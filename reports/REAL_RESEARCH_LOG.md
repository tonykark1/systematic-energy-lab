# Real-data research log

| ID | Hypothesis / idea | Frozen decision | Evidence | Status |
|---|---|---|---|---|
| MA-01 | Trend has positive net return after costs | Test under common delayed-execution framework | Negative development and holdout Sharpe; adjusted p = 1.00 | Rejected |
| MA-02 | Composite improves on trend | Same weights/costs, moving-block test | Positive but weak effect; adjusted p = 0.338 | Rejected |
| MA-03 | Carry proxy is broad cross-asset carry | Use only defensible public fields | Only rates has a direct yield; other assets contribute zero rather than fabricated carry | Limited proxy |
| EN-01 | Linear features improve NESO day-ahead peak forecast | Select on walk-forward validation before holdout | 687 MW holdout RMSE vs 712 MW; adjusted p = 0.008 | Supported in sample |
| EN-02 | Boosted stumps improve on linear | 60 rounds, 0.05 learning rate | 1,238 MW holdout RMSE; adjusted p = 1.00 | Rejected |
| EN-03 | Forecast creates useful risk action | Frozen reserve-cost scenario | Linear saves GBP 217k vs no reserve, GBP 25k vs NESO | Scenario-supported |
| EX-01 | Limit execution always improves outcomes | Same real bars and cost assumptions | Better price but 25% unfilled | Rejected as universal claim |

No rejected idea was deleted or relabeled after holdout inspection. New hypotheses require a new frozen protocol and future data.

## 2026-12-01: protocol v2 and fresh 2026 snapshot (Gate A)

- Froze `config/protocol_v2.yml` (probabilistic and decision-aware forecasting, stop gates A/B/C)
  before downloading any 2026 data.
- `scripts/download_real_data.R` now takes `--start/--end/--tag`. The default run was verified
  byte-identical to the frozen v1 panels in a scratch copy.
- Downloaded 2026 NESO, Open-Meteo and FRED data to `data/raw/real_2026/` (not redistributed;
  MD5 hashes committed). Only completeness was checked. The test window is 2026-01-01 to
  2026-10-31 (303 scorable days). NESO has no day-ahead forecast for 2026-09-01.
- Gate A passed. No 2026 outcomes have been inspected.

## 2026-12-01: phases 1-3 on development data (Gate B)

Run with `scripts/energy_probabilistic_dev.R` on walk-forward folds 2-8 (630 days). Each fold is
fitted only on earlier folds; no 2026 or final-holdout data is read.

- **Rejected:** quantile regression averaging on the four sister forecasts. Its mean pinball
  loss (210.9 MW) is worse than simple split-conformal intervals around the linear forecast
  (200.8 MW). The sisters are highly collinear and the early folds are short.
- **Passed:** adaptive conformal intervals (gamma 0.01, chosen on development data). Coverage
  is 89.5% vs 91.8% for split conformal at 90% nominal, with intervals 7% narrower.
- **Passed:** the newsvendor reserve rule (procure if P(peak > threshold) > reserve cost /
  shortage penalty). Using conformal-linear quantiles it is cheaper than the point-forecast rule
  in 37 of 60 cost scenarios (dearer in 8); using QRA quantiles, in 43 (dearer in 8). The NESO
  point rule is cheaper in only 12.
- These choices are frozen in `config/protocol_v2.yml` before any 2026 outcome is examined.

## 2026-12-01: phases 4-5, conditional tests and overfitting checks

Run with `scripts/research_tests.R` on existing out-of-sample predictions and the v1
multi-asset snapshot. Nothing was refitted and no 2026 data was read.

- **Model confidence set** (90%, T_max, circular block bootstrap with block 10): only linear
  remains on the 1,005 pooled out-of-sample days. On the 285-day holdout, linear and NESO
  both remain.
- **Giacomini-White** (linear vs NESO, squared error): significant unconditionally on pooled
  data (p = 0.002), but the instruments add nothing stable. The peak-day coefficient favours
  linear in walk-forward data and NESO in the holdout. The earlier "NESO wins on extreme peaks"
  observation is therefore reported as a small-sample result, not a regime effect.
- **Deflated Sharpe ratio:** the composite holdout Sharpe (0.40) deflates to 0.44; the best
  holdout signal (value, 1.02) to 0.66. Neither is distinguishable from selection luck.
- **Probability of backtest overfitting** (CSCV over 5 signals x 3 scalings): 0.56 on
  development data. The in-sample winner loses money out of sample in 75% of splits.
- These results strengthen the existing negative multi-asset finding and change nothing
  in the frozen 2026 plan.

## 2026-12-01: the one-shot fresh 2026 evaluation (Gate C)

Before scoring, the script was debugged in `--dry-run` mode on the already-seen second half of
2025 (results not reported). 2026 was then scored once, with models refitted on all of
2022-2025 as frozen. 302 days were scored, not the 303 expected at Gate A: 2026-09-24 also
drops out, because its 23-day forecast-bias feature falls on the 2026-09-01 forecast gap.

- **Point forecast:** linear 745.5 vs NESO 754.2 MW RMSE (DM p = 0.67). The v1 edge has shrunk
  to about 1% and is not significant. NESO is again slightly better on peak days.
- **Intervals:** split conformal under-covered (87.1%, worst rolling 90-day window 78.9%).
  The pre-registered adaptive conformal intervals reached 90.4% with a better Winkler score
  (3,298 vs 3,453 MW).
- **Reserve decisions:** the newsvendor rule on conformal-linear quantiles was cheaper than the
  point-forecast rule in 51 of 60 scenarios and dearer in none (48/0 with QRA quantiles).
  In 24 scenarios reserve costs at least as much as the penalty, so never procuring is trivially
  right. Excluding them, the rule is cheaper in 27 of 36 and dearer in none. At the baseline
  costs all rules make identical decisions.
- Gate C: written up and stopped. No further 2026 evaluation will be run.

## 2026-12-04: self-audit finding and protocol v3 pre-registration

- **Finding:** `adaptive_conformal()` (v2) updates each day with the settled NESO demand.
  The project's data rule treats settled demand as unavailable for about 21 days (23-day
  feature lag). The 2026 ACI coverage (90.4%) is therefore an infeasible-oracle figure. Split
  conformal, QRA and the newsvendor results are unaffected: they use fixed residual pools.
  The v2 numbers stay as scored (v2 gate C), with a correction note in the README.
- **Protocol v3** (`config/protocol_v3.yml`), frozen before any new data download: online
  conformal calibration that updates on Elexon's provisional demand outturn (INDO, published
  about 30 minutes after each period) and corrects itself exactly when settled demand arrives.
  Regimes: oracle, delayed, provisional-naive, provisional-corrected, provisional-debiased-
  corrected. Phases: theory, simulation, 2022-2025 development (2026 Jan-Oct excluded), and a
  one-shot fresh test on 2026-11-01..2027-03-31.
- Gate A pre-check (availability only, no values analysed): the Elexon endpoint returns all 48
  periods for sample days in 2022 and 2025, each with a publishTime.
- Literature check (3 searches, not exhaustive): delayed-feedback ACI (arXiv 2609.07251) and
  noisy or corrupted feedback (arXiv 2501.18363, 2605.20515) exist. No method found for
  provisional-then-revised feedback.

## 2026-12-04: protocol v3 Gate A passed

- Elexon INDO, 2022-2025: 99.994% of settlement periods present (threshold 99%).
- Every day's provisional peak period was published before the 23:00 UTC decision. The last
  1-2 periods never are, so the provisional peak is defined as the max over periods published
  before the decision (recorded in the protocol before any method was run).
- Revisions (settled ND peak minus provisional peak): mean +33 MW, SD 54 MW, lag-1
  autocorrelation 0.84, stable across years. That is small next to forecast errors of about
  700 MW. Expectation recorded before Gate B: on GB data, provisional feedback should nearly
  recover the oracle. The correction step matters little here, and its value has to be shown in
  the simulation's high-revision regimes.

## 2026-12-05: protocol v3 phases 1-2 (theory and simulation)

- `adaptive_conformal_feedback()` added, with 3 unit tests (27 tests pass). The v2
  `adaptive_conformal()` is unchanged, so v2 results reproduce.
- Theorem (`reports/V3_PROVISIONAL_FEEDBACK.md`): the corrected update keeps a settled-coverage
  bound of (1 + gamma(d + 3))/(gamma T) + d/T under any revision process. The uncorrected
  provisional update has no such guarantee.
- Simulation (288 cells x 500 replications): corrected beat delayed on the primary metric in
  216/216 cells with d > 1. At d = 23 and gamma = 0.01: 0.029 vs 0.055, against 0.025 for the
  infeasible oracle. Uncorrected provisional coverage ranged from 85.4% to 96.9%. Debiasing
  recovers near-oracle tracking under a persistent bias. The bound held in every replication
  (largest gap 27% of the bound).
- Deviations from the protocol text, both in the simulation, which the protocol allows to be
  iterated: a fixed Gaussian score instead of a residual pool, and post-shift 100-step coverage
  in place of steps-to-recover. Both were fixed before the full run.

## 2026-12-05: protocol v3 phase 3 and Gate B (GB development, 630 days)

- Both proposed regimes pass the pre-registered Gate B, but narrowly. Mean |rolling-90 coverage
  - 90%| was 0.0266 for corrected and 0.0255 for debiased, against 0.0275 for delayed and
  0.0260 for the infeasible oracle. Long-run coverage was 89.5% for all three.
- The clearest effect is how closely each regime tracks the oracle: rolling-coverage gap 0.0016
  for corrected vs 0.0068 for waiting 23 days. This matches the Gate A expectation: GB revisions
  are small, so provisional feedback almost reproduces the oracle.
- Honest caveats: the uncorrected provisional regime had the best primary score (0.0212) while
  tracking the oracle worst, so the primary metric is noisy on 630 days. At gamma 0.005 the
  ranking against delayed flips. The reserve decision shows no gain (dearer than delayed in
  3/60 scenarios, cheaper in 0). At gamma 0.05, waiting 23 days made alpha_t overshoot on
  95 days, against 9 for corrected.
- Next, under the protocol: one-shot fresh test on 2026-11-01..2027-03-31, scored after NESO
  publishes settled March 2027 demand (expected late April 2027).
