# Crypto Price Pipeline — Zero-Touch ELT in Snowflake

A small, end-to-end project that exercises the Snowflake features interviewers
actually ask about — with **no external orchestrator** (no Airflow, no dbt).
Snowflake ingests, transforms, and serves the data itself.

![Dashboard](docs/dashboard.png)
<!-- Save your Streamlit-in-Snowflake screenshot as docs/dashboard.png -->

```
JSON files ──PUT──> Internal Stage ──Snowpipe──> RAW.PRICES_RAW (VARIANT)
                                                      │
                                            Stream (append-only CDC)
                                                      │
                                     Task 1: MERGE ──> CLEAN.PRICES
                                                      │
                                     Task 2 (chained) ─> CLEAN.DAILY_SUMMARY
                                                      │
                            Dynamic Tables ──> MARTS.PRICE_TRENDS
                                               MARTS.LATEST_PRICES
                                                      │
                                            Streamlit in Snowflake
                                          (read via ANALYST_ROLE, RBAC)
```

## Features demonstrated

| Feature | Where |
|---|---|
| Snowpipe (continuous ingestion) | `01_ingestion.sql` |
| Semi-structured data (VARIANT, `:` paths) | `01_ingestion.sql`, `02_streams_tasks.sql` |
| Streams (CDC) | `02_streams_tasks.sql` |
| Tasks + task DAG (`AFTER`) + `WHEN SYSTEM$STREAM_HAS_DATA` | `02_streams_tasks.sql` |
| MERGE + QUALIFY + window functions | `02_streams_tasks.sql` |
| Dynamic Tables (`TARGET_LAG`) | `03_dynamic_tables.sql` |
| Time Travel (`AT`, `BEFORE`), UNDROP | `04_timetravel_cloning.sql` |
| Zero-Copy Cloning (table + schema) | `04_timetravel_cloning.sql` |
| RBAC (roles, future grants, hierarchy) | `00_setup.sql`, `05_rbac_demo.sql` |
| Streamlit in Snowflake | `streamlit/streamlit_app.py` |

## Run order

### 1. Generate data (pick one)
```bash
# Offline, zero dependencies — 30 days of synthetic prices:
python scripts/generate_sample_data.py

# Or live data from CoinGecko (run several times / cron it):
python scripts/fetch_prices.py
```

### 2. Set up Snowflake
Run in a Snowsight worksheet, in order:
1. `sql/00_setup.sql` (as ACCOUNTADMIN)
2. `sql/01_ingestion.sql`
3. `sql/02_streams_tasks.sql`
4. `sql/03_dynamic_tables.sql`

### 3. Upload the files
```bash
pip install snowflake-connector-python
export SNOWFLAKE_ACCOUNT=your_account   # e.g. abc12345.ap-south-1
export SNOWFLAKE_USER=your_user
export SNOWFLAKE_PASSWORD=your_password
python scripts/upload_to_snowflake.py
```
Or manually with SnowSQL:
```sql
PUT file:///full/path/to/data/*.json @CRYPTO_DB.RAW.PRICE_STAGE AUTO_COMPRESS=TRUE;
ALTER PIPE CRYPTO_DB.RAW.PRICE_PIPE REFRESH;
```

### 4. Watch it flow
```sql
SELECT COUNT(*) FROM CRYPTO_DB.RAW.PRICES_RAW;                    -- snowpipe landed it
SELECT SYSTEM$STREAM_HAS_DATA('CRYPTO_DB.RAW.PRICES_RAW_STREAM'); -- stream sees it
EXECUTE TASK CRYPTO_DB.CLEAN.T_LOAD_PRICES;                       -- or wait 5 min
SELECT COUNT(*) FROM CRYPTO_DB.CLEAN.PRICES;                      -- merged + deduped
ALTER DYNAMIC TABLE CRYPTO_DB.MARTS.PRICE_TRENDS REFRESH;         -- or wait 10 min
SELECT * FROM CRYPTO_DB.MARTS.LATEST_PRICES;
```

### 5. Demos
- `sql/04_timetravel_cloning.sql` — corrupt → time travel → restore, UNDROP, zero-copy clone
- `sql/05_rbac_demo.sql` — prove analysts see only MARTS
- Deploy `streamlit/streamlit_app.py` via Snowsight → Projects → Streamlit

### 6. IMPORTANT — suspend everything when done
```sql
ALTER TASK CRYPTO_DB.CLEAN.T_LOAD_PRICES   SUSPEND;
ALTER TASK CRYPTO_DB.CLEAN.T_DAILY_SUMMARY SUSPEND;
ALTER DYNAMIC TABLE CRYPTO_DB.MARTS.PRICE_TRENDS  SUSPEND;
ALTER DYNAMIC TABLE CRYPTO_DB.MARTS.LATEST_PRICES SUSPEND;
```

## Cost notes
- XS warehouse + `AUTO_SUSPEND = 60` → each task run costs seconds of compute.
- `WHEN SYSTEM$STREAM_HAS_DATA(...)` means the task **doesn't even wake the
  warehouse** if there's nothing to process.
- Fits comfortably in the 30-day free trial ($400 credits) — realistically uses
  under $2 total if you suspend tasks between sessions.

## Interview narrative (30 seconds)
> "I built a self-managing pipeline entirely inside Snowflake. Snowpipe
> auto-ingests raw JSON into a VARIANT landing table; an append-only Stream
> captures new rows; a Task DAG merges and deduplicates them into a typed
> table using MERGE + QUALIFY, gated by SYSTEM$STREAM_HAS_DATA so idle runs
> cost nothing. The marts layer uses Dynamic Tables with a 10-minute
> TARGET_LAG — so I can compare the imperative Streams+Tasks pattern against
> the declarative Dynamic Tables approach. Governance is future-grant RBAC
> with a read-only analyst role scoped to marts, and I demo Time Travel and
> zero-copy cloning for recovery and dev environments. A Streamlit-in-Snowflake
> dashboard sits on top."

## Common follow-up questions to prep
- Streams: what happens when a stream is consumed? (offset advances only when
  the DML using it **commits**)
- Snowpipe internal vs external stage: internal needs `REFRESH` or REST API;
  S3/GCS/Azure get event-driven `AUTO_INGEST`.
- Dynamic Tables vs Materialized Views vs Streams+Tasks — when to use which.
- Time Travel retention vs Fail-safe.
- Why `QUALIFY ROW_NUMBER()` for dedup instead of `DISTINCT`.
