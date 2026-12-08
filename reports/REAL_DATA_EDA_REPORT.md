# Real-data exploratory analysis

**Snapshot:** 2022-01-01 through 2025-12-31 (frozen).  
**Energy:** NESO half-hourly National Demand and timestamped day-ahead cardinal-point forecasts.  
**Weather:** Open-Meteo GFS Previous Runs forecasts made 24 hours before valid time for London, Manchester, and Edinburgh.  
**Markets:** FRED S&P 500, 10-year Treasury yield, broad dollar index, and WTI spot proxies.

## Main findings

- The energy panel contains **1461 complete calendar days**. Day-ahead forecast timestamps precede every target date.
- NESO's cardinal-point peak proxy has **579 MW MAE**, **745 MW RMSE**, and **61 MW bias** over the frozen sample.
- Actual peak demand ranges from **21680 MW to 46147 MW**. The cold-weather relationship is visibly nonlinear.
- The largest absolute market-proxy correlation is **0.30** outside the diagonal, supporting cross-asset diversification but not independence.
- FRED series are public market/macro proxies, not executable total-return instruments. Treasury returns use a disclosed duration approximation. Capacity inputs remain explicit assumptions.

## Leakage and interpretation

The day-ahead NESO forecast is filtered to records issued before the target day. Open-Meteo uses the Previous Runs `temperature_2m_previous_day1` field, not retrospective reanalysis. NESO actual demand is treated as available only after the documented 21-day publication lag. EDA holdout labels are descriptive only and are not used to select a final model.

## Figures

![Market proxies](figures/real_eda/01-market-cumulative.png)

![Demand and forecast](figures/real_eda/03-demand-and-forecast.png)

![Demand and temperature](figures/real_eda/04-demand-temperature.png)

![Forecast errors](figures/real_eda/05-forecast-errors.png)

## Reproduction

Run `Rscript scripts/download_real_data.R`, then `Rscript scripts/run_real_eda.R`. Detailed tables are in `outputs/real_eda/`.
