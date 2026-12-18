"""Build the self-contained HTML report (and PDF via headless Chromium) from
reports/report_template.md. Every number in the text is computed from outputs/*.csv through
{{ expression }} placeholders, so the prose cannot drift from the results.
Usage: python -I 60_build_report.py DOMAIN_ROOT
"""
import base64, os, re, subprocess, sys
import pandas as pd
import markdown

ROOT = sys.argv[1]
O = lambda *a: os.path.join(ROOT, "outputs", *a)
R = lambda *a: os.path.join(ROOT, "reports", *a)


def rd(*a):
    f = O(*a)
    return pd.read_csv(f) if os.path.exists(f) else pd.DataFrame()


T = {p: {k: rd(p, f"{p if p != 'dev' else 'dev'}_{k}.csv") for k in
         ["scores", "dm_tests", "decisions", "decision_tests", "intervals", "by_area", "regimes", "official_checks"]}
     for p in ["holdout", "fresh2026"]}
T["dev"] = {"scores": rd("dev", "dev_scores.csv"), "dm_tests": rd("dev", "dev_dm_tests.csv"),
            "decisions": rd("dev", "dev_decisions.csv"), "intervals": rd("dev", "dev_intervals_2024.csv")}
ROB = {k: rd("robustness", f"{k}.csv") for k in ["robustness_slices", "clustering_inflation_holdout", "brier_decomposition"]}


def sc(per, pol, model, col="bss_vs_clim"):
    d = T[per]["scores"]; return d[(d.pollutant == pol) & (d.model == model)][col].iloc[0]


def dm(per, pol, model="logit_full", col="rel_change", loss="brier"):
    d = T[per]["dm_tests"]; return d[(d.pollutant == pol) & (d.model == model) & (d.loss == loss)][col].iloc[0]


def rev(per, pol, rule, ratio):
    d = T[per]["decisions"]; return d[(d.pollutant == pol) & (d.rule == rule) & (abs(d.ratio - ratio) < 1e-9)].rev.iloc[0]


def dt(per, pol, ratio, rule="logit_full_nv", base="official_rule", col="saving_pct"):
    d = T[per]["decision_tests"]
    return d[(d.pollutant == pol) & (d.rule == rule) & (d.baseline == base) & (abs(d.ratio - ratio) < 1e-9)][col].iloc[0]


def wins(per, rule="logit_full_nv", base="official_rule", alpha=0.05):
    d = T[per]["decision_tests"]; d = d[(d.rule == rule) & (d.baseline == base)]
    return f"{int(((d.saving_pct > 0) & (d.holm_p < alpha)).sum())} of {len(d)}"


def cov(per, pol, method, col="coverage_90"):
    d = T[per]["intervals"]; return d[(d.pollutant == pol) & (d.method == method)][col].iloc[0]


def n_ev(per, pol):
    d = T[per]["scores"]; z = d[(d.pollutant == pol) & (d.model == "official_cal")]
    return f"{int(z.n.iloc[0]):,} area-days, {int(z.events.iloc[0])} exceedances"


pct = lambda x: f"{100 * x:.1f}%"
spct = lambda x: f"{100 * x:+.1f}%"
f2 = lambda x: f"{x:.2f}"
f3 = lambda x: f"{x:.3f}"
pv = lambda x: "&lt;0.001" if x < 0.001 else f"{x:.3f}"


def table(df, cols=None, fmt=None):
    df = df if cols is None else df[cols]
    fmt = fmt or {}
    out = df.copy()
    for c in out.columns:
        if c in fmt:
            out[c] = out[c].map(fmt[c])
        elif out[c].dtype.kind == "f":
            out[c] = out[c].map(lambda v: f"{v:.3f}")
    return out.to_html(index=False, border=0, classes="tbl", escape=False)


def headline_table():
    rows = []
    for per, lab in [("dev", "Dev 2023–24"), ("holdout", "Holdout 2025"), ("fresh2026", "Fresh 2026")]:
        if T[per]["scores"].empty:
            continue
        for pol in ["OZONE", "PM2.5"]:
            rows.append({"Period": lab, "Pollutant": "Ozone" if pol == "OZONE" else "PM2.5",
                         "Events": int(sc(per, pol, "official_cal", "events")),
                         "BSS official raw": f2(sc(per, pol, "official_raw")),
                         "BSS official recal.": f2(sc(per, pol, "official_cal")),
                         "BSS primary": f2(sc(per, pol, "logit_full")),
                         "Brier Δ vs recal.": spct(dm(per, pol)),
                         "DM p (1-sided)": pv(dm(per, pol, col="p_one_sided_better")),
                         "AUC primary": f3(sc(per, pol, "logit_full", "auc")),
                         "AUC recal.": f3(sc(per, pol, "official_cal", "auc"))})
    return pd.DataFrame(rows).to_html(index=False, border=0, classes="tbl", escape=False)


CTX = {k: v for k, v in globals().items() if not k.startswith("_")}


def render(text):
    def sub(m):
        try:
            return str(eval(m.group(1), CTX))
        except Exception as e:  # surface template errors loudly
            raise RuntimeError(f"template error in {{{{{m.group(1)}}}}}: {e}")
    return re.sub(r"\{\{(.+?)\}\}", sub, text, flags=re.S)


def img(name, caption):
    p = R("figures", name)
    if not os.path.exists(p):
        return f"<p><em>[missing figure {name}]</em></p>"
    b = base64.b64encode(open(p, "rb").read()).decode()
    return f'<figure><img src="data:image/png;base64,{b}" alt="{caption}"/><figcaption>{caption}</figcaption></figure>'


CTX["img"] = img; CTX["headline_table"] = headline_table; CTX["table"] = table; CTX["ROB"] = ROB; CTX["T"] = T

CSS = """
:root{--ink:#1d2330;--muted:#5b6475;--rule:#d9dde5;--accent:#0072B2;--warn:#D55E00;--bg:#ffffff;--panel:#f4f6f9}
@media (prefers-color-scheme: dark){:root:not([data-theme="light"]){--ink:#e6e9ef;--muted:#a7afbd;--rule:#3a4150;--bg:#151922;--panel:#1f2430}}
:root[data-theme="dark"]{--ink:#e6e9ef;--muted:#a7afbd;--rule:#3a4150;--bg:#151922;--panel:#1f2430}
body{background:var(--bg);color:var(--ink);font:15px/1.55 "Source Sans 3","Segoe UI",Helvetica,Arial,sans-serif;margin:0}
main{max-width:980px;margin:0 auto;padding:28px 16px 60px}
h1{font-size:30px;line-height:1.2;margin:.2em 0 .1em} h2{border-top:3px solid var(--accent);padding-top:10px;margin-top:2.2em;font-size:22px}
h3{font-size:17px;margin-top:1.6em} .sub{color:var(--muted);font-size:15px;margin-bottom:1.4em}
.keybox{display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:12px;margin:18px 0}
.kpi{background:var(--panel);border-left:4px solid var(--accent);padding:10px 12px;border-radius:4px}
.kpi .v{font-size:26px;font-weight:700} .kpi .l{font-size:12.5px;color:var(--muted)}
.kpi.warn{border-left-color:var(--warn)}
.verdict{background:var(--panel);border:1px solid var(--rule);padding:12px 16px;border-radius:6px}
table.tbl{border-collapse:collapse;font-size:12.5px;margin:10px 0;width:100%;display:block;overflow-x:auto}
table.tbl th{text-align:left;border-bottom:2px solid var(--ink);padding:4px 6px;white-space:nowrap}
table.tbl td{border-bottom:1px solid var(--rule);padding:3px 6px;white-space:nowrap}
figure{margin:18px 0} figure img{max-width:100%;background:#fff;border-radius:4px} figcaption{font-size:12.5px;color:var(--muted)}
code{font-size:12.5px} .small{font-size:12.5px;color:var(--muted)}
@media print{body{font-size:11pt} h2{break-before:auto} figure{break-inside:avoid} table.tbl{display:table}}
"""


def main():
    md = open(R("report_template.md"), encoding="utf-8").read()
    body = markdown.markdown(render(md), extensions=["tables", "md_in_html", "attr_list"])
    html = ("<!doctype html><html lang='en'><head><meta charset='utf-8'><meta name='viewport' "
            "content='width=device-width, initial-scale=1'><title>Air-quality alert forecasts</title>"
            f"<style>{CSS}</style></head><body><main>{body}</main></body></html>")
    out = R("air_quality_exceedance_report.html")
    open(out, "w", encoding="utf-8").write(html)
    js = (f"const {{chromium}}=require('playwright');(async()=>{{const b=await chromium.launch();"
          f"const p=await b.newPage();await p.goto('file://{os.path.abspath(out)}');"
          f"await p.emulateMedia({{media:'print',colorScheme:'light'}});"
          f"await p.pdf({{path:'{os.path.abspath(R('air_quality_exceedance_report.pdf'))}',format:'A4',"
          f"margin:{{top:'14mm',bottom:'14mm',left:'12mm',right:'12mm'}},printBackground:true}});await b.close();}})();")
    subprocess.run(["node", "-e", js], check=True)
    print("wrote", out)


if __name__ == "__main__":
    main()
