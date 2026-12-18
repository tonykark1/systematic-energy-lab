#!/usr/bin/env Rscript
# Decision layer (per-state surge-bed newsvendor), robustness checks, and the fresh
# 2026-27 check. Runs after 05 (reads the frozen protocol; does not change selection).
source("domains/flu/scripts/flu_methods.R"); source("domains/flu/scripts/flu_eval.R")
OUT <- "domains/flu/outputs"; P <- load_panel()
protocol <- readRDS(file.path(OUT, "protocol.rds"))
stopifnot(file.exists(file.path(OUT, "holdout_guard.txt")))   # holdout already opened once
cands <- unlist(protocol$candidates)
season_of <- function(s) P$rounds[season %in% s & step > protocol$warmup_rounds, reference_date]
ALL <- c("ENS", "BASE", cands)

# ---- decision: per-state reserve beds sized by newsvendor ------------------------------
# Reserve R = (1 - c/p) quantile of the forecast of weekly confirmed flu admissions;
# cost = c * R + p * (y - R)+, with c = 1 (one reserved bed-week) and p the shortage penalty.
SCEN <- data.table(c_over_p = c(1/2, 1/4, 1/10, 1/20, 1/50))[, `:=`(p = 1 / c_over_p, tau = 1 - c_over_p)]
decision_eval <- function(seasons, label) {
  F <- load_fc(ALL)[reference_date %in% season_of(seasons) & location != "US"]
  key <- P$ens[, .(reference_date, location, horizon, y)]
  F <- merge(F, key, by = c("reference_date", "location", "horizon"))[is.finite(y)]
  Q <- as.matrix(F[, P$qcols, with = FALSE])
  rows <- list(); costs <- list()
  for (i in seq_len(nrow(SCEN))) {
    R <- newsvendor_quantity(Q, P$taus, SCEN$tau[i])
    cst <- newsvendor_cost(R, F$y, 1, SCEN$p[i])
    D <- F[, .(variant, reference_date, location, horizon, y, reserve = R, cost = cst,
               short = pmax(y - R, 0) > 0)]
    D[, c_over_p := SCEN$c_over_p[i]]
    costs[[i]] <- D
  }
  D <- rbindlist(costs)
  agg <- D[, .(total_cost = sum(cost), reserve_bed_weeks = sum(reserve), shortfall_rate = mean(short),
               n = .N), by = .(variant, c_over_p, horizon)]
  agg[, rel_cost_vs_ens := total_cost / total_cost[variant == "ENS"], by = .(c_over_p, horizon)]
  # clustered DM on per-case cost differences vs ENS
  tests <- D[variant != "ENS", {
    b <- D[variant == "ENS" & c_over_p == .BY$c_over_p & horizon == .BY$horizon]
    m <- merge(.SD[, .(reference_date, location, cost)], b[, .(reference_date, location, cb = cost)],
               by = c("reference_date", "location"))
    t <- clustered_dm_test(m$cost - m$cb, as.character(m$reference_date), 4L)
    .(p_two_sided = t$p_value, mean_diff = t$mean_diff)
  }, by = .(variant, c_over_p, horizon)]
  agg <- merge(agg, tests, by = c("variant", "c_over_p", "horizon"), all.x = TRUE)
  agg[, sample := label]
  agg
}
dec <- rbind(decision_eval(c("2023-24", "2024-25"), "development"), decision_eval("2025-26", "holdout"),
             decision_eval("2026-27", "fresh"))
dec[variant != "ENS", p_holm := p.adjust(p_two_sided, "holm"), by = sample]
fwrite(dec[order(sample, horizon, c_over_p, variant)], file.path(OUT, "decision_newsvendor.csv"))
print(dec[sample == "holdout" & horizon %in% 1:2, .(variant, horizon, c_over_p, rel_cost_vs_ens, shortfall_rate, p_two_sided, p_holm)], digits = 3)

# ---- robustness ------------------------------------------------------------------------
rb <- list()
hold <- season_of("2025-26"); dev <- season_of(c("2023-24", "2024-25"))
# (1) provisional (first-report) truth instead of settled
Sp <- score_fc(load_fc(ALL)[reference_date %in% hold], P, "y_first")
rb$provisional_truth <- summ(Sp)[, rel_wis_vs_ens := wis / wis[variant == "ENS"]][, check := "holdout, first-report truth"]
# (2) excluding the national series; states only
Sh <- score_fc(load_fc(c(ALL, "ACIRES_h0_corrected")), P, "y")
Sh[, sample := fifelse(reference_date %in% dev, "development", fifelse(reference_date %in% hold, "holdout",
               fifelse(season == "2026-27", "fresh", "warmup")))]
rb$states_only <- summ(Sh[sample == "holdout" & location != "US" & variant %in% ALL])[, rel_wis_vs_ens := wis / wis[variant == "ENS"]][, check := "holdout, states only (no US)"]
# (3) high- vs low-activity weeks (national settled admissions above/below the season median)
nat <- P$ens[location == "US" & horizon == 0L, .(target_end_date, season, ynat = y)]
nat[, high := ynat > median(ynat, na.rm = TRUE), by = season]
Sh <- merge(Sh, unique(nat[, .(target_end_date, high)]), by = "target_end_date", all.x = TRUE)
rb$activity <- summ(Sh[sample == "holdout" & variant %in% ALL & !is.na(high)], c("variant", "high"))[
  , rel_wis_vs_ens := wis / wis[variant == "ENS"], by = high][, check := "holdout by activity level"]
rbt <- rbindlist(rb, fill = TRUE)
fwrite(rbt, file.path(OUT, "robustness_summary.csv"))

# (4) feedback regimes for adaptive CQR (both gammas) and (5) leaky final-label training
reg_ids <- grep("^ACQR_|FINALLABELS$|^QLC_all$|^CQR_all$", list.files(FC_DIR), value = TRUE)
reg_ids <- sub("\\.rds$", "", reg_ids)
Sr <- score_fc(load_fc(c("ENS", reg_ids)), P, "y")
Sr[, sample := fifelse(reference_date %in% dev, "development", fifelse(reference_date %in% hold, "holdout", "other"))]
regimes <- summ(Sr[sample != "other"], c("variant", "sample"))[, rel_wis_vs_ens := wis / wis[variant == "ENS"], by = sample]
fwrite(regimes[order(sample, variant)], file.path(OUT, "robustness_feedback_and_labels.csv"))
print(regimes[order(sample, variant), .(sample, variant, wis, rel_wis_vs_ens, cov50, cov90)], digits = 3)

# (6) per-location relative WIS (holdout) and per-round series for charts
loc_rel <- Sh[sample == "holdout" & variant %in% ALL, .(wis = mean(wis)), by = .(variant, location)]
loc_rel[, rel := wis / wis[variant == "ENS"], by = location]
fwrite(loc_rel, file.path(OUT, "holdout_location_relwis.csv"))
fwrite(summ(Sh[variant %in% c(ALL, "ACIRES_h0_corrected")], c("variant", "sample", "horizon")), file.path(OUT, "scores_by_sample_horizon.csv"))
fwrite(Sh[variant %in% ALL, .(wis = mean(wis), cov50 = mean(cov50), cov90 = mean(cov90)), by = .(variant, reference_date, sample)],
       file.path(OUT, "scores_by_round.csv"))
fwrite(Sh[variant %in% ALL & sample %in% c("development", "holdout"), .(pit, variant, sample, horizon)],
       file.path(OUT, "pit_values.csv.gz"))
# national forecast vs outcome series (h = 1) for the fan chart
nat_fc <- load_fc(ALL)[location == "US" & horizon == 1L]
nat_fc <- merge(nat_fc, P$ens[location == "US" & horizon == 1L, .(reference_date, target_end_date, y, y_first)],
                by = "reference_date")
fwrite(nat_fc, file.path(OUT, "national_h1_forecasts.csv"))

# (7) exogenous-feature drift between development and holdout (repository monitor)
fd <- P$ens[horizon == 0L, .(reference_date, g_obs, g_ili)]
drift <- feature_drift_report(as.data.frame(fd[reference_date %in% dev]), as.data.frame(fd[reference_date %in% hold]),
                              c("g_obs", "g_ili"))
fwrite(as.data.table(drift), file.path(OUT, "feature_drift.csv"))

# ---- fresh 2026-27 check (outcomes mostly first reports; not yet settled) -------------
fresh <- Sh[sample == "fresh" & variant %in% ALL]
fresh_sum <- summ(fresh)[, rel_wis_vs_ens := wis / wis[variant == "ENS"]][order(wis)]
fresh_dm <- dm_table(fresh, cands, "ENS")
fwrite(fresh_sum, file.path(OUT, "fresh_summary.csv")); fwrite(fresh_dm, file.path(OUT, "fresh_dm_tests.csv"))
print(fresh_sum, digits = 3); print(fresh_dm[, .(variant, horizon, n, weeks, rel, p_two_sided)], digits = 3)
cat("fresh rounds scored:", uniqueN(fresh$reference_date), " last target week:", as.character(max(fresh$target_end_date)), "\n")
