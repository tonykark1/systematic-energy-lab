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
  title: [Can the CDC FluSight ensemble be recalibrated?],
  subtitle: [Leakage-controlled post-processing of weekly influenza hospital-admission forecasts, 2023-24 to 2026-27],
  authors: (
    ( name: [systematic-energy-lab, flu track],
      affiliation: [],
      email: [] ),
    ),
  date: [2026-12-18],
  margin: (x: 1.8cm,y: 1.8cm,),
  paper: "a4",
  fontsize: 9.5pt,
  sectionnumbering: "1.1.a",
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
#strong[No.] The recalibrations here do not significantly improve the FluSight ensemble. The best method, split-conformal CQR, cut WIS by 2.7% on the one-shot 2025-26 holdout. No horizon is significant (p ≥ 0.44; Holm-adjusted p = 1). It also fixes the ensemble’s under-coverage: 90% interval coverage rises from 0.86 to 0.93. In the first ten rounds of 2026-27 it is 7% worse, because it widens intervals that early in the season were already too wide. The surge-bed decision rule built on CQR costs 14-27% less than the ensemble rule when shortages are expensive (p/c = 50), but this is not significant (p ≈ 0.4-0.5) and reverses in the fresh season.

]
, 
title: 
[
Verdict
]
, 
background_color: 
rgb("#f7dddc")
, 
icon_color: 
rgb("#CC1914")
, 
icon: 
fa-exclamation()
)
]
#block[
#heading(
level: 
1
, 
numbering: 
none
, 
[
Executive summary
]
)
]
#block[
#table(
  columns: (42.86%, 57.14%),
  align: (auto,right,),
  table.header([Key numbers (holdout 2025-26, 53 locations × 28 weeks × 4 horizons)], [],),
  table.hline(),
  [CQR relative WIS vs FluSight ensemble], [#strong[0.973] (DM p = 0.44-0.87 by horizon)],
  [FluSight ensemble relative WIS vs FluSight baseline], [#strong[0.659] (Holm p ≥ 0.09)],
  [90% interval coverage: ensemble → CQR], [#strong[0.86 → 0.93];],
  [50% interval coverage: ensemble → CQR], [0.52 → 0.53],
  [Reserve-cost ratio CQR/ensemble at p/c = 50, h = 1 / h = 2], [#strong[0.86 / 0.73] (p = 0.51 / 0.43)],
  [Fresh 2026-27 (10 rounds, unsettled) CQR relative WIS], [#strong[1.07] (worse)],
  [Waiting for settled data instead of using first reports], [#strong[worse] (dev rel. WIS 1.022 vs 0.982)],
)
]
- #strong[Question.] Can a post-processing step that uses only data available on each Wednesday submission date improve the CDC FluSight ensemble’s quantile forecasts of weekly confirmed flu admissions? Does that help a per-state surge-bed decision?
- #strong[Answer for skill.] The ensemble is already hard to beat. Four registered candidates (CQR, adaptive CQR, quantile-linear correction, QRA with NHSN/ILINet growth) are all in the 90% model confidence set with the ensemble. None passes the pre-registered success rule. The regression-based corrections (QLC, QRA) are worse than doing nothing.
- #strong[Answer for calibration.] The ensemble’s 90% intervals under-cover in development (0.82) and holdout (0.86). The problem is concentrated in high-activity weeks (0.76). Conformal widening repairs coverage at almost no WIS cost. If the operational target is coverage rather than WIS, this is the one usable result.
- #strong[Answer for decisions.] Gains appear only at extreme shortage penalties. The decision test is a pinball-loss test at the critical quantile, so it inherits the tail-calibration result and adds no independent evidence.
- #strong[Data revisions.] NHSN first reports understate national counts by about 5%. Recalibration that learns from first reports, corrected later, is as good as an infeasible oracle that sees settled data immediately. Waiting for settled data is worse.

= Question and decision
<question-and-decision>
FluSight collects weekly probabilistic forecasts from dozens of teams and publishes a median ensemble. The ensemble is CDC’s communication product. Evaluations rank it at or near the top: Mathis et al.~(2024) for 2021-23, and the CDC 2023-24 season report, which found it better than 27 of 28 models. Recalibration of epidemic forecasts can improve skill in-sample (Rumack et al.~2022). We ask whether this survives a strictly causal, revision-aware, out-of-sample test against the ensemble itself.

#strong[Decision.] A state health department holds R reserve beds for the coming week. Each reserved bed costs c.~Each admission above R costs p (surge staffing, diversion). The optimal reserve is the (1 − c/p) quantile of the admissions forecast. Total cost c·R + p·(y − R)⁺ is evaluated for p/c ∈ {2, 4, 10, 20, 50} at horizons 1 and 2, summed over 52 jurisdictions (the national series is excluded).

= Data
<data>
#figure(image("figures/fig0_timing.png", width: 100%), caption: [Information timing for forecast round r.])
- #strong[Forecasts.] FluSight-ensemble and FluSight-baseline, 23 quantiles, horizons 0-3, 96 rounds (hub commit `46de8ca`).
- #strong[Outcomes and vintages.] The hub’s `time-series.csv` holds 107 weekly NHSN vintages. For each round we use only the vintage released by the Wednesday decision time; it ends at week r − 7 in all 96 rounds. Scoring uses the latest series ("settled").
- #strong[Exogenous data.] ILINet %wILI first and second releases (Delphi Epidata, `lag` = 1, 2). Wastewater was excluded because there is no vintage archive and leakage cannot be ruled out.
- #strong[Revisions.] First reports are revised up: median +4.9% nationally, and state P90 |log revision| is 0.25. Revisions settle after about 5 weeks, which defines the "settled" label used by the feedback methods.

#figure([
#box(image("figures/fig7_revisions.png", width: 70%))
], caption: figure.caption(
position: bottom, 
[
NHSN revisions by weeks since first report.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)


= Protocol
<protocol>
+ #strong[Snapshot.] 8 MB of processed files with a SHA-256 manifest, rebuilt from the pinned commit (`scripts/01_download_snapshot.py`).
+ #strong[Point-in-time panel.] `assert_point_in_time` checks every input’s publication time against the decision time. Perturbation tests show that corrupting data published after the decision leaves forecasts unchanged.
+ #strong[Walk-forward.] Each round’s correction is fitted on past rounds with labels from the current vintage. Methods are fitted on the log1p scale, pooled over locations, per horizon. A validation gate on 4 rounds checks the output before the full run.
+ #strong[Development.] 2023-24 and 2024-25 (52 rounds after a 5-round warm-up). Each family’s best configuration is selected and the protocol frozen. The frozen protocol was committed to git before any holdout scoring.
+ #strong[Holdout.] 2025-26 (28 rounds), opened once via `evaluate_holdout_once`.
+ #strong[Fresh check.] 2026-27 rounds to 2026-12-12 (10 rounds, mostly unsettled outcomes).
+ #strong[Tests.] Diebold-Mariano with losses averaged over locations within each week and a Newey-West (lag 4) t-test on the weekly series. Holm and BH adjustments over candidates × horizons. MCS on weekly mean WIS.
+ #strong[Success rule (pre-registered).] Relative WIS \< 1 with Holm p \< 0.05 at two or more horizons, and 90% coverage no worse than the ensemble’s minus 0.02.

= Results
<results>
== Holdout skill (2025-26)
<holdout-skill-2025-26>
#figure([
#table(
  columns: (8.57%, 11.43%, 11.43%, 11.43%, 11.43%, 11.43%, 11.43%, 11.43%, 11.43%),
  align: (auto,right,right,right,right,right,right,right,right,),
  table.header([Forecast], [Mean WIS], [Rel. WIS vs ensemble], [Rel. WIS vs baseline], [DM p vs ens. (h0/h1/h2/h3)], [min Holm p], [50% cov.], [90% cov.], [95% cov.],),
  table.hline(),
  [FluSight ensemble], [115.2], [1.000], [0.659], [-], [-], [0.52], [0.86], [0.90],
  [CQR, split conformal (primary)], [112.2], [0.973], [0.641], [0.867/0.525/0.436/0.513], [1.000], [0.53], [0.93], [0.97],
  [Adaptive CQR, corrected feedback], [113.2], [0.982], [0.647], [0.776/0.776/0.555/0.643], [1.000], [0.52], [0.93], [0.98],
  [Quantile-linear correction], [116.6], [1.011], [0.666], [0.968/0.786/0.925/0.957], [1.000], [0.51], [0.89], [0.94],
  [QRA + NHSN growth + ILINet], [118.9], [1.032], [0.680], [0.685/0.925/0.709/0.710], [1.000], [0.48], [0.89], [0.94],
  [FluSight baseline], [174.9], [1.518], [1.000], [-], [-], [0.43], [0.82], [0.86],
)
], caption: figure.caption(
position: top, 
[
Holdout scores against settled NHSN values. The DM test is clustered by week, with Holm adjustment over 16 candidate × horizon tests.
]), 
kind: "quarto-float-tbl", 
supplement: "Table", 
)
<tbl-headline>


#figure([
#box(image("figures/fig1_national_fan.png"))
], caption: figure.caption(
position: bottom, 
[
National 1-week-ahead forecasts: ensemble (top) vs CQR (bottom). Shading marks the evaluation samples.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)


#figure([
#box(image("figures/fig2_relwis_by_horizon.png"))
], caption: figure.caption(
position: bottom, 
[
WIS relative to the ensemble by horizon (log scale; below 1 is better).
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)


#figure([
#table(
  columns: (9.68%, 12.9%, 12.9%, 12.9%, 12.9%, 12.9%, 12.9%, 12.9%),
  align: (auto,right,right,right,right,right,right,right,),
  table.header([Candidate], [h], [Rel. WIS], [Mean diff (adm.)], [Clustered SE], [p], [Holm p], [BH p],),
  table.hline(),
  [Adaptive CQR, corrected feedback], [0], [1.002], [0.12], [0.41], [0.776], [1.000], [0.968],
  [Adaptive CQR, corrected feedback], [1], [0.994], [-0.60], [2.09], [0.776], [1.000], [0.968],
  [Adaptive CQR, corrected feedback], [2], [0.976], [-3.38], [5.66], [0.555], [1.000], [0.968],
  [Adaptive CQR, corrected feedback], [3], [0.974], [-4.21], [8.98], [0.643], [1.000], [0.968],
  [CQR, split conformal (primary)], [0], [0.998], [-0.09], [0.53], [0.867], [1.000], [0.968],
  [CQR, split conformal (primary)], [1], [0.985], [-1.51], [2.34], [0.525], [1.000], [0.968],
  [CQR, split conformal (primary)], [2], [0.967], [-4.62], [5.85], [0.436], [1.000], [0.968],
  [CQR, split conformal (primary)], [3], [0.962], [-6.10], [9.19], [0.513], [1.000], [0.968],
  [Quantile-linear correction], [0], [1.004], [0.22], [5.48], [0.968], [1.000], [0.968],
  [Quantile-linear correction], [1], [1.024], [2.49], [9.07], [0.786], [1.000], [0.968],
  [Quantile-linear correction], [2], [1.010], [1.44], [15.16], [0.925], [1.000], [0.968],
  [Quantile-linear correction], [3], [1.007], [1.15], [21.00], [0.957], [1.000], [0.968],
  [QRA + NHSN growth + ILINet], [0], [0.957], [-2.43], [5.92], [0.685], [1.000], [0.968],
  [QRA + NHSN growth + ILINet], [1], [1.009], [0.97], [10.30], [0.925], [1.000], [0.968],
  [QRA + NHSN growth + ILINet], [2], [1.050], [7.07], [18.78], [0.709], [1.000], [0.968],
  [QRA + NHSN growth + ILINet], [3], [1.057], [9.13], [24.27], [0.710], [1.000], [0.968],
)
], caption: figure.caption(
position: top, 
[
Per-horizon holdout tests vs the ensemble.
]), 
kind: "quarto-float-tbl", 
supplement: "Table", 
)
<tbl-dm>


The ensemble’s advantage over the FluSight baseline is large but statistically fragile with 28 clusters:

#table(
  columns: (15.79%, 21.05%, 21.05%, 21.05%, 21.05%),
  align: (auto,right,right,right,right,),
  table.header([Horizon], [Rel. WIS (ens/base)], [DM p (two-sided)], [Holm p (20 tests)], [Weeks],),
  table.hline(),
  [0], [0.602], [0.101], [0.964], [28],
  [1], [0.644], [0.058], [0.814], [28],
  [2], [0.674], [0.022], [0.375], [28],
  [3], [0.678], [0.004], [0.089], [28],
)
#figure([
#table(
  columns: 4,
  align: (auto,right,right,right,),
  table.header([Model], [Mean weekly WIS], [MCS p], [In 90% MCS],),
  table.hline(),
  [Adaptive CQR, corrected feedback], [113.2], [0.910], [yes],
  [FluSight baseline], [174.9], [0.028], [no],
  [CQR, split conformal (primary)], [112.2], [1.000], [yes],
  [FluSight ensemble], [115.2], [0.910], [yes],
  [Quantile-linear correction], [116.6], [0.910], [yes],
  [QRA + NHSN growth + ILINet], [118.9], [0.828], [yes],
)
], caption: figure.caption(
position: top, 
[
90% model confidence set on weekly mean WIS (holdout). Only the baseline is excluded.
]), 
kind: "quarto-float-tbl", 
supplement: "Table", 
)
<tbl-mcs>


== Calibration
<calibration>
#figure([
#box(image("figures/fig3_coverage.png"))
], caption: figure.caption(
position: bottom, 
[
Empirical coverage of 50% and 90% intervals by horizon. Dashed lines show nominal coverage.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)


#figure([
#box(image("figures/fig4_pit_holdout.png", width: 95%))
], caption: figure.caption(
position: bottom, 
[
PIT histograms, holdout. The ensemble’s U-shape shows intervals that are too narrow in the tails.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)


The ensemble’s coverage falls with horizon: 0.90 at h = 0 and 0.84 at h = 3 for 90% intervals. CQR restores 0.92-0.93 at every horizon. Most of its WIS gain comes from lower under-prediction (h = 3: 84.6 → 71.4), partly offset by higher dispersion (38.6 → 51.0).

== Skill by location and over time
<skill-by-location-and-over-time>
#figure([
#box(image("figures/fig5_location_relwis.png"))
], caption: figure.caption(
position: bottom, 
[
CQR vs ensemble by jurisdiction (holdout). CQR is better in 39 of 53, with a median ratio of 0.981.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)


#figure([
#box(image("figures/fig8_relwis_over_time.png"))
], caption: figure.caption(
position: bottom, 
[
Week-by-week relative WIS. Gains cluster in the growth and peak weeks and reverse in quiet weeks.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)


== Decision cost
<decision-cost>
#figure([
#box(image("figures/fig6_decision_cost.png"))
], caption: figure.caption(
position: bottom, 
[
Total per-state reserve cost relative to the ensemble-based rule, h = 1.
]), 
kind: "quarto-float-fig", 
supplement: "Figure", 
)


#figure([
#table(
  columns: (9.68%, 12.9%, 12.9%, 12.9%, 12.9%, 12.9%, 12.9%, 12.9%),
  align: (auto,right,right,right,right,right,right,right,),
  table.header([Sample], [Forecast], [h], [c/p=1/50], [c/p=1/20], [c/p=1/10], [c/p=1/4], [c/p=1/2],),
  table.hline(),
  [development], [Adaptive CQR, corrected feedback], [1], [0.897 (p=0.535)], [0.904 (p=0.370)], [0.964 (p=0.475)], [1.001 (p=0.851)], [1.000 (p=0.473)],
  [development], [Adaptive CQR, corrected feedback], [2], [0.850 (p=0.574)], [0.899 (p=0.460)], [0.964 (p=0.612)], [1.001 (p=0.943)], [1.000 (p=0.268)],
  [development], [CQR, split conformal (primary)], [1], [0.821 (p=0.247)], [0.903 (p=0.315)], [0.969 (p=0.436)], [1.000 (p=0.981)], [1.000 (p=0.478)],
  [development], [CQR, split conformal (primary)], [2], [0.707 (p=0.211)], [0.897 (p=0.383)], [0.956 (p=0.474)], [0.996 (p=0.858)], [1.000 (p=0.345)],
  [development], [FluSight baseline], [1], [1.426 (p=0.018)], [1.317 (p=0.008)], [1.245 (p=0.004)], [1.114 (p=0.004)], [1.063 (p=0.021)],
  [development], [FluSight baseline], [2], [1.394 (p=0.025)], [1.303 (p=0.012)], [1.241 (p=0.005)], [1.141 (p=0.002)], [1.100 (p=0.019)],
  [development], [Quantile-linear correction], [1], [0.822 (p=0.289)], [0.895 (p=0.396)], [0.957 (p=0.605)], [1.010 (p=0.788)], [1.020 (p=0.340)],
  [development], [Quantile-linear correction], [2], [0.739 (p=0.240)], [0.884 (p=0.427)], [0.951 (p=0.643)], [1.019 (p=0.742)], [1.049 (p=0.188)],
  [holdout], [Adaptive CQR, corrected feedback], [1], [0.920 (p=0.725)], [0.935 (p=0.595)], [0.992 (p=0.825)], [1.003 (p=0.458)], [1.000 (p=0.811)],
  [holdout], [Adaptive CQR, corrected feedback], [2], [0.777 (p=0.565)], [0.910 (p=0.675)], [0.999 (p=0.990)], [1.008 (p=0.118)], [1.000 (p=0.223)],
  [holdout], [CQR, split conformal (primary)], [1], [0.858 (p=0.505)], [0.926 (p=0.518)], [0.984 (p=0.684)], [1.001 (p=0.448)], [1.000 (p=0.966)],
  [holdout], [CQR, split conformal (primary)], [2], [0.727 (p=0.426)], [0.904 (p=0.616)], [0.980 (p=0.789)], [1.007 (p=0.525)], [1.000 (p=0.202)],
  [holdout], [FluSight baseline], [1], [2.203 (p=0.157)], [1.695 (p=0.127)], [1.453 (p=0.109)], [1.189 (p=0.116)], [1.079 (p=0.024)],
  [holdout], [FluSight baseline], [2], [1.833 (p=0.169)], [1.542 (p=0.114)], [1.367 (p=0.074)], [1.192 (p=0.055)], [1.098 (p=0.008)],
  [holdout], [Quantile-linear correction], [1], [0.930 (p=0.759)], [0.947 (p=0.774)], [0.991 (p=0.939)], [1.010 (p=0.825)], [1.011 (p=0.466)],
  [holdout], [Quantile-linear correction], [2], [0.753 (p=0.521)], [0.915 (p=0.755)], [0.999 (p=0.995)], [1.044 (p=0.560)], [1.016 (p=0.358)],
  [fresh], [Adaptive CQR, corrected feedback], [1], [1.321 (p=\<0.001)], [1.103 (p=\<0.001)], [1.015 (p=\<0.001)], [0.999 (p=0.691)], [1.000 (p=0.480)],
  [fresh], [Adaptive CQR, corrected feedback], [2], [1.555 (p=\<0.001)], [1.248 (p=\<0.001)], [1.069 (p=\<0.001)], [0.997 (p=0.367)], [1.000 (p=0.311)],
  [fresh], [CQR, split conformal (primary)], [1], [1.280 (p=\<0.001)], [1.121 (p=\<0.001)], [1.036 (p=0.002)], [1.000 (p=0.179)], [1.000 (p=0.420)],
  [fresh], [CQR, split conformal (primary)], [2], [1.456 (p=\<0.001)], [1.240 (p=\<0.001)], [1.097 (p=\<0.001)], [1.001 (p=0.693)], [1.000 (p=0.309)],
  [fresh], [FluSight baseline], [1], [0.980 (p=0.819)], [1.133 (p=0.157)], [1.334 (p=0.061)], [1.354 (p=0.007)], [1.127 (p=0.003)],
  [fresh], [FluSight baseline], [2], [0.921 (p=0.254)], [1.096 (p=0.275)], [1.358 (p=0.026)], [1.481 (p=0.003)], [1.231 (p=\<0.001)],
  [fresh], [Quantile-linear correction], [1], [1.486 (p=0.001)], [1.358 (p=0.002)], [1.212 (p=0.004)], [1.045 (p=0.026)], [0.997 (p=0.581)],
  [fresh], [Quantile-linear correction], [2], [1.705 (p=\<0.001)], [1.589 (p=\<0.001)], [1.379 (p=\<0.001)], [1.086 (p=0.014)], [0.991 (p=0.003)],
)
], caption: figure.caption(
position: top, 
[
Relative total reserve cost vs the ensemble rule. Each p-value is a clustered DM test on per-case cost differences.
]), 
kind: "quarto-float-tbl", 
supplement: "Table", 
)
<tbl-decision>


At p/c ≤ 4 the critical quantile sits at 0.5-0.75, where the ensemble is roughly calibrated, and all rules cost the same. At p/c = 20-50 the critical quantile is 0.95-0.98, where the ensemble under-covers. Here CQR saves 7-29% in development and holdout, but the saving is never significant and reverses in early 2026-27. The cost function equals p·pinball + c·y, so this decision evidence is tail-quantile skill restated, not a separate finding.

= Robustness
<robustness>
#figure([
#table(
  columns: (13.04%, 17.39%, 17.39%, 17.39%, 17.39%, 17.39%),
  align: (auto,right,right,right,right,right,),
  table.header([Check], [Forecast], [Mean WIS], [Rel. vs ens.], [50% cov.], [90% cov.],),
  table.hline(),
  [holdout, first-report truth], [FluSight ensemble], [107.3], [1.000], [0.54], [0.86],
  [holdout, first-report truth], [FluSight baseline], [167.5], [1.561], [0.43], [0.82],
  [holdout, first-report truth], [Quantile-linear correction], [114.8], [1.071], [0.48], [0.86],
  [holdout, first-report truth], [CQR, split conformal (primary)], [105.3], [0.981], [0.54], [0.93],
  [holdout, first-report truth], [Adaptive CQR, corrected feedback], [106.4], [0.991], [0.52], [0.94],
  [holdout, states only (no US)], [FluSight ensemble], [63.9], [1.000], [0.52], [0.86],
  [holdout, states only (no US)], [FluSight baseline], [94.7], [1.481], [0.43], [0.82],
  [holdout, states only (no US)], [Quantile-linear correction], [66.0], [1.032], [0.50], [0.89],
  [holdout, states only (no US)], [CQR, split conformal (primary)], [62.4], [0.976], [0.53], [0.93],
  [holdout, states only (no US)], [Adaptive CQR, corrected feedback], [62.9], [0.983], [0.52], [0.93],
  [holdout by activity level: low-activity weeks], [FluSight ensemble], [21.5], [1.000], [0.63], [0.95],
  [holdout by activity level: low-activity weeks], [FluSight baseline], [48.7], [2.268], [0.65], [0.99],
  [holdout by activity level: low-activity weeks], [Quantile-linear correction], [24.4], [1.137], [0.58], [0.94],
  [holdout by activity level: low-activity weeks], [CQR, split conformal (primary)], [22.7], [1.057], [0.62], [0.97],
  [holdout by activity level: low-activity weeks], [Adaptive CQR, corrected feedback], [23.0], [1.069], [0.61], [0.98],
  [holdout by activity level: high-activity weeks], [FluSight ensemble], [210.7], [1.000], [0.40], [0.76],
  [holdout by activity level: high-activity weeks], [FluSight baseline], [303.5], [1.441], [0.18], [0.64],
  [holdout by activity level: high-activity weeks], [Quantile-linear correction], [210.5], [0.999], [0.44], [0.85],
  [holdout by activity level: high-activity weeks], [CQR, split conformal (primary)], [203.3], [0.965], [0.43], [0.88],
  [holdout by activity level: high-activity weeks], [Adaptive CQR, corrected feedback], [205.2], [0.974], [0.42], [0.88],
)
], caption: figure.caption(
position: top, 
[
Holdout robustness: first-report truth, states only, and split by national activity level.
]), 
kind: "quarto-float-tbl", 
supplement: "Table", 
)
<tbl-robust>


#figure([
#table(
  columns: 6,
  align: (auto,right,right,right,right,right,),
  table.header([Sample], [Variant], [Mean WIS], [Rel. vs ens.], [50% cov.], [90% cov.],),
  table.hline(),
  [development], [ACQR\_g01\_corrected], [123.0], [0.982], [0.54], [0.87],
  [development], [ACQR\_g01\_delayed], [127.9], [1.022], [0.53], [0.85],
  [development], [ACQR\_g01\_oracle], [122.7], [0.980], [0.54], [0.87],
  [development], [ACQR\_g01\_provisional], [122.6], [0.980], [0.54], [0.87],
  [development], [ACQR\_g05\_corrected], [142.2], [1.136], [0.54], [0.89],
  [development], [ACQR\_g05\_delayed], [156.2], [1.248], [0.55], [0.87],
  [development], [ACQR\_g05\_oracle], [140.9], [1.126], [0.54], [0.89],
  [development], [ACQR\_g05\_provisional], [142.6], [1.139], [0.54], [0.89],
  [holdout], [ACQR\_g01\_corrected], [113.2], [0.982], [0.52], [0.93],
  [holdout], [ACQR\_g01\_delayed], [115.5], [1.002], [0.52], [0.94],
  [holdout], [ACQR\_g01\_oracle], [113.1], [0.981], [0.52], [0.93],
  [holdout], [ACQR\_g01\_provisional], [113.1], [0.981], [0.51], [0.92],
  [holdout], [ACQR\_g05\_corrected], [116.2], [1.008], [0.49], [0.94],
  [holdout], [ACQR\_g05\_delayed], [120.5], [1.046], [0.49], [0.97],
  [holdout], [ACQR\_g05\_oracle], [115.8], [1.005], [0.48], [0.94],
  [holdout], [ACQR\_g05\_provisional], [116.0], [1.007], [0.48], [0.92],
)
], caption: figure.caption(
position: top, 
[
Feedback regimes for adaptive CQR and leaky final-label training (the FINALLABELS rows).
]), 
kind: "quarto-float-tbl", 
supplement: "Table", 
)
<tbl-regimes>


- #strong[First-report truth.] Scoring against first reports instead of settled values leaves the ranking unchanged (CQR 0.981).
- #strong[Activity level.] CQR gains in high-activity weeks (0.965; ensemble 90% coverage 0.76) and loses in low-activity weeks (1.057; ensemble 90% coverage 0.95). This is the mechanism behind both the holdout gain and the fresh-season loss.
- #strong[Feedback timing.] Corrected ≈ provisional ≈ oracle. Waiting for settled data ("delayed") is worse: 1.022 in development, 1.002 in the holdout. Using first reports costs nothing because revisions (about 5%) are small next to forecast errors.
- #strong[Leaky labels.] Training on the final revised series does not help (CQR 121.9 vs 121.8 development WIS). NHSN revisions are not what limits post-processing.
- #strong[Gamma.] Faster adaptation (γ = 0.05) is clearly worse (development 1.14) because it chases noise in 50-60 pooled weekly steps.
- #strong[Feature drift.] NHSN and ILINet growth features show no drift alert between development and holdout. The standardised mean shift is −0.13 and −0.20.

== Fresh season (2026-27 to date)
<fresh-season-2026-27-to-date>
#figure([
#table(
  columns: (13.04%, 17.39%, 17.39%, 17.39%, 17.39%, 17.39%),
  align: (auto,right,right,right,right,right,),
  table.header([Forecast], [Mean WIS], [Rel. vs ens.], [DM p (h0/h1/h2/h3)], [50% cov.], [90% cov.],),
  table.hline(),
  [FluSight ensemble], [60.6], [1.000], [-], [0.63], [0.97],
  [CQR, split conformal (primary)], [64.8], [1.070], [0.197/0.002/\<0.001/0.001], [0.63], [0.98],
  [Adaptive CQR, corrected feedback], [63.6], [1.050], [0.815/0.023/\<0.001/\<0.001], [0.58], [0.98],
  [Quantile-linear correction], [81.1], [1.339], [0.163/0.005/0.006/0.007], [0.66], [0.97],
  [QRA + NHSN growth + ILINet], [81.0], [1.338], [0.129/0.004/0.006/0.008], [0.67], [0.97],
  [FluSight baseline], [138.6], [2.289], [-], [0.21], [0.86],
)
], caption: figure.caption(
position: top, 
[
Fresh-season scores against latest (mostly unsettled) values. Only 7-10 weekly clusters, so p-values are descriptive.
]), 
kind: "quarto-float-tbl", 
supplement: "Table", 
)
<tbl-fresh>


= What is new relative to the literature
<what-is-new-relative-to-the-literature>
- #strong[Bracher et al.~(2021)] define the WIS used here. #strong[Cramer et al.~(2022)] and #strong[Mathis et al.~(2024)] document that hub ensembles are the most consistently accurate forecasts, using latest-available truth and no post-processing. #strong[Bosse et al.~(2023)] motivate the log-scale secondary score.
- #strong[Rumack et al.~(2022)] recalibrate FluSight-network forecasts via the PIT, with gains that are guaranteed in-sample. Our contribution is narrower and more stringent. First, a strictly causal, vintage-aware test against the current FluSight ensemble, training only on outcomes as they stood at each submission date. Second, a one-shot holdout with multiplicity control and week-clustered inference. Third, an explicit comparison of outcome-feedback regimes for adaptive conformal recalibration under NHSN revisions, which extends Gibbs & Candès (2021) and CQR (Romano et al.~2019) to delayed and revised labels.
- #strong[Incremental value, plainly stated.] This is a well-identified negative result for skill, plus a modest coverage repair. It is not a new forecasting method and not monetisable as such. The feedback-regime result (provisional data is as good as settled) is the most transferable finding for agencies running online recalibration.

= Limitations
<limitations>
- #strong[Power.] The holdout has 28 weekly clusters. A 3% WIS gain is undetectable at that size: for CQR the clustered SE of the weekly mean WIS difference is 0.5-9 admissions against mean differences of 0.1-6. Significance at h = 3 would need roughly a 3x larger gain or about 9x more weeks. Even the ensemble’s 34% gain over the baseline is not significant after Holm across 20 tests (min Holm p = 0.089).
- #strong[Selection.] 11 candidate configurations were compared in development. The holdout tests only the 4 family winners and is adjusted for multiplicity. Development p-values are biased and not used for inference.
- #strong[Fresh season.] 10 early-season rounds, scored against unsettled values (7-10 clusters). DM p-values there are descriptive. The ensemble over-covers early in the season, so widening corrections are penalised.
- #strong[Non-stationary benchmark.] FluSight membership and weighting change each season. Corrections learned on 2023-25 target a moving object.
- #strong[Decision model.] The newsvendor uses stylised costs (c = 1 bed-week, p/c from 2 to 50) and treats weekly admissions as bed demand. It ignores length of stay, staffing lead times and inter-state transfers. The decision test is a pinball-loss test at a single quantile, so it adds no information beyond that quantile’s skill.
- #strong[Exogenous data.] Only ILINet was used point-in-time. Wastewater and NSSP ED data might add signal but lack verifiable vintages here.
- #strong[Timing assumption.] 2023-24 Saturday-labelled vintages are assumed available the following Wednesday. If they were available earlier, the assumption is merely conservative.
- #strong[Scope.] US NHSN confirmed flu admissions only. No claims about ILI, deaths, or other countries.

= Reproducibility appendix
<reproducibility-appendix>
```
python3 domains/flu/scripts/01_download_snapshot.py   # snapshot + manifest (pinned hub commit)
Rscript domains/flu/scripts/02_build_panel.R          # vintages, timing gate, features, revision profile
Rscript domains/flu/scripts/03_walk_forward.R         # validation gate, then all variants (checkpointed)
Rscript domains/flu/scripts/04_dev_select.R           # dev scores, selection, protocol freeze
Rscript domains/flu/scripts/05_holdout.R              # one-shot holdout (guarded)
Rscript domains/flu/scripts/06_decision_robustness_fresh.R
python3 domains/flu/scripts/07_charts.py && python3 domains/flu/scripts/08_tables.py
quarto render domains/flu/reports/flu_report.qmd
Rscript tests/run_all.R && Rscript domains/flu/tests/test_flu.R
```

Runtime is about 20 minutes on one core, mostly the IRLS quantile regressions. The shared functions added to `R/epi_forecast.R` are `wis_quantiles`, `interval_coverage`, `quantile_pit`, `clustered_dm_test`, `newsvendor_quantity`, `newsvendor_cost`, `quantile_linear_recalibrate`, `cqr_scores`, `cqr_correction`, `apply_cqr_correction`, `adaptive_cqr_feedback` and `sort_quantile_rows`. `sha256_file` was added to `R/data_integrity.R`. All are covered by `tests/run_all.R`.

#figure([
#table(
  columns: (13.04%, 17.39%, 17.39%, 17.39%, 17.39%, 17.39%),
  align: (auto,right,right,right,right,right,),
  table.header([Variant], [Mean WIS], [Rel. vs ens.], [Rel. log-WIS vs ens.], [50% cov.], [90% cov.],),
  table.hline(),
  [CQR\_all], [121.8], [0.973], [0.999], [0.54], [0.87],
  [ACQR\_g01\_provisional], [122.6], [0.980], [1.002], [0.54], [0.87],
  [ACQR\_g01\_oracle], [122.7], [0.980], [1.002], [0.54], [0.87],
  [ACQR\_g01\_corrected], [123.0], [0.982], [1.003], [0.54], [0.87],
  [ENS], [125.2], [1.000], [1.000], [0.50], [0.82],
  [CQR\_w8], [126.5], [1.011], [1.005], [0.55], [0.86],
  [ACQR\_g01\_delayed], [127.9], [1.022], [1.023], [0.53], [0.85],
  [CQR\_all\_shift], [136.2], [1.088], [1.020], [0.46], [0.85],
  [QRAX\_obs\_ili], [136.6], [1.092], [1.025], [0.45], [0.83],
  [QRAX\_obs], [138.3], [1.105], [1.028], [0.46], [0.83],
  [ACQR\_g05\_oracle], [140.9], [1.126], [1.016], [0.54], [0.89],
  [QLC\_all], [141.8], [1.133], [1.035], [0.47], [0.83],
  [ACQR\_g05\_corrected], [142.2], [1.136], [1.019], [0.54], [0.89],
  [ACQR\_g05\_provisional], [142.6], [1.139], [1.017], [0.54], [0.89],
  [ACQR\_g05\_delayed], [156.2], [1.248], [1.068], [0.55], [0.87],
  [QLC\_w8], [157.4], [1.257], [1.152], [0.42], [0.78],
  [BASE], [182.5], [1.458], [1.474], [0.27], [0.71],
  [CQR\_w8\_shift], [190.0], [1.518], [1.151], [0.43], [0.79],
)
], caption: figure.caption(
position: top, 
[
Development (2023-25) scores for all registered variants, including diagnostic variants.
]), 
kind: "quarto-float-tbl", 
supplement: "Table", 
)
<tbl-dev>


#strong[References.] Bosse NI, Abbott S, Cori A, van Leeuwen E, Bracher J, Funk S (2023). Scoring epidemiological forecasts on transformed scales. #emph[PLOS Comput Biol] 19(8): e1011393. Bracher J, Ray EL, Gneiting T, Reich NG (2021). Evaluating epidemic forecasts in an interval format. #emph[PLOS Comput Biol] 17(2): e1008618. Cramer EY et al.~(2022). Evaluation of individual and ensemble probabilistic forecasts of COVID-19 mortality in the United States. #emph[PNAS] 119(15): e2113561119. Gibbs I, Candès E (2021). Adaptive conformal inference under distribution shift. #emph[NeurIPS 34];. Mathis SM et al.~(2024). Evaluation of FluSight influenza forecasting in the 2021-22 and 2022-23 seasons with a new target laboratory-confirmed influenza hospitalizations. #emph[Nat Commun] 15: 6289. Romano Y, Patterson E, Candès E (2019). Conformalized quantile regression. #emph[NeurIPS 32];. Rumack A, Tibshirani RJ, Rosenfeld R (2022). Recalibrating probabilistic forecasts of epidemics. #emph[PLOS Comput Biol] 18(12): e1010771. CDC (2024). FluSight 2023-2024 Evaluation. cdc.gov/flu-forecasting/evaluation/2023-2024-report.html.
