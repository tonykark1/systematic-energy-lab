# systematicenergylab 0.1.0 (2026-12-15)

## river_flood track (2026-12-18)

- New `R/extremes.R`: `fit_gpd`, `qgpd`, `sgpd`, `gpd_tail_quantiles`, `prob_exceed_gpd`, `quantile_score_rows`, `brier_score`, `reliability_table`, `cost_loss_expense` (additive, tested).
- `sha256_file()` fallback so manifest checks run on R < 4.5; exported `protocol_fingerprint`, `moving_block_p_value`, `read_manifest_hashes`.
- New domain `domains/river_flood/` (NWM post-processing for high-flow decisions).

First tagged release. Results and protocols are frozen as of this version.

## Energy track (GB next-day peak demand)
- Leakage-controlled walk-forward pipeline on real NESO, Open-Meteo and FRED data
  (2022-2025 snapshot, hashes committed), with a one-shot holdout guard.
- Holdout: linear correction of NESO's forecast, RMSE 687 vs 712 MW (DM p = 0.27, about 20%
  power). Fresh 2026 test (protocol v2, scored once): 745 vs 754 MW, p = 0.67.
- Newsvendor reserve rule cheaper than the point-forecast rule in 51 of 60 cost scenarios on
  2026 data and dearer in none.
- Protocol v3 (pre-registered 2026-12-04): `adaptive_conformal_feedback()` for conformal
  updating from provisional, later revised outcomes, with a coverage bound, a simulation study
  and a development gate. Its one-shot fresh test (Nov 2026 to Mar 2027) is not yet scored.

## Multi-asset track
- Trend, carry, value and defensive signals with costs and a one-bar delay. Negative result:
  no signal survives Benjamini-Hochberg correction; PBO 56%, deflated Sharpe 0.44 for the
  composite.

## Engineering
- C++20 execution simulator exposed through `.Call` and a Python JSON interface, with
  differential tests against an R reference.
- 27 base-R unit tests plus a real-data acceptance audit; `R CMD check` and a coverage job in CI.
- External cross-checks: the holdout Diebold-Mariano test matches statsmodels exactly; MAPIE
  split-conformal coverage differs by up to 1.4 points because it builds symmetric intervals.
- Execution-engine timing table against the base-R reference.

## Corrections made before this release
- Adaptive conformal coverage in the 2026 test (90.4%) used same-day settled demand and is an
  optimistic upper bound; disclosed and studied by protocol v3.
- An outcome-selected "NESO is better on peak days" claim was replaced by an ex-ante check
  (73 days, RMSE 825 vs 923 MW).
