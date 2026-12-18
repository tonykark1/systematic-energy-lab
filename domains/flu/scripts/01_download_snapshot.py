#!/usr/bin/env python3
"""Download and freeze the flu snapshot (run from repo root).

Sources (all public):
  * cdcepi/FluSight-forecast-hub, pinned commit HUB_COMMIT (blobless sparse clone):
      - target-data/time-series.csv           -> every weekly NHSN vintage (as_of) since 2023-09-23
      - target-data/target-hospital-admissions.csv -> latest ("settled") NHSN series
      - model-output/FluSight-ensemble, FluSight-baseline -> quantile forecasts
  * Delphi Epidata fluview (api.delphi.cmu.edu): ILINet %wILI, first release (lag=1) and lag=2.
Outputs: domains/flu/data/processed/*.csv.gz + data_manifest.yml (SHA-256).
Raw hub files (~320 MB) are NOT committed; this script rebuilds the snapshot exactly
from the pinned commit. Delphi values are fixed issues (lag-specific), hence reproducible.
"""
import hashlib, json, os, subprocess, sys, time, urllib.request
import pandas as pd

HUB = "https://github.com/cdcepi/FluSight-forecast-hub.git"
HUB_COMMIT = os.environ.get("HUB_COMMIT", "46de8cae0a5014b568ac05fd09e571a25aaa5542")
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(ROOT, "data", "processed")
CACHE = os.environ.get("FLU_HUB_CACHE", os.path.join(ROOT, "data", "_hub_cache"))
MODELS = ["FluSight-ensemble", "FluSight-baseline"]


def sh(*cmd, cwd=None):
    subprocess.run(cmd, cwd=cwd, check=True)


def clone():
    if not os.path.isdir(os.path.join(CACHE, ".git")):
        sh("git", "clone", "--filter=blob:none", "--no-checkout", HUB, CACHE)
    sh("git", "sparse-checkout", "set", "target-data", *[f"model-output/{m}" for m in MODELS], cwd=CACHE)
    sh("git", "checkout", "--quiet", HUB_COMMIT, cwd=CACHE)


def forecasts():
    rows = []
    for m in MODELS:
        d = os.path.join(CACHE, "model-output", m)
        for f in sorted(os.listdir(d)):
            if not f.endswith(".csv"):
                continue
            x = pd.read_csv(os.path.join(d, f), dtype={"location": str, "output_type_id": str})
            x = x[(x.target == "wk inc flu hosp") & (x.output_type == "quantile") & (x.horizon >= 0)]
            x = x.assign(model=m, tau=x.output_type_id.astype(float))
            rows.append(x[["model", "reference_date", "horizon", "location", "target_end_date", "tau", "value"]])
    out = pd.concat(rows, ignore_index=True)
    out["horizon"] = out.horizon.astype(int)
    return out.sort_values(["model", "reference_date", "location", "horizon", "tau"])


def vintages():
    ts = pd.read_csv(os.path.join(CACHE, "target-data", "time-series.csv"), dtype={"location": str})
    ts = ts[(ts.target == "wk inc flu hosp") & (ts.target_end_date >= "2023-06-01")]
    return ts[["as_of", "target_end_date", "location", "observation"]].sort_values(
        ["as_of", "location", "target_end_date"])


def latest():
    t = pd.read_csv(os.path.join(CACHE, "target-data", "target-hospital-admissions.csv"), dtype={"location": str})
    t = t[t.date >= "2023-06-01"]
    return t[["date", "location", "location_name", "value"]].rename(columns={"date": "target_end_date"}).sort_values(
        ["location", "target_end_date"])


STATES = ("al ak az ar ca co ct de dc fl ga hi id il in ia ks ky la me md ma mi mn ms mo mt ne nv nh nj nm ny "
          "nc nd oh ok or pa ri sc sd tn tx ut vt va wa wv wi wy pr").split()


def ili():
    regions = ["nat"] + STATES
    rows = []
    for lag in (1, 2):
        for i in range(0, len(regions), 12):
            q = ",".join(regions[i:i + 12])
            url = (f"https://api.delphi.cmu.edu/epidata/fluview/?regions={q}"
                   f"&epiweeks=202330-202652&lag={lag}")
            for attempt in range(4):
                try:
                    with urllib.request.urlopen(url, timeout=120) as r:
                        js = json.load(r)
                    break
                except Exception as e:  # noqa: BLE001
                    time.sleep(2 ** attempt)
            else:
                raise RuntimeError(url)
            if js.get("result") != 1:
                print("warning", q, lag, js.get("message"))
                continue
            for e in js["epidata"]:
                rows.append({"region": e["region"], "epiweek": e["epiweek"], "issue": e["issue"], "lag": e["lag"],
                             "release_date": e["release_date"], "wili": e["wili"], "ili": e["ili"]})
    return pd.DataFrame(rows).sort_values(["lag", "region", "epiweek"])


def main():
    os.makedirs(OUT, exist_ok=True)
    clone()
    files = {"forecasts.csv.gz": forecasts(), "vintages.csv.gz": vintages(),
             "target_latest.csv.gz": latest(), "ilinet_lagged.csv.gz": ili()}
    lines = ["# Frozen flu snapshot. Rebuild: python3 domains/flu/scripts/01_download_snapshot.py",
             f"hub_repository: {HUB}", f"hub_commit: {HUB_COMMIT}",
             "delphi_endpoint: https://api.delphi.cmu.edu/epidata/fluview/ (lag=1,2; epiweeks 202330-202652)",
             f"built_utc: {pd.Timestamp.now('UTC').strftime('%Y-%m-%dT%H:%MZ')}", "files:"]
    for name, df in files.items():
        p = os.path.join(OUT, name)
        # mtime=0 -> byte-identical gzip for identical content
        import gzip, io
        buf = io.StringIO(); df.to_csv(buf, index=False)
        with open(p, "wb") as fh, gzip.GzipFile(fileobj=fh, mode="wb", mtime=0) as gz:
            gz.write(buf.getvalue().encode())
        h = hashlib.sha256(open(p, "rb").read()).hexdigest()
        lines += [f"  - path: domains/flu/data/processed/{name}", f"    rows: {len(df)}", f"    sha256: {h}"]
        print(name, len(df), h[:12])
    open(os.path.join(ROOT, "data", "data_manifest.yml"), "w").write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
