-- ============================================================
-- 03_dynamic_tables.sql
-- Dynamic Tables — the modern declarative alternative to
-- Streams + Tasks. You declare the SQL + a TARGET_LAG and
-- Snowflake figures out incremental refreshes itself.
-- Run as: SYSADMIN
-- ============================================================

USE ROLE SYSADMIN;
USE WAREHOUSE PIPELINE_WH;
USE DATABASE CRYPTO_DB;
USE SCHEMA MARTS;

-- ------------------------------------------------------------
-- 1. Moving averages mart — auto-refreshes within 10 minutes
--    of upstream (CLEAN.PRICES) changing. No stream, no task.
-- ------------------------------------------------------------
CREATE OR REPLACE DYNAMIC TABLE MARTS.PRICE_TRENDS
  TARGET_LAG = '10 minutes'
  WAREHOUSE  = PIPELINE_WH
AS
  SELECT
    COIN,
    PRICE_TS,
    PRICE_USD,
    -- 7-observation and 30-observation moving averages
    AVG(PRICE_USD) OVER (PARTITION BY COIN ORDER BY PRICE_TS
                         ROWS BETWEEN 6 PRECEDING AND CURRENT ROW)   AS MA_7,
    AVG(PRICE_USD) OVER (PARTITION BY COIN ORDER BY PRICE_TS
                         ROWS BETWEEN 29 PRECEDING AND CURRENT ROW)  AS MA_30,
    -- Period-over-period return
    (PRICE_USD / NULLIF(LAG(PRICE_USD) OVER (PARTITION BY COIN
                                             ORDER BY PRICE_TS), 0) - 1) * 100
                                                                     AS PCT_CHANGE,
    -- Volatility proxy: stddev over trailing 7 observations
    STDDEV(PRICE_USD) OVER (PARTITION BY COIN ORDER BY PRICE_TS
                            ROWS BETWEEN 6 PRECEDING AND CURRENT ROW) AS VOLATILITY_7
  FROM CRYPTO_DB.CLEAN.PRICES;

-- ------------------------------------------------------------
-- 2. Latest snapshot mart — one row per coin, always fresh
-- ------------------------------------------------------------
CREATE OR REPLACE DYNAMIC TABLE MARTS.LATEST_PRICES
  TARGET_LAG = '10 minutes'
  WAREHOUSE  = PIPELINE_WH
AS
  SELECT COIN, PRICE_TS, PRICE_USD, MARKET_CAP, VOLUME_24H
  FROM CRYPTO_DB.CLEAN.PRICES
  QUALIFY ROW_NUMBER() OVER (PARTITION BY COIN ORDER BY PRICE_TS DESC) = 1;

-- ------------------------------------------------------------
-- 3. Monitoring / manual refresh
-- ------------------------------------------------------------
-- Force an immediate refresh (useful in demos):
-- ALTER DYNAMIC TABLE MARTS.PRICE_TRENDS  REFRESH;
-- ALTER DYNAMIC TABLE MARTS.LATEST_PRICES REFRESH;

-- Refresh history:
-- SELECT * FROM TABLE(INFORMATION_SCHEMA.DYNAMIC_TABLE_REFRESH_HISTORY())
-- ORDER BY REFRESH_START_TIME DESC LIMIT 20;

-- Suspend when you're done experimenting (saves credits):
-- ALTER DYNAMIC TABLE MARTS.PRICE_TRENDS  SUSPEND;
-- ALTER DYNAMIC TABLE MARTS.LATEST_PRICES SUSPEND;

-- ------------------------------------------------------------
-- INTERVIEW TALKING POINT
-- ------------------------------------------------------------
-- Streams + Tasks  = imperative: you write the MERGE, schedule it,
--                    manage the DAG yourself. Full control.
-- Dynamic Tables   = declarative: you write only the SELECT and a
--                    freshness SLA (TARGET_LAG). Snowflake handles
--                    incremental vs full refresh automatically.
-- This project deliberately uses BOTH so you can compare them.
