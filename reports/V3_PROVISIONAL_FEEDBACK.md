# Protocol v3: online conformal calibration with provisional-then-revised feedback

Status: phases 1-3 complete and Gate B passed. The one-shot fresh test (Nov 2026 - Mar 2027) is
scored after settled March 2027 data is published.

## 1. Setting

At each step t a forecaster issues a central interval C_t(a_t) for an outcome Y_t at nominal
miscoverage alpha in (0, 1). The family C_t(a) may depend on anything known before step t
(for example a residual pool that changes over time). It is nested: smaller a gives a wider
set. Its boundary behaviour is C_t(a) = R for a <= 0 and C_t(a) = empty for a >= 1.

The outcome is observed twice:

- a **provisional** value Y~_t, usable from step t + 1. Example: Elexon's initial demand
  outturn, about 30 minutes after each half-hour.
- a **settled** value Y_t, usable from step t + d (d >= 1). Example: NESO's settled
  demand, about 3 weeks later.

Write e_t = 1{Y_t not in C_t(a_t)} for the settled miss and e~_t = 1{Y~_t not in C_t(a_t)}
for the provisional miss. Coverage is judged on settled outcomes.

## 2. The corrected update (R3)

    a_{t+1} = a_t + gamma * (alpha - e~_t) + gamma * (e~_{t-d+1} - e_{t-d+1})

The first term is the ordinary ACI step (Gibbs & Candes 2021), applied to the provisional miss
as soon as it is available. The second term, applied when the settled value of step t - d + 1
arrives, swaps that step's provisional contribution for its settled one. (Indices follow the
implementation, `adaptive_conformal_feedback()`: the settled outcome of step s is applied before
forming the interval for step s + d.) R4 uses the same update with a debiased proxy
Y~_t + b_t in place of Y~_t, where b_t is the mean revision over already-settled steps.
The results below hold for any proxy formed from information available at step t + 1.

## 3. Results

**Lemma (bounded state).** If a_1 = alpha, then for every t

    -gamma * (1 + (1 - alpha)(d + 1))  <=  a_t  <=  1 + gamma * (1 + alpha (d + 1)).

*Proof.* Each step is the ACI term gamma(alpha - e~) plus a correction gamma*c with
c in {-1, 0, 1}. Take an excursion above 1 that starts at step s, with a_{s-1} <= 1. The
entry step adds at most gamma*alpha + gamma, so a_s <= 1 + gamma(1 + alpha). While a_t > 1
the set is empty, so e~_t = e_t = 1. The ACI term is then -gamma(1 - alpha), and any step whose
correction refers to a step inside the excursion has c = 0. So only the first d steps of the
excursion can carry c = 1, each adding at most gamma*alpha in total. After that a_t strictly
decreases until it leaves the excursion. This gives the upper bound. The lower bound follows
in the same way: below 0 the set is R, so e~ = e = 0, the ACI term is +gamma*alpha, and the
entry step is at least -gamma(2 - alpha). ∎

**Theorem (coverage under arbitrary revisions).** For R3 and R4, for any T > d and *any*
sequence of outcomes and provisional values (deterministic or adversarial),

    | (1/T) * sum_{t<=T} e_t  -  alpha |  <=  (1 + gamma (d + 3)) / (gamma T)  +  d / T.

*Proof.* Summing the updates, every correction cancels the provisional term it refers to. What
remains is the settled sum up to T, plus provisional-minus-settled terms for at most d recent
steps whose settled values have not arrived yet:

    a_{T+1} = a_1 + gamma * sum_{t<=T} (alpha - e_t) + gamma * sum_{recent d} (e_t - e~_t).

Rearrange, then bound |a_1 - a_{T+1}| by the lemma's range 1 + gamma(d + 3) and the recent
terms by d. ∎

So the corrected update keeps the same O(1/(gamma T) + d/T) guarantee as waiting for settled
outcomes (R1). It holds whatever the revision process does: biased, noisy, autocorrelated or
adversarial. Meanwhile the update acts on fresh information d - 1 steps earlier.

**Proposition (no correction, no guarantee).** For the uncorrected provisional update (R2)
the same telescoping gives (1/T) sum e~_t -> alpha. Settled miscoverage therefore converges to
alpha + lim (1/T) sum (e_t - e~_t), which need not be zero. Example: a constant revision bias
pushes provisional outcomes towards the centre of the interval. Then e~_t <= e_t with strict
inequality on a positive fraction of steps, and settled coverage stays below nominal for
ever. The test suite checks this with a +3 SD bias.

**What the theory does not give.** The bound is about long-run averages. It says nothing about
how quickly coverage recovers after a shift. That is where provisional feedback should help, and
it is measured empirically: in the simulation (Section 4) and on GB data (phase 3). It also
requires the boundary behaviour above. The v2 `adaptive_conformal()` clamps a_t to
[1e-4, 0.9999], so it is not covered. The v3 function does not clamp.

**Relation to existing work.** With e~ = e the update is ACI. With no provisional data it is
delayed ACI (the d/T term matches the delayed-feedback literature). Noisy-label online
conformal methods (e.g. arXiv 2501.18363) correct for noise of known form. The correction here
needs no model of the noise, because the settled value eventually arrives.

## 4. Simulation (phase 2)

Script `scripts/v3_simulation.R`; results `outputs/real/v3_simulation_summary.csv`.
The grid has 288 cells: AR(1) errors (phi 0, 0.5, 0.9) with random level shifts (rate 1/400);
revision bias 0, 0.5 or 1 error SD; revision noise 0 to 1 SD; delay d of 1, 7, 23 or 60;
gamma 0.01 or 0.05. Each cell has T = 2,000 and 500 replications, with the same random numbers
across regimes. A fixed standard-normal score is used, so the regimes differ only in feedback.
The primary metric is the mean absolute gap between rolling 90-step coverage and 90%.

| d | gamma | oracle (infeasible) | delayed | provisional, uncorrected | corrected | debiased |
|---|---|---|---|---|---|---|
| 23 | 0.01 | 0.025 | 0.055 | 0.037 (unbiased) / 0.112 (bias 1 SD) | 0.029 / 0.039 | 0.029 / 0.025 |
| 60 | 0.01 | 0.025 | 0.088 | 0.037 / 0.111 | 0.032 / 0.057 | 0.033 / 0.026 |
| 23 | 0.05 | 0.011 | 0.060 | 0.029 / 0.108 | 0.018 / 0.036 | 0.018 / 0.012 |

Each cell shows two values: the average over unbiased-revision cells, then bias 1 SD with no
revision noise.

- **Corrected beats delayed in all 216 cells with d > 1.** With d = 1 the regimes coincide, as
  they must. The gain grows with the delay and with gamma.
- **Uncorrected provisional feedback is unreliable.** Long-run settled coverage ranges from
  85.4% to 96.9% across cells. Noise alone pushes it to about 92% (noisy proxies miss more
  often), and bias distorts it further. This matches the proposition.
- **Debiasing removes most of the cost of a persistent bias.** With a 1 SD bias the debiased
  update almost matches the infeasible oracle (0.025 vs 0.025 at d = 23, gamma 0.01). It adds
  nothing when revisions are unbiased.
- **The theorem held in every replication.** The largest observed long-run gap was 27% of the
  bound.
- Limitations: the score is fixed and Gaussian, revision noise is i.i.d. and shifts are only
  in level. Phase 3 tests the real case: a growing empirical residual pool, autocorrelated
  revisions, and a 23-day delay.

## 5. GB development study (phase 3, Gate B)

Script `scripts/v3_development.R`; outputs `outputs/real/v3_dev_*.csv` and `v3_gate_b.csv`.
The study uses 630 walk-forward days (2023-05-07 to 2025-01-25), the linear point forecast,
gamma 0.01, a growing residual pool and a 23-day settled delay.

| Regime | Mean abs rolling-90 gap | Coverage | Gap to oracle | Winkler (MW) |
|---|---|---|---|---|
| Oracle (infeasible) | 0.0260 | 0.895 | 0 | 3,049 |
| Delayed (wait 23 days) | 0.0275 | 0.894 | 0.0068 | 3,107 |
| Provisional, uncorrected | 0.0212 | 0.892 | 0.0095 | 3,056 |
| **Corrected** | 0.0266 | 0.895 | **0.0016** | 3,052 |
| **Debiased** | 0.0255 | 0.895 | 0.0037 | 3,061 |

- Both proposed regimes pass Gate B. The margins are small and not tested for significance.
- On GB data, provisional feedback almost reproduces the oracle. This follows from the small
  revisions (SD 54 MW against about 700 MW forecast error), as expected at Gate A. The method
  matters more where revisions are large (Section 4).
- The primary metric is noisy here: the uncorrected regime scored best on it while tracking
  the oracle worst, and at gamma 0.005 corrected falls behind delayed.
- Reserve decisions show no gain: corrected is dearer than delayed in 3 of 60 scenarios and
  cheaper in none.
- At gamma 0.05, waiting 23 days made alpha_t overshoot outside (0, 1) on 95 days, against 9
  with the correction. This is a stability benefit worth stating in a paper.
