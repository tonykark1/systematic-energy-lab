#!/usr/bin/env python3
"""Download USGS discharge (parameter 00060, cfs) for the selected gauges.

1. Daily values (dv service), water years 1994-2023 (1993-10-01 .. 2023-09-30): used ONLY to
   set station flood-type thresholds (Q99 / Q95 of daily-mean flow) strictly before the
   forecast sample starts -> no look-ahead in the event definition.
2. Instantaneous values (USGS Water Data OGC API, collection 'continuous'), 2023-09-25 .. end: aggregated to hourly means on
   nearest-hour bins (UTC), converted to m3/s. Used for targets and for the observed-flow
   features known at issue time.

Note on vintage: the services return the CURRENT vintage (approved where approved, else
provisional). The real-time provisional value a forecaster saw may have differed slightly;
this is documented as a limitation.

Usage: python3 -I 03_download_usgs.py <domain_root> <iv_end YYYY-MM-DD>
"""
import sys, os, io, time
import pandas as pd, requests

root, iv_end = sys.argv[1], sys.argv[2]
CFS2CMS = 0.0283168466
sites = pd.read_csv(os.path.join(root, "data/raw/sites.csv"), dtype={"site_no": str})
raw = os.path.join(root, "data/raw/usgs"); os.makedirs(raw, exist_ok=True)


def rdb(url, params):
    for a in range(5):
        try:
            r = requests.get(url, params=params, timeout=180)
            if r.status_code == 404:
                return pd.DataFrame()
            r.raise_for_status()
            lines = [l for l in r.text.splitlines() if not l.startswith("#")]
            if len(lines) < 3:
                return pd.DataFrame()
            return pd.read_csv(io.StringIO("\n".join([lines[0]] + lines[2:])), sep="\t", dtype=str)
        except Exception as e:
            time.sleep(3 * (a + 1)); err = e
    raise RuntimeError(f"USGS request failed: {err}")


def flow_col(df):
    c = [c for c in df.columns if c.endswith("_00060") or c.endswith("_00060_00003")]
    return c[0] if c else None


dv_path = os.path.join(raw, "dv_1994_2023.csv.gz")


def dv_site(s):
    df = rdb("https://waterservices.usgs.gov/nwis/dv/",
             {"format": "rdb", "sites": s, "parameterCd": "00060", "statCd": "00003",
              "startDT": "1993-10-01", "endDT": "2023-09-30", "siteStatus": "all"})
    c = flow_col(df)
    if c is None:
        return None
    d = pd.DataFrame({"site_no": s, "date": df["datetime"],
                      "q_cms": pd.to_numeric(df[c], errors="coerce") * CFS2CMS}).dropna()
    print("dv", s, len(d), flush=True)
    return d


if not os.path.exists(dv_path):
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(4) as ex:
        out = [d for d in ex.map(dv_site, list(sites.site_no)) if d is not None]
    pd.concat(out).to_csv(dv_path + ".tmp.gz", index=False)
    os.replace(dv_path + ".tmp.gz", dv_path)          # atomic: never leave a truncated snapshot

iv_path = os.path.join(raw, f"iv_hourly_20230925_{iv_end.replace('-', '')}.csv.gz")
def iv_site(s):
    # Historical IV (> 120 days old) on waterservices.usgs.gov now redirects to
    # nwis.waterservices.usgs.gov (blocked here), so IV comes from the official USGS Water Data
    # OGC API "continuous" collection, which serves the same instantaneous series.
    url = "https://api.waterdata.usgs.gov/ogcapi/v0/collections/continuous/items"

    def fetch(a, b):
        params = {"monitoring_location_id": f"USGS-{s}", "parameter_code": "00060",
                  "time": f"{a:%Y-%m-%dT%H:%M:%SZ}/{b:%Y-%m-%dT%H:%M:%SZ}", "f": "csv", "limit": 50000,
                  "skipGeometry": "true", "properties": "time,value,approval_status"}
        r = None
        for att in range(6):
            try:
                r = requests.get(url, params=params, timeout=300)
                if r.status_code == 429:
                    time.sleep(30 * (att + 1)); r = None; continue
                if r.status_code == 404:
                    return []
                r.raise_for_status(); break
            except Exception:
                time.sleep(10 * (att + 1)); r = None
        if r is None:
            raise RuntimeError(f"IV request failed {s} {a} {b}")
        if not r.text.strip():
            return []
        df = pd.read_csv(io.StringIO(r.text))
        if len(df) >= 50000:  # page limit: split the window instead of paginating
            mid = a + (b - a) / 2
            return fetch(a, mid) + fetch(mid, b)
        if not len(df):
            return []
        t = pd.to_datetime(df["time"], utc=True, errors="coerce", format="mixed")
        q = pd.to_numeric(df["value"], errors="coerce") * CFS2CMS
        return [pd.DataFrame({"t": t, "q": q, "approved": (df["approval_status"] == "Approved").astype(int)}).dropna()]

    edges = pd.to_datetime(["2023-09-25", "2024-06-01", "2025-02-01", "2025-10-01", "2026-06-01", iv_end], utc=True)
    parts = []
    for a, b in zip(edges[:-1], edges[1:]):
        parts += fetch(a, b)
    if not parts:
        print("iv none", s, flush=True); return None
    d = pd.concat(parts).drop_duplicates("t")
    d["hour"] = d["t"].dt.round("h")
    h = d.groupby("hour").agg(q_cms=("q", "mean"), n_obs=("q", "size"), approved=("approved", "mean")).reset_index()
    h = h.rename(columns={"hour": "time_utc"})
    h.insert(0, "site_no", s)
    print("iv", s, len(h), flush=True)
    return h


if not os.path.exists(iv_path):
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(4) as ex:
        out = [h for h in ex.map(iv_site, list(sites.site_no)) if h is not None]
    pd.concat(out).to_csv(iv_path + ".tmp.gz", index=False, date_format="%Y-%m-%dT%H:%MZ")
    os.replace(iv_path + ".tmp.gz", iv_path)
print("done")
