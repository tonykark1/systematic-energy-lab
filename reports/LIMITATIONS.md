# Limitations

- The primary snapshot is real public data, but index/yield/spot proxies cannot
  substantiate executable total-return performance without instrument-level validation.
- The synthetic snapshot is retained solely as an offline test fixture.
- Daily bars cannot reproduce queue position, order-book resiliency, adverse selection,
  venue routing, or intraday volume-curve revisions.
- Carry and value are explicit proxies, not instrument-level futures roll or cash-flow
  yields. Production use requires point-in-time contract/reference data.
- Capacity is a scenario based on participation and ADV, not a capital-raising claim.
- FRED provides no executable volume. Native execution volume is explicitly assumed.
- Statistical power is limited: the energy holdout is 285 days and the 25 MW RMSE gain
  over NESO is not significant (Diebold-Mariano p = 0.27, `outputs/real/energy_holdout_dm_test.csv`).
  The multi-asset holdout is similarly short. No registered signal survives correction.
- Pooling walk-forward and holdout days (n = 1,005) makes the gain over NESO significant
  (p = 0.002), but linear was selected on the walk-forward folds, so that pooled test is
  optimistic. The robustness addendum was added after the frozen evaluation and reuses
  existing predictions only.
- The linear correction under-forecasts the most extreme peaks: on the 11 highest-demand
  holdout days NESO is more accurate, and NESO is cheaper for P95 reserve rules.
- The snapshot covers a single 2022-2025 regime (post-2021 energy-price shock, rate hikes), so
  results may not transfer to other regimes.
- The energy track forecasts physical peak demand and a reserve decision. It does not
  forecast or trade power or gas prices.
- Energy reserve costs and shortage penalties are disclosed scenarios, not market quotes.
- Projected mean-variance is an educational constrained optimizer, not a guarantee of
  global optimality under all constraint sets.
- Factor attribution is linear and conditional on the chosen factor specification.
- Multiple-testing adjustment cannot repair undisclosed specification search. The log
  therefore preserves rejected ideas.
- This repository is research software, not investment advice or an execution system.
