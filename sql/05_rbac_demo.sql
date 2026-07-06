-- ============================================================
-- 05_rbac_demo.sql
-- Prove the RBAC boundaries work (roles created in 00_setup.sql)
-- ============================================================

-- ------------------------------------------------------------
-- 1. As ANALYST_ROLE: marts are readable...
-- ------------------------------------------------------------
USE ROLE ANALYST_ROLE;
USE WAREHOUSE PIPELINE_WH;

SELECT * FROM CRYPTO_DB.MARTS.LATEST_PRICES;          -- works
SELECT * FROM CRYPTO_DB.MARTS.PRICE_TRENDS LIMIT 10;  -- works

-- ------------------------------------------------------------
-- 2. ...but RAW and CLEAN are invisible, and writes fail
-- ------------------------------------------------------------
-- Each of these should FAIL with "does not exist or not authorized":
-- SELECT * FROM CRYPTO_DB.RAW.PRICES_RAW LIMIT 5;
-- SELECT * FROM CRYPTO_DB.CLEAN.PRICES LIMIT 5;
-- DELETE FROM CRYPTO_DB.MARTS.LATEST_PRICES;   -- fails: no DML privilege

-- ------------------------------------------------------------
-- 3. Inspect the grants (as SYSADMIN)
-- ------------------------------------------------------------
USE ROLE SYSADMIN;
SHOW GRANTS TO ROLE ANALYST_ROLE;
SHOW GRANTS TO ROLE PIPELINE_ENGINEER;
SHOW GRANTS ON SCHEMA CRYPTO_DB.MARTS;

-- ------------------------------------------------------------
-- INTERVIEW TALKING POINTS
-- ------------------------------------------------------------
-- * Snowflake RBAC is role-based only — privileges go to roles,
--   roles go to users (or other roles = role hierarchy).
-- * FUTURE GRANTS (used in 00_setup.sql) mean new tables in MARTS
--   are automatically visible to analysts — no grant drift.
-- * Best practice hierarchy: ACCOUNTADMIN > SYSADMIN > custom roles.
--   Never do day-to-day work as ACCOUNTADMIN.
