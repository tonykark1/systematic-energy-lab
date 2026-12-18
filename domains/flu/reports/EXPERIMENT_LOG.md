# Flu track: experiment and decision log

Every idea below was registered before the 2025-26 holdout was scored. The commit
`Flu track: ... frozen protocol (before holdout)` contains `outputs/protocol.json` and the
development results. The holdout was then opened once (`outputs/holdout_guard.txt`). Failed
ideas stay in this file. New hypotheses get new IDs.

## Registered hypotheses

| ID | Hypothesis | Decision rule | Dev result (2023-25) | Holdout (2025-26) | Status |
|---|---|---|---|---|---|
| FL-01 | CQR on log1p(ensemble quantiles), expanding window, improves WIS | rel. WIS < 1 and Holm p < 0.05 at >= 2 horizons; 90% cov. >= ENS - 0.02 | 0.973 (selected primary) | 0.973, p >= 0.44 every horizon, Holm p = 1 | **not supported** (direction right, not significant) |
| FL-02 | Adaptive CQR with provisional + corrected feedback (gamma 0.01) | same | 0.982 | 0.982, p >= 0.56 | not supported |
| FL-03 | Quantile-linear correction per level (QLC), expanding window | same | 1.133 | 1.011 | rejected |
| FL-04 | QRA with NHSN growth + ILINet growth (point-in-time) | same | 1.092 | 1.032 | rejected |
| FL-05 | Residual ACI around the ensemble median (reuses `adaptive_conformal_feedback`), h = 0 | rel. WIS < 1 at h = 0 | 0.947 at h = 0 | 1.002 at h = 0 (p = 0.96) | rejected |
| FL-06 | Recalibration lowers the cost of the per-state newsvendor reserve rule | relative cost < 1 with clustered DM p < 0.05 | 0.82 to 0.97 for c/p <= 1/10, p >= 0.21 | CQR 0.86 (h1) and 0.73 (h2) at c/p = 1/50, p = 0.51 / 0.43 | not supported; fresh season reverses |
| FL-07 | Waiting for settled data (delayed regime) beats using first reports | rel. WIS of delayed < corrected | delayed 1.022 vs corrected 0.982 | 1.002 vs 0.982 | **rejected**: provisional feedback is better. Corrected ~ provisional ~ oracle |
| FL-08 | Training on the final revised series (leaky) changes the conclusions | difference in dev WIS > 1% | CQR 121.92 vs 121.84 (PIT); QLC 144.0 vs 141.8 | (not scored) | rejected: NHSN revisions do not drive the results |

## Decisions and justifications

1. **Data source.** FluSight hub `target-data/time-series.csv` holds 107 weekly NHSN vintages
   (`as_of`) since 2023-09-23. That gives exact point-in-time outcome histories without the
   Delphi archive. The hub commit is pinned (`46de8ca`). Delphi fluview is used only for ILINet
   (lag = 1 and lag = 2 issues, which are fixed releases).
2. **Vintage timing.** Rounds are decided on Wednesday r − 3. Vintages dated on a Wednesday
   (2024-25 onward) count as available that day. Saturday-dated vintages (2023-24) are labelled
   by their last data week, so they are treated as available four days later. This is
   conservative. The gate checks that each round's vintage ends at least 7 days before r. It
   passed for all 96 rounds.
3. **Settled label.** This is the vintage 5 weeks after first report. It is the smallest lag
   where the state-level P90 |log revision| < 0.05, a rule written before looking at results
   (`outputs/revision_profile.csv`). The final series is used only for scoring, never for
   training.
4. **Scale.** Models are fitted on log1p counts, pooled across all 53 locations, per horizon.
   Counts span 0 to 60k, so a pooled count-scale fit would be dominated by the national series
   and the large states. Scoring is on counts (hub convention), with log-scale WIS as a
   secondary measure (Bosse et al. 2023).
5. **Warm-up.** The first 5 rounds of 2023-24 are excluded from development scoring. In those
   rounds methods have fewer than 200 labelled rows and fall back to the ensemble.
6. **Selection.** Within each family, the configuration with the lowest development WIS is
   kept: window {expanding, last 8 rounds}, median shift {yes, no}, exogenous set,
   gamma {0.01, 0.05}. The primary is the family winner with the lowest development WIS (CQR).
   That makes 11 candidate configurations across 5 families, plus 8 diagnostic variants: feedback regimes and leaky labels. Development p-values are therefore biased
   toward the winners. Only the holdout tests count.
7. **Tests.** The DM loss differential is averaged over locations within each week, which
   handles cross-state co-movement. A Newey-West t-test with lag 4 is then run on 28 weekly
   means, which handles overlapping horizons. Holm and BH adjustments are applied over 4
   candidates × 4 horizons. The MCS uses weekly mean WIS (block bootstrap, block 4,
   B = 2000).
8. **Decision.** Reserve R is set at the (1 − c/p) quantile, and cost is c·R + p·(y − R)+.
   This makes the decision test a pinball-loss test at one quantile level, and the report says
   so. National rows are excluded so that states are not double counted.
9. **Exogenous data.** ILINet was chosen over NWSS wastewater. NWSS on data.cdc.gov has no
   public vintage history, so a point-in-time join cannot be guaranteed and the source would
   leak. Climate data was not used: there is no credible mechanism at a 0-3 week horizon beyond
   what the ensemble members already use. Both are logged as rejected below.
10. **ACI clamp.** `adaptive_cqr_feedback` clamps alpha_t to [0.001, 0.999] so that WIS stays
    finite. This voids the exact long-run guarantee at the boundary.
11. **Fresh season.** 2026-27 rounds 2026-10-10 to 2026-12-12 were scored against the latest
    available NHSN values. Most of these are first or second reports. DM tests here rest on
    only 7-10 weekly clusters and are treated as descriptive.

## Rejected or not pursued (not run on the holdout)

| ID | Idea | Why not |
|---|---|---|
| FL-R1 | NWSS wastewater influenza A as a regressor | No vintage archive, so publication timing cannot be verified; leakage risk |
| FL-R2 | Open-Meteo temperature / humidity | Weak mechanism at a 0-3 week horizon beyond what the ensemble members already use; adds a specification search |
| FL-R3 | Binary surge activation above a per-capita threshold | Needs a threshold choice and population denominators not in the frozen snapshot; the continuous newsvendor covers the decision |
| FL-R4 | Per-location recalibration | About 30 rounds per location per season is too few for 23 quantile levels; pooled log-scale fits used instead |
| FL-R5 | Activity-conditional CQR (separate corrections for growth/high vs low activity) | **Post-hoc idea** from the holdout robustness split (ensemble 90% coverage 0.76 in high-activity weeks vs 0.95 in low). It cannot be tested on the opened holdout. Registered as FL-09 for evaluation on 2026-27 once that season has settled |

## Registered for future evaluation

| ID | Hypothesis | Evaluation sample |
|---|---|---|
| FL-09 | CQR with corrections conditioned on the point-in-time NHSN growth sign (`g_obs > 0`) beats unconditional CQR | 2026-27 full season, settled values (summer 2027), one-shot |
