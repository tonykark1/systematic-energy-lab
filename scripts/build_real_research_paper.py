from pathlib import Path
import csv
from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.lib.units import mm
from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, Image, Table, TableStyle, PageBreak, KeepTogether

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "reports" / "REAL_RESEARCH_PAPER.pdf"
OUT.parent.mkdir(parents=True, exist_ok=True)

navy = colors.HexColor("#16324F"); blue = colors.HexColor("#246BCE"); teal = colors.HexColor("#17A398")
orange = colors.HexColor("#F59E0B"); light = colors.HexColor("#E8EEF5"); gray = colors.HexColor("#5F6B7A")
styles = getSampleStyleSheet()
styles.add(ParagraphStyle(name="TitleP2", parent=styles["Title"], fontName="Helvetica-Bold", fontSize=25, leading=29, textColor=navy, alignment=TA_CENTER, spaceAfter=12))
styles.add(ParagraphStyle(name="Sub", parent=styles["Normal"], fontSize=11, leading=16, textColor=gray, alignment=TA_CENTER, spaceAfter=18))
styles.add(ParagraphStyle(name="H1P2", parent=styles["Heading1"], fontSize=17, leading=21, textColor=navy, spaceBefore=4, spaceAfter=10))
styles.add(ParagraphStyle(name="H2P2", parent=styles["Heading2"], fontSize=12.5, leading=16, textColor=blue, spaceBefore=6, spaceAfter=6))
styles.add(ParagraphStyle(name="BodyP2", parent=styles["BodyText"], fontSize=9.3, leading=13.3, textColor=colors.HexColor("#25313C"), spaceAfter=7))
styles.add(ParagraphStyle(name="Callout", parent=styles["BodyText"], fontSize=11, leading=16, textColor=navy, backColor=light, borderPadding=10, spaceAfter=12))
styles.add(ParagraphStyle(name="Small", parent=styles["BodyText"], fontSize=7.8, leading=10.5, textColor=gray))

def rows(name):
    with open(ROOT / "outputs" / "real" / name, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))

dm = {r["benchmark"]:r for r in rows("energy_holdout_dm_test.csv")}
dm_neso_p = float(dm["neso_official"]["p_two_sided"])

def fmt_p(p):
    return "< 0.001" if p < 0.001 else (f"{p:.3f}" if p < 0.01 else f"{p:.2f}")

def chart(name, width=175*mm, height=98*mm):
    return Image(str(ROOT / "reports" / "figures" / "real_research" / name), width=width, height=height)

def table(data, widths=None):
    t = Table(data, colWidths=widths, repeatRows=1, hAlign="LEFT")
    t.setStyle(TableStyle([
        ("BACKGROUND", (0,0), (-1,0), navy), ("TEXTCOLOR", (0,0), (-1,0), colors.white),
        ("FONTNAME", (0,0), (-1,0), "Helvetica-Bold"), ("FONTNAME", (0,1), (-1,-1), "Helvetica"),
        ("FONTSIZE", (0,0), (-1,-1), 7.8), ("LEADING", (0,0), (-1,-1), 10),
        ("GRID", (0,0), (-1,-1), .3, colors.HexColor("#C9D3DF")),
        ("ROWBACKGROUNDS", (0,1), (-1,-1), [colors.white, colors.HexColor("#F5F8FB")]),
        ("VALIGN", (0,0), (-1,-1), "MIDDLE"), ("LEFTPADDING", (0,0), (-1,-1), 5),
        ("RIGHTPADDING", (0,0), (-1,-1), 5), ("TOPPADDING", (0,0), (-1,-1), 4), ("BOTTOMPADDING", (0,0), (-1,-1), 4),
    ])); return t

def footer(canvas, doc):
    canvas.saveState(); canvas.setStrokeColor(light); canvas.line(18*mm, 14*mm, 192*mm, 14*mm)
    canvas.setFont("Helvetica", 7.5); canvas.setFillColor(gray)
    canvas.drawString(18*mm, 9*mm, "Systematic Multi-Asset and Energy Research & Execution Lab - real frozen snapshot")
    canvas.drawRightString(192*mm, 9*mm, f"{doc.page}"); canvas.restoreState()

story = [Spacer(1,20*mm), Paragraph("Systematic Multi-Asset and Energy<br/>Research & Execution Lab", styles["TitleP2"]),
         Paragraph("Real-data research paper | Frozen 2022-2025 snapshot | R + C++20 + Python", styles["Sub"]),
         Spacer(1,8*mm), Paragraph("I took a market hypothesis from raw data to a leakage-controlled, cost-aware out-of-sample strategy, then tested how execution and model choices changed the result.", styles["Callout"]),
         Spacer(1,6*mm), Paragraph("Executive result", styles["H1P2"]),
         Paragraph(f"The multi-asset study is an honest mixed/negative result: the composite final-holdout Sharpe is 0.40, but no registered multi-asset hypothesis survives correction. The energy study is stronger: a linear correction selected in walk-forward validation improves NESO peak-demand RMSE from 712 MW to 687 MW on the untouched holdout, although this 25 MW gain is not statistically significant (Diebold-Mariano p = {dm_neso_p:.2f}). The boosted-tree challenger is rejected.", styles["BodyP2"]),
         Paragraph("Under a disclosed reserve-risk scenario, the selected forecast reduces modeled holdout cost by GBP 217,000 versus no reserve and GBP 25,000 versus the uncorrected NESO forecast.", styles["BodyP2"]),
         Paragraph("A pre-registered, one-shot test on fresh 2026 data (section 5) found that the point-forecast edge does not persist (p = 0.67). However, adaptive conformal intervals held 90% coverage, and a newsvendor reserve rule was cheaper than the point-forecast rule in 51 of 60 cost scenarios and dearer in none.", styles["BodyP2"]),
         Spacer(1,10*mm), Paragraph("Evidence, not a performance claim", styles["H2P2"]),
         Paragraph("This paper demonstrates point-in-time data engineering, model discipline, economic translation, portfolio risk, native execution, and post-trade analysis. Public proxy limitations and scenario assumptions are explicit.", styles["BodyP2"]), PageBreak()]

story += [Paragraph("1. Data, timing, and protocol", styles["H1P2"]),
          Paragraph("Energy data combine NESO half-hourly National Demand, timestamped day-ahead forecasts, and Open-Meteo GFS temperature forecasts retrieved from the Previous Runs API at a fixed 24-hour lead. Market proxies are FRED S&P 500, 10-year Treasury yield, broad dollar, and WTI spot.", styles["BodyP2"]),
          table([["Control","Implementation"],["Snapshot","2022-01-01 to 2025-12-31, source manifest and SHA-256 hashes"],["Market clock","Prior published observation, one-bar delayed execution"],["Energy clock","23:00 UTC before target day, weather previous_day1"],["Load availability","Conservative 23-day lag for NESO 21-day publication delay"],["Validation","Expanding walk-forward folds, preprocessing fitted inside train only"],["Holdout","Final 20%, protocol fingerprint and one-shot guard"],["Testing","Moving-block bootstrap plus Benjamini-Hochberg family correction"]],[48*mm,125*mm]),
          Spacer(1,7*mm), Paragraph("The data ingestion test explicitly handles annual NESO schema/date changes. Row-level point-in-time assertions fail if any publication timestamp exceeds its decision timestamp.", styles["BodyP2"]),
          chart("03-energy-models.png",170*mm,96*mm), PageBreak()]

sig = rows("multi_asset_signal_metrics.csv")
hold = [r for r in sig if r["sample"] == "final_holdout"]
sig_table = [["Signal","Ann. return","Sharpe","Max DD"]] + [[r["signal"],f'{100*float(r["annual_return"]):.2f}%',f'{float(r["sharpe"]):.2f}',f'{100*float(r["max_drawdown"]):.2f}%'] for r in hold]
story += [Paragraph("2. Multi-asset strategy", styles["H1P2"]),
          Paragraph("Trend, carry/proxy, value/proxy, defensive, and composite sleeves share volatility scaling, gross limits, costs, capacity, and delayed execution. The carry sleeve is deliberately sparse: only rates has a direct public yield rather than fabricated cross-asset carry.", styles["BodyP2"]),
          table(sig_table,[55*mm,35*mm,30*mm,35*mm]), Spacer(1,5*mm), chart("01-composite-growth.png",170*mm,88*mm),
          Paragraph("The value proxy leads the holdout, while trend is negative in development and holdout. This is not sufficient evidence of a persistent alpha: the short sample and multiple-testing result argue for caution.", styles["BodyP2"]), PageBreak()]

val = {r["model"]:r for r in rows("energy_validation_model_comparison.csv")}; ho = {r["model"]:r for r in rows("energy_holdout_model_comparison.csv")}
order = ["linear","neso_official","boosted_stumps","technical","naive"]
LABELS = {"linear":"Linear (selected)","neso_official":"NESO official","boosted_stumps":"Boosted stumps","technical":"Technical","naive":"Naive"}
model_table = [["Model","Validation RMSE","Holdout RMSE","Holdout MAE","DM p vs linear"]] + [[LABELS[m],f'{float(val[m]["rmse"]):,.0f}',f'{float(ho[m]["rmse"]):,.0f}',f'{float(ho[m]["mae"]):,.0f}',"-" if m == "linear" else fmt_p(float(dm[m]["p_two_sided"]))] for m in order]
story += [Paragraph("3. Energy forecasting and economic signal", styles["H1P2"]),
          Paragraph("The target is next-day GB peak National Demand. Naive, technical, official NESO, and linear baselines precede the single ML challenger: boosted decision stumps. Linear is selected solely on walk-forward validation.", styles["BodyP2"]),
          table(model_table,[42*mm,33*mm,33*mm,33*mm,33*mm]),
          Paragraph("DM: two-sided Diebold-Mariano test on squared holdout errors with Newey-West variance and the Harvey-Leybourne-Newbold correction (scripts/holdout_significance.R). The linear-vs-NESO gap is consistent across validation and holdout but not significant on 285 holdout days.", styles["BodyP2"]), Spacer(1,3*mm), chart("04-reserve-cost.png",170*mm,91*mm),
          Paragraph("Economic usefulness is tested as a peak-risk reserve decision, not a fabricated price trade. A 500 MW block costs GBP 50/MW-day, shortages cost GBP 50,000/day and action changes GBP 1,000. The selected model costs GBP 333,000 on holdout versus GBP 358,000 for NESO and GBP 550,000 for no reserve.", styles["BodyP2"]), PageBreak()]

pdm = {r["sample"]:r for r in rows("energy_pooled_dm_test.csv")}
pooled_table = [["Out-of-sample set","Days","Linear RMSE","NESO RMSE","DM p"]] + [[lab, f'{float(pdm[k]["n"]):.0f}', f'{float(pdm[k]["rmse_linear"]):,.0f}', f'{float(pdm[k]["rmse_neso"]):,.0f}', fmt_p(float(pdm[k]["p_two_sided"]))] for k, lab in [("walk_forward_validation","Walk-forward validation*"),("final_holdout","Final holdout"),("walk_forward_plus_holdout","All out-of-sample days")]]
sens = rows("energy_reserve_sensitivity.csv"); wins = sum(float(r["linear_saving_gbp"]) >= 0 for r in sens)
cov = {(r["model"], r["nominal"]): r for r in rows("energy_interval_coverage.csv")}
c90l, c90n = cov[("linear","0.9")], cov[("neso_official","0.9")]
story += [Paragraph("4. Robustness addendum (no refitting)", styles["H1P2"]),
          Paragraph("Added after the frozen evaluation, this section reuses existing out-of-sample predictions only. No model is refitted and no choice uses holdout outcomes.", styles["BodyP2"]),
          table(pooled_table,[52*mm,22*mm,32*mm,32*mm,36*mm]),
          Paragraph("*Linear was selected on these folds, so this row is selection-biased in its favour. Pooled over all 1,005 out-of-sample days, the correction is significant, but the 285-day holdout alone is underpowered.", styles["BodyP2"]),
          chart("07-energy-regimes.png",170*mm,90*mm),
          Paragraph(f"The gain is concentrated in winter and at weekends, when NESO's error is largest. Ranking days by realised demand suggests NESO is better on the highest-demand days, but that selects on the outcome. On peak days chosen in advance (NESO forecast above its development P90, 73 out-of-sample days), the linear correction beats NESO (RMSE 825 vs 923 MW, from scripts/energy_peak_day_power.R, exploratory and post hoc). The selected model's 90% split-conformal interval covers {100*float(c90l['holdout_coverage']):.1f}% of holdout days and is {100*(1-float(c90l['width_mw'])/float(c90n['width_mw'])):.0f}% narrower than the equivalent NESO interval.", styles["BodyP2"]), PageBreak(),
          chart("08-reserve-sensitivity.png",170*mm,90*mm),
          Paragraph(f"Across 60 cost scenarios (peak threshold, shortage penalty, reserve price), the linear model is at least as cheap as NESO in {wins}. It loses mainly when reserves target the most extreme peaks (P95, 4 holdout days). A risk-aware rule that adds a walk-forward residual quantile to the forecast was tuned on walk-forward data only (median selected) and did not change any holdout decision. Practical reading: the correction is useful for routine and winter planning. Tail reserves need a quantile model.", styles["BodyP2"]), PageBreak()]

fp = {r["model"]: r for r in rows("fresh_2026_point_scores.csv")}
fi = {r["method"]: r for r in rows("fresh_2026_intervals.csv")}
fr = {r["rule"]: r for r in rows("fresh_2026_reserve_decisions.csv")}
fresh_table = [["Pre-registered question", "2026 result", "Verdict"],
    ["Linear correction beats NESO?", f'RMSE {float(fp["linear"]["rmse_mw"]):,.0f} vs {float(fp["neso_official"]["rmse_mw"]):,.0f} MW, DM p = {fmt_p(float(fp["neso_official"]["dm_p_two_sided"]))}', "Not significant"],
    ["Adaptive intervals fix coverage?", f'{100*float(fi["adaptive_conformal_linear_gamma_0.01"]["coverage_90"]):.1f}% vs {100*float(fi["split_conformal_linear"]["coverage_90"]):.1f}% coverage (90% target)', "Yes"],
    ["Newsvendor beats point rule?", f'Cheaper in {fr["newsvendor_conformal_linear"]["scenarios_cheaper_than_point_linear"]} of 60 scenarios, dearer in {fr["newsvendor_conformal_linear"]["scenarios_dearer_than_point_linear"]}', "Yes"]]
story += [Paragraph("5. Fresh 2026 test: probabilistic and decision-aware forecasting", styles["H1P2"]),
          Paragraph("Protocol v2 froze every model, quantile level, interval rule, threshold and cost assumption on 2022-2025 walk-forward data, with stop gates. Quantile regression averaging failed the development gate and is used only inside the newsvendor rule. The 302 scorable days from 1 January to 31 October 2026 were then evaluated once, behind a guard file.", styles["BodyP2"]),
          table(fresh_table, [52*mm, 88*mm, 34*mm]), Spacer(1,4*mm),
          chart("09-fresh-2026.png", 172*mm, 78*mm),
          Paragraph("The point-forecast edge over NESO largely disappeared out of sample. The probabilistic layer held up. Adaptive conformal intervals stayed close to nominal coverage while split conformal drifted down to 79% over the summer. Correction: the adaptive intervals were updated with settled demand that is only published about three weeks later, so their 90.4% is an optimistic upper bound. Protocol v3 studies this gap. The newsvendor rule (procure when P(peak above threshold) exceeds reserve cost / penalty) matched the point rule at the baseline cost ratio of 0.5, and was never dearer elsewhere. In 24 scenarios reserve costs at least as much as the penalty, so never procuring is trivially right. Excluding those, the rule was cheaper in 27 of 36. In this project, deciding with the cost ratio was worth more than a better point forecast.", styles["BodyP2"]), PageBreak()]

ex = rows("execution_shortfall.csv")
ex_table = [["Order","Filled","Unfilled","Shortfall (bps)"]] + [[r["order_type"].upper(),f'{float(r["filled_quantity"]):,.0f}',f'{float(r["unfilled_quantity"]):,.0f}',f'{float(r["shortfall_bps"]):.1f}'] for r in ex]
story += [Paragraph("6. Execution and post-trade analysis", styles["H1P2"]),
          Paragraph("The C++20 simulator covers market, limit, TWAP, and VWAP-style orders with spread, fees, participation, latency, square-root impact, partial fills, fill logs, and implementation shortfall. It is callable from both registered R native code and a dependency-free Python JSON wrapper.", styles["BodyP2"]),
          table(ex_table,[45*mm]*4), Spacer(1,5*mm), chart("06-execution-shortfall.png",170*mm,91*mm),
          Paragraph("Real S&P 500 proxy price bars are used, while volume is explicitly an assumed capacity scenario because FRED provides no executable volume. Favorable market movement can produce negative implementation shortfall. The limit order's better price comes with 25% unfilled quantity.", styles["BodyP2"]), PageBreak()]

story += [Paragraph("7. Risk, statistical discipline, and conclusion", styles["H1P2"]),
          chart("05-drawdown.png",170*mm,88*mm),
          Paragraph("Risk outputs include gross/net exposure, drawdown, 97.5% expected shortfall, factor attribution, capacity, inverse-volatility and risk-parity weights, constrained mean-variance, and four scenarios. Results are dispersed by calendar year and walk-forward fold.", styles["BodyP2"]),
          Paragraph("Only the registered energy linear-versus-NESO hypothesis survives Benjamini-Hochberg correction (adjusted p = 0.008). Trend, composite improvement, and boosted-stump improvement are rejected and retained in the research log.", styles["Callout"]),
          Paragraph("Conclusion", styles["H2P2"]),
          Paragraph("The platform does what a serious research process should: it rejects weak complexity, quantifies costs and implementation, and preserves uncertainty. It does not establish a robust multi-asset alpha in four years of public proxy data. It does identify a modest, economically interpretable correction to an operational day-ahead demand forecast that remains useful on the final holdout.", styles["BodyP2"]),
          Paragraph("Limitations: public index/yield/spot proxies are not executable total-return instruments. Treasury returns use a duration approximation, volume and reserve costs are scenarios, and revisions and limited regimes constrain external validity. No result is investment advice.", styles["Small"])]

doc = SimpleDocTemplate(str(OUT), pagesize=A4, rightMargin=18*mm, leftMargin=18*mm, topMargin=17*mm, bottomMargin=18*mm, title="Systematic Multi-Asset and Energy Research Lab - Real-Data Paper", author="Systematic Energy Lab")
doc.build(story, onFirstPage=footer, onLaterPages=footer)
print(f"Wrote {OUT}")
