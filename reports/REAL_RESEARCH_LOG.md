# Real-data research log

| ID | Hypothesis / idea | Frozen decision | Evidence | Status |
|---|---|---|---|---|
| MA-01 | Trend has positive net return after costs | Test under common delayed-execution framework | Negative development and holdout Sharpe; adjusted p = 1.00 | Rejected |
| MA-02 | Composite improves on trend | Same weights/costs, moving-block test | Positive but weak effect; adjusted p = 0.338 | Rejected |
| MA-03 | Carry proxy is broad cross-asset carry | Use only defensible public fields | Only rates has a direct yield; other assets contribute zero rather than fabricated carry | Limited proxy |
| EN-01 | Linear features improve NESO day-ahead peak forecast | Select on walk-forward validation before holdout | 687 MW holdout RMSE vs 712 MW; adjusted p = 0.008 | Supported in sample |
| EN-02 | Boosted stumps improve on linear | 60 rounds, 0.05 learning rate | 1,238 MW holdout RMSE; adjusted p = 1.00 | Rejected |
| EN-03 | Forecast creates useful risk action | Frozen reserve-cost scenario | Linear saves GBP 217k vs no reserve, GBP 25k vs NESO | Scenario-supported |
| EX-01 | Limit execution always improves outcomes | Same real bars and cost assumptions | Better price but 25% unfilled | Rejected as universal claim |

No rejected idea was deleted or relabeled after holdout inspection. New hypotheses require a new frozen protocol and future data.

## 2026-12-01: protocol v2 and fresh 2026 snapshot (Gate A)

- Froze `config/protocol_v2.yml` (probabilistic and decision-aware forecasting, stop gates A/B/C)
  before downloading any 2026 data.
- `scripts/download_real_data.R` now takes `--start/--end/--tag`. The default run was verified
  byte-identical to the frozen v1 panels in a scratch copy.
- Downloaded 2026 NESO, Open-Meteo and FRED data to `data/raw/real_2026/` (not redistributed;
  MD5 hashes committed). Only completeness was checked. The test window is 2026-01-01 to
  2026-10-31 (303 scorable days). NESO has no day-ahead forecast for 2026-09-01.
- Gate A passed. No 2026 outcomes have been inspected.

## 2026-12-01: phases 1-3 on development data (Gate B)

Run with `scripts/energy_probabilistic_dev.R` on walk-forward folds 2-8 (630 days). Each fold is
fitted only on earlier folds; no 2026 or final-holdout data is read.

- **Rejected:** quantile regression averaging on the four sister forecasts. Its mean pinball
  loss (210.9 MW) is worse than simple split-conformal intervals around the linear forecast
  (200.8 MW). The sisters are highly collinear and the early folds are short.
- **Passed:** adaptive conformal intervals (gamma 0.01, chosen on development data). Coverage
  is 89.5% vs 91.8% for split conformal at 90% nominal, with intervals 7% narrower.
- **Passed:** the newsvendor reserve rule (procure if P(peak > threshold) > reserve cost /
  shortage penalty). Using conformal-linear quantiles it is cheaper than the point-forecast rule
  in 37 of 60 cost scenarios (dearer in 8); using QRA quantiles, in 43 (dearer in 8). The NESO
  point rule is cheaper in only 12.
- These choices are frozen in `config/protocol_v2.yml` before any 2026 outcome is examined.
