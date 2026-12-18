# Data card: heat-mortality domain

| Item | Detail |
|---|---|
| Deaths | Eurostat `demo_r_mwk2_ts`, weekly deaths, both sexes, all ages, NUTS 2 regions of EL, IT, ES, PT, CY, ISO weeks 2010-W01 to 2026-W44. Dataset updated 2026-12-16. Values flagged `p` (provisional) kept with a flag. Licence: Eurostat reuse policy (attribution). |
| Portugal composite | `PTXC` = PT16+PT17+PT18 (NUTS 2021, to 2023) = PT19+PT1A+PT1B+PT1C+PT1D (NUTS 2024, from 2024). |
| Excluded regions | ITC2, ES63, ES64 (< 30 deaths/week), `*XX` (unknown region). |
| Population | Eurostat `demo_r_d2jan` (descriptive only, not used in models). |
| Realised temperature | NOAA NCEI GSOD daily mean/max, one station per region (nearest < 700 m elevation to the region's largest city; `data/stations.csv`). GSOD ends 2025-08-24. After that: Open-Meteo forecast day-0 temperature mapped to the station by per-region linear regression (source column `day0_mapped`). |
| As-issued forecasts | Open-Meteo previous-runs API, `best_match`, hourly 2 m temperature from runs 1-7 days earlier, aggregated to local-day mean/max; 56 locations, 10 May - 20 Sep of 2022-2026. Licence CC BY 4.0. |
| Release lag | 73 days (EL, IT, PT, CY) and 45 days (ES) after week end, measured on the 2026-12-16 release, applied to all years (no vintages exist). |
| Not obtained | Open-Meteo ERA5 archive (HTTP 429, shared-IP daily quota exhausted on 2026-12-18); `dlnm` package (CRAN/GitHub blocked; cross-basis re-implemented). |
| Snapshot | `data/processed/*.csv` with SHA-256 in `data/processed/MANIFEST.sha256` and `manifest.yml`. Raw downloads (~60 MB) are not committed; `scripts/01_download.R` re-creates them. Forecast JSONs were fetched with the URLs of `01_download.R` using 4 parallel curl workers. |
| Known issues | Station exposure is not population-weighted; Caceres (85 km) used for Badajoz, Pontecagnano (75 km) for Potenza; Naples uses a naval air station. Revisions of provisional deaths unmeasured. |
