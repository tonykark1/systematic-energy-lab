# Acceptance audit

Audit date: 2026-08-01. Evidence is tied to current source, generated outputs, or an
explicit test. Synthetic results demonstrate the workflow and are not live claims.

| Requirement | Evidence | Status |
|---|---|---|
| Connected multi-asset and energy tracks | `scripts/reproduce.R`; shared feature/model/risk modules | Pass |
| Point-in-time construction and publication lags | `R/point_in_time.R`, `R/features.R`; deliberate-leak and as-of tests | Pass |
| Naive, technical, linear, then one interpretable ML challenger | `R/models.R`; `outputs/model_comparison.csv` | Pass |
| Fold-local scaling and feature screening | `R/preprocess.R`, `R/walk_forward.R`; training-only test | Pass |
| Walk-forward validation and untouched holdout | `outputs/model_fold_dispersion.csv`; frozen fingerprint and one-use test | Pass |
| Costs, turnover, slippage, capacity, participation, delay | `R/portfolio.R`; `outputs/capacity.csv`; delay/cost tests | Pass |
| Volatility scaling, risk parity, constrained mean-variance | `R/portfolio.R`; `outputs/portfolio_weights.csv` | Pass |
| Exposure, drawdown, tail loss, attribution, scenarios | `outputs/multi_asset_returns.csv`, `strategy_metrics.csv`, `factor_attribution.csv`, `scenarios.csv` | Pass |
| Subperiod/model dispersion | `outputs/subperiod_metrics.csv`, `model_fold_dispersion.csv` | Pass |
| Monitoring | `R/monitoring.R`; `outputs/feature_drift.csv`, `risk_limit_monitor.csv` | Pass |
| Exploratory data analysis | `scripts/run_eda.R`; 12 evidence tables, 9 inspected figures, post-freeze governance note | Pass |
| Multiple-testing discipline and rejected ideas | Moving-block bootstrap plus BH in `R/risk.R`; `outputs/multiple_testing.csv`; experiment log | Pass |
| Honest negative result | Linear beats boosted stumps in validation and holdout; paper rejects challenger | Pass |
| C++20 market, limit, TWAP, VWAP-style simulator | `src/execution_engine.*`; standalone CMake target | Implemented |
| Spread, fees, participation, latency, impact, partial fills | C++ core, R reference, four-order acceptance test | Pass in native and reference modes |
| Native R interface, fill logs, implementation shortfall | `src/native_interface.cpp`, `R/execution.R`, generated execution CSVs | Implemented |
| Immutable, legally redistributable snapshot | CC0 synthetic data, SHA-256 manifest, integrity test | Pass |
| Deterministic raw-to-report run | Fixed seeds and metadata; repeated SHA-256 equality for key CSVs and PDF | Pass |
| Recruiter-openable research paper | Six-page rendered and visually inspected `reports/synthetic/RESEARCH_PAPER.pdf` | Pass |

## Verified commands

```text
Rscript scripts/reproduce.R
Rscript scripts/run_eda.R
Rscript tests/run_all.R
Rscript scripts/build_charts.R
python scripts/build_research_paper.py
```

The local R source suite passes 14 tests. R modules parse and the combined Rd topic
passes `tools::checkRd`. Two consecutive reproductions produced identical SHA-256
hashes for model comparison, holdout predictions, multi-asset returns, fill logs, and
the holdout fingerprint. Two consecutive paper builds produced an identical PDF hash.

## Native verification

The official CRAN Rtools45 GCC 14 base toolchain was extracted into a temporary workspace
and used without a system-wide installation. It compiled the standalone CLI and the R
DLL. R loaded the DLL and `tests/native_manual.R` passed exact native/reference
differential tests for all four order styles. Generated execution output is labeled
`cpp20_native`. GitHub Actions independently builds the package and runs the installed
native acceptance path.
