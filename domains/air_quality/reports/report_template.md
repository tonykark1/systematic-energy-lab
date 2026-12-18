# Can a post-processor beat the official next-day air-quality alert?

<p class="sub">Next-day AQI&nbsp;&gt;&nbsp;100 exceedances for ozone and PM2.5 in 65 U.S. reporting areas, verified against as-issued AirNow forecasts. Development 2023–24, one-shot holdout 2025, fresh check 2026 (to 16 Dec). Systematic Energy Lab, air-quality track, December 2026.</p>

## Executive summary

<div class="keybox">
<div class="kpi"><div class="v">{{spct(dm('holdout','OZONE'))}}</div><div class="l">Ozone Brier score change, primary model vs recalibrated official, 2025 holdout (Holm p = {{pv(dm('holdout','OZONE',col='holm_p'))}})</div></div>
<div class="kpi warn"><div class="v">{{spct(dm('fresh2026','OZONE'))}}</div><div class="l">Same comparison on fresh 2026 data (p = {{pv(dm('fresh2026','OZONE',col='p_one_sided_better'))}}): <b>not replicated</b></div></div>
<div class="kpi warn"><div class="v">{{spct(dm('holdout','PM2.5'))}}</div><div class="l">PM2.5 Brier change vs recalibrated official, 2025 (p = {{pv(dm('holdout','PM2.5',col='p_one_sided_better'))}}); 2026: {{spct(dm('fresh2026','PM2.5'))}} (p = {{pv(dm('fresh2026','PM2.5',col='p_one_sided_better'))}})</div></div>
<div class="kpi"><div class="v">{{f2(rev('holdout','OZONE','official_rule',0.1))}} → {{f2(rev('holdout','OZONE','official_cal_nv',0.1))}}</div><div class="l">Ozone relative economic value at C/L = 0.1 (2025): official "alert if forecast &gt; 100" rule → the <i>same</i> forecast recalibrated with a cost-based threshold</div></div>
<div class="kpi"><div class="v">{{pct(cov('holdout','PM2.5','aci_delay2'))}} / {{pct(cov('holdout','PM2.5','aci_delay2','coverage_on_exceedance_days'))}}</div><div class="l">PM2.5 adaptive-conformal 90% interval coverage, all days / exceedance days (2025)</div></div>
</div>

<div class="verdict" markdown="1">

**Verdict.** The official next-day forecasts are hard to beat on information content. A leakage-controlled logistic post-processor, using the official forecast, recent observed AQI and the official forecast's own recent error, cut the ozone Brier score by {{pct(-dm('holdout','OZONE'))}} on the one-shot 2025 holdout. This was statistically significant after date-clustering and Holm correction. On fresh 2026 data the gain fell to {{pct(-dm('fresh2026','OZONE'))}} and was not significant. The ozone gain is concentrated in Southern California. For PM2.5, which is rare and driven by smoke, no model *significantly* beat the recalibrated official forecast in any period (point estimates of −4% to −8% in 2025–26, p > 0.1). **The useful result is simpler: the official forecast's alert rule is miscalibrated as a decision rule.** Turning the *same* official AQI into a probability, by recalibration fitted on past data, and alerting when that probability exceeds the cost–loss ratio beats the "alert if forecast > 100" rule. In 2025 this cut the expected cost of ozone alerting by {{pct(dt('holdout','OZONE',0.1,'official_cal_nv'))}} at C/L = 0.1 (Holm p {{pv(dt('holdout','OZONE',0.1,'official_cal_nv',col='holm_p'))}}), and by {{pct(dt('fresh2026','OZONE',0.1,'official_cal_nv'))}} in 2026. The extra post-processing inputs add little on top of that. The gain is a recalibration result, not a new forecasting model. It matters for alert *policy* at low cost–loss ratios, and it is not a monetisable forecasting edge.

</div>

{{headline_table()}}
<p class="small">BSS = Brier skill score vs area-month climatology (1 = perfect). "Brier Δ vs recal." = relative change in mean Brier score of the primary model against the recalibrated official forecast (negative is better). The DM p-value is one-sided, from Newey–West on daily cross-area mean losses (clustered by date).</p>

## 1. Question and decision

Public agencies issue a next-day AQI forecast for each reporting area. When the forecast exceeds 100 ("Unhealthy for Sensitive Groups"), they issue an alert or Air Quality Action Day. Two questions follow:

1. **Forecast:** can a leakage-controlled probabilistic model, run the same morning after the official forecast is issued, give better exceedance probabilities than the official forecast? The comparison is scored on Brier and log score, and on reliability, ROC and PR curves.
2. **Decision:** suppose an alert costs *C* (behaviour change, outreach, credibility) and an unalerted exceedance costs *L* (exposure of sensitive groups). Does the newsvendor rule "alert if P(AQI > 100) > C/L" reduce expected cost compared with alerting on the official forecast?

The benchmark is **not** the raw 0/1 official forecast. Comparing a probability with a 0/1 forecast on proper scores flatters any probabilistic model. The benchmark is the official AQI recalibrated into a probability by a logistic fit on past data ("official, recalibrated"). The primary model and the benchmark were fixed before any score was seen.

## 2. Data and timing

The official forecasts come from the AirNow `reportingarea.dat` daily archive on files.airnowtech.org. Each daily folder stores that day's final file, which contains the as-issued next-day forecast AQI for each reporting area and pollutant, plus the observed daily AQI for the previous day. All 1,843 days from 2021-12-01 to 2026-12-17 were retrieved. The panel was selected on 2022–24 data only: 25 ozone areas with frequent exceedances, kept at least 40 km apart, and 40 PM2.5 areas with at least 5 development exceedances. That makes 65 pairs across 14 states. See the [data card](DATA_CARD.md).

{{img('fig1_timeline.png', 'Figure 1. Decision clock. All inputs are published by the morning of decision day t. AQI observed on t or on the target day d is never an input. Refits use outcomes up to 2 days before each quarter starts.')}}

{{img('fig8_context.png', 'Figure 2. Official AQI>100 forecasts in the panel: hit rate (probability of detection) and false-alarm ratio by year, with the exceedance base rate shown as bars.')}}

The official forecasts catch about half the ozone exceedances, with false-alarm ratios of 35–45%. For PM2.5 they catch 34–56% with false-alarm ratios of 50–66%. PM2.5 exceedances occur on about 1% of area-days and are mostly smoke episodes.

## 3. Protocol

* **Models (6, fixed in advance):** climatology (area × month); official raw (AQI>100 indicator); official recalibrated (ridge logistic on the official AQI with a hinge at 100); **primary**: ridge logistic on the official forecast, the same-day forecast, lagged observed AQI (d−2 to d−8), 7-day max and mean, the official forecast's last known error, the action-day flag, seasonality and fold-local shrunk area encodings; boosted stumps on the same inputs; and linear quantile regression with a generalised-Pareto upper tail (QR+GPD).
* **Walk-forward:** quarterly expanding refits. Development has 8 folds (2023Q1–2024Q4). The holdout (2025) and the fresh check (2026) use the same refit rule. A leakage guard asserts in every fold that all training targets fall before the first decision date.
* **One-shot holdout:** the protocol was frozen and fingerprinted, and `evaluate_holdout_once` writes a guard file that refuses a second evaluation.
* **Inference:** losses are averaged across areas per date, then a Diebold–Mariano/Giacomini–White HAC test is applied to the daily series, with a 14-day moving-block bootstrap as a second check. Clustering by date matters: a naive area-day test inflates the ozone t-statistic by {{f2(ROB['clustering_inflation_holdout'].query("pollutant=='OZONE'").inflation.iloc[0]) if len(ROB['clustering_inflation_holdout']) else 'n/a'}}×. Holm correction is applied over the two primary hypotheses and within the decision family, and BH/Holm over all secondary tests.
* **Tail handling:** exceedances are rare and smoke-driven. QR+GPD fits a GPD to training exceedances above the q95 fit, giving a PM2.5 shape ξ ≈ 0.38, a heavy tail. The probability above q95 therefore decays smoothly instead of flat-lining. Regime dependence is reported separately for episode onsets and persistent episodes.

## 4. Results

### 4.1 Probability skill

{{img('fig2_skill.png', 'Figure 3. Brier skill score vs climatology by model and period. The raw official 0/1 forecast scores below climatology on Brier because it is a categorical forecast. Recalibration recovers most of the skill.')}}

* **Recalibration is the big step.** Mapping the official AQI to a probability lowers the 2025 Brier score by {{pct(-T['holdout']['official_checks'].query("pollutant=='OZONE' and benchmark=='official_raw'").rel_change.iloc[0])}} for ozone and {{pct(-T['holdout']['official_checks'].query("pollutant=='PM2.5' and benchmark=='official_raw'").rel_change.iloc[0])}} for PM2.5 (both p < 0.001).
* **The additional post-processing helps ozone, but not stably.** The gain was {{spct(dm('dev','OZONE'))}} in development, {{spct(dm('holdout','OZONE'))}} in the 2025 holdout and {{spct(dm('fresh2026','OZONE'))}} in fresh 2026 (p = {{pv(dm('fresh2026','OZONE',col='p_one_sided_better'))}}). Ranking skill (AUC) rises from {{f3(sc('holdout','OZONE','official_cal','auc'))}} to {{f3(sc('holdout','OZONE','logit_full','auc'))}} in 2025.
* **PM2.5: no significant gain in any period.** In 2025 the primary model's Brier score was {{spct(dm('holdout','PM2.5'))}} vs the recalibrated official forecast (p = {{pv(dm('holdout','PM2.5',col='p_one_sided_better'))}}), and in 2026 it was {{spct(dm('fresh2026','PM2.5'))}} (p = {{pv(dm('fresh2026','PM2.5',col='p_one_sided_better'))}}). The development-best PM2.5 model (QR+GPD) gave {{spct(dm('holdout','PM2.5','qr_gpd'))}} in 2025 (secondary test, not significant).

{{img('fig3_reliability_holdout.png', 'Figure 4. Reliability diagrams, 2025 holdout (marker size ∝ √n). Both probabilistic forecasts are close to the diagonal for ozone. For PM2.5 the upper bins hold only a handful of area-days.')}}

### 4.2 Where the skill comes from: onsets vs persistence

{{table(T['holdout']['regimes'].query("model in ['official_raw','official_cal','logit_full','qr_gpd']")[['pollutant','regime','model','n','events','brier','mean_p_on_events']])}}

Most PM2.5 exceedances ({{int(T['holdout']['regimes'].query("pollutant=='PM2.5' and model=='logit_full' and regime.str.startswith('onset')").events.iloc[0])}} of {{int(sc('holdout','PM2.5','logit_full','events'))}} in 2025) are **onsets**, days when the AQI two days earlier was ≤ 100. Every model gives these low probabilities, with a mean of about 0.2 on event days. Lagged AQI carries no information about smoke that has not arrived yet, and the official forecasters' advantage on these days is knowledge of the plume. The post-processor's ozone gain comes mostly from **persistent episodes**. On those days it raises the mean probability on event days from {{f2(T['holdout']['regimes'].query("pollutant=='OZONE' and model=='official_cal' and regime.str.startswith('persist')").mean_p_on_events.iloc[0])}} to {{f2(T['holdout']['regimes'].query("pollutant=='OZONE' and model=='logit_full' and regime.str.startswith('persist')").mean_p_on_events.iloc[0])}}. In effect it learns that official forecasters under-forecast the continuation of an ongoing episode.

{{img('fig7_episode.png', 'Figure 5. Example PM2.5 episode in the 2025 holdout (the area with the most PM2.5 exceedances). The upper panel shows observed and official forecast AQI. The lower panel shows exceedance probabilities.')}}

{{img('fig5_by_area_holdout.png', 'Figure 6. Brier skill of the primary model vs the recalibrated official forecast by reporting area, 2025 holdout. The pooled gain is not uniform across areas.')}}

### 4.3 Intervals and coverage

{{table(T['holdout']['intervals'][['pollutant','method','coverage_90','coverage_on_exceedance_days','upper_miss_on_exceedance_days','mean_width','interval_score']])}}

{{img('fig6_intervals_holdout.png', 'Figure 7. Empirical coverage of 90% AQI intervals, 2025. Marginal coverage is on target. Coverage on exceedance days is far below it, especially for PM2.5, where most misses lie above the upper bound.')}}

All three interval methods reach about 90% coverage overall. That figure hides the tail: on PM2.5 exceedance days, the conformal intervals covered only {{pct(cov('holdout','PM2.5','split_conformal','coverage_on_exceedance_days'))}} of outcomes in 2025 and {{pct(cov('fresh2026','PM2.5','split_conformal','coverage_on_exceedance_days'))}} in 2026. Marginal conformal guarantees do not help an alerting decision, which depends on exactly those days.

### 4.4 Decision value

{{img('fig4_value_holdout.png', 'Figure 8. Relative economic value (1 = perfect foresight, 0 = the better of always/never alerting) against the cost–loss ratio, 2025 holdout. The dashed line is the official AQI>100 rule.')}}

{{img('fig4_value_fresh2026.png', 'Figure 9. As Figure 8, fresh 2026 data.')}}

* The official rule has one fixed operating point. At low C/L, when an alert is cheap relative to the harm it prevents, it under-alerts badly: ozone relative value is {{f2(rev('holdout','OZONE','official_rule',0.05))}} at C/L = 0.05 in 2025.
* **Recalibrated official forecast + cost rule vs the official rule** (2025): lower cost in {{wins('holdout','official_cal_nv','official_rule')}} pollutant × ratio scenarios (Holm p < 0.05). In 2026: {{wins('fresh2026','official_cal_nv','official_rule')}}.
* **Primary model + cost rule vs the official rule** (2025): {{wins('holdout')}} scenarios. In 2026: {{wins('fresh2026')}}.
* **Primary model vs the recalibrated official forecast, both with the cost rule:** {{wins('holdout','logit_full_nv','official_cal_nv')}} scenarios in 2025 and {{wins('fresh2026','logit_full_nv','official_cal_nv')}} in 2026. Once the official forecast is used probabilistically, the extra model adds no robust decision value.

{{table(T['holdout']['decision_tests'].query("ratio in [0.05,0.1,0.2]"), ['pollutant','ratio','rule','baseline','total_saving','saving_pct','p_one_sided','holm_p'], {'saving_pct': pct, 'total_saving': lambda v: f'{v:.1f}', 'p_one_sided': pv, 'holm_p': pv})}}
<p class="small">total_saving is the expense saved over the year, in units of L (one unprotected exceedance), summed over areas. saving_pct is relative to the baseline rule's expense.</p>

## 5. Robustness

{{table(ROB['robustness_slices'].query("model=='logit_full' and period!='dev'"), ['period','slice','pollutant','events','rel_change','p_one_sided_better'], {'rel_change': spct, 'p_one_sided_better': pv}) if len(ROB['robustness_slices']) else ''}}

* **The ozone gain is mostly a Southern California effect.** California holds most ozone exceedances. Outside California the primary model's Brier change vs the recalibrated official forecast was {{spct(ROB['robustness_slices'].query("period=='dev' and slice=='excl_california' and pollutant=='OZONE' and model=='logit_full'").rel_change.iloc[0])}} in development (not significant), {{spct(ROB['robustness_slices'].query("period=='holdout' and slice=='excl_california' and pollutant=='OZONE' and model=='logit_full'").rel_change.iloc[0])}} in 2025 (p = {{pv(ROB['robustness_slices'].query("period=='holdout' and slice=='excl_california' and pollutant=='OZONE' and model=='logit_full'").p_one_sided_better.iloc[0])}}) and {{spct(ROB['robustness_slices'].query("period=='fresh2026' and slice=='excl_california' and pollutant=='OZONE' and model=='logit_full'").rel_change.iloc[0])}} in 2026 (p = {{pv(ROB['robustness_slices'].query("period=='fresh2026' and slice=='excl_california' and pollutant=='OZONE' and model=='logit_full'").p_one_sided_better.iloc[0])}}). In 2026 the California gain disappeared ({{spct(ROB['robustness_slices'].query("period=='fresh2026' and slice=='california_only' and pollutant=='OZONE' and model=='logit_full'").rel_change.iloc[0])}}). One plausible reading is that SoCal forecasters corrected the systematic persistence bias the model was exploiting, but this is not tested here.
* Leaving out the top 2% of extreme-AQI dates does not change the 2025 ozone result, so it is not driven by a handful of extreme days.
* Brier decomposition (`outputs/robustness/brier_decomposition.csv`): the post-processor's ozone gain is mainly *resolution* (sharper separation of event and non-event days). Both probabilistic forecasts already have small reliability terms.
* All slice tests are post-hoc and descriptive, with no multiplicity correction. They test stability and are not new claims.

## 6. What is new compared with the literature

* **Bias correction of NWP-driven air-quality models** is established: analog and Kalman-filter post-processing of CMAQ PM2.5 (Djalalova et al., 2015, *Atmos. Environ.* 119) and NOAA NAQFC PM2.5 bias correction (Huang et al., 2017, *Weather and Forecasting* 32). Both note that the methods struggle in wildfire smoke events. This report post-processes the **human, as-issued public forecast** rather than model guidance, and finds the same smoke failure mode, now for the forecasts that actually trigger alerts.
* **Verification of the human AirNow reporting-area forecasts** is mostly agency-internal. EPA's forecasting guidelines (EPA-456/R-03-002, 2003) define hit rate, false-alarm rate and critical success index, but we found no peer-reviewed multi-year probabilistic verification against the archived `reportingarea.dat` vintages. That archive, with its daily vintages, is the main reusable contribution here.
* **Decision framing:** relative economic value follows Richardson (2000, *QJRMS* 126). Our finding that converting a categorical forecast into a probability adds value at low cost–loss ratios echoes the ensemble-versus-deterministic result there. It is applied here to public-health alerting, where we did not find it quantified.
* **Leakage:** much of the ML air-quality forecasting literature evaluates with random splits, uses same-day observations or uses reanalysis meteorology, which is not available at issue time. Kapoor & Narayanan (2023, *Patterns* 4) document how such leakage inflates ML results. In this report every input has a publication time before the decision, refits respect a 2-day outcome lag, and the holdout was evaluated once. Under these controls a gradient-boosted model was *not* better than a ridge logistic, and neither was reliably better than the recalibrated official forecast for PM2.5.
* **Context:** wildfire smoke now drives a large share of U.S. PM2.5 variability and has eroded about a quarter of earlier PM2.5 progress (Burke et al., 2023, *Nature* 622). This is consistent with our finding that PM2.5 exceedance onsets cannot be predicted from lagged AQI.

**Incremental contribution, honestly:** small. The forecasting gain is modest and did not replicate in 2026. The decision-policy result is robust, but it amounts to "use the official forecast as a probability with a cost-based threshold", which is known decision theory applied to a new and policy-relevant dataset.

## 7. Limitations

See [LIMITATIONS.md](LIMITATIONS.md). In brief: preliminary AirNow observations; vintages from end-of-day snapshots; a selected high-exceedance panel; very few PM2.5 events (low power); no weather or smoke-plume inputs; cost–loss ratios that are scenarios rather than estimates; gains concentrated in some areas; tail coverage that fails; and a single 2022–26 regime.

## 8. Reproducibility

* Code: `domains/air_quality/scripts/` (01 download → 02 panel → 10 development walk-forward, with a `--gate` subset validation → 20 one-shot holdout → 30 fresh 2026 → 40 robustness → 50 charts → 60 report). Run them in order with `scripts/reproduce.sh`.
* Shared package functions reused: `walk_forward` guards, `evaluate_holdout_once`, `protocol_fingerprint`, `assert_point_in_time`, `fit_quantile_linear`, `fit_boosted_stumps`, `prob_exceed`, `newsvendor_action`, `adaptive_conformal_feedback`, `interval_score`, `pinball_loss`, `giacomini_white`, `model_confidence_set`, `adjust_research_tests`, `moving_block_p_value` and `verify_data_manifest`. Added (with tests): `fit_logistic_ridge`, `brier_score`, `log_score_binary`, `roc_auc`, `average_precision`, `reliability_table`, `gpd_fit`, `prob_exceed_gpd`, `cost_loss_expense`, `relative_economic_value` and `sha256_file`.
* The frozen snapshot is listed with SHA-256 hashes in `data/data_manifest.yml`. The holdout protocol fingerprint is in `outputs/holdout/protocol_fingerprint.txt`. Deterministic tests: `tests/run_all.R` (repo-wide) and `domains/air_quality/tests/test_air_quality.R`. The synthetic fixtures in those tests are labelled as such and are never used for results.
* Design: the key-numbers box and one-line verdict follow EEA's "Europe's air quality status" briefings (key messages first). The headline-score table against a reference forecast follows ECMWF's annual "Evaluation of ECMWF forecasts" memoranda. The large-figure KPI tiles follow EPA's "Our Nation's Air" trends report. The charts use the Okabe–Ito colour-blind-safe palette with direct units on every axis.

<p class="small">Sources for figures: U.S. EPA AirNow (files.airnowtech.org). All results are computed from public data and none are synthetic.</p>
