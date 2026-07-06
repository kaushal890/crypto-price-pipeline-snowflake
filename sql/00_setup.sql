-- ============================================================
-- 00_setup.sql
-- Crypto Price Pipeline — Zero-Touch ELT in Snowflake
-- Creates: warehouse, database, schemas, roles (RBAC)
-- Run as: ACCOUNTADMIN (once), then switch to SYSADMIN
-- ============================================================

USE ROLE ACCOUNTADMIN;

-- ------------------------------------------------------------
-- 1. Warehouse (XS + aggressive auto-suspend = near-zero cost)
-- ------------------------------------------------------------
CREATE WAREHOUSE IF NOT EXISTS PIPELINE_WH
  WAREHOUSE_SIZE   = 'XSMALL'
  AUTO_SUSPEND     = 60          -- suspend after 60s idle
  AUTO_RESUME      = TRUE
  INITIALLY_SUSPENDED = TRUE
  COMMENT = 'XS warehouse for the crypto price pipeline';

-- ------------------------------------------------------------
-- 2. Database + layered schemas (RAW -> CLEAN -> MARTS)
-- ------------------------------------------------------------
CREATE DATABASE IF NOT EXISTS CRYPTO_DB
  COMMENT = 'End-to-end crypto price pipeline demo';

CREATE SCHEMA IF NOT EXISTS CRYPTO_DB.RAW
  COMMENT = 'Landing zone - Snowpipe loads raw JSON here';

CREATE SCHEMA IF NOT EXISTS CRYPTO_DB.CLEAN
  COMMENT = 'Deduplicated, typed tables built by Streams + Tasks';

CREATE SCHEMA IF NOT EXISTS CRYPTO_DB.MARTS
  COMMENT = 'Analytics-ready aggregates (Dynamic Tables live here)';

-- ------------------------------------------------------------
-- 3. RBAC — two roles: engineer (read/write) + analyst (read-only marts)
-- ------------------------------------------------------------
CREATE ROLE IF NOT EXISTS PIPELINE_ENGINEER;
CREATE ROLE IF NOT EXISTS ANALYST_ROLE;

-- Role hierarchy: SYSADMIN owns everything engineers create
GRANT ROLE PIPELINE_ENGINEER TO ROLE SYSADMIN;
GRANT ROLE ANALYST_ROLE      TO ROLE SYSADMIN;

-- Engineer: full access to the database + warehouse
GRANT USAGE ON WAREHOUSE PIPELINE_WH TO ROLE PIPELINE_ENGINEER;
GRANT USAGE ON DATABASE CRYPTO_DB    TO ROLE PIPELINE_ENGINEER;
GRANT ALL ON ALL SCHEMAS IN DATABASE CRYPTO_DB TO ROLE PIPELINE_ENGINEER;
GRANT ALL ON FUTURE TABLES IN DATABASE CRYPTO_DB TO ROLE PIPELINE_ENGINEER;
GRANT EXECUTE TASK ON ACCOUNT TO ROLE PIPELINE_ENGINEER;  -- needed to run tasks

-- Analyst: READ-ONLY on MARTS schema only (the interview talking point)
GRANT USAGE ON WAREHOUSE PIPELINE_WH        TO ROLE ANALYST_ROLE;
GRANT USAGE ON DATABASE CRYPTO_DB           TO ROLE ANALYST_ROLE;
GRANT USAGE ON SCHEMA CRYPTO_DB.MARTS       TO ROLE ANALYST_ROLE;
GRANT SELECT ON ALL TABLES IN SCHEMA CRYPTO_DB.MARTS    TO ROLE ANALYST_ROLE;
GRANT SELECT ON FUTURE TABLES IN SCHEMA CRYPTO_DB.MARTS TO ROLE ANALYST_ROLE;
GRANT SELECT ON ALL DYNAMIC TABLES IN SCHEMA CRYPTO_DB.MARTS    TO ROLE ANALYST_ROLE;
GRANT SELECT ON FUTURE DYNAMIC TABLES IN SCHEMA CRYPTO_DB.MARTS TO ROLE ANALYST_ROLE;

-- Grant both roles to yourself so you can test them
-- (replace YOUR_USERNAME with your actual Snowflake username)
SET my_user = CURRENT_USER();
GRANT ROLE PIPELINE_ENGINEER TO USER IDENTIFIER($my_user);
GRANT ROLE ANALYST_ROLE      TO USER IDENTIFIER($my_user);

-- ------------------------------------------------------------
-- 4. Verify
-- ------------------------------------------------------------
SHOW SCHEMAS IN DATABASE CRYPTO_DB;
SHOW GRANTS TO ROLE ANALYST_ROLE;
