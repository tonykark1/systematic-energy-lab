# Model card: FluSight-ensemble recalibration

**Recommended use: none in production.** The primary method (CQR) did not significantly beat
the FluSight ensemble on the one-shot holdout, and it was worse in the first weeks of 2026-27.

| Variant | What it does | Inputs at round r |
|---|---|---|
| CQR_all (primary) | Split-conformal CQR on log1p quantiles. For each of the 11 central intervals, it widens or narrows by the finite-sample (1 − α) quantile of past conformity scores. The median is unchanged | Past ensemble quantiles; NHSN values from the vintage usable at r; expanding window, per horizon, pooled over 53 locations |
| ACQR_g01_corrected | CQR with an adaptive α_t (Gibbs & Candès 2021), γ = 0.01. Misses use first reports when available and are replaced by settled values 5 weeks later | Same, plus first and settled reports with their release timing |
| QLC_all | Linear quantile regression of log1p(y) on log1p(q_τ), one per level | Same |
| QRAX_obs_ili | QLC plus point-in-time NHSN log growth and ILINet log growth | Same, plus ILINet lag-1/lag-2 issues |
| ACIRES_h0 | Residual ACI around the ensemble median (`adaptive_conformal_feedback`), h = 0 only | Per-location residual history |

Each forecast round is causal: re-running with perturbed future data leaves the forecasts
unchanged (`tests/test_flu.R`). The holdout guard prevents re-scoring 2025-26.

**Model risk.** The ensemble's miscalibration depends on the epidemic state. Intervals are too
narrow in growth and peak weeks (90% coverage 0.76) and too wide in low-activity weeks (0.95).
A pooled static correction trades one error against the other. The gains it shows in a season
come from the peak and do not carry over to quiet weeks. The ensemble itself changes over
time: its member models and weights change every season. This limits how stable any
post-processing can be.
