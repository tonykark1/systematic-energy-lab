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
