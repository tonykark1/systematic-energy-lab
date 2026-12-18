# Experiment log - river_flood

Every decision is logged with its justification at the time it was made. Entries marked
**[pre-registered]** were written before the development walk-forward was run; entries marked
**[post-dev]** or **[post-holdout]** came after and say so.

## 2026-12-18 - data sourcing

1. **Operational forecast = NOAA National Water Model v3.0 medium-range, deterministic member 1,
   00Z cycle, as issued.** Source: public archive `storage.googleapis.com/national-water-model`
   (`nwm.YYYYMMDD/medium_range_mem1/nwm.t00z.medium_range.channel_rt_1.fHHH.conus.nc`). This is
   the operational output written at run time (GCS `timeCreated` ~06:15-06:25Z), not a reanalysis
   or retrospective run, so it is as-issued. Checked: archive runs continuously from 2018-09-17 to
   today. *Why mem1 and not the 6-member medium-range ensemble*: mem1 is the long (10-day)
   deterministic run that NWS products use; the ensemble members would multiply the download by 6
   and the user's question is about correcting "the operational forecast".
2. **Lead times read: f024, f048, ..., f168 (one instantaneous value per lead day)**, 7 files per
   issue day. Reading the 168 hourly files per issue would cost 24x the I/O for little gain on rivers
   draining > 2,000 km2, where flow changes slowly within a day. Target is matched to the same
   instant (hourly-mean USGS flow at the valid hour). Documented as a limitation: daily peaks
   between 00Z snapshots are missed.
3. **HTTP range reads.** The NWM NetCDF stores `streamflow` as one gzip chunk of 2.78 M reaches
   (~1.9 MB of 14 MB). h5py over fsspec transfers metadata + that chunk only. ~20 GB avoided.
   Threads were serialised by h5py's global lock, so the downloader uses processes (spawn).
4. **Gauge-reach crosswalk** from the NWM v3.0 retrospective Zarr on AWS
   (`noaa-nwm-retrospective-3-0-pds/CONUS/zarr/chrtout.zarr`, variables `gage_id`, `feature_id`):
   the model's own routing-link gauge assignment (8,660 reaches with a gauge). NLDI
   (`api.water.usgs.gov`) is blocked from this environment; the NWM crosswalk is the official
   equivalent and is the one NWM uses for nudging.
5. **Sample period = NWM v3.0 era only.** v3.0 went operational in Sep 2023; v3.1 became operational
   2026-08-18 (NWS SCN 26-64; it also starts assimilating USGS observations into the first hours
   of the medium-range forecast). A model upgrade is a structural break for any statistical
   correction, so: development = issues 2023-10-01..2025-09-30 (WY2024-WY2025), **one-shot holdout =
   2025-10-01..2026-08-17 (WY2026 up to the last v3.0 issue)**, **fresh-data check = v3.1 issues
   2026-08-18..2026-12-10** (last issue whose day-7 target is observed by 2026-12-18). The fresh
   check doubles as an out-of-version test: does a correction learned on v3.0 survive an upgrade?
6. **Observations.** USGS IV discharge (00060) via waterservices.usgs.gov, aggregated to hourly
   means; the 00Z value is the target/feature. **Vintage caveat**: the service returns today's
   vintage (approved or revised provisional), not the real-time value a forecaster saw. Revisions
   of high flows can be material (rating shifts); this biases nothing toward the correction or the
   NWM specifically, but it is a limitation.
7. **Event thresholds without look-ahead**: station Q95 and Q99 of daily-mean flow over WY1994-WY2023
   (USGS daily values, 30 years strictly before the sample). NWS flood stages are in stage (ft), not
   discharge; converting needs the current rating curve per gauge (another vintage problem) and many
   panel gauges have no NWS flood category. **Rejected** in favour of the pre-sample percentile
   definition. "Q99 exceedance" is a high-flow event, roughly bankfull or above on most rivers; it
   is not the same as an NWS "minor flood" category and the report says so.
8. **Precipitation forecasts (Open-Meteo previous-runs) rejected as a feature.** NWM medium-range
   is forced by GFS; Open-Meteo previous-runs serves GFS/other-model runs. Adding them mostly tests
   GFS against GFS and costs a per-gauge API pull. Opportunity cost not justified for v1; listed as
   a follow-up (an independent NWP, e.g. ECMWF IFS, would be the informative test).
9. **GloFAS via Open-Meteo flood API rejected**: the API serves GloFAS reanalysis/"seamless"
   products, not an archive of as-issued forecasts, so it cannot serve as a fair operational
   benchmark for 2023-2026.

## 2026-12-18 - panel design [pre-registered]

10. **Gauge selection (deterministic, outcome-blind)**: USGS stream sites with a unique NWM reach,
    drainage area 2,000-40,000 km2, stratified by HUC2 region (18 CONUS regions), 5 candidates per
    region in a seeded random order (seed 20231001). Screening on data availability only: >= 90% of
    WY1994-2023 daily values, >= 85% of 00Z observations in the development period, >= 99% NWM
    values. Final panel = first 3 passing candidates per region. *Why 2,000-40,000 km2*: daily
    snapshots are meaningful and NWM resolves these rivers; the largest regulated main stems are
    excluded. No regulation screen is applied (not reliably available); regulated rivers stay in and
    are a known source of NWM error that a correction may legitimately fix.
11. **Target & features in log space.** z = log(Q_{d+L} + 0.01) - log(Q_obs,d + 0.01). Log-flow
    makes errors comparable across gauges so one pooled model can be fitted per lead; scores are
    reported in log units (CRPS in log-flow = relative error) with KGE/NSE in flow units for context.
12. **Model set kept small to limit selection bias** (6 methods, all pre-specified):
    - `nwm_raw`: the official deterministic forecast (CRPS = absolute error).
    - `nwm_dressed`: NWM + empirical lead-specific error quantiles from the training window
      (split-conformal dressing). **This is the benchmark the candidates must beat**: it is the
      cheapest way to make the NWM probabilistic.
    - `persist_dressed`: issue-time observation + empirical change quantiles.
    - `qra_A`: linear quantile regression of z on the NWM-implied change only (conditional bias
      correction in the spirit of Weerts et al. 2011).
    - `qra_B`: QRA on NWM-implied change, |change|, observed 1-day trend, day-1 NWM minus obs
      (initial-state mismatch), 7-day mean realised NWM error at the same lead (only errors whose
      valid time <= issue time), seasonal harmonics, and pre-sample gauge flashiness (sd of daily
      log changes, WY1994-2023).
    - `qra_B_gpd`: qra_B with the upper tail (tau > 0.9) replaced by a GPD fitted by MLE to
      exceedances above the conditional 0.9 quantile, standardised by the conditional upper spread
      (q90 - q50). This gives smooth exceedance probabilities beyond the 0.99 quantile instead of
      the flat tail of linear interpolation.
13. **Walk-forward**: monthly refits, expanding window from 2023-10-01; development folds are the 12
    months of WY2025 (WY2024 = initial training year). A row enters training only once its target is
    observed before the fold starts (valid_date < fold start), i.e. an embargo of L days for lead L.
14. **Selection rules (frozen before the dev run)**: primary forecast = candidate with lowest mean
    dev quantile score (15 levels, ~CRPS); primary exceedance model = candidate with lowest dev
    Brier score for the Q99 event. No other tuning. ACI: alpha 0.10, gamma 0.005, delayed regime with
    delay = lead (outcome of a lead-L forecast is known L days later).
15. **Tests**: Diebold-Mariano with HAC variance on the cross-gauge mean loss differential per issue
    date (clusters by date, so co-moving errors across gauges during one storm are not counted as
    independent); lag >= lead. Benjamini-Hochberg across all lead x benchmark tests. MCS (T_max,
    block bootstrap, block 10) over the 6 methods.
16. **Decision**: cost/loss (newsvendor) rule - deploy temporary barriers / pre-position crews at a
    gauge-day if P(Q > Q99) > C/L. Ratios C/L in {0.02, 0.05, 0.1, 0.2, 0.3, 0.5}. Value measured as
    Richardson's relative economic value V (0 = climatology, 1 = perfect). The raw NWM rule acts when
    the deterministic forecast exceeds the threshold. Headline lead: day 3 (a realistic barrier
    deployment lead).

## 2026-12-18 - development results and freeze [post-dev]

17. Validation gate (6 gauges, 2 folds) passed: finite scores, probabilities in [0,1], monotone
    quantiles, embargo respected, all 6 methods present (`outputs/dev_validation_gate.txt`).
18. Gauge-level sanity check before scaling: raw NWM day-1 log errors are small at most eastern
    gauges (correlation with obs > 0.9) and very large at a handful of arid/regulated western
    gauges (e.g. 08383500, 13206000, 10183500: log bias 1.2-1.9). Mapping verified as correct;
    this is genuine NWM error and is kept (excluding it would flatter the NWM).
19. Dev (WY2025, 102,606 rows per method): QS (log-flow CRPS proxy) nwm_raw 0.60, nwm_dressed 0.37,
    persist_dressed 0.180, qra_A 0.177, qra_B 0.164, qra_B_gpd 0.165. Brier(Q99): qra_A 0.00795
    best, qra_B 0.00814, qra_B_gpd 0.00814, persist 0.00910, nwm_dressed 0.0104, nwm_raw 0.0135.
20. Frozen selection by the pre-registered rules: **primary forecast = qra_B**, **primary
    exceedance model = qra_A**. The GPD tail did not improve either criterion in dev (negative
    result for the EVT idea at this sample size; it stays in the holdout table for transparency
    but is not the claim).
21. **Benchmark set widened before the holdout (post-dev, pre-holdout)**: dev showed that the
    NWM-dressed benchmark is far weaker than dressed persistence (0.37 vs 0.18). Testing only
    against NWM would overstate the contribution. The confirmatory family therefore includes
    persist_dressed: primary vs {nwm_raw, nwm_dressed, persist_dressed} x {QS, Brier Q99} x 7 leads
    = 42 DM tests, BH-adjusted. Protocol fingerprint 6571093a8a98c2ad88695ba96981eb72.
22. Runtime: base-R IRLS quantile regression (shared fit_quantile_linear) ~0.5 s per fit; walk-forward
    parallelised over leads (mclapply, 4 cores; no RNG in fits, so identical to serial).

## 2026-12-18 - holdout and fresh check [post-holdout]

23. Holdout run once (guard written). 89,663 pairs per method. Primary qra_B CRPS 0.163; skill +73%
    versus nwm_raw, +55% versus nwm_dressed, +9% versus persist_dressed. Confirmatory DM tests: 37 of
    42 significant after BH. All 7 CRPS-versus-persistence tests are significant (+6% to +10%).
    Brier(Q99) versus persistence is significant only at leads 6-7.
24. Decision (Richardson V, Q99, C/L 0.02-0.5): the qra_A newsvendor rule beats nwm_dressed nearly
    everywhere. Versus the official deterministic "NWM > Q99" rule it is better at lead 1, not
    significantly different at lead 3, and significantly worse at lead 5 for C/L <= 0.1.
    **Negative result for the decision question at operational leads.**
25. Fresh (NWM v3.1, 2026-08-18..12-10): same ranking; qra_B 90% coverage dropped to 86.9%; ACI
    (gamma 0.005, delay = lead) restored 89.5%. The qra rule beats the official rule at C/L >= 0.1 for
    leads 3-5. V is unstable where the event rate departs from the dev base rate (documented).
26. **Rejected after results / not pursued**: (a) tuning ACI gamma for the headline (reported only as
    sensitivity: 0.002/0.005/0.01); (b) gauge-specific models; (c) adding the GPD tail to the claims
    (no dev or holdout gain); (d) outcome-conditioned "event-only" CRPS (forecaster's dilemma, Lerch et
    al. 2017), replaced by a proper upper-tail quantile score; (e) Typst PDF (blocked package host),
    replaced by Chromium print of the HTML.
27. Follow-ups worth the opportunity cost: NWM medium-range ensemble members 1-6 as an exceedance
    benchmark; ECMWF-forced alternative; real-time provisional observations.
