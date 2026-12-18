# Flu track: recalibrating the CDC FluSight ensemble

**Bottom line.** No candidate significantly improves the FluSight ensemble's weekly flu
hospital-admission forecasts on the one-shot 2025-26 holdout. The best candidate,
split-conformal CQR, has relative WIS 0.973 with p ≥ 0.44 at every horizon and Holm p = 1.
It repairs 90% interval coverage (0.86 → 0.93) but is 7% worse in early 2026-27. The surge-bed
newsvendor rule saves 14-27% only at extreme shortage penalties, which is not significant, and
the saving reverses in the fresh season. The finding that transfers: using provisional NHSN
first reports for online recalibration works as well as an oracle that sees settled data,
while waiting for settled data is worse.

| Deliverable | Path |
|---|---|
| Report (self-contained HTML / PDF) | `reports/flu_report.html`, `reports/flu_report.pdf` (source `reports/flu_report.qmd`) |
| Experiment log incl. rejected ideas | `reports/EXPERIMENT_LOG.md` |
| Data card / model card / limitations | `reports/DATA_CARD.md`, `reports/MODEL_CARD.md`, `reports/LIMITATIONS.md` |
| Frozen snapshot + SHA-256 manifest | `data/processed/`, `data/data_manifest.yml` |
| Frozen protocol, holdout guard | `outputs/protocol.json`, `outputs/holdout_guard.txt` |
| Results tables | `outputs/*.csv` |
| Domain tests | `tests/test_flu.R` (leakage perturbation tests, manifest, timing gate) |

## Pipeline (run from the repository root)
```
R CMD INSTALL .
python3 domains/flu/scripts/01_download_snapshot.py   # optional: rebuilds the committed snapshot
Rscript domains/flu/scripts/02_build_panel.R
Rscript domains/flu/scripts/03_walk_forward.R          # ~15 min, checkpointed in outputs/fc/
Rscript domains/flu/scripts/04_dev_select.R
Rscript domains/flu/scripts/05_holdout.R               # refuses to run twice (guard file)
Rscript domains/flu/scripts/06_decision_robustness_fresh.R
python3 domains/flu/scripts/07_charts.py && python3 domains/flu/scripts/08_tables.py
(cd domains/flu/reports && quarto render flu_report.qmd --to html)
NODE_PATH=$(npm root -g) node domains/flu/scripts/09_pdf.js   # PDF via headless Chromium
Rscript tests/run_all.R && Rscript domains/flu/tests/test_flu.R
```
To re-run 05 you must delete `outputs/holdout_guard.txt`. That is a deliberate and visible
act, and the guard file is in git.

## Reused from the shared package
`verify_data_manifest` (new `manifest` argument), `assert_point_in_time`,
`fit_quantile_linear` (inside `quantile_linear_recalibrate`), `adaptive_conformal_feedback`
(the residual-ACI candidate), `model_confidence_set`, `.nw_cov` (inside the clustered DM),
`pinball_loss`, `protocol_fingerprint` / `evaluate_holdout_once`, `feature_drift_report`.
New shared code is in `R/epi_forecast.R` and `sha256_file` in `R/data_integrity.R`. All
changes are additive and tested in `tests/run_all.R`.

## Report design: what was borrowed
The pages could not be fetched (cdc.gov is blocked from this environment), so these notes come
from search summaries and familiarity with the publications.
- **CDC FluSight season evaluation reports (2023-24, 2024-25).** Relative WIS against the
  FluSight baseline as the headline skill metric. Coverage at 50/95% (here 50/90/95%). A
  per-jurisdiction breakdown, which shows smaller jurisdictions are harder.
- **Mathis et al. 2024 (Nat Commun) and Cramer et al. 2022 (PNAS).** Skill-by-horizon
  panels, coverage-by-horizon panels, and a fan chart of the national forecast against
  observed values.
- **MMWR / ECDC ERVISS weekly summaries.** A verdict box first, then a key-numbers box, then
  short bullet findings in plain language.
- **Central-bank forecast-evaluation reports (e.g. inflation-report fan charts).** 50%/90%
  bands with darker inner shading, sample periods shaded in the background, and a timing /
  information-set diagram.
- Okabe-Ito colour-blind-safe palette, used consistently: ensemble blue, CQR vermillion,
  baseline grey.
