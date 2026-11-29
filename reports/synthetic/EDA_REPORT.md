# Exploratory data analysis

Generated from the immutable `2026-08-01-synthetic-v1` snapshot.

> Governance note: this EDA is a post-freeze descriptive audit. Full-sample charts may
> describe the already-evaluated holdout, but they must not be used to revise features,
> hypotheses, thresholds, or model selection without registering a new experiment.

## Executive findings

- All 15 automated data-quality checks passed; both SHA-256 hashes reconcile.
- The multi-asset panel is balanced: 4 assets x 1200 dates with no key duplicates or missing cells.
- In the development segment, CMDTY has the highest annualized mean return (8.0%), while CMDTY has the highest volatility (16.5%).
- Mean returns are regime-unstable: CMDTY rises from 8.0% annualized in development to 53.9% in holdout, while EQ moves from -16.1% to 13.7%; these synthetic shifts argue against extrapolating sample means.
- The largest absolute cross-asset return correlation is EQ/CMDTY (0.14); diversification is present but not uniform.
- Energy load is strongly seasonal: mean load peaks in Mar and is lowest in Jul; weekends are visibly lower.
- The weather-load relationship is nonlinear (heating and cooling tails), so the simple linear temperature correlation is incomplete.
- Load-price correlation is 0.60 and gas-price correlation is 0.08, consistent with scarcity and marginal-fuel channels in the synthetic design.
- The maximum load observation is 11047 MWh on 2019-04-10 at a 0.8 temperature forecast and 90.4 price.

## Data quality and coverage

The multi-asset snapshot has 4,800 rows from four liquid proxy classes. The energy
snapshot has 1,461 consecutive daily rows. There are no missing/non-finite cells,
duplicate keys, invalid non-positive load/price values, or manifest mismatches.

Detailed evidence: `outputs/eda/data_quality.csv`.

## Multi-asset EDA

![Cumulative returns](figures/eda/01-multi-asset-cumulative.png)

The dashed line marks the final chronological holdout. Divergent paths and changing
risk regimes justify reporting subperiod dispersion rather than a single full-sample
ratio.

![Return distributions](figures/eda/02-multi-asset-distributions.png)

![Return correlation](figures/eda/03-multi-asset-correlation.png)

![Rolling volatility](figures/eda/04-multi-asset-rolling-volatility.png)

The distribution and rolling-volatility panels support robust tail metrics and
volatility scaling. Carry/value correlations with next-period return are reported as
descriptive diagnostics only, not as evidence of a tradeable effect.

Tables: `multi_asset_summary.csv`, `multi_asset_yearly.csv`,
`multi_asset_diagnostics.csv`, and `multi_asset_extremes.csv` under `outputs/eda/`.

## Energy EDA

![Energy time series](figures/eda/05-energy-time-series.png)

![Energy distributions](figures/eda/06-energy-distributions.png)

![Energy seasonality](figures/eda/07-energy-seasonality.png)

![Energy physical relationships](figures/eda/08-energy-relationships.png)

The U-shaped weather response is physically more informative than its single Pearson
correlation. The price-load curve steepens at high load, and gas retains a positive
association with price. These relationships motivate lagged weather, load, and gas
features while remaining subject to publication-lag controls.

![Autocorrelation](figures/eda/09-autocorrelation.png)

Load autocorrelation and the seven-day seasonal structure explain why a naive baseline
must be difficult to beat. Asset returns are much less persistent than energy levels.

## Risks and follow-ups

- Synthetic structure can make physical relationships look cleaner than real markets.
- Full-sample EDA is descriptive after holdout evaluation; any new research idea needs
  a new versioned snapshot or future holdout.
- Pearson correlations do not capture nonlinear weather response or establish causality.
- Daily data hide intraday spikes, negative-price intervals, outages, and order-book effects.
- Production work should replace proxies with licensed point-in-time contract, weather,
  load, outage, and publication-calendar data.

## Reproduce

```text
Rscript scripts/run_eda.R
```
