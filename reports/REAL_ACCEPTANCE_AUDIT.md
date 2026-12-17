# Real-data acceptance audit

| Requirement | Evidence |
|---|---|
| Two connected real-data tracks | `scripts/reproduce_real.R`, `outputs/real/` |
| Point-in-time features and publication lags | `build_multi_asset_features()`, `build_real_energy_features()`, PIT assertions |
| Baselines before ML | Naive, technical, official NESO, linear, then boosted stumps |
| Walk-forward and final holdout | Energy folds and frozen guard `REAL_HOLDOUT_EVALUATED.txt`, development/holdout signal tables |
| Costs, turnover, slippage, capacity, delay | `cost_aware_backtest()` and capacity output |
| Vol scaling, risk parity, constrained MV | Signal sizing and `portfolio_construction_weights.csv` |
| Exposure, drawdown, tail loss, attribution, scenarios | Corresponding `outputs/real/*.csv` tables |
| Multiple testing and rejected ideas | `multiple_testing.csv`, `REAL_RESEARCH_LOG.md` |
| Interpretable ML only | Base-R boosted decision stumps, linear selected |
| Training-window preprocessing | Fold diagnostics and preprocessing unit test |
| Subperiod dispersion | Yearly multi-asset and fold-level energy outputs |
| C++20 market/limit/TWAP/VWAP | Native simulator and four-style tests |
| Spread, fees, participation, latency, impact | `ExecutionParams`, fill log, shortfall table |
| Holdout significance | Diebold-Mariano (HAC, HLN-corrected) in `energy_holdout_dm_test.csv` |
| Robustness addendum | Pooled DM, regime errors, 60-scenario cost sensitivity, conformal coverage, walk-forward-only rule selection frozen in `ENERGY_ADDENDUM_PROTOCOL.txt` |
| R and Python interfaces | Registered `.Call`, `python/systematic_energy_execution.py` |

Verification gates: 24 R source tests, native R/reference differential tests, Python/C++ four-order test, real panel completeness/PIT checks, and visual PDF inspection.

Last verified 2026-12-01 on R 4.6.1 / Rtools 4.5 (Windows 11): `R CMD check --no-manual` Status OK
(0 errors, 0 warnings, 0 notes). `scripts/reproduce.ps1` reproduced every `outputs/real/` table byte-for-byte
from the frozen snapshot, and `tests/run_all.R` 24/24 and `tests/real_acceptance.R` pass.
