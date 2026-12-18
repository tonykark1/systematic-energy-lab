// Some definitions presupposed by pandoc's typst output.
#let blockquote(body) = [
  #set text( size: 0.92em )
  #block(inset: (left: 1.5em, top: 0.2em, bottom: 0.2em))[#body]
]

#let horizontalrule = [
  #line(start: (25%,0%), end: (75%,0%))
]

#let endnote(num, contents) = [
  #stack(dir: ltr, spacing: 3pt, super[#num], contents)
]

#show terms: it => {
  it.children
    .map(child => [
      #strong[#child.term]
      #block(inset: (left: 1.5em, top: -0.4em))[#child.description]
      ])
    .join()
}

// Some quarto-specific definitions.

#show raw.where(block: true): set block(
    fill: luma(230),
    width: 100%,
    inset: 8pt,
    radius: 2pt
  )

#let block_with_new_content(old_block, new_content) = {
  let d = (:)
  let fields = old_block.fields()
  fields.remove("body")
  if fields.at("below", default: none) != none {
    // TODO: this is a hack because below is a "synthesized element"
    // according to the experts in the typst discord...
    fields.below = fields.below.amount
  }
  return block.with(..fields)(new_content)
}

#let empty(v) = {
  if type(v) == "string" {
    // two dollar signs here because we're technically inside
    // a Pandoc template :grimace:
    v.matches(regex("^\\s*$")).at(0, default: none) != none
  } else if type(v) == "content" {
    if v.at("text", default: none) != none {
      return empty(v.text)
    }
    for child in v.at("children", default: ()) {
      if not empty(child) {
        return false
      }
    }
    return true
  }

}

// Subfloats
// This is a technique that we adapted from https://github.com/tingerrr/subpar/
#let quartosubfloatcounter = counter("quartosubfloatcounter")

#let quarto_super(
  kind: str,
  caption: none,
  label: none,
  supplement: str,
  position: none,
  subrefnumbering: "1a",
  subcapnumbering: "(a)",
  body,
) = {
  context {
    let figcounter = counter(figure.where(kind: kind))
    let n-super = figcounter.get().first() + 1
    set figure.caption(position: position)
    [#figure(
      kind: kind,
      supplement: supplement,
      caption: caption,
      {
        show figure.where(kind: kind): set figure(numbering: _ => numbering(subrefnumbering, n-super, quartosubfloatcounter.get().first() + 1))
        show figure.where(kind: kind): set figure.caption(position: position)

        show figure: it => {
          let num = numbering(subcapnumbering, n-super, quartosubfloatcounter.get().first() + 1)
          show figure.caption: it => {
            num.slice(2) // I don't understand why the numbering contains output that it really shouldn't, but this fixes it shrug?
            [ ]
            it.body
          }

          quartosubfloatcounter.step()
          it
          counter(figure.where(kind: it.kind)).update(n => n - 1)
        }

        quartosubfloatcounter.update(0)
        body
      }
    )#label]
  }
}

// callout rendering
// this is a figure show rule because callouts are crossreferenceable
#show figure: it => {
  if type(it.kind) != "string" {
    return it
  }
  let kind_match = it.kind.matches(regex("^quarto-callout-(.*)")).at(0, default: none)
  if kind_match == none {
    return it
  }
  let kind = kind_match.captures.at(0, default: "other")
  kind = upper(kind.first()) + kind.slice(1)
  // now we pull apart the callout and reassemble it with the crossref name and counter

  // when we cleanup pandoc's emitted code to avoid spaces this will have to change
  let old_callout = it.body.children.at(1).body.children.at(1)
  let old_title_block = old_callout.body.children.at(0)
  let old_title = old_title_block.body.body.children.at(2)

  // TODO use custom separator if available
  let new_title = if empty(old_title) {
    [#kind #it.counter.display()]
  } else {
    [#kind #it.counter.display(): #old_title]
  }

  let new_title_block = block_with_new_content(
    old_title_block, 
    block_with_new_content(
      old_title_block.body, 
      old_title_block.body.body.children.at(0) +
      old_title_block.body.body.children.at(1) +
      new_title))

  block_with_new_content(old_callout,
    block(below: 0pt, new_title_block) +
    old_callout.body.children.at(1))
}

// 2023-10-09: #fa-icon("fa-info") is not working, so we'll eval "#fa-info()" instead
#let callout(body: [], title: "Callout", background_color: rgb("#dddddd"), icon: none, icon_color: black) = {
  block(
    breakable: false, 
    fill: background_color, 
    stroke: (paint: icon_color, thickness: 0.5pt, cap: "round"), 
    width: 100%, 
    radius: 2pt,
    block(
      inset: 1pt,
      width: 100%, 
      below: 0pt, 
      block(
        fill: background_color, 
        width: 100%, 
        inset: 8pt)[#text(icon_color, weight: 900)[#icon] #title]) +
      if(body != []){
        block(
          inset: 1pt, 
          width: 100%, 
          block(fill: white, width: 100%, inset: 8pt, body))
      }
    )
}



#let article(
  title: none,
  subtitle: none,
  authors: none,
  date: none,
  abstract: none,
  abstract-title: none,
  cols: 1,
  margin: (x: 1.25in, y: 1.25in),
  paper: "us-letter",
  lang: "en",
  region: "US",
  font: "linux libertine",
  fontsize: 11pt,
  title-size: 1.5em,
  subtitle-size: 1.25em,
  heading-family: "linux libertine",
  heading-weight: "bold",
  heading-style: "normal",
  heading-color: black,
  heading-line-height: 0.65em,
  sectionnumbering: none,
  toc: false,
  toc_title: none,
  toc_depth: none,
  toc_indent: 1.5em,
  doc,
) = {
  set page(
    paper: paper,
    margin: margin,
    numbering: "1",
  )
  set par(justify: true)
  set text(lang: lang,
           region: region,
           font: font,
           size: fontsize)
  set heading(numbering: sectionnumbering)
  if title != none {
    align(center)[#block(inset: 2em)[
      #set par(leading: heading-line-height)
      #if (heading-family != none or heading-weight != "bold" or heading-style != "normal"
           or heading-color != black or heading-decoration == "underline"
           or heading-background-color != none) {
        set text(font: heading-family, weight: heading-weight, style: heading-style, fill: heading-color)
        text(size: title-size)[#title]
        if subtitle != none {
          parbreak()
          text(size: subtitle-size)[#subtitle]
        }
      } else {
        text(weight: "bold", size: title-size)[#title]
        if subtitle != none {
          parbreak()
          text(weight: "bold", size: subtitle-size)[#subtitle]
        }
      }
    ]]
  }

  if authors != none {
    let count = authors.len()
    let ncols = calc.min(count, 3)
    grid(
      columns: (1fr,) * ncols,
      row-gutter: 1.5em,
      ..authors.map(author =>
          align(center)[
            #author.name \
            #author.affiliation \
            #author.email
          ]
      )
    )
  }

  if date != none {
    align(center)[#block(inset: 1em)[
      #date
    ]]
  }

  if abstract != none {
    block(inset: 2em)[
    #text(weight: "semibold")[#abstract-title] #h(1em) #abstract
    ]
  }

  if toc {
    let title = if toc_title == none {
      auto
    } else {
      toc_title
    }
    block(above: 0em, below: 2em)[
    #outline(
      title: toc_title,
      depth: toc_depth,
      indent: toc_indent
    );
    ]
  }

  if cols == 1 {
    doc
  } else {
    columns(cols, doc)
  }
}

#set table(
  inset: 6pt,
  stroke: none
)
#import "@preview/fontawesome:0.1.0": *

#show: doc => article(
  title: [Correcting the National Water Model for high-flow decisions],
  subtitle: [1-7 day probabilistic post-processing at 42 U.S. river gauges, with a cost-loss test of protective action],
  authors: (
    ( name: [systematic-energy-lab · river\_flood track],
      affiliation: [],
      email: [] ),
    ),
  date: [2026-12-18],
  margin: (x: 1.8cm,y: 1.8cm,),
  paper: "a4",
  toc: true,
  toc_title: [Table of contents],
  toc_depth: 3,
  cols: 1,
  doc,
)

#block[
#callout(
body: 
[
- #strong[Forecast skill: yes, but mostly from information the official forecast ignores.] The corrected forecast (quantile regression on NWM + latest observations) cuts the log-flow CRPS by #strong[73% versus the official NWM] and 55% versus the NWM with error dressing over the one-shot holdout (Oct 2025 - Aug 2026, 42 gauges, 89,663 pairs). But plain #strong[dressed persistence already gets 70%];. Against that hard benchmark the gain is #strong[6-10% CRPS per lead, significant at every lead after BH correction];. That is the honest incremental contribution.
- #strong[Flood-threshold probabilities: clearly better than NWM, barely better than persistence.] Brier skill for the station-Q99 event is +25% to +62% versus the official NWM (all leads significant) but only −1% to +12% versus persistence (significant at days 6-7 only).
- #strong[Calibration is good without tricks.] The 90% intervals cover 90.1% in the holdout. Adaptive conformal recalibration was not needed there; it repaired under-coverage (86.9% → 89.5%) after the NWM v3.1 upgrade.
- #strong[Decision value: negative result at the operational lead.] For a deploy-if-P\>C/L barrier rule at day 3, the probabilistic rule does #strong[not] beat the same costs applied to the official NWM’s own "forecast above Q99" signal (differences not significant except at C/L = 0.5). At day 5 the official signal is significantly better for C/L ≤ 0.1. The rule beats NWM + dressing at almost every cost ratio, and beats the official signal at day 1 and in the post-upgrade (v3.1) fresh period for C/L ≥ 0.1.
- #strong[The peaks-over-threshold (GPD) tail added nothing] (same CRPS and Brier, ξ ≈ 0.15-0.19). #strong[Verdict: a solid, cheap, well-calibrated post-processor whose CRPS gains are real but small over persistence. It is not a demonstrated improvement in protective-action decisions over the raw NWM at 3-5 day leads.]

]
, 
title: 
[
Bottom line
]
, 
background_color: 
rgb("#dae6fb")
, 
icon_color: 
rgb("#0758E5")
, 
icon: 
fa-info()
)
]
#block[
#heading(
level: 
2
, 
numbering: 
none
, 
[
Key numbers
]
)
]
#table(
  columns: 2,
  align: (auto,auto,),
  table.header([Measure (holdout Oct 2025 - Aug 2026, NWM v3.0, 42 gauges, leads 1-7)], [Value],),
  table.hline(),
  [Forecast-observation pairs per method], [89,663],
  [CRPS skill of corrected forecast vs official NWM], [73%],
  [CRPS skill vs NWM + error dressing], [55%],
  [CRPS skill vs persistence + dressing (hardest benchmark)], [9%],
  [Brier skill, Q99 exceedance, vs official NWM], [37%],
  [Brier skill, Q99 exceedance, vs persistence], [6%],
  [Confirmatory DM tests significant after BH (5%)], [37 of 42],
  [90% interval coverage: QRA / ACI-recalibrated], [90.1% / 89.7%],
  [Fresh check (NWM v3.1, Aug-Dec 2026): CRPS skill vs NWM / vs persistence], [74% / 11%],
)
= Question and decision
<question-and-decision>
#strong[Question.] The U.S. National Water Model (NWM) issues a 10-day deterministic streamflow forecast for 2.7 million river reaches every six hours. Can a leakage-controlled statistical correction of that forecast give better #emph[probabilistic] 1-7 day forecasts of high flow at gauged rivers, and does a cost-loss protective-action rule built on it beat the same rule built on the raw forecast?

#strong[Decision.] Each morning at 07:00 UTC, after the 00Z NWM run is published, an operator decides gauge by gauge whether to deploy temporary flood barriers / pre-position crews for day #emph[d+L];. Deploying costs #emph[C];; not deploying when flow exceeds the station’s Q99 costs #emph[L];. The optimal rule is newsvendor: act when P(exceed) \> C/L. Value is measured by Richardson’s relative economic value V (0 = always use climatology, 1 = perfect foresight) over C/L from 0.02 to 0.5.

= Data and timing
<data-and-timing>
#figure([
#box(image("river_flood_report_files/figure-typst/fig-timing-output-1.png"))
], caption: figure.caption(
position: bottom, 
[
Information timing for one issue day (top) and the sample split (bottom). Every feature carries a publication stamp checked against the 07:00 decision time.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)
<fig-timing>


- #strong[Operational forecast];: NWM v3.0 (v3.1 from 2026-08-18) medium-range deterministic member, 00Z cycle, read #strong[as issued] from NOAA’s public archive on Google Cloud; lead days 1-7 at the 00Z valid hour. Only the streamflow chunk of each file was transferred (HTTP range reads).
- #strong[Observations];: USGS instantaneous discharge (hourly means at the valid hour); 1994-2023 daily values only to set thresholds (Q95/Q99) and gauge flashiness #strong[before] the sample starts.
- #strong[Panel];: 42 gauges, 2,000-40,000 km², 17 HUC2 regions, chosen by a seeded, outcome-blind rule (3 per region after data-availability screening). Gauge-to-reach mapping is the NWM’s own crosswalk.
- Full provenance, hashes and screening: `DATA_CARD.md`.

#figure([
#box(image("river_flood_report_files/figure-typst/fig-map-output-1.png"))
], caption: figure.caption(
position: bottom, 
[
Gauges coloured by holdout CRPS skill of the corrected forecast versus dressed persistence (green = better than persistence). Marker size = drainage area.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)
<fig-map>


= Protocol
<protocol>
+ #strong[Target] z = log(Q at d+L) − log(Q observed at issue); scored back in log-flow, so the CRPS is a relative error and gauges of different size pool cleanly.
+ #strong[Six pre-specified methods] (small set, to limit selection bias): the official NWM; NWM with empirical error dressing; dressed persistence; QRA on the NWM signal only; QRA with NWM signal, recent realised NWM error, initial-state mismatch, observed trend, season and pre-sample flashiness ("full"); the full QRA with a generalised Pareto upper tail fitted by peaks-over-threshold above the conditional 90% quantile.
+ #strong[Walk-forward];: monthly refits on an expanding window; a row enters training only after its target is observed (lead-L embargo). WY2024 = initial window; WY2025 = 12 dev folds.
+ #strong[Selection] (rules frozen before the dev run): lowest dev CRPS → primary forecast (full QRA); lowest dev Brier for Q99 → exceedance model (NWM-only QRA). Protocol hashed; holdout run once behind a guard file. After dev showed persistence beats the dressed NWM, persistence was added to the confirmatory benchmarks #strong[before] the holdout (logged).
+ #strong[Tests];: Diebold-Mariano on the cross-gauge mean loss per issue date (one cluster = one date, Newey-West lag ≥ lead); Benjamini-Hochberg over the 42 confirmatory holdout tests; model confidence set over all six methods. Statistical significance is reported separately from the decision value.

= Results
<results>
== Forecast skill versus the official and benchmark forecasts
<forecast-skill-versus-the-official-and-benchmark-forecasts>
#figure([
#box(image("river_flood_report_files/figure-typst/fig-skill-output-1.png"))
], caption: figure.caption(
position: bottom, 
[
Holdout CRPS (log-flow) by lead day. Lower is better. Dashed lines: development period.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)
<fig-skill>


Open markers: not significant after BH correction.

#figure([
#table(
  columns: 9,
  align: (auto,auto,auto,auto,auto,auto,auto,auto,auto,),
  table.header([Method], [CRPS], [Upper-tail QS], [MAE median], [Cov. 80%], [Cov. 90%], [Brier Q99], [CRPSS vs NWM], [BSS vs NWM],),
  table.hline(),
  [NWM + error dressing], [0.362], [0.180], [0.599], [78.0%], [88.3%], [0.0065], [39.9%], [7.4%],
  [NWM (official, deterministic)], [0.601], [0.490], [0.601], [0.0%], [0.0%], [0.0070], [0.0%], [0.0%],
  [Persistence + dressing], [0.178], [0.126], [0.273], [80.6%], [90.6%], [0.0047], [70.4%], [32.7%],
  [QRA on NWM only], [0.175], [0.122], [0.273], [80.1%], [90.2%], [0.0044], [70.9%], [36.9%],
  [QRA, full (primary)], [0.163], [0.107], [0.267], [80.7%], [90.1%], [0.0043], [73.0%], [38.2%],
  [QRA full + GPD tail], [0.163], [0.108], [0.267], [80.7%], [90.1%], [0.0043], [72.9%], [38.1%],
)
], caption: figure.caption(
position: top, 
[
Headline holdout results (all leads pooled). CRPS and quantile-tail scores in log-flow units; Brier for the station-Q99 event.
]), 
kind: "quarto-float-tbl", 
supplement: "Table", 
)
<tbl-head>


#figure([
#table(
  columns: 8,
  align: (auto,auto,auto,auto,auto,auto,auto,auto,),
  table.header(table.cell(align: right)[], table.cell(align: right)[day 1], table.cell(align: right)[day 2], table.cell(align: right)[day 3], table.cell(align: right)[day 4], table.cell(align: right)[day 5], table.cell(align: right)[day 6], table.cell(align: right)[day 7],
    table.cell(align: right)[test], table.cell(align: right)[], table.cell(align: right)[], table.cell(align: right)[], table.cell(align: right)[], table.cell(align: right)[], table.cell(align: right)[], table.cell(align: right)[],),
  table.hline(),
  table.cell(align: horizon)[Brier Q99 (NWM-only QRA) vs NWM (official, deterministic)], [+62%], [+47%], [+39%], [+35%], [+29%], [+31%], [+25%],
  table.cell(align: horizon)[Brier Q99 (NWM-only QRA) vs NWM + error dressing], [+62%], [+44%], [+31%], [+27%], [+22%], [+22%], [+24%],
  table.cell(align: horizon)[Brier Q99 (NWM-only QRA) vs Persistence + dressing], [+1% (ns)], [-1% (ns)], [-1% (ns)], [+5% (ns)], [+7% (ns)], [+10%], [+12%],
  table.cell(align: horizon)[CRPS (full QRA) vs NWM (official, deterministic)], [+84%], [+78%], [+74%], [+71%], [+70%], [+68%], [+67%],
  table.cell(align: horizon)[CRPS (full QRA) vs NWM + error dressing], [+75%], [+65%], [+57%], [+52%], [+49%], [+46%], [+45%],
  table.cell(align: horizon)[CRPS (full QRA) vs Persistence + dressing], [+6%], [+7%], [+8%], [+9%], [+10%], [+10%], [+10%],
)
], caption: figure.caption(
position: top, 
[
Confirmatory Diebold-Mariano tests, holdout. Skill = 1 − loss(primary)/loss(reference); p-values HAC, clustered by issue date; BH over all 42 tests.
]), 
kind: "quarto-float-tbl", 
supplement: "Table", 
)
<tbl-dm>


#figure([
#table(
  columns: 4,
  align: (auto,auto,auto,auto,),
  table.header([period], [dev], [holdout], [fresh],
    [Method], [~], [~], [~],),
  table.hline(),
  [NWM (official, deterministic)], [0.000], [0.000], [0.000],
  [NWM + error dressing], [0.000], [0.000], [0.000],
  [Persistence + dressing], [0.000], [0.000], [0.000],
  [QRA full + GPD tail], [0.000], [0.003], [1.000],
  [QRA on NWM only], [0.000], [0.000], [0.000],
  [QRA, full (primary)], [1.000], [1.000], [0.864],
)
], caption: figure.caption(
position: top, 
[
Model confidence set (90%), daily mean CRPS, all leads pooled. Methods with p ≥ 0.10 are in the set of best models.
]), 
kind: "quarto-float-tbl", 
supplement: "Table", 
)
<tbl-mcs>


== Calibration and interval coverage
<calibration-and-interval-coverage>
#figure([
#box(image("river_flood_report_files/figure-typst/fig-cal-output-1.png"))
], caption: figure.caption(
position: bottom, 
[
Left: reliability of Q99-exceedance probabilities (holdout; bubble area = number of forecasts). Right: 90% interval coverage by lead; ACI = adaptive conformal recalibration with outcomes fed back after L days.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)
<fig-cal>


== Skill by gauge and region
<skill-by-gauge-and-region>
#figure([
#box(image("river_flood_report_files/figure-typst/fig-site-output-1.png"))
], caption: figure.caption(
position: bottom, 
[
Holdout CRPS skill of the corrected forecast per gauge, versus the official NWM (black) and versus dressed persistence (orange), sorted. Gains concentrate where the NWM is most biased.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)
<fig-site>


#figure([
#table(
  columns: 5,
  align: (auto,auto,auto,auto,auto,),
  table.header([~], table.cell(colspan: 2)[qss\_vs\_raw], table.cell(colspan: 2)[qss\_vs\_dressed],
    [period], [holdout], [fresh], [holdout], [fresh],
    [slice], [~], [~], [~], [~],),
  table.hline(),
  [all], [73.0%], [73.6%], [55.1%], [57.0%],
  [drainage \< median], [72.2%], [72.6%], [55.2%], [54.9%],
  [drainage \>= median], [73.9%], [74.3%], [54.9%], [58.6%],
  [flashiness top tercile], [67.8%], [63.7%], [48.5%], [41.8%],
  [flashiness bottom 2/3], [76.8%], [79.5%], [60.3%], [66.4%],
  [season Dec-May], [73.3%], [64.4%], [56.0%], [40.8%],
  [season Jun-Nov], [72.6%], [74.3%], [54.0%], [58.3%],
  [target approved], [70.3%], [79.1%], [51.3%], [63.7%],
  [target provisional], [78.1%], [72.3%], [62.6%], [55.6%],
  [NWM forecast high (f \> Q95 thr)], [69.1%], [83.2%], [43.9%], [71.8%],
)
], caption: figure.caption(
position: top, 
[
Robustness slices: skill of the primary forecast (CRPS) and the exceedance model (Brier Q99) versus dressed NWM, holdout and fresh v3.1 period.
]), 
kind: "quarto-float-tbl", 
supplement: "Table", 
)
<tbl-rob>


== Decision value of protective action
<decision-value-of-protective-action>
#figure([
#box(image("river_flood_report_files/figure-typst/fig-value-output-1.png"))
], caption: figure.caption(
position: bottom, 
[
Relative economic value of a deploy-if-P\>C/L rule for the station-Q99 event, holdout. Day 3 is the headline (barrier deployment lead). Official NWM rule: deploy when its single forecast exceeds Q99.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)
<fig-value>


#figure([
#table(
  columns: 9,
  align: (auto,auto,auto,auto,auto,auto,auto,auto,auto,),
  table.header([~], [V NWM (official, deterministic)], [V Persistence + dressing], [V QRA on NWM only], [p\_vs\_raw], [dV\_vs\_raw\_lo], [dV\_vs\_raw\_hi], [action\_rate], [event\_rate],
    [cost\_loss], [~], [~], [~], [~], [~], [~], [~], [~],),
  table.hline(),
  [0.020000], [0.631], [0.494], [0.516], [0.257], [-0.271], [0.055], [0.153], [0.005],
  [0.050000], [0.615], [0.566], [0.603], [0.911], [-0.141], [0.158], [0.046], [0.005],
  [0.100000], [0.586], [0.582], [0.489], [0.189], [-0.213], [0.022], [0.021], [0.005],
  [0.200000], [0.520], [0.605], [0.562], [0.579], [-0.058], [0.164], [0.007], [0.005],
  [0.300000], [0.442], [0.563], [0.506], [0.348], [-0.047], [0.162], [0.005], [0.005],
  [0.500000], [0.228], [0.439], [0.439], [0.048], [0.065], [0.496], [0.004], [0.005],
)
], caption: figure.caption(
position: top, 
[
Day-3 decision results, holdout. Expense per gauge-day in loss units (L = 1). p-values: moving-block bootstrap on daily expense differences of the QRA rule; the 90% interval is a block-bootstrap interval for V(QRA) − V(official NWM).
]), 
kind: "quarto-float-tbl", 
supplement: "Table", 
)
<tbl-dec>


== Fresh data: does the correction survive the NWM v3.1 upgrade?
<fresh-data-does-the-correction-survive-the-nwm-v3.1-upgrade>
#figure([
#box(image("river_flood_report_files/figure-typst/fig-fresh-output-1.png"))
], caption: figure.caption(
position: bottom, 
[
CRPS by lead: holdout (NWM v3.0) versus fresh period (NWM v3.1, Aug-Dec 2026). The v3.1 upgrade assimilates USGS observations into the start of the forecast; the official NWM gets much closer to observations at short leads.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)
<fig-fresh>


== An example
<an-example>
#figure([
#box(image("river_flood_report_files/figure-typst/fig-example-output-1.png"))
], caption: figure.caption(
position: bottom, 
[
Day-3 forecasts at the holdout gauge with the most Q99 exceedances: observed flow, official NWM, corrected median and 5-95% band, and the station Q99 threshold.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)
<fig-example>


= Robustness and the tail model
<robustness-and-the-tail-model>
- #strong[Every gauge improves versus the official NWM] (42/42; median CRPS skill 64%). 41/42 improve versus the NWM with error dressing. The gains are largest in the arid and regulated West (HUC2 13-17: 68-90% versus the official NWM), where the NWM is most biased. They are smallest in the Mid-Atlantic and Tennessee (HUC2 02, 06: 2-18% versus dressing).
- #strong[Slices] (table above): skill versus the dressed NWM is 49-63% in every slice: drainage size, flashiness, season, approved versus provisional targets, and days when the NWM itself forecasts high flow (44%). The Brier gain versus the dressed NWM is positive in every holdout slice except HUC2 15 (Lower Colorado, very few events). In the fresh period it is also negative in HUC2 08 and 11, so regional event-probability claims are not robust.
- #strong[Vintage];: skill is similar on approved and provisional targets (51% versus 63%), so the use of revised USGS data is unlikely to drive the result.
- #strong[NWM v3.1 (fresh period, Aug-Dec 2026)];: the ranking is unchanged and the CRPS gain over persistence is larger (7-13%). The upgrade did #emph[not] make the official forecast better at these gauges in this window (CRPS 0.68 versus 0.60). The windows differ in season (late summer and autumn versus a full water year), so this is not a version comparison. QRA interval coverage fell to 86.9% (feature drift: the volatility of NWM-implied changes rose \~20%), and ACI restored it.
- #strong[Model confidence set];: the full QRA is the only member of the 90% MCS in dev and holdout. In the fresh period it shares the set with its GPD-tail variant.
- #strong[Decision value with the climatology base rate taken from dev] becomes unstable when the event rate shifts (the fresh period has 1.1% versus 0.7%). V values below −1 at high C/L in the fresh period reflect a near-zero denominator, not catastrophic decisions. The expense comparisons and their p-values are the robust quantities.
- #strong[Hydrology convention (context only)];: median gauge KGE (flow units, day 1-7 pooled) rises from 0.43 (NWM) to 0.71 (corrected median) in the holdout. Median NSE rises from 0.19 to 0.46.
- #strong[Selection bias];: six methods were compared and two were selected on dev by rules frozen in advance. The holdout claims concern only those two. The persistence benchmark was added before the holdout run, after dev showed that it dominates the dressed NWM (logged). There is no further tuning.

#figure([
#table(
  columns: 7,
  align: (auto,auto,auto,auto,auto,auto,auto,),
  table.header(table.cell(align: left)[], table.cell(align: left, colspan: 3)[sigma], table.cell(align: left, colspan: 3)[xi],
    table.cell(align: left)[period], table.cell(align: left)[dev], table.cell(align: left)[fresh], table.cell(align: left)[holdout], table.cell(align: left)[dev], table.cell(align: left)[fresh], table.cell(align: left)[holdout],
    table.cell(align: right)[lead], table.cell(align: right)[], table.cell(align: right)[], table.cell(align: right)[], table.cell(align: right)[], table.cell(align: right)[], table.cell(align: right)[],),
  table.hline(),
  table.cell(align: horizon)[1], [1.167], [1.174], [1.196], [0.238], [0.282], [0.245],
  table.cell(align: horizon)[2], [0.930], [1.015], [1.002], [0.223], [0.156], [0.160],
  table.cell(align: horizon)[3], [0.815], [0.877], [0.850], [0.256], [0.225], [0.236],
  table.cell(align: horizon)[4], [0.771], [0.823], [0.795], [0.181], [0.149], [0.163],
  table.cell(align: horizon)[5], [0.727], [0.790], [0.771], [0.174], [0.123], [0.130],
  table.cell(align: horizon)[6], [0.762], [0.802], [0.786], [0.136], [0.099], [0.109],
  table.cell(align: horizon)[7], [0.753], [0.796], [0.774], [0.124], [0.064], [0.093],
)
], caption: figure.caption(
position: top, 
[
GPD tail parameters (standardised exceedances above the conditional 90% quantile), median across refits.
]), 
kind: "quarto-float-tbl", 
supplement: "Table", 
)
<tbl-gpd>


= What is new versus the literature
<what-is-new-versus-the-literature>
#table(
  columns: (33.33%, 33.33%, 33.33%),
  align: (auto,auto,auto,),
  table.header([Strand], [What it established], [What this study adds (and does not)],),
  table.hline(),
  [Quantile-regression post-processing of hydrological forecasts: Weerts, Winsemius & Verkade (2011, #emph[HESS] 15, 255-265); López López et al.~(2014, #emph[HESS] 18, 3411-3428)], [Linear QR on the deterministic forecast gives a simple, robust predictive distribution], [Same tool, applied to the #emph[operational] NWM at 42 CONUS gauges with a one-shot holdout. It adds features available at issue time (recent realised NWM error, initial-state mismatch) and a dressed-persistence benchmark, which shows that much of the "post-processing skill" is persistence. This is incremental, not new methodology.],
  [NWM post-processing with ML: Frame et al.~(2021, #emph[JAWRA] 57, 885-905)], [LSTMs improve NWM #emph[retrospective/simulation] NSE (0.62 → 0.73-0.75 median, 531 basins)], [Here the input is the #emph[as-issued medium-range forecast] (lead 1-7), scored probabilistically with significance tests and a decision layer. It does not try deep learning: the linear QR is already well calibrated, and the remaining gap is small.],
  [GloFAS skill and headline-score practice: Alfieri et al.~(2013, #emph[HESS] 17, 1161-1175); Harrigan et al.~(2023, #emph[HESS] 27, 1-19)], [Global ensemble forecasts are skilful against persistence/climatology in most catchments; skill is reported per station as CRPSS by lead], [This study borrows the persistence benchmark and per-gauge, per-lead CRPSS reporting. It reaches the same message: persistence is the benchmark to beat at short leads.],
  [Proper scoring and evaluation of extremes: Gneiting & Raftery (2007, #emph[JASA] 102, 359-378); Lerch et al.~(2017, #emph[Stat. Sci.] 32, 106-127)], [Use proper scores; do not evaluate only on observed extremes], [Tail skill uses a proper upper-quantile score and the Brier score for threshold exceedance, not outcome-conditioned scores],
  [Forecast value: Richardson (2000, #emph[QJRMS] 126, 649-668)], [Relative economic value over cost/loss ratios], [The cost-loss analysis shows that better probabilistic scores did #strong[not] translate into better barrier decisions at days 3-5 relative to the deterministic NWM’s own threshold signal. This negative result is the most decision-relevant finding.],
  [Online calibration: Gibbs & Candès (2021, NeurIPS)], [Adaptive conformal inference keeps long-run coverage under shift], [Applied with a delayed-feedback regime (outcome known L days later). It is not needed under a stable model, but it repairs coverage after an operational model upgrade.],
  [Forecast comparison: Hansen, Lunde & Nason (2011, #emph[Econometrica] 79, 453-497)], [Model confidence set], [Used with date-clustered loss differentials, standard in financial econometrics and rare in hydrological verification],
)
Citations were checked via web search (OpenAlex/Crossref are blocked in this environment). Every reference above was matched to its journal page or DOI landing page. I do not cite an NWM medium-range post-processing paper with lead-time skill numbers, because I could not verify one.

= Limitations
<limitations>
+ #strong[The event is a high-flow percentile, not an NWS flood category.] Station Q99 of daily flow (1994-2023) was exceeded at 0.55% of 00Z gauge-days in the holdout, about 70 event gauge-days per lead, and fewer independent events because exceedances cluster in time and space. Event-level power is low, so Brier differences versus persistence are mostly not significant.
+ #strong[Daily 00Z snapshots] of an hourly forecast miss intra-day peaks. Flashy basins are underrepresented by design (drainage ≥ 2,000 km²).
+ #strong[Observation vintage];: USGS values are today’s revised or approved values, not the real-time ones. Robustness by approval status shows no material effect, but real-time skill could be slightly lower.
+ #strong[Deterministic member only];: the NWM medium-range ensemble (members 2-6) was not used. An ensemble-based exceedance probability might beat both the raw and corrected deterministic rules. This is the most important follow-up.
+ #strong[Fresh window is short and seasonal] (Aug-Dec 2026), so the v3.1 results are indicative only.
+ #strong[Costs are stylised] (C/L grid, no switching cost, gauges treated independently). Real barrier deployment has fixed mobilisation costs and spatially correlated decisions.
+ #strong[Pooled linear QR across gauges];: gauge heterogeneity enters only through features (flashiness, recent error). Gauge-specific models were not tried, to keep the method set small.
+ #strong[Regulated rivers stay in the panel.] Part of the correction learns reservoir operations that the NWM does not model, and could break if operations change.

= Reproducibility appendix
<reproducibility-appendix>
```
R CMD INSTALL .                                   # shared package (R/), incl. new R/extremes.R
python3 -I domains/river_flood/scripts/01_select_sites.py domains/river_flood
python3 -I domains/river_flood/scripts/02_download_nwm.py domains/river_flood 2023-10-01 2026-12-10 32
python3 -I domains/river_flood/scripts/03_download_usgs.py domains/river_flood 2026-12-18
Rscript domains/river_flood/scripts/04_build_panel.R domains/river_flood         # panel + SHA-256 manifest
Rscript domains/river_flood/tests/test_river_flood.R domains/river_flood         # deterministic tests
Rscript domains/river_flood/scripts/05_dev_walkforward.R domains/river_flood gate # validation gate
Rscript domains/river_flood/scripts/05_dev_walkforward.R domains/river_flood full # dev + freeze
Rscript domains/river_flood/scripts/06_holdout_fresh.R domains/river_flood       # one-shot holdout + fresh
Rscript domains/river_flood/scripts/07_analysis.R domains/river_flood            # tables
quarto render domains/river_flood/reports/river_flood_report.qmd                 # HTML + PDF
```

Frozen protocol fingerprint `6571093a8a98c2ad88695ba96981eb72` (`outputs/protocol_frozen.txt`); holdout guard `outputs/holdout_guard.txt`. Shared-package functions reused: `walk_forward`-style expanding refits, `protocol_fingerprint`, `evaluate_holdout_once`, `assert_point_in_time`, `fit_quantile_linear`/`qra_predict`, `conformal_quantiles`, `adaptive_conformal_feedback`, `prob_exceed`, `newsvendor_action`, `giacomini_white`, `model_confidence_set`, `moving_block_p_value`, `feature_drift_report`, plus new additive `fit_gpd`, `qgpd`, `sgpd`, `gpd_tail_quantiles`, `prob_exceed_gpd`, `quantile_score_rows`, `brier_score`, `reliability_table`, `cost_loss_expense`, `sha256_file` (tests in `tests/run_all.R`).

Data: NOAA National Water Model operational output (public domain, NOAA Open Data Dissemination); USGS National Water Information System (public domain).
