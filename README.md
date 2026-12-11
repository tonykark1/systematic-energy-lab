# Systematic Multi-Asset and Energy Research & Execution Lab (R/C++20)

[![R-CMD-check](https://github.com/tonykark1/systematic-energy-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/tonykark1/systematic-energy-lab/actions/workflows/ci.yml)

> I took a market hypothesis from raw data to a leakage-controlled, cost-aware
> out-of-sample strategy, then tested how execution and model choices changed the result.

This is an R-first, dependency-light research package with two connected tracks:

1. **Liquid multi-asset signals** - trend, carry proxy, value, and defensive signals
   for equity, duration, FX, and commodity proxies under one evaluation protocol.
2. **Energy-market forecasting** - next-day load forecasting from lagged load,
   weather, calendar, and NESO's own day-ahead forecast, followed by an economic peak-risk
   decision rule. (Gas prices appear only in the synthetic demo track, the real-data model
   has no gas feature.)

The repository now supports a frozen **real-data snapshot** for EDA: NESO national
demand and timestamped day-ahead forecasts, Open-Meteo archived forecast weather,
and FRED public market proxies. The deterministic synthetic snapshot remains only as
an offline test fixture. No synthetic output is presented as real performance.

## Results at a glance (real data, frozen 2022–2025 snapshot)

Full write-up: [reports/REAL_RESEARCH_PAPER.pdf](reports/REAL_RESEARCH_PAPER.pdf) ·
[reports/REAL_RESEARCH_REPORT.md](reports/REAL_RESEARCH_REPORT.md)

**Fresh 2026 test: scored once, on data no model or choice had seen**

All models, quantiles, thresholds and cost rules were frozen on 2022–2025 data
([config/protocol_v2.yml](config/protocol_v2.yml)) before any 2026 outcome was examined. The
302 days from 1 January to 31 October 2026 were then scored once (`scripts/energy_fresh_2026.R`,
guarded by `outputs/real/FRESH_2026_EVALUATED.txt`). Two days are excluded because NESO
published no forecast for 1 September, which also removes a lag feature on 24 September.

| Pre-registered question | 2026 result | Verdict |
|---|---|---|
| Does the linear correction still beat NESO? | RMSE 746 vs 754 MW, DM p = 0.67 | Edge shrank to ~1% (**not significant**) |
| Do adaptive intervals fix coverage drift? | 90.4% coverage vs 87.1% for split conformal, with Winkler 3,298 vs 3,453 | **Yes**, but see the correction below |
| Does the newsvendor reserve rule beat the point-forecast rule? | Cheaper in **51 of 60** cost scenarios, dearer in **0** | **Yes** |

- **Reserve decisions:** at the baseline costs (where the cost ratio is exactly 0.5), all four
  rules make the same 22 reserve calls (GBP 718k vs GBP 1.15m with no reserve). The gains come
  from scenarios where the cost ratio is far from 0.5. In 24 of the 60 scenarios, reserve costs
  at least as much as the penalty, so "never procure" is obviously right. Excluding those, the
  newsvendor rule is still cheaper in 27 of the remaining 36 and dearer in none.
- **Honest negatives:** the point-forecast gain over NESO has largely disappeared out of
  sample. On the 23 days whose *actual* demand turned out highest, NESO is slightly better (RMSE
  810 vs 825 MW), but that comparison selects days on the outcome. See the peak-day note below. Quantile
  regression averaging failed at the development gate, so it is used only inside the
  newsvendor rule, not as a probabilistic forecast.
- **Correction (2026-12-04):** the adaptive intervals updated each day with settled NESO
  demand, which the project's own data rule treats as unavailable for about 21 days. The 90.4%
  is therefore an optimistic upper bound, not a figure that could have been achieved in real time. The newsvendor result does not depend
  on it (it uses fixed split-conformal residuals). Protocol v3 (`config/protocol_v3.yml`)
  pre-registers a study of this gap and of updating from provisional outturn instead.
- **The takeaway:** in this project, deciding with the cost ratio was worth more than a better
  point forecast.

<p><img src="reports/figures/real_research/09-fresh-2026.png" width="98%" alt="Fresh 2026 coverage and reserve-rule savings"></p>

**Energy: next-day GB peak demand (untouched final holdout, n = 285 days)**

| Model | Validation RMSE (MW) | Holdout RMSE (MW) | DM test vs linear, p (two-sided) |
|---|---:|---:|---:|
| **Linear correction of NESO (selected on validation)** | **710** | **687** | n/a |
| NESO official day-ahead forecast | 743 | 712 | 0.27 |
| Boosted decision stumps (rejected) | 1,564 | 1,238 | < 0.001 |
| Technical rule | 4,693 | 4,198 | < 0.001 |
| Naive training mean | 5,777 | 5,356 | < 0.001 |

- The linear model beats NESO's own forecast on both validation and holdout, but the 25 MW
  holdout gain is **not statistically significant** (Diebold–Mariano with HAC variance,
  `scripts/holdout_significance.R`). It is reported as a consistent, not a proven, edge.
- Under a disclosed reserve-procurement scenario, the selected forecast lowers modeled
  holdout cost by GBP 217k versus never procuring reserve and GBP 25k versus raw NESO.

**Robustness addendum (existing predictions only, no refitting, see `scripts/energy_robustness.R`)**

| Out-of-sample set | Days | Linear RMSE | NESO RMSE | DM p |
|---|---:|---:|---:|---:|
| Walk-forward validation (selection-biased) | 720 | 710 | 743 | 0.002 |
| Final holdout | 285 | 687 | 712 | 0.27 |
| **All out-of-sample days** | **1,005** | **704** | **734** | **0.002** |

Power note: at the observed effect, the 285-day holdout had only about 25% power (roughly
1,800 days would be needed for 80%), so a non-significant holdout DM p = 0.27 was the expected
outcome, not evidence against the gain (exploratory check, post hoc).

- **Where the gain comes from:** −7% RMSE in winter (Nov–Mar) and −7% at weekends, when
  NESO's error is largest.
- **Peak days, chosen in advance:** an earlier version of this README said NESO is better on
  peak days, based on the 11 highest *actual*-demand holdout days. That selects on the outcome.
  Choosing peak days ex ante (NESO forecast above the development P90, 63 out-of-sample days),
  the linear correction beats NESO (RMSE 812 vs 877 MW) and is nearly unbiased (mean error
  −35 MW). This is an exploratory, post hoc check on already-scored data.
- **Economic robustness:** across 60 cost scenarios (peak threshold × shortage penalty ×
  reserve price), the linear model is at least as cheap as NESO in **49**. It loses only when
  reserves target the most extreme peaks (P95).
- **Calibrated uncertainty:** the 90% split-conformal interval covers 91.6% of holdout days and
  is 6% narrower than the equivalent NESO interval.
- **What didn't work:** a risk-aware reserve rule tuned on walk-forward data changed no holdout
  decision. Tail reserves need a quantile model, which is the natural next step.
- **Formal follow-up tests** (`scripts/research_tests.R`, same predictions):
  - The **model confidence set** (Hansen–Lunde–Nason, 90%, block bootstrap) keeps only the
    linear model on all 1,005 out-of-sample days. On the 285-day holdout alone it cannot
    separate linear from NESO.
  - A **Giacomini–White** test with ex-ante instruments (winter, NESO forecast above P90, the
    loss gap 23 days earlier) finds **no stable conditional pattern**: the peak-day coefficient changes sign between
    walk-forward and holdout data. Together with the ex-ante peak-day check above, there is no
    evidence that NESO is better on peak days.

<p>
  <img src="reports/figures/real_research/07-energy-regimes.png" width="49%" alt="Error by regime">
  <img src="reports/figures/real_research/08-reserve-sensitivity.png" width="49%" alt="Reserve-cost sensitivity">
</p>

**Multi-asset signals (cost-aware, one-bar delay, 10% vol target)**

| Signal | Development Sharpe | Holdout Sharpe | Holdout max drawdown |
|---|---:|---:|---:|
| Trend | -0.41 | -0.32 | -5.95% |
| Carry proxy | -0.47 | 0.30 | -2.25% |
| Value proxy | 0.15 | 1.02 | -5.72% |
| Defensive | -0.05 | 0.39 | -7.88% |
| Composite | -0.38 | 0.40 | -4.09% |

This is an honest negative result: **no registered multi-asset hypothesis survives
Benjamini–Hochberg correction**, and trend loses money in both samples. Two overfitting
checks (`scripts/research_tests.R`) confirm it:
- **Deflated Sharpe ratio:** the composite's 0.40 holdout Sharpe has a deflated Sharpe of
  0.44, so it is not distinguishable from the best of 5 random signals. Even the best holdout
  signal (value, 1.02) only reaches 0.66, below the usual 0.95 bar.
- **Probability of backtest overfitting** (CSCV, 5 signals × 3 scalings, 252 splits): **56%**
  on development data. The in-sample winner loses money out of sample in 75% of splits, so
  choosing a signal on 2022–2024 performance would have been worse than a coin flip.

<p>
  <img src="reports/figures/real_research/03-energy-models.png" width="49%" alt="Energy model comparison">
  <img src="reports/figures/real_research/01-composite-growth.png" width="49%" alt="Composite growth">
</p>

### What this project demonstrates

- **Systematic research discipline:** point-in-time joins with row-level publication-lag
  assertions, a frozen protocol, a one-shot holdout guard, walk-forward preprocessing
  fitted inside each training window, and multiple-testing control with rejected ideas logged.
- **Energy and commodities:** working with real NESO demand, timestamped day-ahead forecasts
  and archived weather forecasts, then turning forecast error into a reserve-cost decision.
- **Cost-aware portfolios:** spread, fees, square-root impact, participation caps, vol
  scaling, risk parity, constrained mean-variance, expected shortfall and stress scenarios.
- **Execution engineering:** a C++20 market/limit/TWAP/VWAP simulator exposed to R via
  registered `.Call` and to Python via a JSON subprocess, with differential tests.
- **Engineering hygiene:** a dependency-free R package that passes `R CMD check` with no
  errors, warnings or notes, plus CI.

## Why R

The full research layer is implemented as a standard R package. The interpretable ML
challenger is gradient boosting over decision stumps implemented in base R, so the
model and its feature contributions remain inspectable. The execution engine is pure
C++20 and is exposed to R through a registered native `.Call` interface.

## Reproduce

Requires R >= 4.3 and a C++20-capable compiler (Rtools on Windows).

```sh
R CMD INSTALL .
Rscript scripts/download_real_data.R
Rscript scripts/reproduce_real.R
Rscript tests/run_all.R
Rscript tests/real_acceptance.R
```

Windows PowerShell (finds R and Rtools itself, reuses the frozen snapshot unless
`-Download` is passed):

```powershell
./scripts/reproduce.ps1
```

Linux/macOS:

```bash
./scripts/reproduce.sh
```

The pipeline verifies data hashes, builds point-in-time features, freezes the research
protocol before touching the holdout, compares naive/technical/linear/boosted models,
runs cost-aware portfolios, passes a sample parent order through the execution engine,
and writes CSV/Markdown artifacts to `outputs/`.

The recruiter-facing, visually verified real-data paper is
[reports/REAL_RESEARCH_PAPER.pdf](reports/REAL_RESEARCH_PAPER.pdf).
Its charts and tables are regenerated with `scripts/build_real_charts.R` and
`scripts/build_real_research_paper.py`. The latter only lays out the PDF, while all research
calculations remain in R.

The synthetic-fixture EDA (offline test data only) runs with:

```sh
Rscript scripts/run_eda.R
```

It produces the [synthetic EDA report](reports/synthetic/EDA_REPORT.md), nine diagnostic figures, and
versioned CSV evidence under `outputs/eda/`. The EDA is explicitly treated as a
post-freeze descriptive audit so it cannot silently reopen the final holdout.

For the complete real-data lab, run:

```sh
Rscript scripts/download_real_data.R
Rscript scripts/reproduce_real.R
Rscript scripts/run_real_eda.R
```

This creates the two complete research tracks, [the real research report](reports/REAL_RESEARCH_REPORT.md),
[the EDA report](reports/REAL_DATA_EDA_REPORT.md), execution evidence, source/licence
metadata, and normalized frozen panels for 2022–2025. Raw upstream files are downloaded
locally and are not required to be redistributed with the repository. `scripts/reproduce.R`
and the synthetic EDA remain only as deterministic offline fixtures.

Run the dependency-free R acceptance suite from source with:

```r
source("tests/run_all.R")
```

For a manually linked DLL, `tests/native_manual.R` performs exact native/reference
differential checks when `SEL_NATIVE_DLL` points to the compiled library. Normal package
checks exercise the installed native symbol through `tests/run_all.R`.

## Research clock and leakage controls

- Daily decisions are formed after the close on day *t* and executed on day *t+1*.
- Market features have a one-observation availability lag.
- Weather forecasts are assumed available at 18:00 local time for next-day delivery.
- Gas settlement has a one-day publication lag. Load actuals have a two-day lag.
- Every walk-forward window fits imputation, scaling, and feature screening only on
  its own training sample.
- The final 20% chronological holdout is evaluated by a one-shot function that writes
  a protocol fingerprint and refuses a second evaluation unless explicitly reset.

## Strategy and risk accounting

Net returns include half-spread, fees, nonlinear market impact, a participation/capacity
limit, turnover, and delayed execution. Portfolio choices include volatility scaling,
inverse-volatility risk parity, and box-constrained projected mean-variance. Outputs
include exposure, drawdown, historical expected shortfall, factor attribution, stress
scenarios, subperiod dispersion, and Benjamini-Hochberg adjusted research results.

## Repository map

```text
R/                    research, models, backtest, portfolio and analytics modules
src/                  C++20 engine and native R interface
execution_engine/     standalone CMake target and CLI example
config/               universe, features, costs and frozen experiment protocol
data/raw/sample/      immutable synthetic test fixture
data/raw/real/        locally downloaded authoritative source snapshots
reports/              real-data paper/report, protocol, cards and limitations
reports/synthetic/    synthetic-fixture paper, EDA and audit (not performance claims)
outputs/real*/        committed real-data evidence tables (CSV)
tests/                base-R unit and acceptance tests, including deliberate leakage
scripts/              data download, reproduction, charts, paper and significance test
python/               dependency-free Python interface to the C++ execution engine
app/                  optional Shiny dashboard over the synthetic fixture
```

## Honest limitations

This is a research/portfolio artifact, not a production trading system. FRED inputs
are market proxies rather than executable total-return instruments. Borrow, queue
position, venue fragmentation, partial exchange outages, tax, and derivatives margin
are not modeled. See `reports/LIMITATIONS.md` and
`reports/MODEL_CARD.md` before interpreting any result.
