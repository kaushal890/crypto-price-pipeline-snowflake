"""
streamlit_app.py — Streamlit in Snowflake dashboard

How to deploy:
1. Snowsight -> Projects -> Streamlit -> + Streamlit App
2. Database: CRYPTO_DB, Schema: MARTS, Warehouse: PIPELINE_WH
3. Paste this entire file, click Run.

Uses only MARTS tables — so it also works when you log in
with ANALYST_ROLE (nice RBAC demo).
"""

import streamlit as st
import pandas as pd
from snowflake.snowpark.context import get_active_session

st.set_page_config(page_title="Crypto Pipeline", layout="wide")
session = get_active_session()

# Point the app at the right database/schema (Streamlit's default is the
# user's own DB, so MARTS tables won't resolve without this).
session.sql("USE DATABASE CRYPTO_DB").collect()
session.sql("USE SCHEMA MARTS").collect()

st.title("🪙 Crypto Price Pipeline")
st.caption(
    "Snowpipe → Stream → Tasks → Dynamic Tables → Streamlit. "
    "All inside Snowflake."
)

# ---------------- Latest snapshot ----------------
latest = session.sql(
    "SELECT COIN, PRICE_TS, PRICE_USD, MARKET_CAP, VOLUME_24H "
    "FROM MARTS.LATEST_PRICES ORDER BY MARKET_CAP DESC"
).to_pandas()

cols = st.columns(len(latest))
for col, (_, row) in zip(cols, latest.iterrows()):
    col.metric(
        label=row["COIN"].capitalize(),
        value=f"${row['PRICE_USD']:,.2f}",
    )

st.divider()

# ---------------- Trend explorer ----------------
coins = latest["COIN"].tolist()
left, right = st.columns([1, 3])

with left:
    coin = st.selectbox("Coin", coins)
    metric = st.radio("Metric", ["Price + Moving Averages", "% Change", "Volatility"])

trends = session.sql(
    f"""
    SELECT PRICE_TS, PRICE_USD, MA_7, MA_30, PCT_CHANGE, VOLATILITY_7
    FROM MARTS.PRICE_TRENDS
    WHERE COIN = '{coin}'
    ORDER BY PRICE_TS
    """
).to_pandas()
trends = trends.set_index("PRICE_TS")

with right:
    if metric == "Price + Moving Averages":
        st.line_chart(trends[["PRICE_USD", "MA_7", "MA_30"]])
    elif metric == "% Change":
        st.bar_chart(trends[["PCT_CHANGE"]])
    else:
        st.area_chart(trends[["VOLATILITY_7"]])

st.divider()

# ---------------- Raw mart data ----------------
with st.expander("Underlying data (MARTS.PRICE_TRENDS)"):
    st.dataframe(trends.reset_index(), use_container_width=True)

st.caption(
    "Data freshness is governed by the Dynamic Tables' TARGET_LAG (10 min) "
    "and the task schedule (5 min)."
)
