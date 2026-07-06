"""
fetch_prices.py
Pulls current prices for a few coins from the free CoinGecko API
and writes one JSON file per run into ./data/.

No API key needed. Run it a few times (or cron it) to accumulate files.

Usage:
    python scripts/fetch_prices.py
"""

import json
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

COINS = ["bitcoin", "ethereum", "solana", "cardano", "dogecoin"]
DATA_DIR = Path(__file__).resolve().parent.parent / "data"

URL = (
    "https://api.coingecko.com/api/v3/simple/price"
    f"?ids={','.join(COINS)}"
    "&vs_currencies=usd"
    "&include_market_cap=true"
    "&include_24hr_vol=true"
)


def fetch() -> list[dict]:
    req = urllib.request.Request(URL, headers={"User-Agent": "snowflake-demo/1.0"})
    with urllib.request.urlopen(req, timeout=30) as resp:
        payload = json.load(resp)

    ts = datetime.now(timezone.utc).replace(microsecond=0).isoformat()
    records = []
    for coin, vals in payload.items():
        records.append(
            {
                "coin": coin,
                "ts": ts,
                "price_usd": vals.get("usd"),
                "market_cap": vals.get("usd_market_cap"),
                "volume_24h": vals.get("usd_24h_vol"),
            }
        )
    return records


def main() -> None:
    DATA_DIR.mkdir(exist_ok=True)
    records = fetch()
    stamp = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%S")
    out = DATA_DIR / f"prices_{stamp}.json"
    out.write_text(json.dumps(records, indent=2))
    print(f"Wrote {len(records)} records -> {out}")


if __name__ == "__main__":
    main()
