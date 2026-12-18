# Model card: next-day AQI > 100 exceedance post-processor

| | |
|---|---|
| Purpose | Probability that the next-day reporting-area AQI for ozone or PM2.5 exceeds 100. The model runs on decision day t after the official AirNow forecast is issued. It feeds a cost–loss alert rule (alert if p > C/L). |
| Primary model | Ridge logistic regression (`fit_logistic_ridge`, ridge 0.01). Inputs: official next-day and same-day forecast AQI, a hinge at 100, AQI lags d−2…d−3, 7-day max and mean (to d−2), the official forecast's error at d−2, the action-day flag, seasonal harmonics and fold-local shrunk area encodings. Pooled within each pollutant and refitted quarterly on an expanding window. |
| Benchmark | The official AQI recalibrated by logistic regression on [AQI, (AQI−100)+], fitted on the same windows. |
| Secondary | Boosted stumps (150 rounds, learning rate 0.1), linear QR at 7 quantiles with a GPD tail above q95, and area-month climatology. |
| Not for | Health advice, regulatory exceedance determination, areas outside the 65-pair panel, or onset prediction of smoke episodes (it has no smoke or meteorological inputs). |
| Results (Brier change vs benchmark) | Ozone: −15.1% in development, **−10.1% in the 2025 holdout (Holm p = 0.005)** and **−1.3% in 2026 (p = 0.29, not replicated)**. PM2.5: +4.3% in development, −4.0% in 2025 (p = 0.11) and −8.5% in 2026 (p = 0.23). The ozone gain is concentrated in Southern California. |
| Decision | Alerting on the recalibrated official forecast with the cost rule beats the official AQI>100 rule at low C/L. For ozone at C/L = 0.1 the saving is 34% (2025) and 26% (2026). The primary model adds no robust decision value over the recalibrated official forecast. |
| Uncertainty | 90% conformal intervals keep marginal coverage (90–93%). On PM2.5 exceedance days they cover only about 25–30%. |
| Known weaknesses | Low power for PM2.5 (about 100 events a year), a selected panel, preliminary AirNow data, a single regime and fixed cost scenarios. See [LIMITATIONS.md](LIMITATIONS.md). |
