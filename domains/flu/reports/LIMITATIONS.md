# Limitations: flu track

- **Power.** The holdout has 28 weekly clusters. A 3% WIS gain is undetectable at that size:
  for CQR the clustered SE of the weekly mean WIS difference is 0.5-9 admissions against
  mean differences of 0.1-6. Significance at h = 3 would need roughly a 3x larger gain or about
  9x more weeks. Even the ensemble's 34% gain over the baseline is not significant after
  Holm across 20 tests (min Holm p = 0.089).
- **Selection.** 11 candidate configurations were compared in development. The holdout tests
  only the 4 family winners and is adjusted for multiplicity. Development p-values are biased
  and not used for inference.
- **Fresh season.** 10 early-season rounds, scored against unsettled values (7-10 clusters).
  DM p-values there are descriptive. The ensemble over-covers early in the season, so
  widening corrections are penalised.
- **Non-stationary benchmark.** FluSight membership and weighting change each season.
  Corrections learned on 2023-25 target a moving object.
- **Decision model.** The newsvendor uses stylised costs (c = 1 bed-week, p/c from 2 to 50)
  and treats weekly admissions as bed demand. It ignores length of stay, staffing lead times
  and inter-state transfers. The decision test is a pinball-loss test at a single quantile, so
  it adds no information beyond that quantile's skill.
- **Exogenous data.** Only ILINet was used point-in-time. Wastewater and NSSP ED data might
  add signal but lack verifiable vintages here.
- **Timing assumption.** 2023-24 Saturday-labelled vintages are assumed available the
  following Wednesday. If they were available earlier, the assumption is merely conservative.
- **Scope.** US NHSN confirmed flu admissions only. No claims about ILI, deaths, or other
  countries.
