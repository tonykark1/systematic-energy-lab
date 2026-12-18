# Heat-related excess mortality early warning (domain `heat_mortality`)

**Bottom line.** As-issued 1-7 day temperature forecasts improve probabilistic forecasts of next week's
summer deaths in 56 Southern-European regions by 28% over a EuroMOMO-style seasonal baseline on the
untouched 2024 holdout (DM p = 0.02, BH-adjusted 0.08) and 12% in 2025 (p < 0.001), but a plain DLNM
fed the same forecasts captures all of it, and in 2026 the temperature models over-predicted and lost
to the baseline. A cost-based activation rule helps only for cheap actions (c/L <= 0.1).

* Report: [`reports/heat_mortality_report.html`](reports/heat_mortality_report.html) (self-contained) and [`reports/heat_mortality_report.pdf`](reports/heat_mortality_report.pdf); source `reports/heat_mortality_report.qmd`.
* Cards: [`reports/DATA_CARD.md`](reports/DATA_CARD.md), [`reports/MODEL_CARD.md`](reports/MODEL_CARD.md), [`reports/LIMITATIONS.md`](reports/LIMITATIONS.md); decisions and rejected ideas in [`reports/EXPERIMENT_LOG.md`](reports/EXPERIMENT_LOG.md).
* Evidence tables: `outputs/` (dev, holdout, fresh predictions; `eval_*.csv` summaries, DM/BH tests, MCS, decision costs, ACI coverage; `robustness.csv`).

## Pipeline

```
Rscript domains/heat_mortality/scripts/01_download.R          # Eurostat, NOAA GSOD, Open-Meteo previous-runs (cached, paced)
Rscript domains/heat_mortality/scripts/02_build_panel.R       # frozen processed snapshot + SHA-256 manifest
Rscript domains/heat_mortality/scripts/03_dev_walkforward.R   # validation gate (Greece, 2 seasons) + dev walk-forward + selection
Rscript domains/heat_mortality/scripts/04_holdout_fresh.R     # one-shot holdout 2024 (evaluate_holdout_once) + fresh 2025/2026
Rscript domains/heat_mortality/scripts/05_robustness.R        # post-holdout robustness
Rscript domains/heat_mortality/scripts/06_figures.R
Rscript domains/heat_mortality/tests/test_heat_mortality.R    # deterministic tests (synthetic fixtures)
quarto render domains/heat_mortality/reports/heat_mortality_report.qmd --to html,typst
```

Shared package functions reused: `walk_forward`-style expanding folds, `evaluate_holdout_once`,
`assert_point_in_time`, `fit_quantile_linear`/`qra_predict`, `fit_boosted_stumps`, `conformal_quantiles`,
`adaptive_conformal_feedback` (delayed regime), `prob_exceed`, `newsvendor_action`, `reserve_decision_cost`,
`giacomini_white`, `model_confidence_set`, `adjust_research_tests`, `moving_block_p_value`, `feature_drift_report`.
Added to the shared package (additive, tested in `tests/run_all.R`): `weighted_interval_score`, `brier_score`,
`quantile_coverage`, and `file_sha256` (makes `verify_data_manifest` work on R < 4.5).

## Report design: what was borrowed

* **Copernicus European State of the Climate / ECMWF verification reports**: a boxed "key messages" summary at the top and a single key-numbers table before any method.
* **EuroMOMO bulletins**: observed weekly deaths as points against a baseline line with a shaded band, per region, and the same baseline definition (weeks 16-25 and 37-44, 5 years, 2020-2022 excluded).
* **ONS excess-mortality reports**: plain-language statement of what the baseline is and why some years are excluded, and explicit "provisional data" caveats.
* **Lancet Countdown indicators**: one indicator per chart with a one-line takeaway subtitle; consistent colour-blind-safe palette (Okabe-Ito) across every figure.
