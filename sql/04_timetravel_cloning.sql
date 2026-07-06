-- ============================================================
-- 04_timetravel_cloning.sql
-- Time Travel + UNDROP + Zero-Copy Cloning demo
-- Great "live demo" script for interviews.
-- Run as: SYSADMIN
-- ============================================================

USE ROLE SYSADMIN;
USE WAREHOUSE PIPELINE_WH;
USE DATABASE CRYPTO_DB;
USE SCHEMA CLEAN;

-- ------------------------------------------------------------
-- PART A: TIME TRAVEL — recover from a bad UPDATE
-- ------------------------------------------------------------

-- 0. Baseline
SELECT COUNT(*) AS row_count, AVG(PRICE_USD) AS avg_price FROM CLEAN.PRICES;

-- 1. Note the current time (or grab the query id of the next statement)
SET before_disaster = CURRENT_TIMESTAMP()::STRING;

-- 2. "Oops" — someone corrupts every price
UPDATE CLEAN.PRICES SET PRICE_USD = PRICE_USD * 100;

-- 3. Confirm the damage
SELECT AVG(PRICE_USD) AS corrupted_avg FROM CLEAN.PRICES;

-- 4. Query the past — table AS IT WAS before the update
SELECT AVG(PRICE_USD) AS avg_before_disaster
FROM CLEAN.PRICES AT (TIMESTAMP => $before_disaster::TIMESTAMP_LTZ);

-- Alternative syntaxes worth knowing:
--   AT (OFFSET => -60*5)                       -- 5 minutes ago
--   BEFORE (STATEMENT => '<query_id>')          -- just before a specific query

-- 5. Restore: swap in a time-travel clone
CREATE OR REPLACE TABLE CLEAN.PRICES_RESTORED
  CLONE CLEAN.PRICES AT (TIMESTAMP => $before_disaster::TIMESTAMP_LTZ);

ALTER TABLE CLEAN.PRICES          SWAP WITH CLEAN.PRICES_RESTORED;
DROP  TABLE CLEAN.PRICES_RESTORED;   -- this is now the corrupted copy

-- 6. Verify recovery
SELECT AVG(PRICE_USD) AS recovered_avg FROM CLEAN.PRICES;

-- ------------------------------------------------------------
-- PART B: UNDROP — resurrect a dropped table
-- ------------------------------------------------------------
DROP TABLE CLEAN.DAILY_SUMMARY;
-- SELECT * FROM CLEAN.DAILY_SUMMARY;   -- fails: does not exist

UNDROP TABLE CLEAN.DAILY_SUMMARY;       -- back from the dead
SELECT COUNT(*) FROM CLEAN.DAILY_SUMMARY;

-- ------------------------------------------------------------
-- PART C: ZERO-COPY CLONING — instant dev environment
-- ------------------------------------------------------------

-- Clone the ENTIRE clean schema in seconds, zero extra storage
CREATE OR REPLACE SCHEMA CRYPTO_DB.DEV_CLEAN CLONE CRYPTO_DB.CLEAN;

-- Prove independence: mutate the clone, prod is untouched
DELETE FROM CRYPTO_DB.DEV_CLEAN.PRICES WHERE COIN = 'bitcoin';

SELECT 'PROD' AS env, COUNT(*) AS btc_rows
FROM CRYPTO_DB.CLEAN.PRICES WHERE COIN = 'bitcoin'
UNION ALL
SELECT 'DEV', COUNT(*)
FROM CRYPTO_DB.DEV_CLEAN.PRICES WHERE COIN = 'bitcoin';

-- Storage proof: clones share micro-partitions until modified
-- SELECT TABLE_NAME, CLONE_GROUP_ID, ACTIVE_BYTES, TOTAL_BYTES
-- FROM CRYPTO_DB.INFORMATION_SCHEMA.TABLE_STORAGE_METRICS
-- WHERE TABLE_CATALOG = 'CRYPTO_DB';

-- Clean up dev when done
DROP SCHEMA IF EXISTS CRYPTO_DB.DEV_CLEAN;

-- ------------------------------------------------------------
-- INTERVIEW TALKING POINTS
-- ------------------------------------------------------------
-- * Time Travel default retention: 1 day (Standard), up to 90 days
--   (Enterprise) via DATA_RETENTION_TIME_IN_DAYS.
-- * Fail-safe: additional 7 days after Time Travel, Snowflake-support
--   recovery only, not queryable.
-- * Zero-copy clones share underlying micro-partitions; you only pay
--   for storage of changed partitions (copy-on-write).
