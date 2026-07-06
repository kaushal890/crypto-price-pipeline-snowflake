-- ============================================================
-- 02_streams_tasks.sql
-- Stream (CDC) on the raw table + a chained Task pipeline:
--   TASK 1: consume stream -> MERGE into CLEAN.PRICES
--   TASK 2: (chained) rebuild CLEAN.DAILY_SUMMARY
-- Run as: SYSADMIN
-- ============================================================

USE ROLE SYSADMIN;
USE WAREHOUSE PIPELINE_WH;
USE DATABASE CRYPTO_DB;

-- ------------------------------------------------------------
-- 1. Target clean table — typed, deduplicated
-- ------------------------------------------------------------
CREATE OR REPLACE TABLE CLEAN.PRICES (
  COIN        VARCHAR       NOT NULL,
  PRICE_TS    TIMESTAMP_NTZ NOT NULL,
  PRICE_USD   FLOAT,
  MARKET_CAP  FLOAT,
  VOLUME_24H  FLOAT,
  SRC_FILE    VARCHAR,
  UPDATED_AT  TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
  CONSTRAINT PK_PRICES PRIMARY KEY (COIN, PRICE_TS)   -- informational in Snowflake
);

-- ------------------------------------------------------------
-- 2. Stream — captures only NEW rows landing in RAW.PRICES_RAW
--    APPEND_ONLY because Snowpipe only inserts
-- ------------------------------------------------------------
CREATE OR REPLACE STREAM RAW.PRICES_RAW_STREAM
  ON TABLE RAW.PRICES_RAW
  APPEND_ONLY = TRUE
  COMMENT = 'CDC stream: new raw price rows awaiting transformation';

-- Check what's waiting in the stream:
-- SELECT COUNT(*) FROM RAW.PRICES_RAW_STREAM;
-- SELECT SYSTEM$STREAM_HAS_DATA('RAW.PRICES_RAW_STREAM');

-- ------------------------------------------------------------
-- 3. TASK 1 — root task, runs every 5 minutes, but ONLY when
--    the stream actually has data (WHEN clause = zero wasted credits)
-- ------------------------------------------------------------
CREATE OR REPLACE TASK CLEAN.T_LOAD_PRICES
  WAREHOUSE = PIPELINE_WH
  SCHEDULE  = '5 MINUTE'
  WHEN SYSTEM$STREAM_HAS_DATA('CRYPTO_DB.RAW.PRICES_RAW_STREAM')
AS
  MERGE INTO CLEAN.PRICES tgt
  USING (
    -- Flatten JSON + dedupe within the batch (last write wins)
    SELECT
      RECORD:coin::STRING           AS COIN,
      RECORD:ts::TIMESTAMP_NTZ      AS PRICE_TS,
      RECORD:price_usd::FLOAT       AS PRICE_USD,
      RECORD:market_cap::FLOAT      AS MARKET_CAP,
      RECORD:volume_24h::FLOAT      AS VOLUME_24H,
      SRC_FILE
    FROM CRYPTO_DB.RAW.PRICES_RAW_STREAM
    QUALIFY ROW_NUMBER() OVER (
      PARTITION BY RECORD:coin::STRING, RECORD:ts::TIMESTAMP_NTZ
      ORDER BY LOADED_AT DESC
    ) = 1
  ) src
  ON  tgt.COIN     = src.COIN
  AND tgt.PRICE_TS = src.PRICE_TS
  WHEN MATCHED THEN UPDATE SET
    tgt.PRICE_USD  = src.PRICE_USD,
    tgt.MARKET_CAP = src.MARKET_CAP,
    tgt.VOLUME_24H = src.VOLUME_24H,
    tgt.SRC_FILE   = src.SRC_FILE,
    tgt.UPDATED_AT = CURRENT_TIMESTAMP()
  WHEN NOT MATCHED THEN INSERT
    (COIN, PRICE_TS, PRICE_USD, MARKET_CAP, VOLUME_24H, SRC_FILE)
  VALUES
    (src.COIN, src.PRICE_TS, src.PRICE_USD, src.MARKET_CAP, src.VOLUME_24H, src.SRC_FILE);

-- ------------------------------------------------------------
-- 4. Daily summary table + TASK 2 chained AFTER task 1
-- ------------------------------------------------------------
CREATE OR REPLACE TABLE CLEAN.DAILY_SUMMARY (
  COIN         VARCHAR,
  PRICE_DATE   DATE,
  OPEN_USD     FLOAT,
  CLOSE_USD    FLOAT,
  HIGH_USD     FLOAT,
  LOW_USD      FLOAT,
  AVG_USD      FLOAT,
  OBSERVATIONS NUMBER,
  REFRESHED_AT TIMESTAMP_NTZ
);

CREATE OR REPLACE TASK CLEAN.T_DAILY_SUMMARY
  WAREHOUSE = PIPELINE_WH
  AFTER CLEAN.T_LOAD_PRICES          -- <<< task DAG: runs only after task 1
AS
  INSERT OVERWRITE INTO CLEAN.DAILY_SUMMARY
  SELECT
    COIN,
    PRICE_TS::DATE                                                        AS PRICE_DATE,
    FIRST_VALUE(PRICE_USD) OVER (PARTITION BY COIN, PRICE_TS::DATE
                                 ORDER BY PRICE_TS)                       AS OPEN_USD,
    LAST_VALUE(PRICE_USD)  OVER (PARTITION BY COIN, PRICE_TS::DATE
                                 ORDER BY PRICE_TS
                                 ROWS BETWEEN UNBOUNDED PRECEDING
                                          AND UNBOUNDED FOLLOWING)        AS CLOSE_USD,
    MAX(PRICE_USD) OVER (PARTITION BY COIN, PRICE_TS::DATE)               AS HIGH_USD,
    MIN(PRICE_USD) OVER (PARTITION BY COIN, PRICE_TS::DATE)               AS LOW_USD,
    AVG(PRICE_USD) OVER (PARTITION BY COIN, PRICE_TS::DATE)               AS AVG_USD,
    COUNT(*)       OVER (PARTITION BY COIN, PRICE_TS::DATE)               AS OBSERVATIONS,
    CURRENT_TIMESTAMP()                                                   AS REFRESHED_AT
  FROM CLEAN.PRICES
  QUALIFY ROW_NUMBER() OVER (PARTITION BY COIN, PRICE_TS::DATE
                             ORDER BY PRICE_TS) = 1;

-- ------------------------------------------------------------
-- 5. Enable the DAG (children first, then root)
-- ------------------------------------------------------------
ALTER TASK CLEAN.T_DAILY_SUMMARY RESUME;
ALTER TASK CLEAN.T_LOAD_PRICES   RESUME;

-- Run the root task immediately instead of waiting 5 min:
-- EXECUTE TASK CLEAN.T_LOAD_PRICES;

-- ------------------------------------------------------------
-- 6. Monitoring
-- ------------------------------------------------------------
-- SELECT * FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY(
--   SCHEDULED_TIME_RANGE_START => DATEADD(HOUR, -2, CURRENT_TIMESTAMP())))
-- ORDER BY SCHEDULED_TIME DESC;
--
-- Pause everything when done (saves credits):
-- ALTER TASK CLEAN.T_LOAD_PRICES   SUSPEND;
-- ALTER TASK CLEAN.T_DAILY_SUMMARY SUSPEND;
