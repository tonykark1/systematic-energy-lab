#!/usr/bin/env python3
"""Extract as-issued NOAA National Water Model (v3.0) medium-range (deterministic member 1)
streamflow at the selected gauge reaches from the public Google Cloud archive.

Source: https://storage.googleapis.com/national-water-model/nwm.YYYYMMDD/medium_range_mem1/
        nwm.t00z.medium_range.channel_rt_1.fHHH.conus.nc   (operational output, as issued)

Only the 00Z cycle and lead hours 24, 48, ..., 168 are read (7 files per issue day).
Days are processed in parallel worker processes (h5py holds a global lock, so threads
would serialise). HDF5 is read lazily over HTTP range requests (fsspec), so only the metadata, the
feature_id chunk (to verify reach order) and the streamflow chunk are transferred
(~2.5 MB per file instead of ~14 MB).

Output: one CSV per issue day in data/raw/nwm/ (checkpointing: existing days are skipped).
Columns: issue_time, lead_h, valid_time, feature_id, nwm_cms, nwm_version, file_created
Usage: python3 -I 02_download_nwm.py <domain_root> <start YYYY-MM-DD> <end YYYY-MM-DD> [workers]
"""
import sys, os, datetime as dt, time
from concurrent.futures import ProcessPoolExecutor
import numpy as np, pandas as pd, fsspec, h5py

root, start, end = sys.argv[1], sys.argv[2], sys.argv[3]
workers = int(sys.argv[4]) if len(sys.argv) > 4 else 24
sites = pd.read_csv(os.path.join(root, "data/raw/sites.csv"), dtype={"site_no": str})
fids = sites["feature_id"].astype(np.int64).values
outdir = os.path.join(root, "data/raw/nwm"); os.makedirs(outdir, exist_ok=True)
BASE = "https://storage.googleapis.com/national-water-model"
LEADS = [24 * d for d in range(1, 8)]
_index = {}
_fs = {}


def get_fs():
    # one HTTP filesystem per worker process (fsspec instances are not fork-safe)
    pid = os.getpid()
    if pid not in _fs:
        _fs[pid] = fsspec.filesystem("http", skip_instance_cache=True)
    return _fs[pid]


def read_one(day, lead):
    url = f"{BASE}/nwm.{day:%Y%m%d}/medium_range_mem1/nwm.t00z.medium_range.channel_rt_1.f{lead:03d}.conus.nc"
    for attempt in range(4):
        try:
            with get_fs().open(url, "rb", block_size=512 * 1024, cache_type="bytes") as fo:
                f = h5py.File(fo, "r")
                fid_all = f["feature_id"][:]
                key = (len(fid_all), int(fid_all[0]), int(fid_all[-1]))
                if key not in _index:
                    pos = pd.Series(np.arange(len(fid_all)), index=fid_all)
                    _index[key] = pos.reindex(fids).values
                idx = _index[key]
                ok = ~np.isnan(idx)
                sf = f["streamflow"]; raw = sf[:]
                vals = np.full(len(fids), np.nan)
                ii = idx[ok].astype(np.int64)
                v = raw[ii].astype(float)
                v[v == -999900] = np.nan
                vals[ok] = v * float(sf.attrs["scale_factor"][0])
                ver = f.attrs.get("NWM_version_number", b"")
                ver = ver.decode() if isinstance(ver, bytes) else str(ver)
                valid = f.attrs.get("model_output_valid_time", b"")
                valid = valid.decode() if isinstance(valid, bytes) else str(valid)
            return pd.DataFrame({"issue_time": f"{day:%Y-%m-%d}T00:00Z", "lead_h": lead,
                                 "valid_time": valid.replace("_", "T") + "Z", "feature_id": fids,
                                 "nwm_cms": vals, "nwm_version": ver})
        except FileNotFoundError:
            return "absent"
        except Exception as e:  # network hiccup: back off and retry
            time.sleep(2 ** attempt)
            last = e
    print(f"FAILED {url}: {last}", flush=True)
    return None


def do_day(day):
    out = os.path.join(outdir, f"{day:%Y%m%d}.csv")
    if os.path.exists(out):
        return "skip"
    parts = [read_one(day, L) for L in LEADS]
    absent = sum(isinstance(p, str) for p in parts)
    parts = [None if isinstance(p, str) else p for p in parts]
    if any(p is None for p in parts) and absent < len(LEADS) and not all(p is None for p in parts):
        if absent == 0:
            return "partial (not written; rerun to retry)"
    parts = [p for p in parts if p is not None]
    if not parts:
        if absent == len(LEADS):
            open(out + ".missing", "w").close()
            return "missing (absent from archive)"
        return "failed (not written; rerun to retry)"
    pd.concat(parts).to_csv(out, index=False)
    return f"ok {len(parts)}"


if __name__ == "__main__":
    import multiprocessing as mp
    days = pd.date_range(start, end, freq="D")
    t0 = time.time()
    with ProcessPoolExecutor(workers, mp_context=mp.get_context("spawn")) as ex:
        for i, (d, r) in enumerate(zip(days, ex.map(do_day, days))):
            if i % 50 == 0 or not r.startswith(("ok 7", "skip")):
                print(f"{d:%Y-%m-%d} {r} elapsed={time.time()-t0:.0f}s", flush=True)
    print("done", flush=True)
