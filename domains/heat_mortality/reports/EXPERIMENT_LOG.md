# Experiment log: heat-related excess mortality early warning

Chronological record of decisions, each with its justification, including rejected ideas and
infrastructure problems. Run autonomously; no decision below was confirmed by the user.

## 2026-12-18 Setup

| # | Decision | Justification |
|---|---|---|
| 1 | Unit = NUTS-2 region x ISO week, ISO weeks 22-37 (late May to mid-September). | Eurostat `demo_r_mwk2_ts` is the finest weekly geography with Southern-European coverage. Weeks 22-37 cover the heat season without touching the EuroMOMO autumn window. |
| 2 | 56 regions: EL (13), CY (1), ES (17), IT (20), PT (5). Dropped ITC2 Valle d'Aosta, ES63 Ceuta, ES64 Melilla, `*XX` unknown codes. | Dropped regions average < 30 deaths/week, so weekly heat signal is noise; unknown codes have no geography. |
| 3 | Portugal: PT16+PT17+PT18 (NUTS 2021, to 2023) and PT19+PT1A-PT1D (NUTS 2024, from 2024) summed into one composite `PTXC`. | Same territory under both versions, so the sum is a consistent 2010-2026 series; Lisbon used for its temperature. |
| 4 | Greek regional series start 2015, so training/temperature start 2014-2015 for everyone. | Common window for all countries; avoids a design dominated by IT/ES history. |
| 5 | COVID years 2020-2022 excluded from baselines and model training. | Summer 2020-2022 excess combines COVID waves (incl. the Omicron BA.5 wave in summer 2022) with heat; including them would bias heat coefficients and baseline levels. EuroMOMO also drops 2020-2022 from its baseline. A robustness run adds summer 2022 back to training. |
| 6 | Release lag measured from the snapshot (Eurostat updated 2026-12-16): last published week 2026-W40 (EL, IT, PT, CY: 73 days after week end) and 2026-W44 (ES: 49 days). Applied historically as a fixed lag. | No vintage archive exists in the Eurostat API, so the true historical lag is unobservable; the current lag is the only point-in-time evidence. Robustness: lag +-4 weeks. |
| 7 | Revisions not modelled; provisional flags kept in the panel. | The API returns only the latest values (with a `p` flag), not earlier vintages; revision size cannot be measured. `adaptive_conformal_feedback` therefore runs in the `delayed` regime (outcome = settled value once published). |
| 8 | `dlnm` package unavailable (CRAN and GitHub blocked by the network policy); the DLNM cross-basis is re-implemented with `splines::ns` (natural-spline exposure-response, knots at z = 0, 1, boundary -3.5/4; unconstrained lag-response over lags 0-2 weeks). | Tensor-product cross-basis is the DLNM definition (Gasparrini et al. 2010); with only 3 weekly lags an unconstrained ("integer") lag basis is what `dlnm` would use too. Tested in `tests/test_heat_mortality.R`. |
| 9 | Exposure = weekly mean of daily mean temperature, standardised per region with training-summer mean/sd (relative temperature). | Pools regions with different climates, as in multi-city studies; standardisation uses training seasons only. |
| 10 | Decision clock: Sunday 24:00 before target week w (h = 1) or before week w-1 (h = 2). | Previous-runs archive gives leads 1-7 days, which exactly covers the next Monday-Sunday; nothing beyond day 7 exists in the archive, so the h = 2 target week uses climatology and the forecast enters as lag-1 exposure. |

## 2026-12-18 Data access problems

| # | Event | Response |
|---|---|---|
| 11 | Open-Meteo returned HTTP 429 "Daily API request limit exceeded" after the first ERA5 requests (8 locations x 134 days per call, weight ~75 calls each; the egress IP is shared). | Abandoned Open-Meteo ERA5 for realised exposure. |
| 12 | Realised temperature switched to NOAA NCEI Global Summary of the Day (GSOD), nearest station < 700 m elevation in the same country (first pick rule chose a mountain station, Paganella 2125 m, for Trento; elevation filter added). Station table in `data/stations.csv` (median distance ~6 km; worst Caceres for Badajoz 85 km, Pontecagnano for Potenza 75 km). | Station observations are a valid realised exposure (arguably closer to urban exposure than 31 km ERA5). Limitation: GSOD ends 2025-08-24 and has no 2026 files. |
| 13 | Realised temperature after 2025-08-24 = Open-Meteo forecast day-0 temperature mapped to each station by a per-region linear regression on overlapping days (2022-2025). | Only available source for late 2025 and 2026 within the allowed hosts; mapping fitted on pre-gap overlap only. Labelled `day0_mapped` in the data. |
| 14 | Open-Meteo previous-runs quota recovered at 15:26 UTC; forecast files fetched one location-summer per request (same URLs as `01_download.R`), 4 parallel curl workers because each request takes ~25 s server-side. | Same data, same URLs; parallelism only shortens wall time. |
| 15 | Forecast bias: as-issued forecasts (grid point) differ from station observations; a per-region, per-lead mean bias estimated from earlier forecast seasons only (2022 for 2023, 2022-2023 for 2024, ...) is subtracted. | Point-in-time MOS-style correction; robustness run without it. |

## Benchmarks and candidates (fixed before the holdout)

* `baseline` - EuroMOMO-style: per region quasi-Poisson GLM, linear trend (if >= 3 years) + annual harmonic, fitted on ISO weeks 16-25 and 37-44 of the last <= 5 non-COVID years before the target year (EuroMOMO methods page). Predictive distribution NB2 with a moment estimate of the dispersion on training summers.
* `dlnm` - pooled quasi-Poisson DLNM with offset log(baseline); trained on realised exposure; forecasts plug in the as-issued forecast (lag 0) and climatology where unknown. NB2 predictive.
* `dlnm_lc` - as `dlnm` plus a level-correction covariate: log(deaths / baseline) over the latest four *published* weeks at decision time; trained directly on each horizon's information set.
* `qr` - linear quantile regression (`qra_predict`, 13 levels) of log(deaths / baseline) on the cross-basis, level correction and 1/sqrt(baseline) (lets interval width scale with region size).
* `boost_conf` - boosted stumps (150 rounds, lr 0.1) on log ratio; split-conformal quantiles from the last training season's standardised residuals.

Rejected or not attempted: region-specific DLNMs (4-8 summers per region is too little for 9 coefficients each, MCC-style meta-analysis would need more years); EVT tails (only ~1,000 dev region-weeks, top-decile events ~100 per season: a GPD on that adds variance, not information); gradient-boosted trees with tuning (selection bias, tiny holdout); Tmax-based exposure (kept to one exposure definition to limit the comparison count).

## Validation gate

Greece only, seasons 2018-2019, perfect prognosis: six checks (rows present, finite scores, probabilities in [0, 1], ordered quantiles, plausible 90% coverage, baseline level within 15%) - all passed (`outputs/validation_gate.csv`).

## Development walk-forward (perfect prognosis, 2017-2019, 2023)

Scaled WIS (WIS / sqrt(baseline)), h = 1: qr 0.737, dlnm_lc 0.742, dlnm 0.764, boost_conf 0.766, baseline 0.949.
Selection rule fixed in advance: lowest dev scaled WIS among candidates (not the benchmarks) at h = 1 -> `qr`.
Selection caveat: 3 candidates compared; the winning margin over `dlnm_lc` (0.7%) is far inside noise.

A synthetic-fixture test initially showed a -5% baseline error on 200 deaths/week; diagnosed as trend-slope noise (2.2 SE) amplified by extrapolation, not a bug; the fixture was moved to 5,000/week so the test checks correctness. Same mechanism is a real weakness of EuroMOMO-style baselines in small regions.

## Development with as-issued forecasts (2023)

2023 as-issued, h = 1: qr 0.785, dlnm_lc 0.794, dlnm 0.829, boost_conf 0.837, baseline 1.143 (scaled WIS). Selection unchanged (`qr`). Protocol frozen 2026-12-18.

## One-shot holdout 2024 (guard: `outputs/holdout_guard.txt`)

* First run wrote the predictions and the guard, then failed in scoring (a DLNM-vs-DLNM self comparison made the Newey-West matrix singular). Fixed the scoring code only; the saved predictions were re-scored, not re-fitted.
* h = 1, as-issued: all four temperature models are ~28-29% better than baseline in scaled WIS (raw DM p ~ 0.02, BH 0.076 across 66 comparisons); qr vs dlnm difference +0.003 (p = 0.80). MCS keeps all four candidates, excludes baseline.
* h = 2: 20-23% better than baseline (p ~ 0.04-0.07 raw).
* 90% coverage 87% (qr), 92% (boost_conf).

## Fresh 2025 / 2026

* 2025: qr 12% better than baseline (BH p < 0.001); dlnm 10%.
* 2026: dlnm/dlnm_lc 14% worse, qr 3% worse, boost_conf 10% better. Models predict ~+9% over baseline vs +3% observed, also with realised temperature.
* Diagnostic: GHCN-Daily Sevilla confirms 2026 was hot (JJA mean 29.0 C vs 29.4 C in 2025); the day-0 mapping is ~0.6 C cooler than the station would be, so exposure is not overstated. Probable causes (untestable): provisional 2026 counts, attenuated heat response, regional exposure error.

## Robustness (post-holdout; does not change headline)

* Release lag +-4 weeks: negligible change.
* No forecast bias correction: every temperature model ~3% better -> the per-region MOS correction is harmful (unstable station-grid bias). Reported, not adopted (would be holdout snooping).
* Training with summer 2022: all temperature models worse (qr 0.860 vs 0.813) -> supports the exclusion.
* Event threshold top 20% / top 5%: pooled 2024-2026 Brier of the temperature models does not beat the baseline (2026 drags it), although it does in 2024.

## Decision rule

Newsvendor activation helps only for cheap actions: at c/L = 0.02-0.1 the qr rule is 15-60% cheaper than the seasonal-baseline rule in every season 2024-2026 (several BH p < 0.05); at c/L >= 0.3 no gain, and in 2026 they are 40-80% dearer than the baseline rule.

## Verdict

Real, out-of-sample information from as-issued temperature forecasts, captured entirely by a standard DLNM; candidates add nothing distinguishable; not stable in 2026. Incremental operational evidence, not a methodological contribution; not monetisable.
