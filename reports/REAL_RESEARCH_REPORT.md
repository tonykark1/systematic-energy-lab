# Systematic Multi-Asset and Energy Research & Execution Lab

> I took a market hypothesis from raw data to a leakage-controlled, cost-aware out-of-sample strategy, then tested how execution and model choices changed the result.

## Executive result

This is a real-data, negative-result-friendly study over a frozen 2022-2025 snapshot. The multi-asset composite did not establish a statistically significant edge: its development Sharpe was -0.38 and its untouched final-holdout Sharpe was 0.40. The value proxy was the strongest holdout sleeve (1.02 Sharpe), while trend was negative in both samples. None of the registered multi-asset hypotheses survived multiple-testing correction.

The energy result was more useful. A leakage-controlled linear correction to NESO's published day-ahead peak-demand forecast was selected on walk-forward validation (710 MW RMSE versus 743 MW for NESO) and retained a smaller advantage on the untouched holdout (687 versus 712 MW). That 25 MW holdout gain is consistent with validation but not statistically significant (Diebold-Mariano p = 0.27 on 285 days, `outputs/real/energy_holdout_dm_test.csv`). The gains over the boosted, technical and naive models are significant (p < 0.001). A post-freeze robustness addendum (`scripts/energy_robustness.R`, no refitting) finds the gain significant across all 1,005 out-of-sample days (p = 0.002, selection-biased upward), concentrated in winter and at weekends (−7% RMSE each), and economically positive in 49 of 60 cost scenarios. It also finds the correction worse than NESO under P95 reserve rules and on the top-decile days by actual demand, but the latter selects days on the outcome: on 73 peak days chosen ex ante (NESO forecast above its development P90, `scripts/energy_peak_day_power.R`) the correction beats NESO (RMSE 825 vs 923 MW). The boosted-stump challenger was materially worse, so it was rejected. Under the frozen reserve-risk scenario, the selected linear model reduced modeled decision cost by GBP 217,000 versus never procuring reserve and by GBP 25,000 versus the uncorrected NESO signal.

## Data and research clock

- NESO half-hourly National Demand and timestamped day-ahead cardinal-point forecasts.
- Open-Meteo GFS `temperature_2m_previous_day1`, the forecast produced 24 hours before valid time, aggregated across London, Manchester, and Edinburgh.
- FRED S&P 500, US 10-year Treasury yield, broad trade-weighted dollar, and WTI spot series as public equity, duration, FX, and commodity proxies.
- Snapshot: 2022-01-01 through 2025-12-31. Raw retrieval URLs, licences, timestamps, and SHA-256 hashes are recorded under `data/raw/`.

Market decisions use only the previous published observation and execute one bar later. Energy decisions occur at 23:00 UTC before the target day. NESO actual demand uses a conservative 23-day lag to respect the stated 21-day publication delay. Forecast and weather timestamps are checked row by row against each decision timestamp.

## Track 1 - real multi-asset signals

The same cost and risk framework compares price trend, carry/proxy, value/proxy, defensive, and composite signals. Returns include a one-bar execution delay, spread, fees, slippage, square-root impact, turnover, and a 10% participation ceiling. Position sizes target 10% annual volatility with per-asset and gross limits.

| Signal | Development Sharpe | Holdout Sharpe | Holdout annual return | Holdout max drawdown |
|---|---:|---:|---:|---:|
| Trend | -0.41 | -0.32 | -2.99% | -5.95% |
| Carry proxy | -0.47 | 0.30 | 0.93% | -2.25% |
| Value proxy | 0.15 | 1.02 | 9.92% | -5.72% |
| Defensive | -0.05 | 0.39 | 3.77% | -7.88% |
| Composite | -0.38 | 0.40 | 2.57% | -4.09% |

![Composite growth](figures/real_research/01-composite-growth.png)

![Signal comparison](figures/real_research/02-signal-holdout.png)

Risk parity, inverse-volatility, and constrained mean-variance weights are estimated on development data only and frozen for holdout evaluation. Scenario analysis covers inflation, growth crash, dollar spike, and oil-supply shocks. Factor attribution, expected shortfall, exposure, drawdown, capacity, and yearly dispersion are written to `outputs/real/`.

## Track 2 - next-day GB peak demand

Models are compared in expanding walk-forward folds. Median imputation, variance screening, and scaling are fitted separately inside every training window. Baselines include a training-mean naive forecast, a simple technical rule, the official NESO day-ahead forecast, and a linear model. The only ML challenger is interpretable gradient boosting over decision stumps.

| Model | Validation RMSE (MW) | Holdout RMSE (MW) | Holdout MAE (MW) |
|---|---:|---:|---:|
| Linear (selected) | 710 | 687 | 562 |
| NESO official | 743 | 712 | 566 |
| Boosted stumps | 1,564 | 1,238 | 951 |
| Technical | 4,693 | 4,198 | 3,575 |
| Naive | 5,777 | 5,356 | 4,729 |

![Model comparison](figures/real_research/03-energy-models.png)

The economic layer is a reserve-risk decision rather than a fabricated power-price trade. It procures a 500 MW reserve block when predicted peak demand exceeds the development 90th percentile. Assumptions are GBP 50/MW-day reserve cost, GBP 50,000 shortage penalty, and GBP 1,000 switching cost. These are scenario inputs, not claimed market prices.

![Reserve decision](figures/real_research/04-reserve-cost.png)

## Execution and post-trade analysis

The compact C++20 simulator supports market, limit, TWAP, and VWAP-style orders with spread, fees, latency, participation, nonlinear impact, partial fills, fill logs, and arrival-price implementation shortfall. R uses a registered `.Call` interface. Python uses a dependency-free JSON subprocess interface. Native/reference differential tests cover every order type.

On the frozen real S&P 500 price-bar sample, market and limit orders benefited from favorable price movement, while TWAP and VWAP incurred about 68 bps shortfall. The limit order left 2,500 of 10,000 units unfilled, exposing the fill-quality trade-off.

![Execution](figures/real_research/06-execution-shortfall.png)

## Statistical discipline and conclusion

Moving-block bootstrap tests preserve serial dependence and Benjamini-Hochberg controls the registered family. The energy linear-versus-NESO improvement survived correction (adjusted p = 0.008). Trend and composite hypotheses did not. The research log retains rejected trend, composite, technical, and boosted-stump ideas.

The defensible conclusion is not that this sample proves a profitable multi-asset strategy. It shows that the platform can reject weak signals, preserve a final holdout, and identify a modest, economically interpretable improvement to an operational demand forecast while exposing execution sensitivity.

## Limitations

FRED inputs are public index/yield/spot proxies, not executable total-return instruments. Treasury return is a disclosed duration approximation. FRED does not provide volume, so execution capacity uses a stated scenario. The energy reserve costs are illustrative. The four-year sample contains limited regimes, and source revisions mean the raw snapshot must remain versioned. No result is investment advice.
