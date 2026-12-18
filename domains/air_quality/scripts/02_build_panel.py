"""Consolidate the daily AirNow snapshots into an (area, pollutant, target date) panel.

Timing convention (decision day t, target day d = t + 1):
  * fc1        official next-day forecast AQI issued in file t for day d (as-issued)
  * fc0        official same-day forecast AQI in file t for day t
  * obs_lag2   observed daily AQI for d-2 = t-1 (Y row in file t; known on morning of t)
  * obs_lagk   observed daily AQI for d-k (k = 3..8)
  * fc1_prev_err  obs(d-2) - fc1 issued for d-2 (official error last known at t)
  * y          observed daily AQI for d (Y row in file d+1) -> target, NOT a feature
The observed AQI on day t itself is never used (not final at the official issue time).

Usage: python -I 02_build_panel.py DAYS_DIR OUT_DIR
Outputs:
  OUT_DIR/all_areas_long.parquet   every area/pollutant, (obs, fc1, fc0) per date (local scratch)
  OUT_DIR/panel_selection.csv      dev-period (2022-2024) selection statistics, all candidates
  OUT_DIR/airnow_panel.csv.gz      selected panel with features and target (committed snapshot)
"""
import glob, os, sys
import numpy as np
import pandas as pd

DEV_START, DEV_END = "2022-01-01", "2024-12-31"
POLS = ["PM2.5", "OZONE"]
N_OZONE, OZONE_MIN_KM = 25, 40.0   # ozone: top-25 by dev exceedances, >= 40 km apart
N_PM, PM_MIN_EXC = 40, 5             # PM2.5: up to 40 pairs with >= 5 dev exceedances


def km(lat1, lon1, lat2, lon2):
    r = np.pi / 180
    a = np.sin((lat2 - lat1) * r / 2) ** 2 + np.cos(lat1 * r) * np.cos(lat2 * r) * \
        np.sin((lon2 - lon1) * r / 2) ** 2
    return 6371 * 2 * np.arcsin(np.sqrt(a))


def pick(cands, n, min_km=0.0, min_exc=0):
    chosen = []
    for _, r in cands.iterrows():
        if r.dev_exceed < min_exc or len(chosen) >= n:
            continue
        if min_km > 0 and any(km(r.lat, r.lon, c.lat, c.lon) < min_km for c in chosen):
            continue
        chosen.append(r)
    return [c.name for c in chosen]


def load(days_dir):
    frames = []
    for f in sorted(glob.glob(os.path.join(days_dir, "*.csv.gz"))):
        d = pd.read_csv(f, dtype=str, keep_default_na=False)
        frames.append(d[d.pollutant.isin(POLS)])
    x = pd.concat(frames, ignore_index=True)
    x["file_date"] = pd.to_datetime(x.file_date, format="%m/%d/%y")
    x["valid_date"] = pd.to_datetime(x.valid_date, format="%m/%d/%y")
    x["aqi"] = pd.to_numeric(x.aqi, errors="coerce")
    x["area_id"] = x.area.str.strip() + "|" + x.state.str.strip()
    return x


def main():
    days_dir, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    x = load(days_dir)
    key = ["area_id", "pollutant", "valid_date"]
    # observed: Y rows whose valid date is the day before the file date (the normal case)
    y = x[(x.rec_type == "Y") & (x.valid_date == x.file_date - pd.Timedelta(days=1))]
    obs = y.groupby(key, as_index=False).agg(obs=("aqi", "max"))
    f1 = x[(x.rec_type == "F") & (x.day_index == "1") &
           (x.valid_date == x.file_date + pd.Timedelta(days=1))]
    fc1 = f1.groupby(key, as_index=False).agg(fc1=("aqi", "max"), fc1_cat=("category", "first"),
                                              fc1_action=("action_day", "first"),
                                              fc1_issued=("issued_stamp", "first"))
    f0 = x[(x.rec_type == "F") & (x.day_index == "0") & (x.valid_date == x.file_date)]
    fc0 = f0.groupby(key, as_index=False).agg(fc0=("aqi", "max"))
    meta = x.groupby("area_id", as_index=False).agg(lat=("lat", "first"), lon=("lon", "first"),
                                                    tz=("tz", "first"), agency=("agency", "first"))
    long = obs.merge(fc1, on=key, how="outer").merge(fc0, on=key, how="outer")
    long = long.rename(columns={"valid_date": "date"}).sort_values(["area_id", "pollutant", "date"])
    long.to_parquet(os.path.join(out, "all_areas_long.parquet"), index=False)

    # ---- dev-only panel selection (no 2025/2026 information is used) ----
    dev = long[(long.date >= DEV_START) & (long.date <= DEV_END)]
    sel = dev.assign(both=dev.obs.notna() & dev.fc1.notna(),
                     exc=(dev.obs > 100) & dev.fc1.notna()) \
             .groupby(["area_id", "pollutant"], as_index=False) \
             .agg(dev_days_both=("both", "sum"), dev_exceed=("exc", "sum"),
                  dev_fc_hit=("fc1", lambda s: 0))
    hits = dev[dev.obs.notna() & dev.fc1.notna()]
    hit = hits.assign(h=(hits.obs > 100) & (hits.fc1 > 100)).groupby(
        ["area_id", "pollutant"], as_index=False).h.sum()
    sel = sel.drop(columns="dev_fc_hit").merge(hit, on=["area_id", "pollutant"], how="left")
    sel["eligible"] = sel.dev_days_both >= 500
    sel = sel.merge(meta[["area_id", "lat", "lon"]], on="area_id", how="left")
    sel["lat"], sel["lon"] = pd.to_numeric(sel.lat), pd.to_numeric(sel.lon)
    sel = sel.sort_values(["eligible", "dev_exceed", "dev_days_both"], ascending=[False, False, False])
    el = sel[sel.eligible]
    idx = pick(el[el.pollutant == "OZONE"], N_OZONE, OZONE_MIN_KM) + \
        pick(el[el.pollutant == "PM2.5"], N_PM, 0.0, PM_MIN_EXC)
    sel["selected"] = sel.index.isin(idx)
    sel.to_csv(os.path.join(out, "panel_selection.csv"), index=False)
    chosen = sel[sel.selected][["area_id", "pollutant"]]

    # ---- features on a complete daily grid per selected pair ----
    rows = []
    for (a, p), g in long.merge(chosen, on=["area_id", "pollutant"]).groupby(["area_id", "pollutant"]):
        g = g.set_index("date").asfreq("D")
        g["area_id"], g["pollutant"] = a, p
        o = g.obs
        for k in range(2, 9):
            g[f"obs_lag{k}"] = o.shift(k)
        g["fc1_lag1"] = g.fc1.shift(1)       # official forecast for d-1 (issued t-1)
        g["fc1_prev_err"] = o.shift(2) - g.fc1.shift(2)
        g["fc0_t"] = g.fc0.shift(1)          # same-day forecast for t, issued on t
        g["obs_max7"] = o.shift(2).rolling(7, min_periods=4).max()
        g["obs_mean7"] = o.shift(2).rolling(7, min_periods=4).mean()
        g["y"] = o
        rows.append(g.reset_index())
    panel = pd.concat(rows, ignore_index=True)
    panel = panel.drop(columns=["fc0", "obs"]).merge(meta, on="area_id", how="left")
    panel = panel[(panel.date >= "2021-12-10") & (panel.date <= "2026-12-16")]
    panel["decision_date"] = panel.date - pd.Timedelta(days=1)
    panel.to_csv(os.path.join(out, "airnow_panel.csv.gz"), index=False, compression="gzip")
    print(sel[sel.selected].to_string())
    print(panel.shape)


if __name__ == "__main__":
    main()
