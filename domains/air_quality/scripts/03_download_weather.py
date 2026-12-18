"""Archived as-issued temperature forecasts for each panel area (Open-Meteo previous-runs API).

Variable: temperature_2m_previous_day2 = hourly 2 m temperature from the model run issued
about 48 h before each valid hour (best_match). For target day d the hours of d come from
runs initialised during d-2 = t-1, i.e. available before the decision on day t.
Only temperature is populated for 2022-2023 in this API (checked: humidity, wind,
radiation, precipitation return null before 2024), so it is the only weather driver.
Daily features: max and mean of the local-day hours.

Usage: python -I 03_download_weather.py PANEL_CSV_GZ OUT_DIR
"""
import json, os, sys, time, urllib.request, urllib.error
import pandas as pd

URL = ("https://previous-runs-api.open-meteo.com/v1/forecast?latitude={lat}&longitude={lon}"
       "&hourly=temperature_2m_previous_day2&start_date=2021-12-01&end_date=2026-12-17"
       "&timezone={tz}")
TZ = {"PST": "America/Los_Angeles", "PDT": "America/Los_Angeles", "MST": "America/Phoenix",
      "MDT": "America/Denver", "CST": "America/Chicago", "CDT": "America/Chicago",
      "EST": "America/New_York", "EDT": "America/New_York"}


def main():
    panel, out = sys.argv[1], sys.argv[2]
    os.makedirs(os.path.join(out, "weather_raw"), exist_ok=True)
    p = pd.read_csv(panel, usecols=["area_id", "lat", "lon", "tz"]).drop_duplicates("area_id")
    rows = []
    for _, r in p.iterrows():
        tz = TZ.get(str(r.tz), "auto")
        if r.area_id.endswith("|AZ"):
            tz = "America/Phoenix"
        fn = os.path.join(out, "weather_raw", r.area_id.replace("|", "_").replace(" ", "_") + ".json")
        if not os.path.exists(fn):
            for k in range(40):
                try:
                    with urllib.request.urlopen(URL.format(lat=r.lat, lon=r.lon, tz=tz), timeout=120) as f:
                        body = f.read()
                    js = json.loads(body)
                    if js.get("error"):
                        raise RuntimeError(js.get("reason"))
                    open(fn, "wb").write(body)
                    break
                except Exception as e:  # rate limit / transient
                    print("retry", r.area_id, e, flush=True)
                    time.sleep(60)
            time.sleep(12)
        if not os.path.exists(fn):
            continue
        h = json.load(open(fn))["hourly"]
        d = pd.DataFrame({"time": pd.to_datetime(h["time"]), "t2m": h["temperature_2m_previous_day2"]})
        d["date"] = d.time.dt.normalize()
        g = d.groupby("date").t2m.agg(tmax_fc="max", tmean_fc="mean", n="count").reset_index()
        g.loc[g.n < 20, ["tmax_fc", "tmean_fc"]] = None
        g["area_id"] = r.area_id
        rows.append(g.drop(columns="n"))
    w = pd.concat(rows, ignore_index=True)
    w.to_csv(os.path.join(out, "weather_tmax_fc.csv.gz"), index=False, compression="gzip")
    print(w.groupby("area_id").tmax_fc.count().describe())


if __name__ == "__main__":
    main()
