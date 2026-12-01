#!/usr/bin/env Rscript
# Energy robustness addendum (post-holdout, no model refitting).
#
# Everything here reuses predictions that already exist:
#   - outputs/real/energy_walk_forward_predictions.csv  (out-of-sample, development period)
#   - outputs/real/energy_holdout_predictions.csv       (one-shot final holdout)
#   - outputs/real/energy_reserve_decisions.csv         (holdout dates and actuals)
# No model is refitted and no choice is made using holdout outcomes. The only tunable
# parameter (the reserve quantile in section 5) is selected on walk-forward data, frozen in
# ENERGY_ADDENDUM_PROTOCOL.txt, and only then applied to the holdout.
args <- commandArgs(FALSE); file_arg <- grep("^--file=", args, value = TRUE)
root <- if (length(file_arg)) normalizePath(file.path(dirname(sub("^--file=", "", file_arg[1])), ".."), mustWork = TRUE) else "."
old <- setwd(root); on.exit(setwd(old), add = TRUE)
out <- "outputs/real"
write_out <- function(x, name) write.csv(x, file.path(out, name), row.names = FALSE)

wf   <- read.csv(file.path(out, "energy_walk_forward_predictions.csv"), stringsAsFactors = FALSE)
ho   <- read.csv(file.path(out, "energy_holdout_predictions.csv"), stringsAsFactors = FALSE)
dec  <- read.csv(file.path(out, "energy_reserve_decisions.csv"), stringsAsFactors = FALSE)
daily <- read.csv("data/interim/real_energy_daily.csv", stringsAsFactors = FALSE)

pair <- function(d, a = "linear", b = "neso_official", key = "row_id") {
  x <- d[d$model == a, ]; y <- d[d$model == b, ]
  m <- merge(x, y, by = intersect(c("fold", key), names(d)), suffixes = c("_a", "_b"))
  m <- m[if ("fold" %in% names(m)) order(m$fold, m[[key]]) else order(m[[key]]), ]
  data.frame(actual = m$actual_a, pred_a = m$prediction_a, pred_b = m$prediction_b)
}

# ---- 1. Pooled Diebold-Mariano (same estimator as scripts/holdout_significance.R) ----------
dm <- function(e1, e2) {
  d <- e1^2 - e2^2; n <- length(d); lag <- floor(4 * (n / 100)^(2 / 9)); dc <- d - mean(d)
  g <- vapply(0:lag, function(k) sum(dc[(k + 1):n] * dc[1:(n - k)]) / n, numeric(1))
  lrv <- g[1] + 2 * sum((1 - seq_len(lag) / (lag + 1)) * g[-1])
  s <- mean(d) / sqrt(lrv / n) * sqrt((n - 1) / n)
  c(n = n, rmse_linear = sqrt(mean(e1^2)), rmse_neso = sqrt(mean(e2^2)),
    dm_stat = s, p_two_sided = 2 * stats::pt(-abs(s), n - 1))
}
p_wf <- pair(wf); p_ho <- pair(ho)
e <- function(p) list(a = p$actual - p$pred_a, b = p$actual - p$pred_b)
ew <- e(p_wf); eh <- e(p_ho)
pooled <- rbind(
  data.frame(sample = "walk_forward_validation", t(dm(ew$a, ew$b))),
  data.frame(sample = "final_holdout",           t(dm(eh$a, eh$b))),
  data.frame(sample = "walk_forward_plus_holdout", t(dm(c(ew$a, eh$a), c(ew$b, eh$b)))))
pooled$note <- c("linear was selected on these folds (selection-biased upward)",
                 "one-shot holdout", "all out-of-sample days")
write_out(pooled, "energy_pooled_dm_test.csv")

# ---- 2. Where does the gain come from? (holdout, by regime) ---------------------------------
# Rebuild the exact development sample used by scripts/reproduce_real.R.
suppressPackageStartupMessages(library(systematicenergylab))
energy <- build_real_energy_features(daily)
energy <- energy[is.finite(energy$target_peak_mw) & is.finite(energy$peak_mean28), ]
development <- energy[seq_len(floor(.80 * nrow(energy))), ]
threshold <- stats::quantile(development$target_peak_mw, .90, names = FALSE)
dev_peak <- development$target_peak_mw
h <- dec[dec$model %in% c("linear", "neso_official"), c("date", "model", "predicted_peak_mw", "actual_peak_mw")]
h$date <- as.Date(h$date); h$err <- h$actual_peak_mw - h$predicted_peak_mw
month <- as.integer(format(h$date, "%m")); wd <- as.integer(format(h$date, "%u"))
regimes <- list(all_days = rep(TRUE, nrow(h)),
                top_decile_peak_days = h$actual_peak_mw > threshold,
                winter_nov_mar = month %in% c(11, 12, 1, 2, 3),
                summer_apr_oct = !(month %in% c(11, 12, 1, 2, 3)),
                weekdays = wd <= 5, weekends = wd >= 6)
reg <- do.call(rbind, lapply(names(regimes), function(r) do.call(rbind, lapply(c("linear", "neso_official"), function(m) {
  z <- h[regimes[[r]] & h$model == m, ]
  data.frame(regime = r, model = m, n_days = nrow(z), rmse_mw = sqrt(mean(z$err^2)),
             mae_mw = mean(abs(z$err)), bias_mw = mean(z$err))
}))))
write_out(reg, "energy_regime_errors.csv")

# ---- 3. Does the reserve result survive other cost assumptions? ----------------------------
reserve_cost <- function(pred, actual, thr, mw = 500, gbp_mw_day = 50, penalty = 50000, switch = 1000) {
  a <- as.integer(pred > thr); fn <- actual > thr & a == 0
  sum(a * mw * gbp_mw_day + fn * penalty + c(a[1], abs(diff(a))) * switch)
}
base_lin <- reserve_cost(p_ho$pred_a, p_ho$actual, threshold)
base_neso <- reserve_cost(p_ho$pred_b, p_ho$actual, threshold)
stopifnot(abs(base_lin - 333000) < 1, abs(base_neso - 358000) < 1)  # reproduces the frozen result
grid <- expand.grid(threshold_pct = c(.80, .85, .90, .95), penalty_gbp = c(10000, 25000, 50000, 100000, 200000),
                    reserve_gbp_per_mw_day = c(25, 50, 100))
sens <- do.call(rbind, lapply(seq_len(nrow(grid)), function(i) {
  g <- grid[i, ]; thr <- stats::quantile(dev_peak, g$threshold_pct, names = FALSE)
  lin <- reserve_cost(p_ho$pred_a, p_ho$actual, thr, gbp_mw_day = g$reserve_gbp_per_mw_day, penalty = g$penalty_gbp)
  nes <- reserve_cost(p_ho$pred_b, p_ho$actual, thr, gbp_mw_day = g$reserve_gbp_per_mw_day, penalty = g$penalty_gbp)
  cbind(g, peak_days = sum(p_ho$actual > thr), cost_linear_gbp = lin, cost_neso_gbp = nes, linear_saving_gbp = nes - lin)
}))
write_out(sens, "energy_reserve_sensitivity.csv")

# ---- 4. Calibrated forecast intervals (split-conformal from walk-forward residuals) ---------
levels <- c(.80, .90, .95)
intervals <- do.call(rbind, lapply(c("linear", "neso_official"), function(m) {
  r_wf <- if (m == "linear") ew$a else ew$b; r_ho <- if (m == "linear") eh$a else eh$b
  do.call(rbind, lapply(levels, function(l) {
    lo <- stats::quantile(r_wf, (1 - l) / 2, names = FALSE); hi <- stats::quantile(r_wf, 1 - (1 - l) / 2, names = FALSE)
    data.frame(model = m, nominal = l, holdout_coverage = mean(r_ho >= lo & r_ho <= hi), width_mw = hi - lo)
  }))
}))
write_out(intervals, "energy_interval_coverage.csv")

# ---- 5. Risk-aware reserve rule: quantile chosen on walk-forward, frozen, then holdout -------
qs <- c(.50, .60, .70, .80, .90)
wf_cost <- vapply(qs, function(q) reserve_cost(p_wf$pred_a + stats::quantile(ew$a, q, names = FALSE), p_wf$actual, threshold), numeric(1))
q_star <- qs[which.min(wf_cost)]
guard <- file.path(out, "ENERGY_ADDENDUM_PROTOCOL.txt")
if (file.exists(guard)) {
  frozen <- as.numeric(sub("^reserve_quantile=", "", grep("^reserve_quantile=", readLines(guard), value = TRUE)))
  if (!isTRUE(all.equal(frozen, q_star))) stop("Walk-forward selection changed since the addendum was frozen")
} else {
  writeLines(c("Energy robustness addendum protocol", "frozen_at=2026-12-01",
               "selection_data=walk_forward_validation_only", sprintf("reserve_quantile=%.2f", q_star),
               "rule=procure reserve when point forecast + walk-forward residual quantile exceeds development P90"), guard)
}
offset <- stats::quantile(ew$a, q_star, names = FALSE)
risk <- data.frame(
  rule = c("point_forecast_linear", "point_forecast_neso", sprintf("risk_aware_linear_q%.0f", 100 * q_star)),
  walk_forward_cost_gbp = c(reserve_cost(p_wf$pred_a, p_wf$actual, threshold), reserve_cost(p_wf$pred_b, p_wf$actual, threshold), min(wf_cost)),
  holdout_cost_gbp = c(base_lin, base_neso, reserve_cost(p_ho$pred_a + offset, p_ho$actual, threshold)),
  holdout_missed_peaks = c(sum(p_ho$actual > threshold & p_ho$pred_a <= threshold),
                           sum(p_ho$actual > threshold & p_ho$pred_b <= threshold),
                           sum(p_ho$actual > threshold & p_ho$pred_a + offset <= threshold)),
  holdout_reserve_days = c(sum(p_ho$pred_a > threshold), sum(p_ho$pred_b > threshold), sum(p_ho$pred_a + offset > threshold)))
write_out(risk, "energy_risk_aware_reserve.csv")
write_out(data.frame(quantile = qs, walk_forward_cost_gbp = wf_cost), "energy_risk_quantile_selection.csv")

cat("\n== Pooled DM\n"); print(format(pooled, digits = 4), row.names = FALSE)
cat("\n== Regimes\n"); print(format(reg, digits = 4), row.names = FALSE)
cat(sprintf("\n== Sensitivity: linear <= NESO cost in %d of %d scenarios; median saving GBP %.0f\n",
            sum(sens$linear_saving_gbp >= 0), nrow(sens), stats::median(sens$linear_saving_gbp)))
cat("\n== Intervals\n"); print(format(intervals, digits = 3), row.names = FALSE)
cat("\n== Risk-aware rule\n"); print(risk, row.names = FALSE)
