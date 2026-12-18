"""Report charts for the air-quality track (reads outputs/*, writes reports/figures/*.png).
Palette: Okabe-Ito (colour-blind safe). Every axis carries units.
Usage: python -I 50_charts.py DOMAIN_ROOT
"""
import os, sys
import numpy as np
import pandas as pd
import matplotlib
import matplotlib.ticker
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyArrowPatch

ROOT = sys.argv[1]
OUT = os.path.join(ROOT, "reports", "figures")
os.makedirs(OUT, exist_ok=True)
O = lambda *a: os.path.join(ROOT, "outputs", *a)

C = {"official_raw": "#999999", "official_cal": "#E69F00", "logit_full": "#0072B2",
     "boosted": "#009E73", "qr_gpd": "#CC79A7", "climatology": "#56B4E9",
     "official_rule": "#999999", "official_cal_nv": "#E69F00", "logit_full_nv": "#0072B2",
     "qr_gpd_nv": "#CC79A7", "boosted_nv": "#009E73"}
LABEL = {"official_raw": "Official (raw, AQI>100)", "official_cal": "Official, recalibrated (benchmark)",
         "logit_full": "Post-processor: logistic (primary)", "boosted": "Boosted stumps",
         "qr_gpd": "Quantile reg. + GPD tail", "climatology": "Climatology",
         "official_rule": "Official rule (alert if fcst > 100)", "official_cal_nv": "Recalibrated official + cost rule",
         "logit_full_nv": "Logistic + cost rule", "qr_gpd_nv": "QR+GPD + cost rule", "boosted_nv": "Boosted + cost rule"}
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 10, "axes.spines.top": False,
                     "axes.spines.right": False, "axes.titleweight": "bold", "axes.titlesize": 11,
                     "figure.dpi": 150, "savefig.bbox": "tight"})
POLS = ["OZONE", "PM2.5"]
PNAME = {"OZONE": "Ozone", "PM2.5": "PM2.5"}


def save(fig, name):
    fig.savefig(os.path.join(OUT, name), dpi=170)
    plt.close(fig)


# 1. timing / vintage diagram ------------------------------------------------------------
def fig_timeline():
    fig, ax = plt.subplots(figsize=(10.5, 2.9))
    days = ["d−2", "t = d−1 (decision day)", "d (target day)", "d+1"]
    for i, dname in enumerate(days):
        ax.axvspan(i, i + 1, color="#F2F2F2" if i % 2 == 0 else "#FFFFFF", zorder=0)
        ax.text(i + 0.5, 1.9, dname, ha="center", fontweight="bold")
    ev = [(0.5, 1.35, "Observed daily AQI for d−2\n(final next morning)", "#56B4E9"),
          (1.36, 1.35, "≈08:40 local: official\nnext-day forecast issued", "#E69F00"),
          (1.72, 0.75, "Post-processor runs:\nP(AQI_d > 100), quantiles", "#0072B2"),
          (2.5, 1.35, "Exposure happens\n(AQI for d)", "#D55E00"),
          (3.25, 0.75, "~05 UTC: AQI for d\npublished → scoring,\nrefit after 2-day lag", "#999999")]
    for x, y, s, c in ev:
        ax.plot([x], [y - 0.25], "o", color=c, ms=9, zorder=3)
        ax.text(x, y, s, ha="center", va="bottom", fontsize=8.5)
    ax.add_patch(FancyArrowPatch((0.05, 0.3), (3.95, 0.3), arrowstyle="-|>", mutation_scale=14, color="#333"))
    ax.text(2.0, 0.08, "Inputs used by every model: AQI up to d−2, official forecasts issued on or before t.  "
            "Never used: any AQI observed on t or d.", ha="center", fontsize=8.5, style="italic")
    ax.set_xlim(-0.15, 4.1); ax.set_ylim(0, 2.2); ax.axis("off")
    save(fig, "fig1_timeline.png")


# 2. skill vs climatology by period -----------------------------------------------------------
def fig_skill():
    rows = []
    for per, f in [("Dev 2023–24", O("dev", "dev_scores.csv")), ("Holdout 2025", O("holdout", "holdout_scores.csv")),
                   ("Fresh 2026", O("fresh2026", "fresh2026_scores.csv"))]:
        if os.path.exists(f):
            d = pd.read_csv(f); d["period"] = per; rows.append(d)
    d = pd.concat(rows)
    models = ["official_raw", "official_cal", "logit_full", "boosted", "qr_gpd"]
    fig, axes = plt.subplots(1, 2, figsize=(10, 3.8), sharey=False)
    for ax, pol in zip(axes, POLS):
        z = d[d.pollutant == pol]
        pers = list(dict.fromkeys(z.period))
        w = 0.16
        for j, m in enumerate(models):
            v = [z[(z.period == p) & (z.model == m)].bss_vs_clim.values[0] for p in pers]
            ax.bar(np.arange(len(pers)) + (j - 2) * w, np.clip(v, -0.6, None), w, color=C[m], label=LABEL[m])
        ax.axhline(0, color="#333", lw=0.8)
        ax.set_xticks(range(len(pers))); ax.set_xticklabels(pers)
        ax.set_ylabel("Brier skill score vs climatology\n(1 = perfect, 0 = climatology)")
        ax.set_title(PNAME[pol]); ax.set_ylim(-0.6, 0.8)
    axes[0].legend(fontsize=8, frameon=False, loc="upper left", ncol=1)
    fig.text(0.5, -0.03, "Bars below −0.6 are truncated (the raw 0/1 official forecast scores badly on Brier by construction).",
             ha="center", fontsize=8, style="italic")
    save(fig, "fig2_skill.png")


# 3. reliability ------------------------------------------------------------------------------
def fig_reliability(prefix, sub):
    f = O(sub, f"{prefix}_reliability.csv")
    if not os.path.exists(f):
        return
    d = pd.read_csv(f)
    fig, axes = plt.subplots(1, 2, figsize=(9.5, 4.2))
    for ax, pol in zip(axes, POLS):
        ax.plot([0, 1], [0, 1], color="#bbb", lw=1, ls="--")
        for m in ["official_cal", "logit_full", "qr_gpd"]:
            z = d[(d.pollutant == pol) & (d.model == m)]
            ax.plot(z.mean_forecast, z.observed_rate, "-", color=C[m], label=LABEL[m])
            ax.scatter(z.mean_forecast, z.observed_rate, color=C[m], s=np.clip(np.sqrt(z.n), 8, 120), zorder=3)
        ax.set_xlim(0, 1); ax.set_ylim(0, 1); ax.set_aspect("equal")
        ax.set_xlabel("Forecast probability of AQI > 100"); ax.set_ylabel("Observed frequency")
        ax.set_title(f"{PNAME[pol]} — reliability"); ax.legend(fontsize=7.5, frameon=False, loc="upper left")
    save(fig, f"fig3_reliability_{prefix}.png")


# 4. decision value --------------------------------------------------------------------------
def fig_value(prefix, sub):
    f = O(sub, f"{prefix}_decisions.csv")
    if not os.path.exists(f):
        return
    d = pd.read_csv(f)
    fig, axes = plt.subplots(1, 2, figsize=(10, 3.9))
    for ax, pol in zip(axes, POLS):
        z = d[d.pollutant == pol]
        for r in ["official_rule", "official_cal_nv", "logit_full_nv", "qr_gpd_nv"]:
            y = z[z.rule == r]
            ax.plot(y.ratio, y.rev, marker="o", color=C[r], label=LABEL[r], ms=4,
                    ls="--" if r == "official_rule" else "-")
        ax.axhline(0, color="#333", lw=0.8)
        ax.set_xscale("log"); ax.set_xticks([0.02, 0.05, 0.1, 0.2, 0.5]); ax.set_xticklabels(["0.02", "0.05", "0.1", "0.2", "0.5"]); ax.xaxis.set_minor_formatter(matplotlib.ticker.NullFormatter())
        ax.set_xlabel("Cost–loss ratio C/L\n(alert cost ÷ cost of unprotected exceedance)")
        ax.set_ylabel("Relative economic value\n(1 = perfect, 0 = best of always/never)")
        ax.set_ylim(-0.5, 1); ax.set_title(PNAME[pol])
    axes[0].legend(fontsize=7.5, frameon=False, loc="lower left")
    save(fig, f"fig4_value_{prefix}.png")


# 5. by area ---------------------------------------------------------------------------------
def fig_by_area(prefix, sub):
    f = O(sub, f"{prefix}_by_area.csv")
    if not os.path.exists(f):
        return
    d = pd.read_csv(f)
    d = d[d.events >= 3].sort_values("skill_vs_official_cal")
    fig, ax = plt.subplots(figsize=(7.5, max(4, 0.19 * len(d))))
    col = [C["logit_full"] if v > 0 else "#D55E00" for v in d.skill_vs_official_cal]
    ax.scatter(np.clip(d.skill_vs_official_cal, -1, 1), range(len(d)), c=col, s=18 + 2 * np.sqrt(d.events) * 4)
    ax.set_yticks(range(len(d)))
    ax.set_yticklabels([f"{a.split('|')[0][:26]} ({a.split('|')[1]}) {'O3' if p == 'OZONE' else 'PM'}" for a, p in zip(d.area_id, d.pollutant)], fontsize=7)
    ax.axvline(0, color="#333", lw=0.8)
    ax.set_xlabel("Brier skill of primary model vs recalibrated official (clipped to ±1)")
    ax.set_title("Skill by reporting area (≥3 exceedance days; marker size ∝ √events)")
    save(fig, f"fig5_by_area_{prefix}.png")


# 6. intervals -------------------------------------------------------------------------------
def fig_intervals(prefix, sub):
    f = O(sub, f"{prefix}_intervals.csv")
    if not os.path.exists(f):
        return
    d = pd.read_csv(f)
    fig, axes = plt.subplots(1, 2, figsize=(9.5, 3.6), sharey=True)
    nm = {"qr_raw": "QR 5–95%", "split_conformal": "Split conformal", "aci_delay2": "Adaptive conformal\n(2-day delay)"}
    for ax, pol in zip(axes, POLS):
        z = d[d.pollutant == pol].set_index("method").loc[list(nm)]
        x = np.arange(len(z))
        ax.bar(x - 0.2, z.coverage_90 * 100, 0.4, color="#0072B2", label="All days")
        ax.bar(x + 0.2, z.coverage_on_exceedance_days * 100, 0.4, color="#D55E00", label="Exceedance days")
        ax.axhline(90, color="#333", ls="--", lw=0.9); ax.text(2.45, 91, "nominal 90%", fontsize=8, ha="right")
        ax.set_xticks(x); ax.set_xticklabels(nm.values(), fontsize=8.5)
        ax.set_ylabel("Empirical coverage of 90% interval (%)"); ax.set_ylim(0, 100); ax.set_title(PNAME[pol])
    axes[0].legend(frameon=False, fontsize=8, loc="lower left")
    save(fig, f"fig6_intervals_{prefix}.png")


# 7. episode example -------------------------------------------------------------------------
def fig_episode():
    f = O("holdout", "holdout_predictions.csv.gz")
    if not os.path.exists(f):
        return
    d = pd.read_csv(f, parse_dates=["date"])
    best = d[(d.model == "logit_full") & (d.pollutant == "PM2.5")].groupby("area_id").event.sum().idxmax()
    z = d[(d.area_id == best) & (d.pollutant == "PM2.5")]
    ev_dates = z[z.event == 1].date
    c = ev_dates.iloc[len(ev_dates) // 2] if len(ev_dates) else z.date.iloc[0]
    z = z[(z.date >= c - pd.Timedelta(days=30)) & (z.date <= c + pd.Timedelta(days=30))]
    w = z.pivot_table(index="date", columns="model", values="p")
    o = z[z.model == "logit_full"].set_index("date")
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(9.5, 5), sharex=True, gridspec_kw={"height_ratios": [1.4, 1]})
    a1.plot(o.index, o.y, color="#333", lw=1.6, label="Observed daily AQI (AirNow)")
    a1.plot(o.index, o.fc1, color=C["official_cal"], lw=1.2, ls="--", label="Official next-day forecast AQI")
    a1.axhline(100, color="#D55E00", lw=0.8); a1.text(o.index[0], 103, "AQI 100 (USG)", color="#D55E00", fontsize=8)
    a1.set_ylabel("PM2.5 AQI"); a1.legend(frameon=False, fontsize=8); a1.set_title(f"Holdout episode: {best.replace('|', ', ')} (PM2.5)")
    for m in ["official_cal", "logit_full", "qr_gpd"]:
        a2.plot(w.index, w[m], color=C[m], label=LABEL[m], lw=1.3)
    a2.scatter(o.index[o.event == 1], np.ones((o.event == 1).sum()) * 1.02, marker="v", color="#D55E00", s=14, label="Exceedance day")
    a2.set_ylabel("P(AQI > 100)"); a2.set_ylim(0, 1.08); a2.legend(frameon=False, fontsize=7.5, ncol=2)
    save(fig, "fig7_episode.png")


# 8. context: official skill by year ------------------------------------------------------------
def fig_context():
    p = pd.read_csv(os.path.join(ROOT, "data", "processed", "airnow_panel.csv.gz"), parse_dates=["date"], low_memory=False)
    p = p[p.fc1.notna() & p.y.notna() & (p.date >= "2022-01-01")]
    p["yr"] = p.date.dt.year; p["ex"] = p.y > 100; p["fx"] = p.fc1 > 100
    g = p.groupby(["pollutant", "yr"]).apply(lambda s: pd.Series({
        "rate": s.ex.mean() * 100, "pod": (s.ex & s.fx).sum() / max(s.ex.sum(), 1) * 100,
        "far": (~s.ex & s.fx).sum() / max(s.fx.sum(), 1) * 100})).reset_index()
    g.to_csv(O("official_skill_by_year.csv"), index=False)
    fig, axes = plt.subplots(1, 2, figsize=(11, 3.6))
    fig.subplots_adjust(wspace=0.55)
    for ax, pol in zip(axes, POLS):
        z = g[g.pollutant == pol]
        ax.plot(z.yr, z.pod, "-o", color="#0072B2", label="Hit rate (POD) %")
        ax.plot(z.yr, z.far, "-s", color="#D55E00", label="False-alarm ratio %")
        ax2 = ax.twinx(); ax2.bar(z.yr, z.rate, color="#56B4E9", alpha=0.35, width=0.5)
        ax2.set_ylabel("Exceedance days\n(% of area-days, bars)", color="#3a7fa8", fontsize=9); ax2.spines["top"].set_visible(False)
        ax.set_zorder(ax2.get_zorder() + 1); ax.patch.set_visible(False)
        ax.set_ylim(0, 100); ax.set_ylabel("POD / FAR (%)"); ax.set_title(f"{PNAME[pol]}: official AQI>100 forecasts")
        ax.set_xticks(z.yr); ax.set_xticklabels([str(y) + ("*" if y == 2026 else "") for y in z.yr])
    axes[0].legend(frameon=False, fontsize=8, loc="upper left")
    fig.text(0.5, -0.03, "*2026 to 16 Dec. Panel of 65 area–pollutant pairs; days with a numeric official forecast.", ha="center", fontsize=8, style="italic")
    save(fig, "fig8_context.png")


if __name__ == "__main__":
    fig_timeline(); fig_context(); fig_skill()
    for pre, sub in [("holdout", "holdout"), ("fresh2026", "fresh2026")]:
        fig_reliability(pre, sub); fig_value(pre, sub); fig_by_area(pre, sub); fig_intervals(pre, sub)
    fig_episode()
    print(sorted(os.listdir(OUT)))
