#!/usr/bin/env Rscript
# Protocol v2, phases 1-3 and Gate B. DEVELOPMENT DATA ONLY (2022-2025 walk-forward folds).
# No 2026 data and no final-holdout rows are read here.
#   Phase 1: quantile regression averaging (QRA) on sister forecasts, nested over folds
#   Phase 2: split vs adaptive conformal intervals
#   Phase 3: newsvendor reserve rule across the 60-scenario cost grid
# Every method for fold k is fitted only on folds 1..k-1, so folds 2-8 are scored out of sample.
args <- commandArgs(FALSE); file_arg <- grep("^--file=", args, value = TRUE)
root <- if (length(file_arg)) normalizePath(file.path(dirname(sub("^--file=", "", file_arg[1])), ".."), mustWork = TRUE) else "."
old <- setwd(root); on.exit(setwd(old), add = TRUE)
suppressPackageStartupMessages(library(systematicenergylab))
out <- "outputs/real"
write_out <- function(x, name) write.csv(x, file.path(out, name), row.names = FALSE)

taus <- c(.05, .10, .15, .20, .25, .30, .35, .40, .45, .50, .55, .60, .65, .70, .75, .80, .85, .90, .95)
sisters <- c("linear", "neso_official", "boosted_stumps", "technical")

wf <- read.csv(file.path(out, "energy_walk_forward_predictions.csv"), stringsAsFactors = FALSE)
wide <- reshape(wf[wf$model %in% sisters, c("fold", "row_id", "model", "actual", "prediction")],
                idvar = c("fold", "row_id", "actual"), timevar = "model", direction = "wide")
names(wide) <- sub("^prediction\\.", "", names(wide))
wide <- wide[order(wide$row_id), ]
stopifnot(!anyDuplicated(wide$row_id), all(sisters %in% names(wide)))

# Development sample exactly as in scripts/reproduce_real.R (for reserve thresholds).
daily <- read.csv("data/interim/real_energy_daily.csv", stringsAsFactors = FALSE)
energy <- build_real_energy_features(daily)
energy <- energy[is.finite(energy$target_peak_mw) & is.finite(energy$peak_mean28), ]
development <- energy[seq_len(floor(.80 * nrow(energy))), ]
stopifnot(max(wide$row_id) <= nrow(development))  # walk-forward rows lie inside development

folds <- sort(unique(wide$fold))
pieces <- lapply(folds[-1], function(k) {
  train <- wide[wide$fold < k, ]; test <- wide[wide$fold == k, ]
  stopifnot(max(train$fold) < k, !any(train$row_id %in% test$row_id))  # leakage guard
  list(
    test = test,
    qra = qra_predict(as.matrix(train[, sisters]), train$actual, as.matrix(test[, sisters]), taus),
    conf_linear = conformal_quantiles(test$linear, train$actual - train$linear, taus),
    conf_neso = conformal_quantiles(test$neso_official, train$actual - train$neso_official, taus))
})
test <- do.call(rbind, lapply(pieces, `[[`, "test"))
Q <- list(qra = do.call(rbind, lapply(pieces, `[[`, "qra")),
          conformal_linear = do.call(rbind, lapply(pieces, `[[`, "conf_linear")),
          conformal_neso = do.call(rbind, lapply(pieces, `[[`, "conf_neso")))
y <- test$actual; i05 <- which(taus == .05); i95 <- which(taus == .95)

# ---- Phase 1: probabilistic scores ---------------------------------------------------------
score <- do.call(rbind, lapply(names(Q), function(m) {
  q <- Q[[m]]
  pin <- mean(vapply(seq_along(taus), function(j) pinball_loss(y, q[, j], taus[j]), numeric(1)))
  data.frame(method = m, days = length(y), mean_pinball_mw = pin, crps_approx_mw = 2 * pin,
             winkler_90_mw = interval_score(y, q[, i05], q[, i95], .10),
             coverage_90 = mean(y >= q[, i05] & y <= q[, i95]), mean_width_90_mw = mean(q[, i95] - q[, i05]),
             median_rmse_mw = sqrt(mean((y - q[, which(taus == .5)])^2)))
}))

# ---- Phase 2: adaptive conformal (linear point forecast) ------------------------------------
hist0 <- wide$actual[wide$fold == 1] - wide$linear[wide$fold == 1]
aci <- do.call(rbind, lapply(c(.005, .01, .05), function(g) {
  iv <- adaptive_conformal(test$linear, y, hist0, alpha = .10, gamma = g)
  data.frame(method = sprintf("aci_linear_gamma_%s", g), gamma = g, coverage_90 = mean(y >= iv$lower & y <= iv$upper),
             winkler_90_mw = interval_score(y, iv$lower, iv$upper, .10), mean_width_90_mw = mean(iv$upper - iv$lower),
             worst_rolling90_coverage = min(stats::filter(as.numeric(y >= iv$lower & y <= iv$upper), rep(1 / 90, 90), sides = 1), na.rm = TRUE))
}))
split_roll <- min(stats::filter(as.numeric(y >= Q$conformal_linear[, i05] & y <= Q$conformal_linear[, i95]), rep(1 / 90, 90), sides = 1), na.rm = TRUE)

# ---- Phase 3: newsvendor reserve rule over the 60-scenario grid -----------------------------
grid <- expand.grid(threshold_pct = c(.80, .85, .90, .95), penalty_gbp = c(10000, 25000, 50000, 100000, 200000),
                    reserve_gbp_per_mw_day = c(25, 50, 100))
dec <- do.call(rbind, lapply(seq_len(nrow(grid)), function(i) {
  g <- grid[i, ]; thr <- stats::quantile(development$target_peak_mw, g$threshold_pct, names = FALSE)
  rc <- 500 * g$reserve_gbp_per_mw_day
  cost <- function(a) reserve_decision_cost(a, y, thr, gbp_per_mw_day = g$reserve_gbp_per_mw_day, penalty = g$penalty_gbp)
  nv <- function(q) newsvendor_action(prob_exceed(q, taus, thr), rc, g$penalty_gbp)
  cbind(g, peak_days = sum(y > thr), critical_fractile = min(1, rc / g$penalty_gbp),
        point_linear = cost(as.integer(test$linear > thr)), point_neso = cost(as.integer(test$neso_official > thr)),
        newsvendor_qra = cost(nv(Q$qra)), newsvendor_conformal_linear = cost(nv(Q$conformal_linear)))
}))
dec_summary <- do.call(rbind, lapply(c("point_neso", "newsvendor_qra", "newsvendor_conformal_linear"), function(m) data.frame(
  method = m, scenarios_cheaper_than_point_linear = sum(dec[[m]] < dec$point_linear),
  scenarios_dearer_than_point_linear = sum(dec[[m]] > dec$point_linear),
  total_cost_vs_point_linear_gbp = sum(dec[[m]] - dec$point_linear))))

# ---- Gate B (protocol_v2.yml) -------------------------------------------------------------
base <- score[score$method == "conformal_linear", ]
gate <- data.frame(
  method = c("qra", "aci_linear (best gamma)", "newsvendor_qra", "newsvendor_conformal_linear"),
  criterion = c("mean pinball < conformal_linear", "coverage nearer 0.90 and Winkler <= split conformal",
                "cheaper than point_linear in more scenarios than dearer", "cheaper than point_linear in more scenarios than dearer"),
  passed = c(score$mean_pinball_mw[score$method == "qra"] < base$mean_pinball_mw,
             { b <- aci[which.min(aci$winkler_90_mw), ]; abs(b$coverage_90 - .9) < abs(base$coverage_90 - .9) && b$winkler_90_mw <= base$winkler_90_mw },
             dec_summary$scenarios_cheaper_than_point_linear[2] > dec_summary$scenarios_dearer_than_point_linear[2],
             dec_summary$scenarios_cheaper_than_point_linear[3] > dec_summary$scenarios_dearer_than_point_linear[3]))
write_out(score, "v2_dev_probabilistic_scores.csv"); write_out(aci, "v2_dev_adaptive_conformal.csv")
write_out(dec, "v2_dev_reserve_grid.csv"); write_out(dec_summary, "v2_dev_reserve_summary.csv"); write_out(gate, "v2_gate_b.csv")

cat(sprintf("Development folds 2-%d, %d days. No 2026 or final-holdout data used.\n\n", max(folds), length(y)))
print(format(score, digits = 4), row.names = FALSE)
cat(sprintf("\nSplit conformal linear worst rolling-90-day coverage: %.3f\n", split_roll))
print(format(aci, digits = 4), row.names = FALSE)
cat("\n"); print(dec_summary, row.names = FALSE)
cat("\nGate B:\n"); print(gate, row.names = FALSE)
