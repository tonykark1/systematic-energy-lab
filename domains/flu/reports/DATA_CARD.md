# Data card: flu track

| Item | Value |
|---|---|
| Target | Weekly new hospital admissions with laboratory-confirmed influenza (NHSN `totalconfflunewadm`), 50 states + DC + PR + US |
| Forecasts | FluSight-ensemble and FluSight-baseline, `wk inc flu hosp`, 23 quantiles, horizons 0-3, 96 rounds 2023-10-14 to 2026-12-19 |
| Vintages | 107 weekly NHSN vintages from hub `target-data/time-series.csv` (as_of 2023-09-23 to 2026-12-09) |
| Settled truth | Hub `target-hospital-admissions.csv` at commit `46de8ca` (latest data week 2026-12-12) |
| Exogenous | ILINet %wILI from Delphi Epidata fluview, lag-1 and lag-2 issues (fixed releases), national + 51 jurisdictions; missing for 1.9% of round-locations, set to 0 |
| Snapshot | `data/processed/*.csv.gz`, 8 MB, SHA-256 in `data/data_manifest.yml`; rebuilt exactly by `scripts/01_download_snapshot.py` (pinned hub commit) |
| Licence | Hub data are public CDC/NHSN data; Delphi Epidata terms apply to ILINet |

## Timing (see report Figure 0)
- Round r (Saturday reference date) is submitted Wednesday r − 3.
- The vintage usable at the round holds NHSN data up to week r − 7. This was verified for all 96 rounds.
- The first report of week T arrives in the Wednesday vintage T + 4, so it is usable from round T + 7.
- Settled label: the vintage 5 weeks after first report (rule: state P90 |log revision| < 0.05).

## Known data issues
- First reports understate the final count. The median national upward revision is 4.9% at
  first report and 1.2% after 5 weeks. State P90 |log revision| is 0.25 at first report.
- NHSN influenza reporting was voluntary from May to October 2024. There are no forecast
  rounds in that gap.
- 2023-24 vintages carry Saturday labels. Availability is assumed to be the following
  Wednesday (conservative).
- Fresh-season (2026-27) outcomes are mostly unsettled and will be revised upward.
