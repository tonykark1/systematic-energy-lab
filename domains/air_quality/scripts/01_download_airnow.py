"""Download AirNow reporting-area daily snapshots (reportingarea.dat) and keep the
numeric fields of (a) next-day official forecasts (F, day index 1), (b) same-day
forecasts (F, day index 0) and (c) observed previous-day AQI (Y rows).

Source: https://files.airnowtech.org/airnow/YYYY/YYYYMMDD/reportingarea.dat
Each daily folder holds the last snapshot of that day's file (written ~04-05 UTC the
following day, i.e. late evening US time). Discussion text is dropped; only the
'Last Update' stamp inside the discussion is parsed (forecast issue time, where the
agency provides it).

Usage: python -I 01_download_airnow.py OUT_DIR START END
Writes one gzip CSV per day into OUT_DIR/days/ (checkpointing: existing days skipped).
"""
import csv, gzip, io, os, re, sys, time, datetime as dt
import urllib.request, urllib.error
from concurrent.futures import ThreadPoolExecutor

BASE = "https://files.airnowtech.org/airnow/{y}/{ymd}/reportingarea.dat"
LU = re.compile(r"Last Update:\s*([^<|]+)", re.I)
COLS = ["file_date", "valid_date", "valid_time", "tz", "day_index", "rec_type",
        "primary", "area", "state", "lat", "lon", "pollutant", "aqi", "category",
        "action_day", "issued_stamp", "agency"]


def fetch(url, tries=5):
    for k in range(tries):
        try:
            with urllib.request.urlopen(url, timeout=60) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code in (403, 404):
                return None
            time.sleep(2 ** k)
        except Exception:
            time.sleep(2 ** k)
    return None


def one_day(args):
    out_dir, day = args
    ymd = day.strftime("%Y%m%d")
    path = os.path.join(out_dir, "days", ymd + ".csv.gz")
    if os.path.exists(path):
        return ymd, "skip"
    raw = fetch(BASE.format(y=day.year, ymd=ymd))
    if raw is None:
        return ymd, "missing"
    txt = raw.decode("latin-1")
    buf = io.StringIO()
    w = csv.writer(buf)
    w.writerow(COLS)
    n = 0
    for line in txt.splitlines():
        p = line.split("|")
        if len(p) < 17:
            continue
        typ = p[5]
        if typ not in ("F", "Y"):
            continue
        if typ == "F" and p[4] not in ("0", "1"):
            continue
        m = LU.search(p[15]) if typ == "F" else None
        w.writerow([p[0], p[1], p[2], p[3], p[4], typ, p[6], p[7], p[8], p[9], p[10],
                    p[11], p[12], p[13], p[14], m.group(1).strip() if m else "", p[16]])
        n += 1
    tmp = path + ".tmp"
    with gzip.open(tmp, "wt", newline="") as f:
        f.write(buf.getvalue())
    os.replace(tmp, path)
    return ymd, n


def main():
    out_dir, start, end = sys.argv[1], sys.argv[2], sys.argv[3]
    os.makedirs(os.path.join(out_dir, "days"), exist_ok=True)
    d0 = dt.date.fromisoformat(start)
    d1 = dt.date.fromisoformat(end)
    days = [d0 + dt.timedelta(i) for i in range((d1 - d0).days + 1)]
    with open(os.path.join(out_dir, "download_log.csv"), "a") as log:
        with ThreadPoolExecutor(16) as ex:
            for ymd, st in ex.map(one_day, [(out_dir, d) for d in days]):
                log.write(f"{ymd},{st}\n")
                log.flush()


if __name__ == "__main__":
    main()
