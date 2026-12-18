#!/usr/bin/env python3
"""Select the gauge panel deterministically (no outcome information used).

Inputs : data/raw/nwm_gages.csv (NWM v3.0 reach <-> USGS gage_id, from the NWM v3.0
         retrospective zarr on AWS: s3://noaa-nwm-retrospective-3-0-pds/CONUS/zarr/chrtout.zarr,
         variables gage_id/feature_id/latitude/longitude),
         data/raw/usgs_site_meta_nwm_gages.csv.gz (USGS site service, siteOutput=expanded).
Rule   : stream sites (site_tp_cd ST), CONUS, drainage area 2,000-40,000 km2 (large enough that a
         once-daily 00 UTC snapshot is representative of the day; small enough to avoid the most
         heavily regulated main stems), one reach per gauge; stratified by HUC2 region: up to
         CANDIDATES_PER_HUC2 candidates per region drawn with a fixed seed. Candidates are later
         screened for a complete 1994-2023 daily record and live IV data (03_download_usgs.py
         + 04_build_panel.R); the final panel keeps the first N_FINAL passing candidates in the
         same seeded order.
Output : data/raw/sites_candidates.csv
"""
import sys, os
import numpy as np, pandas as pd
root = sys.argv[1]
CANDIDATES_PER_HUC2 = 5
g = pd.read_csv(os.path.join(root, "data/raw/nwm_gages.csv"), dtype={"gage_id": str})
g = g[g.gage_id.str.len() == 8].drop_duplicates("gage_id", keep=False)
m = pd.read_csv(os.path.join(root, "data/raw/usgs_site_meta_nwm_gages.csv.gz"), dtype=str)
m = m[(m.site_tp_cd == "ST") & m.huc_cd.notna()]
m["da_km2"] = pd.to_numeric(m.drain_area_va, errors="coerce") * 2.58999
m["huc2"] = m.huc_cd.str[:2]
m = m[m.huc2.astype(int).between(1, 18) & m.da_km2.between(2000, 40000)]
d = m.merge(g, left_on="site_no", right_on="gage_id")
rng = np.random.default_rng(20231001)
d = d.iloc[rng.permutation(len(d))]
d["rank_in_huc2"] = d.groupby("huc2").cumcount()
c = d[d.rank_in_huc2 < CANDIDATES_PER_HUC2].sort_values(["rank_in_huc2", "huc2"])
c = c[["site_no", "station_nm", "feature_id", "huc2", "huc_cd", "da_km2", "dec_lat_va", "dec_long_va", "state_cd", "tz_cd", "rank_in_huc2"]]
c.to_csv(os.path.join(root, "data/raw/sites_candidates.csv"), index=False)
print(len(d), "eligible;", len(c), "candidates"); print(c.huc2.value_counts().sort_index().to_dict())
