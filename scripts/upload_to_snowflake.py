"""
upload_to_snowflake.py
Uploads every JSON file in ./data/ to the internal stage and
triggers the Snowpipe to ingest them.

Prereqs:
    pip install snowflake-connector-python
    Set env vars: SNOWFLAKE_ACCOUNT, SNOWFLAKE_USER, SNOWFLAKE_PASSWORD
    (account looks like: abc12345.ap-south-1  or  orgname-accountname)

Usage:
    python scripts/upload_to_snowflake.py
"""

import os
from pathlib import Path

import snowflake.connector

DATA_DIR = Path(__file__).resolve().parent.parent / "data"

CONN_PARAMS = {
    "account": os.environ["SNOWFLAKE_ACCOUNT"],
    "user": os.environ["SNOWFLAKE_USER"],
    "password": os.environ["SNOWFLAKE_PASSWORD"],
    "warehouse": "PIPELINE_WH",
    "database": "CRYPTO_DB",
    "schema": "RAW",
    "role": "SYSADMIN",
}


def main() -> None:
    files = sorted(DATA_DIR.glob("*.json"))
    if not files:
        print("No JSON files in ./data — run generate_sample_data.py or fetch_prices.py first.")
        return

    with snowflake.connector.connect(**CONN_PARAMS) as conn:
        cur = conn.cursor()

        for f in files:
            # PUT requires forward slashes and file:// prefix
            local = f.as_posix()
            print(f"Uploading {f.name} ...")
            cur.execute(
                f"PUT 'file://{local}' @CRYPTO_DB.RAW.PRICE_STAGE AUTO_COMPRESS=TRUE OVERWRITE=TRUE"
            )

        print("Refreshing pipe (tells Snowpipe to scan the stage)...")
        cur.execute("ALTER PIPE CRYPTO_DB.RAW.PRICE_PIPE REFRESH")

        print("Pipe status:")
        cur.execute("SELECT SYSTEM$PIPE_STATUS('CRYPTO_DB.RAW.PRICE_PIPE')")
        print(cur.fetchone()[0])

        print("\nDone. Rows will appear in RAW.PRICES_RAW within ~1 minute.")
        print("Check with: SELECT COUNT(*) FROM CRYPTO_DB.RAW.PRICES_RAW;")


if __name__ == "__main__":
    main()
