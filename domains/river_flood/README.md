# river_flood: correcting the National Water Model for high-flow decisions

**Bottom line.** A leakage-controlled quantile-regression (QRA) correction of the as-issued NOAA
National Water Model (NWM) medium-range forecast, tested at 42 USGS gauges on a one-shot holdout
(Oct 2025 - Aug 2026), cuts log-flow CRPS by 73% versus the official NWM. Dressed persistence alone
gets 70%, so the genuine gain over the hard benchmark is 6-10% CRPS per lead (significant after BH).
Q99-exceedance Brier skill is +25-62% versus NWM but only -1 to +12% versus persistence. A
barrier-deployment cost-loss rule built on it does **not** beat the official NWM's own
"forecast > Q99" signal at days 3-5. The GPD tail adds nothing. The result survives the NWM v3.1
upgrade (fresh data, Aug-Dec 2026), with adaptive conformal recalibration restoring coverage.

- Report: `reports/river_flood_report.html` (self-contained) and `reports/river_flood_report.pdf`
- Decisions, including rejected ideas: `reports/EXPERIMENT_LOG.md`; data: `reports/DATA_CARD.md`;
  model: `reports/MODEL_CARD.md`; limitations: `reports/LIMITATIONS.md`
- Tables behind every number: `outputs/tables/*.csv`; frozen protocol: `outputs/protocol_frozen.txt`;
  holdout guard: `outputs/holdout_guard.txt`

## Layout (mirrors the energy track)
`scripts/01-03` download (seeded site selection, as-issued NWM via HTTP range reads, USGS),
`04` frozen panel + SHA-256 manifest (`data/manifest.yml`), `05` validation gate + dev walk-forward +
freeze, `06` one-shot holdout + fresh check, `07` tests, calibration, decision value and robustness,
`river_lib.R` model set. `tests/test_river_flood.R` holds the deterministic tests: embargo, bias
recovery on a labelled synthetic fixture, GPD tail, DM, relative value, holdout guard, point-in-time
gate, manifest. See the report appendix for the run order.

## Report design: what was borrowed
- **GloFAS forecast-skill product (ECMWF/CEMS)**: per-station CRPSS by lead against a persistence
  benchmark, and the idea of a headline skill per gauge (map + per-gauge bars).
- **USGS water-year streamflow summaries**: a national gauge map with a plain-language summary first.
- **Flood Forecasting Centre annual review (Met Office/Environment Agency)**: a performance-statistics
  key-figures box near the top.
- **ECMWF verification and central-bank report conventions**: bottom line first, a key-numbers box,
  reliability diagrams, a consistent colour-blind-safe Okabe-Ito palette per method, labelled units,
  and a reproducibility appendix.

PDF rendering: Quarto's Typst engine needs packages from a host blocked in this environment, so the
PDF is printed from the self-contained HTML with headless Chromium (Playwright).
