# Systematic Multi-Asset and Energy Research and Execution Lab (R/C++20)

[![R-CMD-check](https://github.com/tonykark1/systematic-energy-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/tonykark1/systematic-energy-lab/actions/workflows/ci.yml)
[![coverage](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/tonykark1/systematic-energy-lab/main/.github/badges/coverage.json)](scripts/coverage.R)

This repository is an R package and a set of scripts for leakage-controlled forecasting and
signal research on public data. It has two tracks that share one evaluation protocol
(point-in-time features, walk-forward model selection, a one-shot final holdout and
multiple-testing control):

1. Energy: next-day peak national demand for Great Britain, forecast from lagged settled
   demand, archived weather forecasts, calendar terms and NESO's own day-ahead forecast,
   followed by a reserve-procurement decision rule that turns forecast error into cost.
2. Multi-asset: trend, carry, value and defensive signals on FRED equity, duration, FX and
   commodity proxies, backtested with transaction costs and a one-bar execution delay.

A C++20 order-execution simulator (market, limit, TWAP and VWAP-style orders) is exposed to
R through a registered `.Call` interface and to Python through a JSON subprocess.

All reported results use real data: NESO demand and timestamped day-ahead forecasts,
Open-Meteo archived weather forecasts and FRED market series, frozen for 2022-2025 with a
separate 2026 snapshot. A deterministic synthetic dataset is kept only as an offline test
fixture, and no synthetic output is presented as a result. The full write-up is
[reports/REAL_RESEARCH_PAPER.pdf](reports/REAL_RESEARCH_PAPER.pdf), with the Markdown version
in [reports/REAL_RESEARCH_REPORT.md](reports/REAL_RESEARCH_REPORT.md).

## Model card

| | |
|---|---|
| Purpose | Next-day GB national peak-demand forecast (a linear correction of NESO's day-ahead forecast) and a reserve-procurement rule that turns forecast uncertainty into a cost-based decision. A multi-asset signal study runs on the same evaluation protocol. |
| Not for | Live grid dispatch, trading or price forecasting. It forecasts demand, not prices, and the multi-asset signals are a negative result. |
| Key assumptions | Settled demand is available 22 days after delivery, NESO's forecast and archived weather forecasts are available at decision time, reserve costs and penalties are scenario inputs, and FRED series are proxies for tradable instruments. |
| Known weaknesses | The holdout has about 20% power, the gain over NESO is not significant on the holdout or on fresh 2026 data, all data come from one 2022-2026 regime, the 2026 adaptive interval coverage is an optimistic upper bound, and the boosted-stump challenger is untuned. See [Validation findings](#validation-findings). |
| Headline metrics | Holdout RMSE 687 vs 712 MW for NESO (DM p = 0.27, n = 285). Fresh 2026: 745 vs 754 MW (p = 0.67). The newsvendor reserve rule was cheaper in 51 of 60 cost scenarios on 2026 data and dearer in none. The 90% split-conformal interval covered 91.6% of holdout days. |

## Quick start

From a clone, after `R CMD INSTALL .` (R >= 4.3 and a C++20 compiler). This uses only the
committed evidence tables, so no data download is needed:

```r
library(systematicenergylab)

# Frozen 2025 holdout: next-day GB peak demand (MW), 285 days x 5 models
p <- read.csv("outputs/real/energy_holdout_predictions.csv")
rmse <- with(p, tapply(actual - prediction, model, function(e) sqrt(mean(e^2))))
round(sort(rmse))

# Which models cannot be told apart from the best? (block-bootstrap model confidence set)
sq <- sapply(split(p, p$model), function(d) (d$actual - d$prediction)^2)
model_confidence_set(sq, alpha = 0.10)[, c("model", "mcs_p_value", "in_mcs")]

# 90% adaptive conformal interval when the settled outcome arrives 23 days late,
# seeded with residuals from the pre-holdout walk-forward folds
wf  <- read.csv("outputs/real/energy_walk_forward_predictions.csv")
res <- with(wf[wf$model == "linear", ], actual - prediction)
lin <- p[p$model == "linear", ]
aci <- adaptive_conformal_feedback(lin$prediction, settled = lin$actual, history = res,
                                   regime = "delayed", delay = 23, alpha = 0.10)
mean(aci$covered)
```

Output (R 4.6.1):

```text
        linear  neso_official boosted_stumps      technical          naive 
           687            712           1238           4198           5356 
           model mcs_p_value in_mcs
1 boosted_stumps       0.000  FALSE
2         linear       1.000   TRUE
3          naive       0.000  FALSE
4  neso_official       0.291   TRUE
5      technical       0.000  FALSE
[1] 0.9087719
```

The linear correction has the lowest holdout RMSE, but on 285 days the model confidence set
cannot separate it from NESO's own forecast, and the interval updated only with settled data
still covers about 91% of days.

## Main findings

In this project, choosing reserve with the cost ratio (a newsvendor rule) was worth more than
a better point forecast. A linear correction of NESO's forecast beat NESO on 2022-2025 data,
but the gain was small and was not significant on the holdout or on fresh 2026 data. No
multi-asset signal survived multiple-testing correction.

### Fresh 2026 test

All models, quantiles, thresholds and cost rules were frozen on 2022-2025 data
([config/protocol_v2.yml](config/protocol_v2.yml)) before any 2026 outcome was examined. The
302 days from 1 January to 31 October 2026 were then scored once by
`scripts/energy_fresh_2026.R`, guarded by `outputs/real/FRESH_2026_EVALUATED.txt`. Two days are
excluded: NESO published no forecast for 1 September, which also removes a lag feature on
24 September.

| Pre-registered question | 2026 result | Answer |
|---|---|---|
| Does the linear correction still beat NESO? | RMSE 745 vs 754 MW, DM p = 0.67 | Gain of about 1%, not significant |
| Do adaptive conformal intervals fix coverage drift? | 90.4% coverage vs 87.1% for split conformal, Winkler score 3,298 vs 3,453 | Yes, but optimistic (see correction below) |
| Does the newsvendor reserve rule beat the point-forecast rule? | Cheaper in 51 of 60 cost scenarios, dearer in none | Yes |

The newsvendor figure is for the rule that uses split-conformal residuals of the linear model.
The variant that uses quantile regression averaging is cheaper in 48 scenarios and dearer in
none. At the baseline costs, where the ratio of reserve cost to shortage penalty is exactly
0.5, all four rules make the same 22 reserve calls (GBP 718k against GBP 1.15m with no
reserve), so the gains come from scenarios where the ratio is far from 0.5. In 24 of the 60
scenarios reserve costs at least as much as the penalty, which makes "never procure" the
obvious answer. Excluding those, the newsvendor rule is cheaper in 27 of the remaining 36 and
dearer in none.

The point-forecast gain over NESO has largely disappeared out of sample. On the 23 days of
2026 with the highest actual demand NESO is slightly better (RMSE 810 vs 825 MW), but that
comparison selects days on the outcome (see the ex-ante peak-day check below). Quantile
regression averaging failed its development gate, so it is used only inside the newsvendor
rule, not as a probabilistic forecast.

Correction (4 December 2026): the adaptive intervals were updated each day with settled NESO
demand, which the project's own data rule treats as unavailable for about 21 days. The 90.4%
coverage is therefore an optimistic upper bound, not a figure that could have been achieved
in real time. The newsvendor result does not depend on it, because it uses fixed
split-conformal residuals. Protocol v3, described below, studies this gap.

<p><img src="reports/figures/real_research/09-fresh-2026.png" width="98%" alt="Fresh 2026 coverage and reserve-rule savings"></p>

### Energy: final holdout, 2022-2025 snapshot (n = 285 days)

| Model | Validation RMSE (MW) | Holdout RMSE (MW) | DM test vs linear, two-sided p |
|---|---:|---:|---:|
| Linear correction of NESO (selected on validation) | 710 | 687 | n/a |
| NESO official day-ahead forecast | 743 | 712 | 0.27 |
| Boosted decision stumps | 1,564 | 1,238 | < 0.001 |
| Technical rule | 4,693 | 4,198 | < 0.001 |
| Naive training mean | 5,777 | 5,356 | < 0.001 |

The model was selected on 720 walk-forward validation days. On the holdout the linear model
beats NESO by 25 MW of RMSE, but the Diebold-Mariano test (Newey-West variance with the
Harvey-Leybourne-Newbold correction, `scripts/holdout_significance.R`) does not reject equal
accuracy. Under a disclosed reserve-procurement scenario, the selected forecast lowers modelled
holdout cost by GBP 217k against never procuring reserve and by GBP 25k against using NESO's
forecast directly.

The boosted-stump challenger is a small base-R implementation (60 rounds at learning rate
0.05, splits at feature deciles, no tuning). It is under-fitted relative to a tuned
gradient-boosting model, so its poor score shows that this configuration lost, not that
tree ensembles cannot help.

A robustness addendum (`scripts/energy_robustness.R`) reuses the existing predictions without
refitting:

| Out-of-sample set | Days | Linear RMSE | NESO RMSE | DM p |
|---|---:|---:|---:|---:|
| Walk-forward validation (selection-biased) | 720 | 710 | 743 | 0.002 |
| Final holdout | 285 | 687 | 712 | 0.27 |
| All out-of-sample days | 1,005 | 704 | 734 | 0.002 |

Power. At the observed effect size the 285-day holdout test had about 20% power, and roughly
1,800 days would be needed for 80% power (`scripts/energy_peak_day_power.R`, an exploratory,
post hoc check). A non-significant holdout p-value was therefore the expected outcome even if
the gain is real, and is not evidence against it.

Where the gain comes from. The linear model's RMSE is about 7% lower than NESO's in winter
(November to March) and at weekends, when NESO's error is largest.

Peak days chosen in advance. An earlier version of this README said NESO is better on peak
days, based on the 11 holdout days with the highest actual demand. That selects on the
outcome. Choosing peak days ex ante instead, as out-of-sample days on which NESO's forecast
exceeds the 90th percentile of its development-sample values (73 days), the linear
correction beats NESO (RMSE 825 vs 923 MW), with a mean error of -69 MW (a slight
over-forecast). This is also an exploratory check on already-scored data
(`scripts/energy_peak_day_power.R`).

Economic robustness. Across 60 cost scenarios (peak threshold, shortage penalty and reserve
price), the linear model is at least as cheap as NESO in 49. It loses mainly when reserves
target the most extreme peaks (the 95th percentile threshold).

Uncertainty. The 90% split-conformal interval around the linear forecast covers 91.6% of
holdout days and is 6% narrower than the equivalent interval around NESO's forecast.

What did not work. A risk-aware reserve rule tuned on walk-forward data changed no holdout
decision; tail reserves need a quantile model.

Formal follow-up tests (`scripts/research_tests.R`, same predictions). The 90% model
confidence set (Hansen, Lunde and Nason 2011, block bootstrap) keeps only the linear model on
all 1,005 out-of-sample days, but on the 285-day holdout alone it cannot separate linear from
NESO. A Giacomini-White test with ex-ante instruments (winter, NESO forecast above its 90th
percentile, and the loss gap 23 days earlier) finds no stable conditional pattern: the
peak-day coefficient changes sign between walk-forward and holdout data. Together with the
ex-ante peak-day check, there is no evidence that NESO is better on peak days.

<p>
  <img src="reports/figures/real_research/07-energy-regimes.png" width="49%" alt="Error by regime">
  <img src="reports/figures/real_research/08-reserve-sensitivity.png" width="49%" alt="Reserve-cost sensitivity">
</p>

### Protocol v3: conformal updating from provisional data (in progress)

Protocol v3 ([config/protocol_v3.yml](config/protocol_v3.yml),
[reports/V3_PROVISIONAL_FEEDBACK.md](reports/V3_PROVISIONAL_FEEDBACK.md)) updates adaptive
conformal intervals from provisional demand outturn, available the next day, and replaces each
provisional contribution with the settled value when it arrives about three weeks later. The
report proves a coverage bound for this corrected update under arbitrary revisions. On 630 GB
walk-forward development days, the corrected and debiased variants both pass the
pre-registered Gate B: the mean absolute gap between rolling 90-day coverage and 90% is 0.0266
and 0.0255 against 0.0275 for waiting for settled data. The margins are small and were not
tested for significance, the metric is noisy (the uncorrected provisional regime scored best
on it), and reserve decisions show no gain. A one-shot fresh test on November 2026 to March
2027 is pre-registered and has not yet been scored.

### Multi-asset signals (cost-aware, one-bar delay, 10% volatility target)

| Signal | Development Sharpe | Holdout Sharpe | Holdout max drawdown |
|---|---:|---:|---:|
| Trend | -0.41 | -0.32 | -5.95% |
| Carry proxy | -0.47 | 0.30 | -2.25% |
| Value proxy | 0.15 | 1.02 | -5.72% |
| Defensive | -0.05 | 0.39 | -7.88% |
| Composite | -0.38 | 0.40 | -4.09% |

This is a negative result. No registered multi-asset hypothesis survives Benjamini-Hochberg
correction, and trend loses money in both samples. Two overfitting checks in
`scripts/research_tests.R` agree. The composite's 0.40 holdout Sharpe ratio has a deflated
Sharpe ratio of 0.44, so it is not distinguishable from the best of five random signals; even
the best holdout signal (value, 1.02) reaches only 0.66, below the usual 0.95 threshold. The
probability of backtest overfitting (combinatorially symmetric cross-validation, 5 signals
times 3 scalings, 252 splits) is 56% on development data, and the in-sample winner loses money
out of sample in 75% of splits, so choosing a signal on 2022-2024 performance would have done
worse than a coin flip.

<p>
  <img src="reports/figures/real_research/03-energy-models.png" width="49%" alt="Energy model comparison">
  <img src="reports/figures/real_research/01-composite-growth.png" width="49%" alt="Composite growth">
</p>

## Validation findings

Scope and intended use: research on public data and a demonstration of leakage-controlled
evaluation, not a production trading or grid-dispatch system. See
[Limitations](#limitations) before relying on any number.

| ID | Area | Finding | Severity | Status | Evidence |
|---|---|---|---|---|---|
| F1 | Energy intervals | The 2026 adaptive conformal intervals were updated with same-day settled demand, which the data rule treats as unavailable for about 21 days, so their 90.4% coverage is an optimistic upper bound | High | Mitigated: disclosed, and protocol v3 studies real-time updating | [Fresh 2026 test](#fresh-2026-test), [V3 report](reports/V3_PROVISIONAL_FEEDBACK.md) |
| F2 | Energy peak days | The claim that NESO is better on peak days selected days on the outcome | Medium | Fixed: replaced by an ex-ante check (73 days, RMSE 825 vs 923 MW) | `scripts/energy_peak_day_power.R`, `outputs/real/energy_peak_day_power.csv` |
| F3 | Energy point forecast | The 285-day holdout has about 20% power, so the 25 MW gain over NESO (DM p = 0.27) cannot be confirmed | Medium | Open, accepted: disclosed | `scripts/energy_peak_day_power.R` |
| F4 | Energy point forecast | The gain over NESO mostly disappears on fresh 2026 data (745 vs 754 MW, p = 0.67) | Medium | Open, accepted | `outputs/real/fresh_2026_point_scores.csv` |
| F5 | Energy quantiles | Quantile regression averaging failed its development gate | Medium | Mitigated: used only inside the newsvendor rule, not reported as a probabilistic forecast | `outputs/real/v2_gate_b.csv` |
| F6 | Multi-asset | No signal survives Benjamini-Hochberg correction; PBO 56%, composite deflated Sharpe 0.44 | High for any trading use | Open, accepted: reported as a negative result | `outputs/real/multi_asset_pbo.csv`, `outputs/real/multi_asset_deflated_sharpe.csv` |
| F7 | Challenger model | The boosted-stump challenger is small and untuned | Low | Open, accepted: its loss is not read as evidence against tree ensembles | [Holdout table](#energy-final-holdout-2022-2025-snapshot-n--285-days) |
| F8 | Reproducibility | Live upstream data can be revised, so a fresh download may not match the frozen snapshot | Low | Mitigated: hashes committed, live reproduction runs in CI only on manual request | `data/raw/real_data_hashes.csv`, `.github/workflows/ci.yml` |
| F9 | Package | A missing help alias for `adaptive_conformal_feedback` caused an `R CMD check` warning | Low | Fixed | `man/systematicenergylab.Rd`, CI `R CMD check` |

## Independent cross-checks

Two headline numbers were recomputed with standard external libraries from the same committed
prediction tables (`python scripts/external_crosscheck.py`, packages in
`requirements-crosscheck.txt`, results in `outputs/real/external_crosscheck.csv`).

| Number | Project | External | Difference | Library |
|---|---:|---:|---:|---|
| Holdout DM statistic, linear vs NESO | -1.1088 | -1.1088 | < 1e-4 | statsmodels 0.15 (OLS on a constant, Newey-West HAC, lag 5, same HLN factor) |
| Holdout DM p-value, two-sided | 0.2685 | 0.2685 | < 1e-4 | statsmodels 0.15 |
| 90% split-conformal coverage, linear | 91.6% | 92.3% | +0.7 pts | MAPIE 1.6 `SplitConformalRegressor` (prefit) |
| 90% split-conformal coverage, NESO | 90.2% | 91.2% | +1.1 pts | MAPIE 1.6 |
| 80% / 95% coverage, both models | | | -1.1 to +1.4 pts | MAPIE 1.6 |

The Diebold-Mariano test matches exactly. The coverage figures differ by up to 1.4 points
because the methods differ: the project uses an equal-tailed interval (separate lower and upper
residual quantiles), while MAPIE's default absolute-residual score gives a symmetric interval
with a finite-sample quantile. Recomputing the project's equal-tailed rule with numpy reproduces
all six project coverages and widths exactly, so the gap comes from the interval
construction, not from the data or the code. Both versions cover at least their nominal level
at 90%.

Execution engine timing (`Rscript scripts/execution_timing.R`, VWAP buy order on synthetic
bars, median of 5 runs, R 4.6.1 on a Windows laptop; scale only):

| Bars | C++20 engine (ms) | Base-R reference (ms) | Fills and summary identical |
|---:|---:|---:|---|
| 1,000 | 0.06 | 250 | yes |
| 10,000 | 0.65 | 2,480 | yes |
| 100,000 | 4.5 | 27,760 | yes |

The base-R reference is a plain loop kept for differential testing, not an optimised R
implementation, so the speed ratio says little beyond "the compiled engine is fast enough for
large backtests".

## Methods and implementation

The research layer is a standard R package with no dependencies beyond base R, so every model
and test is inspectable. It includes point-in-time joins with row-level publication-lag
assertions, walk-forward preprocessing fitted inside each training window, a frozen protocol
with a one-shot holdout guard, cost-aware backtests (spread, fees, square-root impact,
participation caps, volatility scaling), portfolio construction (risk parity and constrained
mean-variance), expected shortfall and stress scenarios, conformal and quantile forecasts, and
forecast-comparison tests (Diebold-Mariano, Giacomini-White, model confidence set, deflated
Sharpe ratio, probability of backtest overfitting). The execution engine is plain C++20 with
differential tests against an R reference implementation. The package passes
`R CMD check --no-manual` with status OK, and CI runs the unit tests, the real-data
acceptance audit on the committed evidence tables, and the package check.

## Reproduce

Requires R >= 4.3 and a C++20 compiler (Rtools 4.5 on Windows). The paper build also needs
Python 3 with the packages in `requirements-report.txt`.

```sh
R CMD INSTALL .
Rscript scripts/download_real_data.R
Rscript scripts/reproduce_real.R
Rscript tests/run_all.R
Rscript tests/real_acceptance.R
```

`scripts/reproduce.ps1` (Windows, finds R and Rtools itself and reuses the frozen snapshot
unless `-Download` is passed) and `scripts/reproduce.sh` (Linux and macOS) run the full chain,
including the significance, robustness and research-test scripts, the EDA, the charts and the
PDF.

Raw upstream files are downloaded to `data/raw/real/` and are not redistributed; their hashes
and manifests are committed under `data/raw/`. Because the holdout guard files are committed,
re-running `scripts/reproduce_real.R` reuses the committed holdout predictions rather than
re-scoring the holdout. Upstream data can be revised, so a fresh download may not match the
committed hashes exactly.

The unit tests can also be run from source without installing the package:

```r
source("tests/run_all.R")
```

The synthetic fixture and its EDA (`scripts/generate_sample_data.R`, `scripts/reproduce.R`,
`scripts/run_eda.R`) are offline tests only; their report is in
[reports/synthetic/](reports/synthetic/README.md).

## Research clock and leakage controls (real-data energy track)

- The forecast for delivery day t+1 is formed on day t, after NESO publishes its day-ahead
  forecast and the archived weather forecast for day t+1 is available.
- Settled NESO demand is treated as available 22 days after the delivery day, because NESO
  publishes historic demand about 21 days in arrears. Demand features therefore use lags of
  23, 30 and 37 days, and a 28-day mean ending 23 days back.
- Multi-asset features use a one-observation availability lag, and trades execute one bar
  after the signal.
- Imputation, scaling and feature screening are refitted on each walk-forward training window.
- The final 20% of each sample is a chronological holdout scored by a function that writes a
  protocol fingerprint and refuses a second evaluation unless explicitly reset.

The synthetic fixture uses a different, shorter clock (two-day load lag, one-day gas
settlement lag); gas prices appear only there, and the real-data model has no gas feature.

## Repository map

```text
R/                    research, models, backtest, portfolio and analytics modules
src/                  C++20 engine and native R interface
execution_engine/     standalone CMake target and CLI example
config/               universe, features, costs and frozen research protocols (v2, v3)
data/raw/             data manifests and hashes; real snapshots are downloaded locally
data/raw/sample/      synthetic test fixture
reports/              real-data paper and report, protocols, data/model cards, limitations
reports/synthetic/    synthetic-fixture paper, EDA and audit (not results)
outputs/real*/        committed real-data evidence tables (CSV)
tests/                base-R unit and acceptance tests, including deliberate leakage cases
scripts/              data download, reproduction, robustness and significance tests, charts
python/               dependency-free Python interface to the C++ execution engine
notebooks/            R Markdown walk-throughs of the synthetic fixture
app/                  optional Shiny dashboard over the synthetic fixture
```

## Limitations

This is a research project, not a production trading or dispatch system. The FRED series are
market proxies rather than executable total-return instruments. Reserve costs and penalties
are scenario inputs, not observed market prices. Borrow, queue position, venue fragmentation,
exchange outages, tax and derivatives margin are not modelled. Several of the energy checks
above are post hoc and labelled as such. See [reports/LIMITATIONS.md](reports/LIMITATIONS.md)
and [reports/MODEL_CARD.md](reports/MODEL_CARD.md) before interpreting any result.

## Licence

MIT; see [LICENSE](LICENSE).

## Domain tracks

- **Flu (US NHSN influenza admissions vs the CDC FluSight ensemble)**: `domains/flu/`.
  Leakage-controlled, vintage-aware recalibration study with a one-shot 2025-26 holdout. The
  result is negative for skill (CQR relative WIS 0.973, not significant) and positive for
  coverage repair. Report: `domains/flu/reports/flu_report.html` / `.pdf`.
