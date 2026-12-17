# Data card

## Primary real snapshot

`2022-2025-real-v1` contains 1,461 daily GB energy observations and 3,998 market-proxy observations. Energy combines NESO half-hourly National Demand, timestamped day-ahead forecasts, and Open-Meteo GFS forecasts made 24 hours before valid time. Markets use FRED S&P 500, 10-year Treasury yield, broad dollar, and WTI spot series.

## Provenance and licence

`scripts/download_real_data.R` queries stable official endpoints. `data/raw/real_data_manifest.csv` records source, licence, retrieval time, and frozen dates, and `real_data_hashes.csv` records raw SHA-256 hashes. NESO files use the NESO Open Data Licence, Open-Meteo is attributed under CC BY 4.0, and FRED retains source-specific citations. Raw upstream downloads are ignored by Git and rebuilt locally.

## Timing contract

Market observations are lagged one bar. Energy decisions occur at 23:00 UTC before target day. Open-Meteo uses `temperature_2m_previous_day1`, and NESO forecast timestamps must precede the target. Actual load uses a conservative 23-day lag for the stated 21-day publication delay. Row-level point-in-time assertions enforce these rules.

## Test fixture

`2026-08-01-synthetic-v1` remains a deterministic CC0 offline fixture for unit tests only. Its results are not presented as empirical market findings.

## Intended use

Reproducible research, portfolio discussion, and software demonstration. The public market series are proxies, not executable total-return instruments, and are not suitable for live allocation without instrument-level validation.
