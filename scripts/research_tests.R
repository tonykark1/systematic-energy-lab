#!/usr/bin/env Rscript
# Protocol v2, phases 4-5: conditional forecast tests and backtest-overfitting checks.
# Uses only existing out-of-sample predictions and the v1 multi-asset snapshot (2022-2025).
# Nothing is refitted on, selected on, or read from 2026.
#   Phase 4: Giacomini-White (linear vs NESO) and the model confidence set (all energy models)
#   Phase 5: deflated Sharpe ratio and probability of backtest overfitting (multi-asset)
args <- commandArgs(FALSE); file_arg <- grep("^--file=", args, value = TRUE)
root <- if (length(file_arg)) normalizePath(file.path(dirname(sub("^--file=", "", file_arg[1])), ".."), mustWork = TRUE) else "."
old <- setwd(root); on.exit(setwd(old), add = TRUE)
for (f in list.files("R", pattern = "[.]R$", full.names = TRUE)) source(f)
out <- "outputs/real"
write_out <- function(x, name) write.csv(x, file.path(out, name), row.names = FALSE)

# ============================ Phase 4: energy =============================================
daily <- read.csv("data/interim/real_energy_daily.csv", stringsAsFactors = FALSE)
energy <- build_real_energy_features(daily)
energy <- energy[is.finite(energy$target_peak_mw) & is.finite(energy$peak_mean28), ]
cut <- floor(.80 * nrow(energy)); development <- energy[seq_len(cut), ]; holdout <- energy[(cut + 1):nrow(energy), ]
p90 <- stats::quantile(development$target_peak_mw, .90, names = FALSE)

wf <- read.csv(file.path(out, "energy_walk_forward_predictions.csv"), stringsAsFactors = FALSE)
ho <- read.csv(file.path(out, "energy_holdout_predictions.csv"), stringsAsFactors = FALSE)
models <- c("linear", "neso_official", "boosted_stumps", "technical", "naive")
wide <- function(d, frame) {
  w <- reshape(d[d$model %in% models, c("row_id", "model", "actual", "prediction")],
               idvar = c("row_id", "actual"), timevar = "model", direction = "wide")
  names(w) <- sub("^prediction[.]", "", names(w)); w <- w[order(w$row_id), ]
  w$date <- as.Date(frame$date[w$row_id]); w
}
W <- list(walk_forward = wide(wf, development), final_holdout = wide(ho, holdout))
stopifnot(abs(sqrt(mean((W$final_holdout$actual - W$final_holdout$linear)^2)) - 687) < 1)

# Instruments are known when the forecast is made: calendar month, NESO's own forecast,
# and the loss differential 23 days earlier (NESO actuals are published with a 23-day lag).
gw_frame <- function(w) {
  d <- ((w$actual - w$linear)^2 - (w$actual - w$neso_official)^2) / 1e6   # MW^2 in millions
  month <- as.integer(format(w$date, "%m"))
  data.frame(d = d, const = 1, winter = as.integer(month %in% c(11, 12, 1, 2, 3)),
             neso_above_p90 = as.integer(w$neso_official > p90), d_lag23 = c(rep(NA, 23), head(d, -23)))
}
G <- lapply(W, gw_frame); G$pooled <- rbind(G$walk_forward, G$final_holdout)
inst_sets <- list(constant_only = "const", calendar_and_level = c("const", "winter", "neso_above_p90"),
                  full = c("const", "winter", "neso_above_p90", "d_lag23"))
gw <- do.call(rbind, lapply(names(G), function(s) do.call(rbind, lapply(names(inst_sets), function(k) {
  r <- giacomini_white(G[[s]]$d, as.matrix(G[[s]][, inst_sets[[k]], drop = FALSE]))
  cf <- r$coefficients
  data.frame(sample = s, instruments = k, n = r$n, df = r$df, gw_statistic = r$statistic, p_value = r$p_value,
             coef_const = cf[["const"]], coef_winter = if ("winter" %in% names(cf)) cf[["winter"]] else NA,
             coef_neso_above_p90 = if ("neso_above_p90" %in% names(cf)) cf[["neso_above_p90"]] else NA,
             coef_d_lag23 = if ("d_lag23" %in% names(cf)) cf[["d_lag23"]] else NA)
}))))
gw$note <- "d = squared error(linear) - squared error(NESO), millions of MW^2; negative favours linear"

mcs <- do.call(rbind, lapply(c("walk_forward", "final_holdout", "pooled"), function(s) {
  w <- if (s == "pooled") rbind(W$walk_forward, W$final_holdout) else W[[s]]
  L <- sapply(models, function(m) (w$actual - w[[m]])^2 / 1e6)
  r <- model_confidence_set(L, alpha = .10, B = 2000, block = 10, seed = 20261201)
  cbind(sample = s, n = nrow(L), r, rmse_mw = sqrt(r$mean_loss * 1e6))
}))

# ============================ Phase 5: multi-asset ========================================
multi_raw <- read.csv("data/interim/real_multi_asset_daily.csv", stringsAsFactors = FALSE)
multi <- build_multi_asset_features(multi_raw); multi <- multi[is.finite(multi$realized_return), ]
dates <- sort(unique(multi$date)); holdout_start <- dates[floor(length(dates) * .80) + 1L]
signal_definitions <- list(
  trend = c("trend_20", "trend_60", "trend_120"), carry_proxy = "carry", value_proxy = "value",
  defensive = "defensive", composite = c("trend_20", "trend_60", "trend_120", "carry", "value", "defensive"))
# Grid: the five pre-registered signals x three signal-squashing scales (1 = the frozen v1 choice).
grid <- expand.grid(signal = names(signal_definitions), scale = c(.5, 1, 2), stringsAsFactors = FALSE)
run <- function(signal, scale) {
  z <- multi
  z$signal <- volatility_scaled_weights(tanh(scale * multi_asset_signal(z, signal_definitions[[signal]])),
                                        pmax(-z$defensive, 1e-4), annual_target = .10, max_abs_weight = .60)
  z <- enforce_gross_limit(z, gross_limit = 2)
  bt <- cost_aware_backtest(z, return_col = "realized_return", execution_delay = 1, capital = 1e6,
                            half_spread_bps = 1, fee_bps = .15, slippage_bps = .5, impact_bps = 12, max_participation = .10)
  p <- aggregate_portfolio_returns(bt); stats::setNames(p$net_return, as.character(p$date))
}
R <- do.call(cbind, lapply(seq_len(nrow(grid)), function(i) run(grid$signal[i], grid$scale[i])))
colnames(R) <- sprintf("%s_x%s", grid$signal, grid$scale)
is_hold <- as.Date(rownames(R)) >= as.Date(holdout_start)
frozen <- read.csv(file.path(out, "multi_asset_signal_metrics.csv"))
chk <- annualized_sharpe(R[is_hold, "composite_x1"])
stopifnot(abs(chk - frozen$sharpe[frozen$signal == "composite" & frozen$sample == "final_holdout"]) < 1e-6)

per_sr <- function(M) apply(M, 2, function(x) mean(x) / stats::sd(x))
v1 <- sprintf("%s_x1", names(signal_definitions))
hold_sr <- per_sr(R[is_hold, v1]); dev_sr_all <- per_sr(R[!is_hold, ])
best_hold <- names(which.max(hold_sr))
dsr <- rbind(
  cbind(case = "composite, final holdout (pre-registered headline)", deflated_sharpe(R[is_hold, "composite_x1"], 5, hold_sr)),
  cbind(case = sprintf("%s, final holdout (best of 5 after the fact)", best_hold), deflated_sharpe(R[is_hold, best_hold], 5, hold_sr)),
  cbind(case = sprintf("%s, development (best of 15 grid)", names(which.max(dev_sr_all))),
        deflated_sharpe(R[!is_hold, which.max(dev_sr_all)], 15, dev_sr_all)))

pb_dev <- pbo_cscv(R[!is_hold, ], S = 10); pb_all <- pbo_cscv(R, S = 10)
pbo <- data.frame(sample = c("development", "development_plus_holdout"), days = c(sum(!is_hold), nrow(R)),
                  strategies = ncol(R), splits = c(pb_dev$n_splits, pb_all$n_splits),
                  pbo = c(pb_dev$pbo, pb_all$pbo), prob_selected_loses_oos = c(pb_dev$prob_oos_loss, pb_all$prob_oos_loss))

write_out(gw, "energy_giacomini_white.csv"); write_out(mcs, "energy_model_confidence_set.csv")
write_out(dsr, "multi_asset_deflated_sharpe.csv"); write_out(pbo, "multi_asset_pbo.csv")
write_out(data.frame(strategy = colnames(R), development_sharpe = dev_sr_all * sqrt(252),
                     holdout_sharpe = per_sr(R[is_hold, ]) * sqrt(252)), "multi_asset_strategy_grid.csv")

print(format(gw[, 1:10], digits = 3), row.names = FALSE)
cat("\n"); print(format(mcs, digits = 4), row.names = FALSE)
cat("\n"); print(format(dsr, digits = 3), row.names = FALSE)
cat("\n"); print(format(pbo, digits = 3), row.names = FALSE)
