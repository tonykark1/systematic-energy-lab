# Experiment log

All ideas are registered before the final holdout is opened. Adjusted p-values are
computed across the registered family. Failed ideas remain in this file.

| ID | Registered hypothesis | Decision rule | Status | Reason |
|---|---|---|---|---|
| MA-01 | 60-day trend predicts next-day sign across assets | validation net Sharpe > 0 | retained for test | pre-registered baseline |
| MA-02 | value improves trend after costs | validation net Sharpe improves by 0.10 | rejected | slow signal added turnover without stable uplift |
| MA-03 | unconstrained mean-variance dominates risk parity | lower validation ES at equal return | rejected | covariance/mean estimation instability |
| EN-01 | lagged load and weather improve next-day load RMSE | lower RMSE than seasonal naive | retained for test | physical-driver hypothesis |
| EN-02 | boosted stumps beat linear load forecast by 5% | relative validation RMSE <= 0.95 | rejected | linear RMSE was lower in validation and holdout |
| EX-01 | VWAP-style execution reduces shortfall vs market | mean shortfall lower at equal filled quantity | inconclusive | one frozen scenario is insufficient for inference |

No row may be deleted because it failed. New hypotheses receive new IDs.
