# Air-quality track: next-day AQI exceedance vs the official forecast

**Bottom line.** A leakage-controlled post-processor beat the recalibrated official AirNow forecast for ozone on the one-shot 2025 holdout (−10% Brier, Holm p = 0.005). The gain did not replicate on 2026 data (−1%, p = 0.29) and is concentrated in Southern California. For PM2.5 the gain was never significant. The robust result concerns decisions rather than forecasting skill: treating the *official* forecast as a probability, by recalibration, and alerting when p > C/L beats the "alert if forecast > 100" rule at low cost–loss ratios (ozone, C/L = 0.1: −34% expected cost in 2025, −26% in 2026).

* Report: [reports/air_quality_exceedance_report.html](reports/air_quality_exceedance_report.html) and [PDF](reports/air_quality_exceedance_report.pdf)
* Cards: [data](reports/DATA_CARD.md), [model](reports/MODEL_CARD.md), [limitations](reports/LIMITATIONS.md), [experiment log](EXPERIMENT_LOG.md)
* Data: AirNow `reportingarea.dat` daily archive, frozen panel `data/processed/airnow_panel.csv.gz` with SHA-256 hashes in `data/data_manifest.yml`
* Reproduce: `bash domains/air_quality/scripts/reproduce.sh` from the repository root (`REBUILD=1` re-downloads the data)
* Tests: `Rscript domains/air_quality/tests/test_air_quality.R` (7 checks) and `Rscript tests/run_all.R` (31 checks, including the new shared functions)

| Folder | Contents |
|---|---|
| `scripts/` | 01 download, 02 panel, 03 weather (abandoned, D7), `aq_common.R`, 10 dev (with `--gate`), 20 holdout (one-shot), 30 fresh 2026, 40 robustness, 50 charts, 60 report |
| `outputs/dev`, `holdout`, `fresh2026`, `robustness` | Scores, DM tests, decisions, intervals, reliability, by-area and regime tables, and predictions |
| `reports/` | The report, its template, figures and cards |
