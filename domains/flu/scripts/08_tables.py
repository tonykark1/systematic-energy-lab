#!/usr/bin/env python3
"""Markdown tables + key numbers (JSON) for the Quarto report (run from repo root after 06)."""
import json, os
import pandas as pd

O = "domains/flu/outputs"; T = "domains/flu/reports/_tables"; os.makedirs(T, exist_ok=True)
LAB = {"ENS": "FluSight ensemble", "BASE": "FluSight baseline", "CQR_all": "CQR, split conformal (primary)",
       "ACQR_g01_corrected": "Adaptive CQR, corrected feedback", "QLC_all": "Quantile-linear correction",
       "QRAX_obs_ili": "QRA + NHSN growth + ILINet", "ACIRES_h0_corrected": "Residual ACI (h=0 only)"}
SHORT = {"ENS": "Ensemble", "BASE": "Baseline", "CQR_all": "CQR", "ACQR_g01_corrected": "Adaptive CQR",
         "QLC_all": "QLC", "QRAX_obs_ili": "QRA+X", "ACIRES_h0_corrected": "Residual ACI"}
CANDS = ["CQR_all", "ACQR_g01_corrected", "QLC_all", "QRAX_obs_ili"]


def md(df):
    cols = list(df.columns)
    num = [all(str(x).replace(".", "").replace("-", "").replace("<", "").strip().isdigit() or str(x) in ("n/a", "-")
               for x in df[c]) for c in cols]
    out = ["| " + " | ".join(cols) + " |", "|" + "|".join(":---" if not n else "---:" for n in num) + "|"]
    for _, r in df.iterrows():
        out.append("| " + " | ".join(str(r[c]) for c in cols) + " |")
    return "\n".join(out) + "\n"


def p(x):
    return "n/a" if pd.isna(x) else ("<0.001" if x < 0.001 else f"{x:.3f}")


hs = pd.read_csv(f"{O}/holdout_summary.csv")
dm = pd.read_csv(f"{O}/holdout_dm_tests.csv")
dme = dm[(dm.reference == "ENS") & (dm.loss == "wis") & dm.variant.isin(CANDS)]
dmb = dm[(dm.reference == "BASE") & (dm.loss == "wis")]

# headline: holdout per candidate
rows = []
for v in ["ENS"] + CANDS + ["BASE"]:
    s = hs[hs.variant == v].iloc[0]
    d = dme[dme.variant == v]
    rows.append({"Forecast": LAB[v], "Mean WIS": f"{s.wis:.1f}", "Rel. WIS vs ensemble": f"{s.rel_wis_vs_ens:.3f}",
                 "Rel. WIS vs baseline": f"{s.rel_wis_vs_base:.3f}",
                 "DM p vs ens. (h0/h1/h2/h3)": "/".join(p(x) for x in d.sort_values("horizon").p_two_sided) if len(d) else "-",
                 "min Holm p": p(d.p_holm.min()) if len(d) else "-",
                 "50% cov.": f"{s.cov50:.2f}", "90% cov.": f"{s.cov90:.2f}", "95% cov.": f"{s.cov95:.2f}"})
open(f"{T}/headline_holdout.md", "w").write(md(pd.DataFrame(rows)))

# ensemble vs baseline (holdout)
eb = dmb[dmb.variant == "ENS"].sort_values("horizon")
open(f"{T}/ens_vs_base.md", "w").write(md(pd.DataFrame({
    "Horizon": eb.horizon, "Rel. WIS (ens/base)": eb.rel.map("{:.3f}".format),
    "DM p (two-sided)": eb.p_two_sided.map(p), "Holm p (20 tests)": eb.p_holm.map(p), "Weeks": eb.weeks})))

# per-horizon holdout table for all candidates
ph = dme.sort_values(["variant", "horizon"])
open(f"{T}/dm_holdout.md", "w").write(md(pd.DataFrame({
    "Candidate": ph.variant.map(SHORT), "h": ph.horizon, "Rel. WIS": ph.rel.map("{:.3f}".format),
    "Mean diff (adm.)": ph.mean_diff.map("{:.2f}".format), "Clustered SE": ph.se.map("{:.2f}".format),
    "p": ph.p_two_sided.map(p), "Holm p": ph.p_holm.map(p), "BH p": ph.p_bh.map(p)})))

# development summary
dv = pd.read_csv(f"{O}/dev_summary.csv")
dv = dv[~dv.variant.str.contains("FINALLABELS")]
open(f"{T}/dev_summary.md", "w").write(md(pd.DataFrame({
    "Variant": dv.variant, "Mean WIS": dv.wis.map("{:.1f}".format), "Rel. vs ens.": dv.rel_wis_vs_ens.map("{:.3f}".format),
    "Rel. log-WIS vs ens.": dv.rel_logwis_vs_ens.map("{:.3f}".format),
    "50% cov.": dv.cov50.map("{:.2f}".format), "90% cov.": dv.cov90.map("{:.2f}".format)})))

# MCS
mc = pd.read_csv(f"{O}/holdout_mcs.csv")
open(f"{T}/mcs.md", "w").write(md(pd.DataFrame({"Model": mc.model.map(LAB), "Mean weekly WIS": mc.mean_loss.map("{:.1f}".format),
    "MCS p": mc.mcs_p_value.map("{:.3f}".format), "In 90% MCS": mc.in_mcs.map({True: "yes", False: "no"})})))

# decision
de = pd.read_csv(f"{O}/decision_newsvendor.csv")
d = de[(de.horizon.isin([1, 2])) & de.variant.isin(["CQR_all", "ACQR_g01_corrected", "QLC_all", "BASE"])]
d = d[d.c_over_p.isin([0.5, 0.25, 0.1, 0.05, 0.02])]
d = d.assign(cell=d.rel_cost_vs_ens.map("{:.3f}".format) + " (p=" + d.p_two_sided.map(p) + ")")
tab = d.pivot_table(index=["sample", "variant", "horizon"], columns="c_over_p", values="cell", aggfunc="first").reset_index()
tab["variant"] = tab.variant.map(SHORT)
tab.columns = ["Sample", "Forecast", "h"] + [f"c/p=1/{round(1/c)}" for c in tab.columns[3:]]
order = {"development": 0, "holdout": 1, "fresh": 2}
tab = tab.sort_values(["Sample", "Forecast", "h"], key=lambda s: s.map(order) if s.name == "Sample" else s)
open(f"{T}/decision.md", "w").write(md(tab))

# fresh
fr = pd.read_csv(f"{O}/fresh_summary.csv"); fd = pd.read_csv(f"{O}/fresh_dm_tests.csv")
rows = []
for v in ["ENS"] + CANDS + ["BASE"]:
    s = fr[fr.variant == v].iloc[0]; dd = fd[fd.variant == v].sort_values("horizon")
    rows.append({"Forecast": LAB[v], "Mean WIS": f"{s.wis:.1f}", "Rel. vs ens.": f"{s.rel_wis_vs_ens:.3f}",
                 "DM p (h0/h1/h2/h3)": "/".join(p(x) for x in dd.p_two_sided) if len(dd) else "-",
                 "50% cov.": f"{s.cov50:.2f}", "90% cov.": f"{s.cov90:.2f}"})
open(f"{T}/fresh.md", "w").write(md(pd.DataFrame(rows)))

# feedback regimes + labels
rg = pd.read_csv(f"{O}/robustness_feedback_and_labels.csv")
rg = rg[rg.variant != "ENS"].sort_values(["sample", "variant"])
open(f"{T}/regimes.md", "w").write(md(pd.DataFrame({"Sample": rg["sample"], "Variant": rg.variant,
    "Mean WIS": rg.wis.map("{:.1f}".format), "Rel. vs ens.": rg.rel_wis_vs_ens.map("{:.3f}".format),
    "50% cov.": rg.cov50.map("{:.2f}".format), "90% cov.": rg.cov90.map("{:.2f}".format)})))

# robustness summary
rb = pd.read_csv(f"{O}/robustness_summary.csv")
rb = rb[rb.variant.isin(["ENS", "CQR_all", "ACQR_g01_corrected", "QLC_all", "BASE"])]
rb["check"] = rb.apply(lambda r: r.check + ("" if pd.isna(r.get("high")) else (": high-activity weeks" if r.high else ": low-activity weeks")), axis=1)
open(f"{T}/robustness.md", "w").write(md(pd.DataFrame({"Check": rb.check, "Forecast": rb.variant.map(SHORT),
    "Mean WIS": rb.wis.map("{:.1f}".format), "Rel. vs ens.": rb.rel_wis_vs_ens.map("{:.3f}".format),
    "50% cov.": rb.cov50.map("{:.2f}".format), "90% cov.": rb.cov90.map("{:.2f}".format)})))

rv = pd.read_csv(f"{O}/revision_profile.csv")
open(f"{T}/revisions.md", "w").write(md(pd.DataFrame({"Scope": rv.scope, "Weeks after first report": rv.k, "n": rv.n,
    "Median abs log rev.": rv.med_abs_logrev.map("{:.3f}".format), "P90 abs log rev.": rv.p90_abs_logrev.map("{:.3f}".format),
    "Median (final-vintage)/vintage": rv.med_rel_rev.map("{:.3f}".format)})))

# key numbers
cq = hs[hs.variant == "CQR_all"].iloc[0]; en = hs[hs.variant == "ENS"].iloc[0]
dq = de[(de["sample"] == "holdout") & (de.variant == "CQR_all") & (de.c_over_p == 0.02)]
K = {"cqr_rel_wis_holdout": round(cq.rel_wis_vs_ens, 3), "cqr_min_p": round(dme[dme.variant == "CQR_all"].p_two_sided.min(), 3),
     "ens_cov90_holdout": round(en.cov90, 3), "cqr_cov90_holdout": round(cq.cov90, 3),
     "ens_cov50_holdout": round(en.cov50, 3), "cqr_cov50_holdout": round(cq.cov50, 3),
     "ens_rel_wis_vs_base_holdout": round(en.rel_wis_vs_base, 3),
     "cqr_cost_h1_cp50": round(dq[dq.horizon == 1].rel_cost_vs_ens.iloc[0], 3),
     "cqr_cost_h2_cp50": round(dq[dq.horizon == 2].rel_cost_vs_ens.iloc[0], 3),
     "cqr_cost_p_h1_cp50": round(dq[dq.horizon == 1].p_two_sided.iloc[0], 3),
     "cqr_cost_p_h2_cp50": round(dq[dq.horizon == 2].p_two_sided.iloc[0], 3),
     "fresh_cqr_rel": round(fr[fr.variant == "CQR_all"].rel_wis_vs_ens.iloc[0], 3)}
lim = open("domains/flu/reports/LIMITATIONS.md").read().split("\n", 1)[1]
open(f"{T}/limitations_body.md", "w").write(lim)
json.dump(K, open(f"{T}/key_numbers.json", "w"), indent=1)
print(K)
