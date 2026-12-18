#!/usr/bin/env python3
"""Report charts (run from repo root after 06). Okabe-Ito palette (colour-blind safe)."""
import os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.dates as mdates
import numpy as np
import pandas as pd

O = "domains/flu/outputs"
FIG = "domains/flu/reports/figures"
os.makedirs(FIG, exist_ok=True)
COL = {"ENS": "#0072B2", "CQR_all": "#D55E00", "ACQR_g01_corrected": "#CC79A7", "QLC_all": "#009E73",
       "QRAX_obs_ili": "#E69F00", "BASE": "#8C8C8C", "obs": "#000000"}
LAB = {"ENS": "FluSight ensemble", "BASE": "FluSight baseline", "CQR_all": "CQR (split conformal)",
       "ACQR_g01_corrected": "Adaptive CQR (provisional+corrected)", "QLC_all": "Quantile-linear correction",
       "QRAX_obs_ili": "QRA + growth + ILINet"}
ORDER = ["ENS", "CQR_all", "ACQR_g01_corrected", "QLC_all", "QRAX_obs_ili", "BASE"]
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 9, "axes.spines.top": False,
                     "axes.spines.right": False, "axes.grid": True, "grid.color": "#e6e6e6",
                     "grid.linewidth": 0.6, "axes.titleweight": "bold", "axes.titlesize": 10,
                     "figure.dpi": 150, "savefig.bbox": "tight"})
SAMPLE_SPANS = {"Development": ("2023-10-14", "2025-05-31"), "Holdout 2025-26": ("2025-11-22", "2026-05-30"),
                "Fresh 2026-27": ("2026-10-10", "2026-12-12")}


def gapbreak(d, col="target_end_date"):
    """Insert NaN rows where consecutive weeks are > 14 days apart (off-season), so lines break."""
    d = d.sort_values(col).reset_index(drop=True)
    gaps = d[col].diff().dt.days > 14
    rows = []
    for i, r in d.iterrows():
        if gaps.iloc[i]:
            blank = {c: np.nan for c in d.columns}; blank[col] = r[col] - pd.Timedelta(days=7); rows.append(blank)
        rows.append(r.to_dict())
    return pd.DataFrame(rows)


def nominor(ax):
    ax.xaxis.set_minor_formatter(matplotlib.ticker.NullFormatter())
    ax.yaxis.set_minor_formatter(matplotlib.ticker.NullFormatter())


def save(fig, name):
    for ax in fig.axes:
        nominor(ax)
    fig.savefig(os.path.join(FIG, name + ".png"))
    fig.savefig(os.path.join(FIG, name + ".svg"))
    plt.close(fig)


def shade(ax):
    for (lab, (a, b)), c in zip(SAMPLE_SPANS.items(), ["#f2f2f2", "#fde9dc", "#e3f0f8"]):
        ax.axvspan(pd.Timestamp(a) - pd.Timedelta(days=3), pd.Timestamp(b) + pd.Timedelta(days=3), color=c, zorder=0)
        ax.text(pd.Timestamp(a), 0.97, " " + lab, transform=ax.get_xaxis_transform(), va="top", fontsize=7.5, color="#555")


# 1. National fan chart, horizon 1 -----------------------------------------------------------
nat = pd.read_csv(f"{O}/national_h1_forecasts.csv", parse_dates=["target_end_date"])
fig, axes = plt.subplots(2, 1, figsize=(10, 6.2), sharex=True)
for ax, v in zip(axes, ["ENS", "CQR_all"]):
    d = gapbreak(nat[nat.variant == v])
    shade(ax)
    ax.fill_between(d.target_end_date, d["q0.050"], d["q0.950"], color=COL[v], alpha=0.18, label="90% interval", lw=0)
    ax.fill_between(d.target_end_date, d["q0.250"], d["q0.750"], color=COL[v], alpha=0.35, label="50% interval", lw=0)
    ax.plot(d.target_end_date, d["q0.500"], "o", ms=2.2, color=COL[v], label="median")
    ax.plot(d.target_end_date, d.y, "-", color=COL["obs"], lw=0.9, label="NHSN, latest (settled)")
    ax.plot(d.target_end_date, d.y_first, ":", color=COL["obs"], lw=0.9, label="NHSN, first report")
    ax.set_ylabel("Weekly confirmed flu admissions (US)")
    ax.set_title(f"{LAB[v]}: 1-week-ahead forecasts, national", loc="left")
    ax.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda x, p: f"{x/1000:.0f}k"))
axes[0].legend(ncol=5, fontsize=7.5, loc="upper left", bbox_to_anchor=(0.16, 0.9), frameon=False)
axes[1].xaxis.set_major_formatter(mdates.DateFormatter("%b %Y"))
save(fig, "fig1_national_fan")

# 2. Relative WIS by horizon and sample --------------------------------------------------------
sh = pd.read_csv(f"{O}/scores_by_sample_horizon.csv")
dm = pd.read_csv(f"{O}/holdout_dm_tests.csv")
fig, axes = plt.subplots(1, 3, figsize=(10.5, 3.4), sharey=True)
for ax, smp, title in zip(axes, ["development", "holdout", "fresh"], ["Development 2023-25", "Holdout 2025-26", "Fresh 2026-27 (provisional)"]):
    s = sh[sh["sample"] == smp]
    ens = s[s.variant == "ENS"].set_index("horizon").wis
    for i, v in enumerate([x for x in ORDER if x != "ENS"]):
        r = s[s.variant == v].set_index("horizon").wis / ens
        ax.plot(r.index + (i - 2) * 0.06, r.values, "o-", color=COL[v], ms=4, lw=1.2, label=LAB[v])
    ax.axhline(1, color=COL["ENS"], lw=1.2, ls="--")
    ax.set_title(title, loc="left"); ax.set_xticks([0, 1, 2, 3]); ax.set_xlabel("Horizon (weeks ahead)")
    ax.set_yscale("log"); ax.set_yticks([0.6, 0.8, 1, 1.25, 1.6, 2.4])
    ax.yaxis.set_major_formatter(matplotlib.ticker.FormatStrFormatter("%.2f"))
axes[0].set_ylabel("WIS relative to FluSight ensemble\n(<1 = better; log scale)")
axes[0].legend(fontsize=7, frameon=False, loc="upper left")
save(fig, "fig2_relwis_by_horizon")

# 3. Coverage by horizon ---------------------------------------------------------------------
fig, axes = plt.subplots(2, 3, figsize=(10.5, 5.2), sharex=True)
for j, smp in enumerate(["development", "holdout", "fresh"]):
    s = sh[sh["sample"] == smp]
    for i, (lvl, nom) in enumerate([("cov50", 0.5), ("cov90", 0.9)]):
        ax = axes[i, j]
        for k, v in enumerate(ORDER):
            r = s[s.variant == v].set_index("horizon")[lvl]
            ax.plot(r.index + (k - 2.5) * 0.05, r.values, "o-", color=COL[v], ms=3.5, lw=1.1, label=LAB[v])
        ax.axhline(nom, color="black", lw=0.8, ls="--")
        ax.set_ylim(nom - 0.35, min(1.0, nom + 0.3) + 0.02)
        ax.set_title(f"{['Development','Holdout 2025-26','Fresh 2026-27'][j]} - {int(nom*100)}% PI", loc="left", fontsize=9)
        if j == 0: ax.set_ylabel("Empirical coverage")
        if i == 1: ax.set_xlabel("Horizon (weeks ahead)")
        ax.set_xticks([0, 1, 2, 3])
axes[1, 1].legend(fontsize=6.5, frameon=False, loc="lower left")
save(fig, "fig3_coverage")

# 4. PIT histograms (holdout) ----------------------------------------------------------------
pit = pd.read_csv(f"{O}/pit_values.csv.gz")
fig, axes = plt.subplots(1, 3, figsize=(10, 2.8), sharey=True)
for ax, v in zip(axes, ["ENS", "CQR_all", "BASE"]):
    p = pit[(pit.variant == v) & (pit["sample"] == "holdout")].pit
    ax.hist(p, bins=np.linspace(0, 1, 11), color=COL[v], alpha=0.85, density=True, edgecolor="white")
    ax.axhline(1, color="black", ls="--", lw=0.8)
    ax.set_title(LAB[v], loc="left"); ax.set_xlabel("PIT value")
axes[0].set_ylabel("Density (uniform = calibrated)")
save(fig, "fig4_pit_holdout")

# 5. Per-location relative WIS, holdout ------------------------------------------------------
loc = pd.read_csv(f"{O}/holdout_location_relwis.csv", dtype={"location": str})
names = pd.read_csv("domains/flu/data/processed/target_latest.csv.gz", dtype={"location": str})[["location", "location_name"]].drop_duplicates()
l = loc[loc.variant == "CQR_all"].merge(names, on="location").sort_values("rel")
fig, ax = plt.subplots(figsize=(10, 3.6))
cols = [COL["CQR_all"] if r < 1 else "#7f7f7f" for r in l.rel]
ax.bar(range(len(l)), l.rel - 1, bottom=1, color=cols, width=0.75)
ax.axhline(1, color=COL["ENS"], ls="--", lw=1)
ax.set_xticks(range(len(l))); ax.set_xticklabels(l.location_name, rotation=90, fontsize=6.5)
ax.set_ylabel("WIS relative to ensemble")
ax.set_title(f"CQR vs ensemble by jurisdiction, holdout 2025-26: better in {(l.rel<1).sum()} of {len(l)}", loc="left")
save(fig, "fig5_location_relwis")

# 6. Decision cost across scenarios ---------------------------------------------------------
dec = pd.read_csv(f"{O}/decision_newsvendor.csv")
fig, axes = plt.subplots(1, 3, figsize=(10.5, 3.3), sharey=True)
for ax, smp in zip(axes, ["development", "holdout", "fresh"]):
    d = dec[(dec["sample"] == smp) & (dec.horizon == 1)]
    for v in ORDER:
        r = d[d.variant == v].sort_values("c_over_p")
        ax.plot(1 / r.c_over_p, r.rel_cost_vs_ens, "o-", color=COL[v], ms=3.5, lw=1.1, label=LAB[v])
    ax.axhline(1, color=COL["ENS"], ls="--", lw=1)
    ax.set_xscale("log"); ax.set_xticks([2, 4, 10, 20, 50]); ax.get_xaxis().set_major_formatter(matplotlib.ticker.ScalarFormatter())
    ax.set_xlabel("Shortage penalty / reserve cost (p/c)")
    ax.set_title({"development": "Development", "holdout": "Holdout 2025-26", "fresh": "Fresh 2026-27"}[smp] + ", h = 1", loc="left")
    ax.set_ylim(0.6, 2.3)
axes[0].set_ylabel("Total state reserve cost\nrelative to ensemble rule")
axes[0].legend(fontsize=6.5, frameon=False, loc="upper left")
save(fig, "fig6_decision_cost")

# 7. Revision profile -----------------------------------------------------------------------
rv = pd.read_csv(f"{O}/revision_profile.csv")
fig, ax = plt.subplots(figsize=(6, 3))
for sc, c in [("state", "#009E73"), ("national", "#0072B2")]:
    r = rv[rv.scope == sc]
    ax.plot(r.k, r.p90_abs_logrev, "o-", color=c, label=f"{sc}: 90th pct |log revision|", ms=3.5)
    ax.plot(r.k, r.med_rel_rev, "s:", color=c, label=f"{sc}: median (final - vintage)/vintage", ms=3)
ax.axhline(0.05, color="black", ls="--", lw=0.8); ax.text(9.5, 0.055, "settle rule 0.05", fontsize=7, ha="right")
ax.set_xlabel("Weeks since first report"); ax.set_ylabel("Revision size (log / relative)")
ax.set_title("NHSN revisions shrink within ~5 weeks", loc="left"); ax.legend(fontsize=7, frameon=False)
save(fig, "fig7_revisions")

# 8. Rolling relative WIS over time ---------------------------------------------------------
rb = pd.read_csv(f"{O}/scores_by_round.csv", parse_dates=["reference_date"])
pv = rb.pivot_table(index="reference_date", columns="variant", values="wis")
fig, ax = plt.subplots(figsize=(10, 3))
shade(ax)
for v in ["CQR_all", "QLC_all", "BASE"]:
    ax.plot(pv.index, pv[v] / pv["ENS"], "o-", ms=2.5, lw=1, color=COL[v], label=LAB[v])
ax.axhline(1, color=COL["ENS"], ls="--"); ax.set_yscale("log"); ax.set_ylim(0.4, 3.5)
ax.set_yticks([0.5, 0.75, 1, 1.5, 2, 3]); ax.yaxis.set_major_formatter(matplotlib.ticker.FormatStrFormatter("%.2f"))
ax.set_ylabel("Weekly mean WIS / ensemble"); ax.legend(fontsize=7, frameon=False, ncol=3, loc="lower right")
ax.set_title("Week-by-week relative WIS (all locations, horizons 0-3)", loc="left")
save(fig, "fig8_relwis_over_time")

# 9. Timing / vintage diagram ---------------------------------------------------------------
fig, ax = plt.subplots(figsize=(10, 2.6))
ax.set_xlim(-16, 32); ax.set_ylim(0, 4); ax.axis("off")
days = {"r-14": -14, "r-7": -7, "Wed r-3\n(decision)": -3, "r (h=0)": 0, "r+7 (h=1)": 7, "r+14 (h=2)": 14, "r+21 (h=3)": 21}
ax.plot([-15, 31], [2, 2], color="black", lw=1)
for lab, d in days.items():
    ax.plot([d, d], [1.85, 2.15], color="black", lw=1)
    ax.text(d, 1.55, lab, ha="center", va="top", fontsize=7.5)
ax.add_patch(plt.Rectangle((-15, 2.3), 8, 0.6, color="#009E73", alpha=0.35))
ax.text(-11, 2.6, "NHSN weeks in vintage\nusable at decision", ha="center", va="center", fontsize=7)
ax.add_patch(plt.Rectangle((-6.8, 2.3), 3.6, 0.6, color="#E69F00", alpha=0.35))
ax.text(-5, 2.6, "no data", ha="center", va="center", fontsize=7)
ax.add_patch(plt.Rectangle((-6, 2.3 + 0.75), 27, 0.5, color="#0072B2", alpha=0.25))
ax.text(7.5, 3.3, "targets: weeks ending r, r+7, r+14, r+21 (horizons 0-3)", ha="center", va="center", fontsize=7.5)
ax.annotate("", xy=(-3, 1.0), xytext=(4, 1.0), arrowprops=dict(arrowstyle="<-", color="#D55E00"))
ax.text(4.5, 1.0, "first report of week r arrives Wed r+4 (usable at round r+7);\n"
        "settled label = vintage 5 weeks after first report", fontsize=7.5, va="center", color="#D55E00")
ax.set_title("Information timing for forecast round r (reference date r = Saturday)", loc="left")
save(fig, "fig0_timing")
print("charts written to", FIG)
