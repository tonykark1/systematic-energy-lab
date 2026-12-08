# Model card

## Models

- Naive: expanding training-window mean (no feature information).
- Technical: sign/level rule using lagged rolling information.
- Linear: standardized ordinary least squares with QR/ridge fallback.
- Challenger: squared-error gradient boosting with decision stumps.

All preprocessing is fitted inside each walk-forward training window. The boosted
model is deliberately shallow and exposes split features, cut points, and updates.

## Selection and evaluation

Models are selected on expanding-window validation RMSE. The last chronological 20%
is untouched until the protocol fingerprint is written. Performance is reported by
calendar subperiod with gross and net economics where a trading rule is formed.
Forecast-error dispersion is also reported fold by fold rather than only as pooled RMSE.

## Model risk

Serial dependence reduces effective sample size, forecast errors are regime dependent,
mean-variance weights are estimation-sensitive, and the four-year real snapshot covers
few regimes. FRED series are proxies rather than executable instruments. A stronger
challenger is not evidence of causal or live-market predictability. In this study the
boosted challenger is rejected because it underperforms linear and official baselines.
