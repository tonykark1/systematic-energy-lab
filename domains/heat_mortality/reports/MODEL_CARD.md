# Model card: weekly summer deaths forecaster

| | |
|---|---|
| Purpose | 1-2 week ahead probabilistic forecast of weekly all-cause deaths per NUTS-2 region (EL, IT, ES, PT, CY), June-September, and probability of a top-decile excess week, for a cost-based heat-health activation rule. |
| Selected model | Linear quantile regression (13 levels) of log(deaths / seasonal baseline) on a DLNM-type cross-basis of standardised weekly temperature (lag 0 from the as-issued forecast, lags 1-2 observed), a level correction from the latest published deaths, and 1/sqrt(baseline). Selected on development seasons; statistically indistinguishable from a plain DLNM. |
| Recommended in practice | The plain DLNM (`dlnm`): same skill, fewer moving parts. |
| Not for | Daily alerts, attribution of heat deaths, age- or cause-specific planning, regions outside Southern Europe, years with an epidemic wave. |
| Key assumptions | Eurostat lag of 45-73 days; as-issued forecasts available Sunday night; 2020-2022 excluded; temperature-mortality curve stable across years. |
| Headline (scaled WIS skill vs seasonal baseline, h = 1, as-issued) | 2024 holdout +28.4% (DM p = 0.020, BH 0.076); 2025 +11.8% (p < 0.001); 2026 -3.4% (n.s.). vs DLNM: -0.4% (p = 0.80). |
| Calibration | 90% intervals cover 87% (2024), 88% (2025), 85% (2026): slightly narrow. |
| Known weaknesses | 2026 over-prediction; per-region forecast bias correction is harmful (found post-holdout); single holdout summer, effective n ~16 weeks per season. |
