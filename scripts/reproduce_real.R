#!/usr/bin/env Rscript

args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
script_path <- if (length(file_arg)) sub("^--file=", "", file_arg[[1L]]) else "scripts/reproduce_real.R"
root <- normalizePath(file.path(dirname(script_path), ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "DESCRIPTION"))) root <- normalizePath(".", mustWork = TRUE)
old <- setwd(root); on.exit(setwd(old), add = TRUE)
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
manual_native_dll <- Sys.getenv("SEL_NATIVE_DLL")
if (nzchar(manual_native_dll) && file.exists(manual_native_dll)) dyn.load(normalizePath(manual_native_dll))
set.seed(20260801)

required <- c("data/interim/real_multi_asset_daily.csv", "data/interim/real_energy_daily.csv")
if (!all(file.exists(required))) stop("Run scripts/download_real_data.R before the real research pipeline")
out <- "outputs/real"; dir.create(out, recursive = TRUE, showWarnings = FALSE)
write_out <- function(x, name) write.csv(x, file.path(out, name), row.names = FALSE, na = "")

# -------------------------------------------------------------------------
# Track 1: liquid multi-asset public proxies
# -------------------------------------------------------------------------
multi_raw <- read.csv(required[1], stringsAsFactors = FALSE)
multi <- build_multi_asset_features(multi_raw)
multi <- multi[is.finite(multi$realized_return), ]
dates <- sort(unique(multi$date))
holdout_start <- dates[floor(length(dates) * .80) + 1L]
multi$sample <- ifelse(multi$date < holdout_start, "development", "final_holdout")
multi_protocol <- list(frozen = TRUE, frozen_at = "2026-08-01T20:00:00Z", seed = 20260801,
                       holdout_start = as.character(holdout_start),
                       signals = c("trend", "carry_proxy", "value_proxy", "defensive", "composite"),
                       costs = c(half_spread_bps = 1, fee_bps = .15, slippage_bps = .5,
                                 impact_bps = 12, execution_delay = 1, max_participation = .10))
multi_guard <- file.path(out, "MULTI_ASSET_HOLDOUT_EVALUATED.txt")
if (!file.exists(multi_guard)) writeLines(c(protocol_fingerprint(multi_protocol), multi_protocol$frozen_at), multi_guard)

signal_definitions <- list(
  trend = c("trend_20", "trend_60", "trend_120"), carry_proxy = "carry",
  value_proxy = "value", defensive = "defensive",
  composite = c("trend_20", "trend_60", "trend_120", "carry", "value", "defensive")
)
signal_backtests <- lapply(names(signal_definitions), function(signal_name) {
  z <- multi
  raw_signal <- tanh(multi_asset_signal(z, signal_definitions[[signal_name]]))
  z$signal <- volatility_scaled_weights(raw_signal, pmax(-z$defensive, 1e-4),
                                        annual_target = .10, max_abs_weight = .60)
  z <- enforce_gross_limit(z, gross_limit = 2)
  bt <- cost_aware_backtest(z, return_col = "realized_return", execution_delay = 1,
                            capital = 1e6, half_spread_bps = 1, fee_bps = .15,
                            slippage_bps = .5, impact_bps = 12, max_participation = .10)
  bt$signal_name <- signal_name; bt$sample <- z$sample[match(paste(bt$date, bt$asset), paste(z$date, z$asset))]
  bt
})
names(signal_backtests) <- names(signal_definitions)
portfolios <- lapply(signal_backtests, aggregate_portfolio_returns)

signal_metrics <- do.call(rbind, lapply(names(portfolios), function(nm) {
  p <- portfolios[[nm]]; p$sample <- ifelse(p$date < holdout_start, "development", "final_holdout")
  do.call(rbind, lapply(split(p, p$sample), function(z)
    cbind(signal = nm, sample = z$sample[1], strategy_metrics(z$net_return, z$turnover))))
}))
rownames(signal_metrics) <- NULL; write_out(signal_metrics, "multi_asset_signal_metrics.csv")

composite <- portfolios$composite
composite$sample <- ifelse(composite$date < holdout_start, "development", "final_holdout")
write_out(composite, "multi_asset_daily_returns.csv")
write_out(subperiod_metrics(composite$date, composite$net_return), "multi_asset_subperiod_metrics.csv")
write_out(capacity_summary(signal_backtests$composite, 1e6, .10), "multi_asset_capacity.csv")

# Static construction comparison: all parameters are estimated on development only,
# then applied without refitting to the final holdout.
wide <- reshape(multi[, c("date", "asset", "realized_return")], idvar = "date", timevar = "asset", direction = "wide")
wide <- wide[order(wide$date), ]; asset_names <- sub("realized_return\\.", "", names(wide)[-1])
ret <- as.matrix(wide[-1]); colnames(ret) <- asset_names
dev_ret <- ret[wide$date < holdout_start, , drop = FALSE]
hold_ret <- ret[wide$date >= holdout_start, , drop = FALSE]
sigma <- cov(dev_ret, use = "pairwise.complete.obs"); mu <- colMeans(dev_ret, na.rm = TRUE)
iv <- 1 / sqrt(diag(sigma)); iv <- iv / sum(iv)
rp <- risk_parity_weights(sigma)
mv <- projected_mean_variance(mu, sigma, lower = 0, upper = .60, gross_limit = 1)
construction_weights <- data.frame(asset = asset_names, inverse_volatility = iv,
                                   risk_parity = rp, constrained_mean_variance = mv)
write_out(construction_weights, "portfolio_construction_weights.csv")
construction_returns <- data.frame(
  date = wide$date[wide$date >= holdout_start],
  inverse_volatility = drop(hold_ret %*% iv), risk_parity = drop(hold_ret %*% rp),
  constrained_mean_variance = drop(hold_ret %*% mv)
)
write_out(construction_returns, "portfolio_construction_holdout.csv")

shocks <- rbind(inflation_shock = c(-.03, -.025, .015, .02),
                growth_crash = c(-.12, .04, .025, -.08),
                dollar_spike = c(-.04, .01, .06, -.05),
                oil_supply_shock = c(-.02, -.01, .01, .15))
colnames(shocks) <- asset_names
write_out(scenario_analysis(rp, shocks), "scenario_analysis.csv")
factor_frame <- as.data.frame(ret); names(factor_frame) <- tolower(asset_names)
aligned_strategy <- composite$net_return[match(wide$date, composite$date)]
write_out(factor_attribution(aligned_strategy, factor_frame), "factor_attribution.csv")

# -------------------------------------------------------------------------
# Track 2: real GB next-day peak-demand forecasting and reserve-risk decision
# -------------------------------------------------------------------------
energy_raw <- read.csv(required[2], stringsAsFactors = FALSE)
energy <- build_real_energy_features(energy_raw)
features <- c("neso_peak_forecast", "neso_mean_forecast", "temp_day1_mean", "temp_day1_min",
              "temp_day1_max", "peak_lag23", "peak_lag30", "peak_lag37", "peak_mean28",
              "forecast_bias_lag23", "dow_sin", "dow_cos", "annual_sin", "annual_cos")
energy <- energy[is.finite(energy$target_peak_mw) & is.finite(energy$peak_mean28), ]
cut <- floor(.80 * nrow(energy)); development <- energy[seq_len(cut), ]; holdout <- energy[(cut + 1):nrow(energy), ]
models <- c("naive", "technical", "linear", "boosted_stumps")
wf <- walk_forward_predict(development, features, "target_peak_mw", initial_train = 365,
                           validation_size = 90, step_size = 90, models = models,
                           boosting_rounds = 60, learning_rate = .05)
# The system operator's published forecast is an additional real-world baseline.
official <- do.call(rbind, lapply(wf$splits, function(s) data.frame(
  fold = match(list(s), wf$splits), row_id = s$validation, model = "neso_official",
  actual = development$target_peak_mw[s$validation], prediction = development$neso_peak_forecast[s$validation])))
wf_predictions <- rbind(wf$predictions, official)
comparison <- do.call(rbind, lapply(split(wf_predictions, wf_predictions$model), function(z)
  data.frame(model = z$model[1], rmse = rmse(z$actual, z$prediction), mae = mae(z$actual, z$prediction), rows = nrow(z))))
comparison <- comparison[order(comparison$rmse), ]; selected <- comparison$model[1]
write_out(comparison, "energy_validation_model_comparison.csv")
write_out(wf_predictions, "energy_walk_forward_predictions.csv")
importance_prep <- fit_preprocessor(development[, features, drop=FALSE])
importance_x <- apply_preprocessor(importance_prep, development[, features, drop=FALSE])
importance_model <- fit_boosted_stumps(importance_x, development$target_peak_mw,
                                       rounds=60, learning_rate=.05)
write_out(boosting_importance(importance_model), "energy_boosting_importance.csv")
fold_dispersion <- do.call(rbind, lapply(split(wf_predictions, list(wf_predictions$model, wf_predictions$fold)), function(z)
  data.frame(model = z$model[1], fold = z$fold[1], rmse = rmse(z$actual, z$prediction), mae = mae(z$actual, z$prediction))))
rownames(fold_dispersion) <- NULL; write_out(fold_dispersion, "energy_fold_dispersion.csv")

protocol <- list(frozen = TRUE, frozen_at = "2026-08-01T20:00:00Z", seed = 20260801,
                 target = "next_day_peak_national_demand_mw", holdout_start = as.character(min(holdout$date)),
                 selected_on_validation = selected, features = features, models = c(models, "neso_official"))
guard <- file.path(out, "REAL_HOLDOUT_EVALUATED.txt")
pred_path <- file.path(out, "energy_holdout_predictions.csv")
if (file.exists(guard) && file.exists(pred_path)) {
  hold_pred <- read.csv(pred_path, stringsAsFactors = FALSE)
} else {
  hold_pred <- fit_and_predict_models(development, holdout, features, "target_peak_mw", models,
                                      boosting_rounds = 60, learning_rate = .05)
  hold_pred <- rbind(hold_pred, data.frame(model = "neso_official", row_id = seq_len(nrow(holdout)),
                                           actual = holdout$target_peak_mw, prediction = holdout$neso_peak_forecast))
  writeLines(c(protocol_fingerprint(protocol), protocol$frozen_at), guard)
  write_out(hold_pred, "energy_holdout_predictions.csv")
}
hold_comparison <- do.call(rbind, lapply(split(hold_pred, hold_pred$model), function(z)
  data.frame(model = z$model[1], rmse = rmse(z$actual, z$prediction), mae = mae(z$actual, z$prediction))))
hold_comparison$selected_on_validation <- hold_comparison$model == selected
write_out(hold_comparison, "energy_holdout_model_comparison.csv")

# Economic decision: procure a 500 MW reserve block when predicted demand exceeds
# the development 90th percentile. Costs are explicit scenario assumptions.
threshold <- quantile(development$target_peak_mw, .90)
reserve_mw <- 500; reserve_gbp_per_mw_day <- 50; shortage_penalty_gbp <- 50000; switch_cost_gbp <- 1000
decision_rows <- lapply(unique(hold_pred$model), function(model) {
  z <- hold_pred[hold_pred$model == model, ]; action <- as.integer(z$prediction > threshold)
  actual_peak <- z$actual > threshold
  false_negative <- actual_peak & action == 0; false_positive <- !actual_peak & action == 1
  cost <- action * reserve_mw * reserve_gbp_per_mw_day + false_negative * shortage_penalty_gbp +
    c(action[1], abs(diff(action))) * switch_cost_gbp
  data.frame(date = holdout$date[z$row_id], model = model, predicted_peak_mw = z$prediction,
             actual_peak_mw = z$actual, reserve_action = action, false_negative = false_negative,
             false_positive = false_positive, daily_cost_gbp = cost)
})
reserve <- do.call(rbind, decision_rows); write_out(reserve, "energy_reserve_decisions.csv")
reserve_summary <- do.call(rbind, lapply(split(reserve, reserve$model), function(z) data.frame(
  model = z$model[1], total_cost_gbp = sum(z$daily_cost_gbp), reserve_days = sum(z$reserve_action),
  false_negatives = sum(z$false_negative), false_positives = sum(z$false_positive),
  cost_vs_no_reserve_gbp = sum(z$daily_cost_gbp) - sum(z$actual_peak_mw > threshold) * shortage_penalty_gbp)))
reserve_summary$selected_on_validation <- reserve_summary$model == selected
write_out(reserve_summary, "energy_economic_value.csv")

# Registered hypotheses and dependence-aware p-values; rejected ideas stay visible.
pred_wide <- reshape(wf_predictions[, c("fold", "row_id", "actual", "model", "prediction")],
                     idvar = c("fold", "row_id", "actual"), timevar = "model", direction = "wide")
tests <- data.frame(
  id = c("MA-01", "MA-02", "EN-01", "EN-02"),
  hypothesis = c("trend net return > 0", "composite improves on trend",
                 "linear squared error < official NESO", "boosting squared error < linear"),
  effect = c(mean(portfolios$trend$net_return), mean(portfolios$composite$net_return - portfolios$trend$net_return),
             mean((pred_wide$actual - pred_wide$prediction.neso_official)^2 - (pred_wide$actual - pred_wide$prediction.linear)^2),
             mean((pred_wide$actual - pred_wide$prediction.linear)^2 - (pred_wide$actual - pred_wide$prediction.boosted_stumps)^2)),
  p_value = c(moving_block_p_value(portfolios$trend$net_return, seed = 20260801),
              moving_block_p_value(portfolios$composite$net_return - portfolios$trend$net_return, seed = 20260802),
              moving_block_p_value((pred_wide$actual - pred_wide$prediction.neso_official)^2 - (pred_wide$actual - pred_wide$prediction.linear)^2, seed = 20260803),
              moving_block_p_value((pred_wide$actual - pred_wide$prediction.linear)^2 - (pred_wide$actual - pred_wide$prediction.boosted_stumps)^2, seed = 20260804))
)
write_out(adjust_research_tests(tests), "multiple_testing.csv")

write_out(feature_drift_report(development[seq_len(floor(nrow(development)/2)), ], holdout, features, .50),
          "feature_drift.csv")
write_out(risk_limit_monitor(composite$net_return, composite$gross_exposure,
                             signal_backtests$composite$participation, -.15, 2, .10),
          "risk_limit_monitor.csv")

# Native/reference execution comparison on real S&P 500 proxy bars. FRED has no
# volume, so the bar volumes are a disclosed capacity scenario, not observed volume.
eq <- multi_raw[multi_raw$asset == "EQ" & is.finite(multi_raw$level), ]
eq <- tail(eq[order(as.Date(eq$date)), ], 12)
bar_prices <- eq$level; bar_volumes <- rep(25000, length(bar_prices))
native_package <- requireNamespace("systematicenergylab", quietly = TRUE)
native_manual <- "systematicenergylab" %in% names(getLoadedDLLs())
engine <- if (native_package || native_manual) "cpp20_native" else "r_reference"
execute <- if (native_package) systematicenergylab::simulate_execution else if (native_manual) simulate_execution else simulate_execution_reference
execution <- lapply(c("market", "limit", "twap", "vwap"), function(kind) execute(
  bar_prices, bar_volumes, kind, side = 1, quantity = 10000,
  limit_price = if (kind == "limit") bar_prices[1] * 1.002 else NA_real_,
  params = list(latency_bars = 1, max_participation = .10, half_spread_bps = 1,
                fee_bps = .15, impact_bps_at_full_participation = 12)))
names(execution) <- c("market", "limit", "twap", "vwap")
fills <- do.call(rbind, lapply(names(execution), function(kind)
  cbind(engine = engine, order_type = kind, execution[[kind]]$fills)))
shortfall <- do.call(rbind, lapply(names(execution), function(kind)
  data.frame(engine = engine, order_type = kind, as.data.frame(execution[[kind]]$summary))))
write_out(fills, "execution_fill_log.csv"); write_out(shortfall, "execution_shortfall.csv")

cat(sprintf("Real P2 research complete. Validation-selected energy model: %s; holdout starts %s.\n",
            selected, min(holdout$date)))
