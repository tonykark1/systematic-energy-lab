# Data card - river_flood

## Snapshot

`river_flood-2026-12-18` : 42 USGS gauges (17 of 18 CONUS HUC2 regions, drainage 2,000-40,000 km2),
NOAA National Water Model medium-range forecasts issued daily at 00Z from 2023-10-01 to 2026-12-10,
lead days 1-7, matched to observed discharge at the forecast valid hour. 331,270 forecast-observation
pairs (gauge x issue day x lead). Every file in `data/raw` and `data/processed` is listed with its
SHA-256 in `data/manifest.yml` and verified by `tests/test_river_flood.R`.

| File | Content | Source |
|---|---|---|
| `raw/nwm_gages.csv` | NWM v3.0 reach (feature_id) <-> USGS gauge crosswalk, 8,660 reaches | NWM v3.0 retrospective Zarr, `noaa-nwm-retrospective-3-0-pds` (AWS Open Data), variables `gage_id`, `feature_id`, `latitude`, `longitude` |
| `raw/usgs_site_meta_nwm_gages.csv.gz` | USGS site metadata (drainage area, HUC, coordinates) | waterservices.usgs.gov site service |
| `raw/sites_candidates.csv` | 90 seeded candidates (5 per HUC2) | `scripts/01_select_sites.py` |
| `raw/nwm_mr_mem1_t00z_lead1-7.csv.gz` | as-issued NWM streamflow (m3/s) for the 90 candidate reaches, f024..f168, 1,167 issue days, NWM version per file | `storage.googleapis.com/national-water-model` (NOAA operational archive), `scripts/02_download_nwm.py` |
| `raw/usgs/dv_1994_2023.csv.gz` | daily mean discharge WY1994-WY2023 (threshold and flashiness estimation only) | waterservices.usgs.gov dv service |
| `raw/usgs/iv_hourly_20230925_20261218.csv.gz` | hourly means of instantaneous discharge (m3/s) + share of "Approved" values | USGS Water Data OGC API, collection `continuous` (api.waterdata.usgs.gov) |
| `processed/site_screening.csv`, `processed/sites_final.csv` | screening flags, final panel, Q95/Q99 thresholds, flashiness | `scripts/04_build_panel.R` |
| `processed/panel.csv.gz` | the modelling panel with point-in-time stamps | `scripts/04_build_panel.R` |

Per-day NWM extraction checkpoints (`data/raw/nwm/`, 55 MB) are git-ignored; the consolidated
file is bit-identical in content and re-creatable with `02_download_nwm.py`.

## Timing contract (UTC)

| Event | Time | Used as |
|---|---|---|
| NWM 00Z cycle reference time | d 00:00 | issue time |
| USGS observation at d 00:00 published | d 02:00 (assumed 2 h latency) | features o0, o1, realised NWM errors |
| NWM medium-range files on the public archive | d 06:15-06:25 (GCS `timeCreated`) | NWM features |
| **Decision** (deploy barriers / crews or not) | **d 07:00** | `decision_at` |
| Target valid time | d+L 00:00 | NWM valid time |
| Target observed | d+L 02:00 | outcome feedback for refits/ACI |

`assert_point_in_time()` (shared package) checks every feature stamp against `decision_at` for all
334,306 rows; a training row enters a refit only if its target was observed before the refit date.

## Periods

| Period | Issues | NWM | Use |
|---|---|---|---|
| Development | 2023-10-01 .. 2025-09-30 | v3.0 | WY2024 initial training, WY2025 monthly walk-forward folds, model selection |
| Holdout (one shot) | 2025-10-01 .. 2026-08-17 | v3.0 | frozen protocol evaluated once (`outputs/holdout_guard.txt`) |
| Fresh / out-of-version | 2026-08-18 .. 2026-12-10 | v3.1 | live-like check after the NWM upgrade |

## Event definitions

Q95 / Q99 = 95th / 99th percentile of daily-mean discharge, WY1994-WY2023 (30 years before the
sample, >= 90% complete). Event = observed discharge at the valid hour above the threshold. These are
high-flow events, not NWS flood categories (which are defined in stage; see EXPERIMENT_LOG #7).

## Screening (outcome-blind)

90 candidates -> 51 pass (>= 90% daily record WY1994-2023: 64; >= 85% of 00Z observations in the
dev period: 73; NWM reach present in the operational files: 89; <= 1% zero/negative flows, i.e. not
tidal/intermittent: 77) -> first 3 passing per HUC2 in seeded order = 42 gauges. HUC2 region 12
(Texas-Gulf) has no passing candidate.

## Known data issues

- **Vintage**: USGS values are today's vintage (approved or revised provisional), not the real-time
  provisional values available at decision time. `y_approved` records the approved share; results
  are split by it in the robustness section.
- One candidate reach (feature_id 165886321) is absent from the operational NWM v3 files; screened out.
- NWM v3.1 replaced v3.0 for the 2026-08-18 cycle (that issue day mixes versions across leads).
- Instantaneous 00Z snapshots miss intra-day peaks; event frequencies are for 00Z values.

## Licences

NOAA NWM output and USGS data are U.S. Government public-domain works. Attribution is given in the report.
