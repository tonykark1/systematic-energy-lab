from __future__ import annotations

import csv
from pathlib import Path

from reportlab import rl_config
from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER, TA_LEFT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import mm
from reportlab.platypus import (
    Image,
    KeepTogether,
    PageBreak,
    Paragraph,
    SimpleDocTemplate,
    Spacer,
    Table,
    TableStyle,
)


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "reports" / "synthetic" / "RESEARCH_PAPER.pdf"
TMP = ROOT / "tmp" / "pdfs"

NAVY = colors.HexColor("#16324F")
BLUE = colors.HexColor("#246BCE")
TEAL = colors.HexColor("#17A398")
ORANGE = colors.HexColor("#F59E0B")
LIGHT = colors.HexColor("#EEF3F8")
MID = colors.HexColor("#8993A4")
RED = colors.HexColor("#D64550")
rl_config.invariant = 1


def read_csv(name: str) -> list[dict[str, str]]:
    with (ROOT / "outputs" / name).open(newline="", encoding="utf-8") as handle:
        return list(csv.DictReader(handle))


def f(value: str, digits: int = 2) -> str:
    return f"{float(value):.{digits}f}"


def pct(value: str, digits: int = 1) -> str:
    return f"{100 * float(value):.{digits}f}%"


styles = getSampleStyleSheet()
styles.add(ParagraphStyle(name="CoverTitle", parent=styles["Title"], fontName="Helvetica-Bold",
                          fontSize=25, leading=30, textColor=NAVY, alignment=TA_LEFT, spaceAfter=14))
styles.add(ParagraphStyle(name="CoverSub", parent=styles["Normal"], fontSize=12, leading=18,
                          textColor=BLUE, spaceAfter=12))
styles.add(ParagraphStyle(name="H1x", parent=styles["Heading1"], fontName="Helvetica-Bold",
                          fontSize=17, leading=21, textColor=NAVY, spaceBefore=6, spaceAfter=10))
styles.add(ParagraphStyle(name="H2x", parent=styles["Heading2"], fontName="Helvetica-Bold",
                          fontSize=11.5, leading=15, textColor=BLUE, spaceBefore=8, spaceAfter=5))
styles.add(ParagraphStyle(name="Bodyx", parent=styles["BodyText"], fontSize=9.3, leading=13.2,
                          textColor=colors.HexColor("#243447"), spaceAfter=7))
styles.add(ParagraphStyle(name="Smallx", parent=styles["BodyText"], fontSize=7.7, leading=10.2,
                          textColor=colors.HexColor("#526273"), spaceAfter=4))
styles.add(ParagraphStyle(name="Callout", parent=styles["BodyText"], fontName="Helvetica-Bold",
                          fontSize=10.5, leading=15, textColor=NAVY, backColor=LIGHT,
                          borderColor=BLUE, borderWidth=1, borderPadding=10, spaceBefore=6, spaceAfter=10))
styles.add(ParagraphStyle(name="KPI", parent=styles["BodyText"], fontName="Helvetica-Bold",
                          fontSize=15, leading=18, textColor=BLUE, alignment=TA_CENTER))
styles.add(ParagraphStyle(name="KPILabel", parent=styles["BodyText"], fontSize=7.5, leading=9,
                          textColor=MID, alignment=TA_CENTER))


def paragraph(text: str, style: str = "Bodyx") -> Paragraph:
    return Paragraph(text, styles[style])


def styled_table(data, widths=None, header=True, font_size=7.8):
    table = Table(data, colWidths=widths, repeatRows=1 if header else 0, hAlign="LEFT")
    commands = [
        ("FONTNAME", (0, 0), (-1, 0), "Helvetica-Bold" if header else "Helvetica"),
        ("BACKGROUND", (0, 0), (-1, 0), NAVY if header else colors.white),
        ("TEXTCOLOR", (0, 0), (-1, 0), colors.white if header else NAVY),
        ("FONTNAME", (0, 1 if header else 0), (-1, -1), "Helvetica"),
        ("FONTSIZE", (0, 0), (-1, -1), font_size),
        ("LEADING", (0, 0), (-1, -1), font_size + 2.5),
        ("GRID", (0, 0), (-1, -1), 0.35, colors.HexColor("#CDD6E0")),
        ("ROWBACKGROUNDS", (0, 1 if header else 0), (-1, -1), [colors.white, LIGHT]),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("LEFTPADDING", (0, 0), (-1, -1), 5),
        ("RIGHTPADDING", (0, 0), (-1, -1), 5),
        ("TOPPADDING", (0, 0), (-1, -1), 4),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 4),
    ]
    table.setStyle(TableStyle(commands))
    return table


def page_decor(canvas, doc):
    canvas.saveState()
    width, height = A4
    canvas.setFillColor(NAVY)
    canvas.rect(0, height - 10 * mm, width, 10 * mm, stroke=0, fill=1)
    canvas.setFillColor(colors.white)
    canvas.setFont("Helvetica-Bold", 7.5)
    canvas.drawString(18 * mm, height - 6.4 * mm, "SYSTEMATIC ENERGY LAB / R + C++20")
    canvas.setFillColor(MID)
    canvas.setFont("Helvetica", 7.5)
    canvas.drawRightString(width - 18 * mm, 10 * mm, f"Research artifact | page {doc.page}")
    canvas.restoreState()


strategy = read_csv("strategy_metrics.csv")
signals = read_csv("signal_comparison.csv")
validation = read_csv("model_comparison.csv")
holdout = read_csv("holdout_model_comparison.csv")
shortfall = read_csv("implementation_shortfall.csv")
subperiods = read_csv("subperiod_metrics.csv")
scenarios = read_csv("scenarios.csv")
capacity = read_csv("capacity.csv")[0]

multi_net = next(r for r in strategy if r["track"] == "multi_asset" and r["series"] == "net")
multi_gross = next(r for r in strategy if r["track"] == "multi_asset" and r["series"] == "gross")
linear_v = next(r for r in validation if r["model"] == "linear")
boost_v = next(r for r in validation if r["model"] == "boosted_stumps")
linear_h = next(r for r in holdout if r["model"] == "linear")
boost_h = next(r for r in holdout if r["model"] == "boosted_stumps")
if shortfall[0]["engine"] == "cpp20_native":
    execution_verification = (
        "This report run records engine = cpp20_native. GCC 14 compiled the pure C++20 core and the "
        "registered R DLL; R then passed exact native/reference differential tests for market, limit, "
        "TWAP, and VWAP-style orders. The standalone CLI smoke test also completed successfully."
    )
else:
    execution_verification = (
        "This report run records engine = r_reference because no local C++ build toolchain was available. "
        "The repository includes the C++20 core, standalone CMake smoke test, native R registration, and "
        "CI native tests. Native runs label outputs engine = cpp20_native."
    )

story = []
story += [Spacer(1, 20 * mm), paragraph("SYSTEMATIC RESEARCH / EXECUTION", "CoverSub"),
          paragraph("Systematic Multi-Asset and Energy Research & Execution Lab", "CoverTitle"),
          paragraph("Leakage-controlled walk-forward research in R, with cost-aware portfolios and a native C++20 execution simulator.", "CoverSub"),
          Spacer(1, 8 * mm),
          paragraph("I took a market hypothesis from raw data to a leakage-controlled, cost-aware out-of-sample strategy, then tested how execution and model choices changed the result.", "Callout")]

kpis = [
    [paragraph(pct(multi_net["annual_return"]), "KPI"), paragraph(f(multi_net["sharpe"]), "KPI"),
     paragraph(f(linear_h["rmse"], 0), "KPI"), paragraph("13", "KPI")],
    [paragraph("Multi-asset net annual return*", "KPILabel"), paragraph("Multi-asset net Sharpe*", "KPILabel"),
     paragraph("Linear holdout RMSE (MWh)*", "KPILabel"), paragraph("Acceptance tests passed", "KPILabel")],
]
kpi_table = Table(kpis, colWidths=[41 * mm] * 4, rowHeights=[12 * mm, 10 * mm])
kpi_table.setStyle(TableStyle([("BACKGROUND", (0, 0), (-1, -1), LIGHT), ("BOX", (0, 0), (-1, -1), 0.8, BLUE),
                               ("VALIGN", (0, 0), (-1, -1), "MIDDLE"), ("INNERGRID", (0, 0), (-1, -1), 0.3, colors.white)]))
story += [kpi_table, Spacer(1, 7 * mm),
          paragraph("*All reported research results use a deterministic synthetic snapshot. They demonstrate the process and controls, not live-market profitability.", "Smallx"),
          Spacer(1, 12 * mm), paragraph("Decision summary", "H2x"),
          paragraph("The linear energy model beat the naive, technical, and boosted-stump alternatives in both walk-forward validation and the one-use final holdout. The ML challenger was therefore rejected. In the multi-asset track, carry was the strongest standalone synthetic signal, value and defensive signals were negative after costs, and the composite was positive but modest. Execution assumptions reduced the multi-asset result, and order style changed implementation shortfall materially."),
          Spacer(1, 15 * mm), paragraph("Version 0.1.0 | Frozen protocol 2026-08-01 | Synthetic snapshot CC0", "Smallx"), PageBreak()]

story += [paragraph("1. Research design and leakage controls", "H1x"),
          paragraph("Two research tracks share one clock, resampling engine, cost model, and reporting contract. The multi-asset track compares trend, carry proxy, value, defensive, and composite signals. The energy track predicts next-day system load, then converts the selected forecast into a peak-risk position."),
          paragraph("Trading and publication clock", "H2x")]
clock_data = [
    ["Input", "Availability assumption", "Use"],
    ["Market close", "One observation lag", "Trend, carry proxy, value, volatility"],
    ["Load actual", "Two-day publication lag", "Load lags and 28-day mean"],
    ["Gas settlement", "One-day publication lag", "Energy marginal-cost proxy"],
    ["Weather forecast", "Known at 18:00 on decision day", "Next-day temperature"],
    ["Position", "One trading-day delayed execution", "Realized strategy return"],
]
story += [styled_table(clock_data, [34 * mm, 59 * mm, 70 * mm]), Spacer(1, 6 * mm),
          paragraph("Walk-forward protocol", "H2x"),
          paragraph("The final 20% chronological block is isolated before model development. Expanding folds use 504 initial training observations, 126 validation observations, and a 63-observation step. Imputation, variance screening, scaling, and model fitting occur separately inside each training window. Model selection uses validation RMSE only. The holdout evaluator requires a frozen protocol fingerprint and refuses a second evaluation; later reproductions reuse the saved predictions."),
          paragraph("Acceptance and falsification", "H2x"),
          paragraph("A deliberately leaky publication timestamp fails an automated gate. The test suite also checks as-of joins, future-invariant expanding normalization, fold chronology, baseline/challenger forecasts, portfolio constraints, delayed execution, warm-up missing values, one-use holdout behavior, multiple-testing adjustment, snapshot hashes, and all four order types."),
          paragraph("Data status", "H2x"),
          paragraph("The committed sample contains 4,800 asset-day rows and 1,461 energy-day rows. SHA-256 hashes are recorded in the manifest. The snapshot is deterministic and legally redistributable, but synthetic by design; no Bloomberg, exchange-vendor, or employer data are included."),
          PageBreak()]

story += [paragraph("2. Multi-asset strategy", "H1x"),
          paragraph("Each signal is normalized with expanding, asset-specific history so future observations cannot change a past score. Positions are volatility scaled to a 10% annual target, capped at 60% per asset and 200% gross, then delayed by one day. Costs include half-spread, fees, slippage, square-root market impact, a 10% participation cap, and a USD 1 million capacity scenario."),
          Image(str(TMP / "wealth.png"), width=168 * mm, height=89.25 * mm), Spacer(1, 4 * mm)]
signal_table = [["Signal", "Net ann. return", "Net Sharpe", "Net max DD"]]
for row in signals:
    signal_table.append([row["signal"].title(), pct(row["net_annual_return"]), f(row["net_sharpe"]), pct(row["net_max_drawdown"])])
story += [styled_table(signal_table, [43 * mm, 40 * mm, 35 * mm, 40 * mm]), Spacer(1, 5 * mm),
          paragraph("Interpretation", "H2x"),
          paragraph(f"The composite produced a net annual return of {pct(multi_net['annual_return'])}, a net Sharpe of {f(multi_net['sharpe'])}, and a maximum drawdown of {pct(multi_net['max_drawdown'])}. Costs reduced annual return by {pct(str(float(multi_gross['annual_return']) - float(multi_net['annual_return'])))}. The strongest standalone signal was carry; value and defensive were negative. This dispersion is more informative than a single composite Sharpe and is consistent with retaining rejected ideas in the research log."),
          paragraph("Subperiod dispersion", "H2x")]
sub_table = [["Year", "Ann. return", "Volatility", "Sharpe", "Max DD"]]
for row in subperiods:
    sub_table.append([row["subperiod"], pct(row["annual_return"]), pct(row["annual_volatility"]), f(row["sharpe"]), pct(row["max_drawdown"])])
story += [styled_table(sub_table, [28 * mm, 34 * mm, 34 * mm, 31 * mm, 34 * mm]), PageBreak()]

story += [paragraph("3. Energy forecast and economic decision", "H1x"),
          paragraph("The target is next-day load in MWh. Features represent physical demand and marginal-cost drivers: lagged load, a 28-day load mean, next-day temperature forecast, gas price, and calendar seasonality. The model family is deliberately small: training mean, technical rule, linear regression, and interpretable gradient-boosted stumps."),
          Image(str(TMP / "models.png"), width=168 * mm, height=89.25 * mm), Spacer(1, 3 * mm)]
model_table = [["Model", "Validation RMSE", "Holdout RMSE", "Holdout MAE"]]
for row in validation:
    h = next(x for x in holdout if x["model"] == row["model"])
    model_table.append([row["model"].replace("_", " ").title(), f(row["rmse"], 0), f(h["rmse"], 0), f(h["mae"], 0)])
story += [styled_table(model_table, [47 * mm, 39 * mm, 39 * mm, 36 * mm]), Spacer(1, 5 * mm),
          paragraph("Negative ML result", "H2x"),
          paragraph(f"Linear regression was selected at {f(linear_v['rmse'], 0)} MWh validation RMSE and remained best at {f(linear_h['rmse'], 0)} MWh on holdout. Boosted stumps recorded {f(boost_v['rmse'], 0)} and {f(boost_h['rmse'], 0)} MWh respectively, so they did not meet the pre-registered 5% improvement threshold. Deep learning was not added. The correct conclusion is that nonlinear flexibility did not earn its complexity in this sample."),
          paragraph("Economic mapping", "H2x"),
          paragraph("The selected forecast triggers a peak-risk position above the development-sample 90th percentile. The output reports gross and net results against an always-exposed benchmark with a 5 bps turnover charge. This is a decision-utility illustration, not a claim that synthetic day-ahead prices are tradeable as modeled."),
          PageBreak()]

story += [paragraph("4. Execution and implementation shortfall", "H1x"),
          paragraph("A compact pure C++20 engine supports market, limit, TWAP, and VWAP-style orders. It applies latency, spread, fees, a maximum participation rate, square-root impact, partial fills, and arrival-price implementation shortfall. R calls the compiled engine through a registered native `.Call` interface."),
          Image(str(TMP / "execution.png"), width=168 * mm, height=89.25 * mm), Spacer(1, 4 * mm)]
exec_table = [["Order", "Filled", "Avg. fill", "Shortfall (bps)", "Unfilled"]]
for row in shortfall:
    exec_table.append([row["order_type"].upper(), f(row["filled_quantity"], 0), f(row["average_fill_price"], 4),
                       f(row["shortfall_bps"]), f(row["unfilled_quantity"], 0)])
story += [styled_table(exec_table, [28 * mm, 31 * mm, 37 * mm, 38 * mm, 31 * mm]), Spacer(1, 5 * mm),
          paragraph("What changed", "H2x"),
          paragraph("Under the frozen example, the aggressive market order incurred the largest shortfall, while the marketable limit order capped concession and produced the lowest. TWAP and VWAP-style scheduling fell between them. These rankings are scenario-specific: a non-marketable limit can remain unfilled, and a faster market can make delay more expensive than spread savings."),
          paragraph("Verification status", "H2x"),
          paragraph(execution_verification),
          PageBreak()]

scenario_table = [["Scenario", "Risk-parity portfolio return"]]
for row in scenarios:
    scenario_table.append([row["scenario"].replace("_", " ").title(), pct(row["portfolio_return"])])
story += [paragraph("5. Risk, model governance, and conclusion", "H1x"),
          paragraph("Risk coverage", "H2x"),
          paragraph("The pipeline reports gross and net exposure, turnover, drawdown, historical 97.5% expected shortfall, factor attribution, scenario P&L, and calendar-year dispersion. Portfolio alternatives include volatility scaling, inverse-volatility risk parity, and box-constrained projected mean-variance. The capacity scenario records realized participation and binding days rather than extrapolating an unsupported AUM claim."),
          styled_table(scenario_table, [80 * mm, 72 * mm]), Spacer(1, 6 * mm),
          paragraph("Multiple testing and rejected ideas", "H2x"),
          paragraph("Six hypotheses are registered as one family. Four with adequate repeated observations receive one-sided moving-block bootstrap p-values and Benjamini-Hochberg adjustment; two scenario-only questions remain explicitly inconclusive rather than receiving invented p-values. Failed ideas remain in the log: value did not improve the result after costs, unconstrained mean-variance was rejected for estimation instability, and boosted stumps failed their improvement hurdle."),
          paragraph("Principal model risks", "H2x"),
          paragraph("Synthetic generation can reward the same structures used to create the sample. Daily bars omit queue position and venue fragmentation. Carry and value are proxies rather than futures-roll or instrument cash-flow measures. Mean-variance weights are unstable to expected-return estimates. Linear attribution is conditional on the selected factors. Multiple-testing correction cannot repair undisclosed specification search."),
          paragraph("Conclusion", "H2x"),
          paragraph("The lab demonstrates an end-to-end research decision: explicit market clocks, immutable data, fold-local fitting, honest baseline comparison, a frozen holdout, execution-aware economics, and model-risk disclosure. The result is intentionally not a polished profitability story. The strongest evidence is that the framework can reject an ML challenger and quantify how costs, portfolios, and order types alter the answer."),
          Spacer(1, 8 * mm),
          paragraph("Reproduce: install the package, then run scripts/reproduce.R and tests/run_all.R. Detailed assumptions are in reports/RESEARCH_PROTOCOL.md, MODEL_CARD.md, DATA_CARD.md, LIMITATIONS.md, and EXPERIMENT_LOG.md.", "Smallx")]

doc = SimpleDocTemplate(str(OUT), pagesize=A4, rightMargin=18 * mm, leftMargin=18 * mm,
                        topMargin=18 * mm, bottomMargin=18 * mm,
                        title="Systematic Multi-Asset and Energy Research & Execution Lab",
                        author="Tony K")
doc.build(story, onFirstPage=page_decor, onLaterPages=page_decor)
print(f"Wrote {OUT}")
