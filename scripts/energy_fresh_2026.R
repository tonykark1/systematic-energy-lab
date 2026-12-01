#!/usr/bin/env Rscript
# Protocol v2, phase 6: the one-shot fresh 2026 evaluation (config/protocol_v2.yml).
# Every model, quantile, threshold, gamma and cost assumption was frozen at Gate B on
# 2022-2025 data. 2026 outcomes are scored once, behind outputs/real/FRESH_2026_EVALUATED.txt.
# Later runs reuse the saved 2026 predictions and never refit.
#   Rscript scripts/energy_fresh_2026.R              # score 2026 (once) or reuse the saved score
#   Rscript scripts/energy_fresh_2026.R --dry-run    # same code on the already-seen 2025 H2, no guard
args <- commandArgs(FALSE); file_arg <- grep("^--file=", args, value = TRUE)
root <- if (length(file_arg)) normalizePath(file.path(dirname(sub("^--file=", "", file_arg[1])), ".."), mustWork = TRUE) else "."
old <- setwd(root); on.exit(setwd(old), add = TRUE)
for (f in list.files("R", pattern = "[.]R$", full.names = TRUE)) source(f)
dry_run <- "--dry-run" %in% commandArgs(TRUE)
out <- if (dry_run) file.path(tempdir(), "fresh_dry_run") else "outputs/real"
dir.create(out, showWarnings = FALSE, recursive = TRUE)
write_out <- function(x, name) write.csv(x, file.path(out, name), row.names = FALSE)

taus <- c(.05, .10, .15, .20, .25, .30, .35, .40, .45, .50, .55, .60, .65, .70, .75, .80, .85, .90, .95)
sisters <- c("linear", "neso_official", "boosted_stumps", "technical")
features <- c("neso_peak_forecast", "neso_mean_forecast", "temp_day1_mean", "temp_day1_min",
              "temp_day1_max", "peak_lag23", "peak_lag30", "peak_lag37", "peak_mean28",
              "forecast_bias_lag23", "dow_sin", "dow_cos", "annual_sin", "annual_cos")
window <- if (dry_run) as.Date(c("2025-07-01", "2025-12-31")) else as.Date(c("2026-01-01", "2026-10-31"))
train_end <- window[1] - 1

# ---- Combined panel on the full calendar ----------------------------------------------------
v1 <- read.csv("data/interim/real_energy_daily.csv", stringsAsFactors = FALSE)
p26 <- read.csv("data/interim/real_2026_energy_daily.csv", stringsAsFactors = FALSE)
stopifnot(identical(names(v1), names(p26)))
panel <- rbind(v1, p26)
cal <- as.character(seq(as.Date(min(panel$date)), as.Date(max(panel$date)), by = 1))
gaps <- setdiff(cal, panel$date)
stopifnot(identical(gaps, "2026-09-01"))   # Gate A: NESO issued no day-ahead forecast for this day
# The gap day keeps its actual demand (needed for later lag features) but has no forecast.
nd <- read.csv("data/raw/real_2026/neso_demand_2026.csv", stringsAsFactors = FALSE)
nd <- nd[nd$SETTLEMENT_DATE == gaps & is.finite(nd$ND), "ND"]
stopifnot(length(nd) >= 46)
gap_row <- panel[1, ]; gap_row[] <- NA
gap_row$date <- gaps; gap_row$mean_demand_mw <- mean(nd); gap_row$peak_demand_mw <- max(nd)
gap_row$settlement_periods <- length(nd)
panel <- rbind(panel, gap_row); panel <- panel[order(panel$date), ]
stopifnot(nrow(panel) == length(cal))

energy <- build_real_energy_features(panel)
ok <- is.finite(energy$target_peak_mw) & is.finite(energy$peak_mean28)
v1_energy <- energy[ok & energy$date <= as.Date("2025-12-31"), ]
development <- v1_energy[seq_len(floor(.80 * nrow(v1_energy))), ]      # v1 development set
thr_p90 <- stats::quantile(development$target_peak_mw, .90, names = FALSE)
v1_only <- build_real_energy_features(v1)
v1_only <- v1_only[is.finite(v1_only$target_peak_mw) & is.finite(v1_only$peak_mean28), ]
stopifnot(identical(v1_only$date, v1_energy$date),
          isTRUE(all.equal(v1_only[, features], v1_energy[, features], check.attributes = FALSE)))

complete <- rowSums(!is.finite(as.matrix(energy[, features]))) == 0
train <- energy[ok & complete & energy$date <= train_end, ]
test <- energy[ok & complete & energy$date >= window[1] & energy$date <= window[2], ]
excluded <- setdiff(as.character(seq(window[1], window[2], by = 1)), as.character(test$date))

# ---- Frozen QRA and conformal inputs: all 2022-2025 walk-forward folds ----------------------
wf <- read.csv("outputs/real/energy_walk_forward_predictions.csv", stringsAsFactors = FALSE)
wide <- reshape(wf[wf$model %in% sisters, c("fold", "row_id", "model", "actual", "prediction")],
                idvar = c("fold", "row_id", "actual"), timevar = "model", direction = "wide")
names(wide) <- sub("^prediction[.]", "", names(wide)); wide <- wide[order(wide$row_id), ]
res_linear <- wide$actual - wide$linear; res_neso <- wide$actual - wide$neso_official

# ---- The single evaluation -----------------------------------------------------------------
predict_window <- function() {
  p <- fit_and_predict_models(train, test, features, "target_peak_mw",
                              c("naive", "technical", "linear", "boosted_stumps"),
                              boosting_rounds = 60, learning_rate = .05)
  p <- rbind(p, data.frame(model = "neso_official", row_id = seq_len(nrow(test)),
                           actual = test$target_peak_mw, prediction = test$neso_peak_forecast))
  p$date <- as.character(test$date[p$row_id])
  p
}
pred_name <- "fresh_2026_predictions.csv"
if (dry_run) {
  pred <- predict_window()
} else {
  guard <- file.path(out, "FRESH_2026_EVALUATED.txt")
  if (file.exists(guard) && file.exists(file.path(out, pred_name))) {
    pred <- read.csv(file.path(out, pred_name), stringsAsFactors = FALSE)
    message("2026 already scored; reusing saved predictions (no refit).")
  } else {
    protocol <- list(frozen = TRUE, frozen_at = "2026-12-01", protocol_md5 = unname(tools::md5sum("config/protocol_v2.yml")),
                     panel_md5 = unname(tools::md5sum("data/interim/real_2026_energy_daily.csv")),
                     window = as.character(window), features = features, taus = taus, aci_gamma = .01)
    pred <- evaluate_holdout_once(protocol, function() {
      p <- predict_window(); write_out(p, pred_name); p }, guard)
  }
}
P <- reshape(pred[, c("row_id", "date", "model", "actual", "prediction")], idvar = c("row_id", "date", "actual"),
             timevar = "model", direction = "wide")
names(P) <- sub("^prediction[.]", "", names(P)); P <- P[order(P$row_id), ]
y <- P$actual

# ---- Point scores and Diebold-Mariano ----------------------------------------------------
dm <- function(e1, e2) {
  d <- e1^2 - e2^2; n <- length(d); lag <- floor(4 * (n / 100)^(2 / 9)); dc <- d - mean(d)
  g <- vapply(0:lag, function(k) sum(dc[(k + 1):n] * dc[1:(n - k)]) / n, numeric(1))
  lrv <- g[1] + 2 * sum((1 - seq_len(lag) / (lag + 1)) * g[-1])
  s <- mean(d) / sqrt(lrv / n) * sqrt((n - 1) / n); c(stat = s, p = 2 * stats::pt(-abs(s), n - 1))
}
point_models <- c("linear", "neso_official", "boosted_stumps", "technical", "naive")
point <- do.call(rbind, lapply(point_models, function(m) {
  e <- y - P[[m]]; t <- if (m == "linear") c(stat = NA, p = NA) else dm(y - P$linear, e)
  data.frame(model = m, days = length(y), rmse_mw = sqrt(mean(e^2)), mae_mw = mean(abs(e)),
             rmse_peak_days_mw = sqrt(mean(e[y > thr_p90]^2)), dm_linear_vs_model_stat = t[["stat"]],
             dm_p_two_sided = t[["p"]], frozen_role = if (m %in% c("linear", "neso_official")) "pre-registered" else "context")
}))

# ---- Intervals ------------------------------------------------------------------------------
cq_lin <- conformal_quantiles(P$linear, res_linear, taus)
cq_neso <- conformal_quantiles(P$neso_official, res_neso, taus)
qra <- qra_predict(as.matrix(wide[, sisters]), wide$actual, as.matrix(P[, sisters]), taus)
aci <- adaptive_conformal(P$linear, y, res_linear, alpha = .10, gamma = .01)
i05 <- which(taus == .05); i95 <- which(taus == .95)
iv <- list(split_conformal_linear = cbind(cq_lin[, i05], cq_lin[, i95]),
           adaptive_conformal_linear_gamma_0.01 = cbind(aci$lower, aci$upper),
           split_conformal_neso = cbind(cq_neso[, i05], cq_neso[, i95]))
roll90 <- function(hit) if (length(hit) >= 90) min(stats::filter(hit, rep(1 / 90, 90), sides = 1), na.rm = TRUE) else NA
intervals <- do.call(rbind, lapply(names(iv), function(m) {
  lo <- iv[[m]][, 1]; hi <- iv[[m]][, 2]; hit <- as.numeric(y >= lo & y <= hi)
  data.frame(method = m, days = length(y), coverage_90 = mean(hit), winkler_90_mw = interval_score(y, lo, hi, .10),
             mean_width_90_mw = mean(hi - lo), worst_rolling90_coverage = roll90(hit),
             mean_pinball_mw = if (m == "split_conformal_linear") mean(vapply(seq_along(taus), function(j) pinball_loss(y, cq_lin[, j], taus[j]), 0))
                               else if (m == "split_conformal_neso") mean(vapply(seq_along(taus), function(j) pinball_loss(y, cq_neso[, j], taus[j]), 0)) else NA)
}))

# ---- Reserve decisions: baseline scenario and the 60-scenario grid --------------------------
grid <- expand.grid(threshold_pct = c(.80, .85, .90, .95), penalty_gbp = c(10000, 25000, 50000, 100000, 200000),
                    reserve_gbp_per_mw_day = c(25, 50, 100))
rules <- c("point_linear", "point_neso", "newsvendor_qra", "newsvendor_conformal_linear")
actions <- function(thr, rc, pen) list(
  point_linear = as.integer(P$linear > thr), point_neso = as.integer(P$neso_official > thr),
  newsvendor_qra = newsvendor_action(prob_exceed(qra, taus, thr), rc, pen),
  newsvendor_conformal_linear = newsvendor_action(prob_exceed(cq_lin, taus, thr), rc, pen))
dec <- do.call(rbind, lapply(seq_len(nrow(grid)), function(i) {
  g <- grid[i, ]; thr <- stats::quantile(development$target_peak_mw, g$threshold_pct, names = FALSE)
  a <- actions(thr, 500 * g$reserve_gbp_per_mw_day, g$penalty_gbp)
  cbind(g, peak_days = sum(y > thr), as.data.frame(lapply(a, function(x)
    reserve_decision_cost(x, y, thr, gbp_per_mw_day = g$reserve_gbp_per_mw_day, penalty = g$penalty_gbp))))
}))
base_a <- actions(thr_p90, 500 * 50, 50000)
baseline <- do.call(rbind, lapply(rules, function(r) data.frame(
  rule = r, cost_gbp = reserve_decision_cost(base_a[[r]], y, thr_p90), reserve_days = sum(base_a[[r]]),
  missed_peaks = sum(y > thr_p90 & base_a[[r]] == 0), peak_days = sum(y > thr_p90),
  scenarios_cheaper_than_point_linear = sum(dec[[r]] < dec$point_linear),
  scenarios_dearer_than_point_linear = sum(dec[[r]] > dec$point_linear),
  grid_total_vs_point_linear_gbp = sum(dec[[r]] - dec$point_linear))))
baseline <- rbind(baseline, data.frame(rule = "no_reserve", cost_gbp = reserve_decision_cost(0 * y, y, thr_p90),
  reserve_days = 0, missed_peaks = sum(y > thr_p90), peak_days = sum(y > thr_p90),
  scenarios_cheaper_than_point_linear = NA, scenarios_dearer_than_point_linear = NA, grid_total_vs_point_linear_gbp = NA))

summary_info <- data.frame(item = c("window", "scored_days", "excluded_days", "train_rows", "train_end", "threshold_p90_mw"),
                           value = c(paste(window, collapse = " to "), length(y), paste(excluded, collapse = " "),
                                     nrow(train), as.character(train_end), round(thr_p90)))
prefix <- if (dry_run) "dryrun_2025h2_" else "fresh_2026_"
write_out(point, paste0(prefix, "point_scores.csv")); write_out(intervals, paste0(prefix, "intervals.csv"))
write_out(baseline, paste0(prefix, "reserve_decisions.csv")); write_out(dec, paste0(prefix, "reserve_grid.csv"))
write_out(summary_info, paste0(prefix, "summary.csv"))
write_out(data.frame(date = P$date, actual = y, linear = P$linear, neso_official = P$neso_official,
                     split_lower = iv[[1]][, 1], split_upper = iv[[1]][, 2], aci_lower = aci$lower, aci_upper = aci$upper,
                     p_exceed_p90_conformal = prob_exceed(cq_lin, taus, thr_p90), p_exceed_p90_qra = prob_exceed(qra, taus, thr_p90)),
          paste0(prefix, "daily.csv"))

cat(if (dry_run) "DRY RUN on 2025 H2 (already-seen data; results not reported)\n" else "FRESH 2026 EVALUATION\n")
print(summary_info, row.names = FALSE)
cat("\n"); print(format(point, digits = 4), row.names = FALSE)
cat("\n"); print(format(intervals, digits = 4), row.names = FALSE)
cat("\n"); print(format(baseline, digits = 4), row.names = FALSE)
