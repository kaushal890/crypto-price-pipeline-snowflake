"""
generate_sample_data.py
Generates 30 days of realistic-looking hourly-ish crypto price data
as multiple JSON files (one per day) — so you can run the whole
Snowflake pipeline with ZERO external dependencies.

Usage:
    python scripts/generate_sample_data.py
Output:
    data/prices_YYYY-MM-DD.json  (30 files, ~120 records each)
"""

import json
import math
import random
from datetime import datetime, timedelta, timezone
from pathlib import Path

DATA_DIR = Path(__file__).resolve().parent.parent / "data"

# coin: (starting price, daily volatility, market cap multiplier)
COINS = {
    "bitcoin":  (65000.0, 0.03, 19_700_000),
    "ethereum": (3400.0,  0.04, 120_000_000),
    "solana":   (150.0,   0.06, 460_000_000),
    "cardano":  (0.45,    0.05, 35_000_000_000),
    "dogecoin": (0.12,    0.08, 145_000_000_000),
}

DAYS = 30
OBS_PER_DAY = 4  # every 6 hours

random.seed(42)


def main() -> None:
    DATA_DIR.mkdir(exist_ok=True)
    start = datetime.now(timezone.utc).replace(
        hour=0, minute=0, second=0, microsecond=0
    ) - timedelta(days=DAYS)

    prices = {c: p for c, (p, _, _) in COINS.items()}
    total = 0

    for d in range(DAYS):
        day = start + timedelta(days=d)
        records = []
        for obs in range(OBS_PER_DAY):
            ts = day + timedelta(hours=obs * (24 // OBS_PER_DAY))
            for coin, (_, vol, cap_mult) in COINS.items():
                # random walk with slight upward drift + a sine "market cycle"
                drift = 0.0005
                cycle = 0.002 * math.sin(2 * math.pi * d / 14)
                shock = random.gauss(0, vol / math.sqrt(OBS_PER_DAY))
                prices[coin] *= 1 + drift + cycle + shock
                price = round(prices[coin], 6)
                records.append(
                    {
                        "coin": coin,
                        "ts": ts.replace(tzinfo=None).isoformat(),
                        "price_usd": price,
                        "market_cap": round(price * cap_mult, 2),
                        "volume_24h": round(
                            price * cap_mult * random.uniform(0.02, 0.08), 2
                        ),
                    }
                )
        out = DATA_DIR / f"prices_{day.date()}.json"
        out.write_text(json.dumps(records, indent=2))
        total += len(records)

    print(f"Wrote {total} records across {DAYS} files -> {DATA_DIR}/")


if __name__ == "__main__":
    main()
