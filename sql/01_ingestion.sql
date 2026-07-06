-- ============================================================
-- 01_ingestion.sql
-- Stage + File Format + Raw table (VARIANT) + Snowpipe
-- Run as: PIPELINE_ENGINEER (or SYSADMIN)
-- ============================================================

USE ROLE SYSADMIN;
USE WAREHOUSE PIPELINE_WH;
USE DATABASE CRYPTO_DB;
USE SCHEMA RAW;

-- ------------------------------------------------------------
-- 1. File format — one JSON document per file
-- ------------------------------------------------------------
CREATE OR REPLACE FILE FORMAT RAW.JSON_FMT
  TYPE = 'JSON'
  STRIP_OUTER_ARRAY = TRUE      -- files contain a JSON array of records
  COMMENT = 'JSON format for crypto price files';

-- ------------------------------------------------------------
-- 2. Internal stage — files land here via PUT (or SnowSQL / Python)
--    (For the S3 + auto-ingest variant, see notes at the bottom)
-- ------------------------------------------------------------
CREATE OR REPLACE STAGE RAW.PRICE_STAGE
  FILE_FORMAT = RAW.JSON_FMT
  COMMENT = 'Landing stage for daily crypto price JSON files';

-- ------------------------------------------------------------
-- 3. Raw landing table — schema-on-read with VARIANT
--    We keep the raw JSON untouched + metadata for lineage
-- ------------------------------------------------------------
CREATE OR REPLACE TABLE RAW.PRICES_RAW (
  RECORD        VARIANT,                                     -- the raw JSON record
  SRC_FILE      VARCHAR,                                     -- which file it came from
  SRC_ROW       NUMBER,                                      -- row number in file
  LOADED_AT     TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()    -- ingestion time
);

-- ------------------------------------------------------------
-- 4. Snowpipe — auto-loads any new file that lands on the stage
--    For INTERNAL stages, trigger with: ALTER PIPE ... REFRESH
--    (S3 external stages get true event-driven auto-ingest)
-- ------------------------------------------------------------
CREATE OR REPLACE PIPE RAW.PRICE_PIPE
  COMMENT = 'Auto-ingest crypto price JSON from PRICE_STAGE into PRICES_RAW'
AS
  COPY INTO RAW.PRICES_RAW (RECORD, SRC_FILE, SRC_ROW)
  FROM (
    SELECT
      $1,
      METADATA$FILENAME,
      METADATA$FILE_ROW_NUMBER
    FROM @RAW.PRICE_STAGE
  )
  FILE_FORMAT = (FORMAT_NAME = 'RAW.JSON_FMT');

-- ------------------------------------------------------------
-- 5. HOW TO LOAD FILES (run these from SnowSQL or Python connector)
-- ------------------------------------------------------------
-- Step A: upload file(s) to the stage
--   PUT file:///path/to/data/prices_2026-07-05.json @CRYPTO_DB.RAW.PRICE_STAGE AUTO_COMPRESS=TRUE;
--
-- Step B: tell the pipe to scan the stage for new files
--   ALTER PIPE CRYPTO_DB.RAW.PRICE_PIPE REFRESH;
--
-- Step C: check pipe status + load history
--   SELECT SYSTEM$PIPE_STATUS('CRYPTO_DB.RAW.PRICE_PIPE');
--   SELECT * FROM TABLE(INFORMATION_SCHEMA.COPY_HISTORY(
--       TABLE_NAME => 'PRICES_RAW', START_TIME => DATEADD(HOUR, -2, CURRENT_TIMESTAMP())));

-- ------------------------------------------------------------
-- 6. Quick peek at raw JSON + semi-structured querying demo
-- ------------------------------------------------------------
-- SELECT
--   RECORD:coin::STRING        AS coin,
--   RECORD:price_usd::FLOAT    AS price_usd,
--   RECORD:ts::TIMESTAMP_NTZ   AS price_ts,
--   SRC_FILE,
--   LOADED_AT
-- FROM RAW.PRICES_RAW
-- LIMIT 20;

-- ============================================================
-- OPTIONAL: S3 external stage variant (true auto-ingest)
-- ============================================================
-- 1. CREATE STORAGE INTEGRATION s3_int TYPE=EXTERNAL_STAGE
--      STORAGE_PROVIDER='S3' ENABLED=TRUE
--      STORAGE_AWS_ROLE_ARN='arn:aws:iam::<acct>:role/snowflake-role'
--      STORAGE_ALLOWED_LOCATIONS=('s3://your-bucket/prices/');
-- 2. CREATE STAGE with STORAGE_INTEGRATION = s3_int
-- 3. CREATE PIPE ... AUTO_INGEST = TRUE
-- 4. Point S3 bucket event notifications at the pipe's SQS ARN
--    (found in: SHOW PIPES -> notification_channel column)
