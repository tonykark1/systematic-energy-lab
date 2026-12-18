# Model card - river_flood

**Primary forecast model: `qra_B`.** Linear quantile regression at 15 levels (0.01-0.99), one
pooled model per lead day (1-7) across 42 gauges, refitted monthly on an expanding window. Target:
log change of flow from the issue-time observation. Inputs, all known at 07:00 UTC on the issue day:
NWM-implied log change and its absolute value, observed 1-day trend, day-1 NWM minus observation,
7-day mean realised NWM error at the same lead, seasonal harmonics, pre-sample gauge flashiness.
Fitted with the shared `fit_quantile_linear` (IRLS); quantile crossings are removed by sorting.

**Exceedance model: `qra_A`** (the NWM-implied change only). P(Q > Q99) comes from linear CDF
interpolation between quantiles (`prob_exceed`).

**Variants evaluated but not selected**: `qra_B_gpd` (GPD tail above the conditional 0.9 quantile,
ξ ≈ 0.15-0.19, no gain); dressed NWM; dressed persistence.

**Selection**: by dev CRPS and dev Brier(Q99), using rules written before the dev run. The holdout was
evaluated once (fingerprint 6571093a8a98c2ad88695ba96981eb72).

**Performance (holdout)**: CRPS 0.163 log-flow (NWM 0.601, dressed NWM 0.362, dressed persistence
0.178); 90% interval coverage 90.1%; Brier(Q99) 0.0043 (NWM 0.0070, persistence 0.0047).

**Intended use**: research benchmark for NWM post-processing; a calibrated probabilistic layer for
gauged rivers of 2,000-40,000 km2. **Not for**: ungauged reaches (the model needs the latest
observation), flash floods, NWS flood-category warnings, or replacing an ensemble-based system.

**Model risk**: NWM version changes (v3.1 caused interval under-coverage until ACI adapted), reservoir
operation changes at regulated gauges, rating-curve revisions in the observations, and few Q99
events (low event-level power).
