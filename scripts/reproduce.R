#!/usr/bin/env Rscript

args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
script_path <- if (length(file_arg)) sub("^--file=", "", file_arg[[1L]]) else "scripts/reproduce.R"
root <- normalizePath(file.path(dirname(script_path), ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "DESCRIPTION"))) root <- normalizePath(".", mustWork = TRUE)
old <- setwd(root)
on.exit(setwd(old), add = TRUE)

r_files <- list.files("R", pattern = "\\.R$", full.names = TRUE)
for (f in r_files) source(f)
manual_native_dll <- Sys.getenv("SEL_NATIVE_DLL")
if (nzchar(manual_native_dll) && file.exists(manual_native_dll)) {
  dyn.load(normalizePath(manual_native_dll))
}
dir.create("outputs", showWarnings = FALSE)

if (!all(file.exists(c("data/raw/sample/multi_asset_daily.csv", "data/raw/sample/energy_daily.csv")))) {
  source("scripts/generate_sample_data.R")
}
integrity <- verify_data_manifest(".")
write.csv(integrity, "outputs/data_integrity.csv", row.names = FALSE)

# Multi-asset track ----------------------------------------------------------
multi_raw <- read.csv("data/raw/sample/multi_asset_daily.csv", stringsAsFactors = FALSE)
multi <- build_multi_asset_features(multi_raw)
signal_definitions <- list(trend = c("trend_20", "trend_60", "trend_120"), carry = "carry",
                           value = "value", defensive = "defensive",
                           composite = c("trend_20", "trend_60", "trend_120", "carry", "value", "defensive"))
signal_backtests <- lapply(names(signal_definitions), function(signal_name) {
  z <- multi
  raw_signal <- tanh(multi_asset_signal(z, signal_definitions[[signal_name]]))
  z$signal <- volatility_scaled_weights(raw_signal, pmax(-z$defensive, 1e-4),
                                        annual_target = 0.10, max_abs_weight = 0.60)
  z <- enforce_gross_limit(z, gross_limit = 2)
  bt <- cost_aware_backtest(z, return_col = "realized_return", execution_delay = 1L,
                            capital = 1e6, half_spread_bps = 1, fee_bps = 0.15,
                            slippage_bps = 0.5, impact_bps = 12,
                            max_participation = 0.10)
  bt$signal_name <- signal_name
  bt
})
names(signal_backtests) <- names(signal_definitions)
multi_bt <- signal_backtests$composite
portfolio <- aggregate_portfolio_returns(multi_bt)
write.csv(portfolio, "outputs/multi_asset_returns.csv", row.names = FALSE)
write.csv(subperiod_metrics(portfolio$date, portfolio$net_return),
          "outputs/subperiod_metrics.csv", row.names = FALSE)
write.csv(capacity_summary(multi_bt, 1e6, 0.10), "outputs/capacity.csv", row.names = FALSE)

strategy_rows <- rbind(
  cbind(track = "multi_asset", series = "gross", strategy_metrics(portfolio$gross_return, portfolio$turnover)),
  cbind(track = "multi_asset", series = "net", strategy_metrics(portfolio$net_return, portfolio$turnover)),
  cbind(track = "multi_asset", series = "benchmark", strategy_metrics(portfolio$benchmark_return))
)
signal_portfolios <- lapply(signal_backtests, aggregate_portfolio_returns)
signal_comparison <- do.call(rbind, lapply(names(signal_backtests), function(signal_name) {
  p <- signal_portfolios[[signal_name]]
  cbind(signal = signal_name, series = "gross", strategy_metrics(p$gross_return, p$turnover),
        net_annual_return = strategy_metrics(p$net_return)$annual_return,
        net_sharpe = strategy_metrics(p$net_return)$sharpe,
        net_max_drawdown = strategy_metrics(p$net_return)$max_drawdown)
}))
write.csv(signal_comparison, "outputs/signal_comparison.csv", row.names = FALSE)

# Portfolio-construction comparison at the final development date.
wide_ret <- reshape(multi[, c("date", "asset", "realized_return")], idvar = "date",
                    timevar = "asset", direction = "wide")
ret_matrix <- as.matrix(wide_ret[, -1, drop = FALSE])
covariance <- stats::cov(tail(ret_matrix, 252), use = "pairwise.complete.obs")
mu <- colMeans(tail(ret_matrix, 252), na.rm = TRUE)
rp <- risk_parity_weights(covariance)
mv <- projected_mean_variance(mu, covariance, lower = 0, upper = 0.60, gross_limit = 1)
portfolio_weights <- data.frame(asset = sub("realized_return\\.", "", colnames(ret_matrix)),
                                risk_parity = rp, constrained_mean_variance = mv)
write.csv(portfolio_weights, "outputs/portfolio_weights.csv", row.names = FALSE)

shocks <- rbind(inflation_shock = c(-0.03, -0.025, 0.015, 0.02),
                growth_crash = c(-0.12, 0.04, 0.025, -0.08),
                dollar_spike = c(-0.04, 0.01, 0.06, -0.05))
write.csv(scenario_analysis(rp, shocks), "outputs/scenarios.csv", row.names = FALSE)

factor_frame <- data.frame(equity = ret_matrix[, 1], duration = ret_matrix[, 2],
                           dollar = ret_matrix[, 3], commodity = ret_matrix[, 4])
write.csv(factor_attribution(portfolio$net_return, factor_frame),
          "outputs/factor_attribution.csv", row.names = FALSE)

# Energy track ---------------------------------------------------------------
energy_raw <- read.csv("data/raw/sample/energy_daily.csv", stringsAsFactors = FALSE)
energy <- build_energy_features(energy_raw)
feature_cols <- c("temp_forecast", "gas_lag1", "load_mean28", "load_lag2", "load_lag7",
                  "load_lag14", "dow_sin", "dow_cos", "annual_sin", "annual_cos")
energy <- energy[is.finite(energy$target_load) & is.finite(energy$load_mean28), ]
cut <- floor(0.80 * nrow(energy))
development <- energy[seq_len(cut), ]
holdout <- energy[seq.int(cut + 1L, nrow(energy)), ]
models <- c("naive", "technical", "linear", "boosted_stumps")
wf <- walk_forward_predict(development, feature_cols, "target_load",
                           initial_train = 504, validation_size = 126, step_size = 63,
                           models = models, boosting_rounds = 40, learning_rate = 0.05)
write.csv(wf$comparison, "outputs/model_comparison.csv", row.names = FALSE)
write.csv(wf$predictions, "outputs/walk_forward_predictions.csv", row.names = FALSE)
model_fold_dispersion <- do.call(rbind, lapply(split(wf$predictions, list(wf$predictions$model, wf$predictions$fold)), function(z) {
  data.frame(model = z$model[[1L]], fold = z$fold[[1L]], rmse = rmse(z$actual, z$prediction),
             mae = mae(z$actual, z$prediction), rows = nrow(z))
}))
rownames(model_fold_dispersion) <- NULL
write.csv(model_fold_dispersion, "outputs/model_fold_dispersion.csv", row.names = FALSE)
selected <- wf$comparison$model[which.min(wf$comparison$rmse)]
protocol <- list(frozen = TRUE, frozen_at = "2026-08-01T00:00:00Z", seed = 20260801,
                 holdout_start = as.character(min(holdout$date)),
                 features = feature_cols, models = models, selected_on_validation = selected,
                 target = "next_day_load_mwh", costs = c(spread_bps = 1, fee_bps = 0.15))
reset_holdout <- identical(tolower(Sys.getenv("RESET_HOLDOUT", "false")), "true")
if (file.exists("outputs/HOLDOUT_EVALUATED.txt") && file.exists("outputs/holdout_predictions.csv") && !reset_holdout) {
  holdout_predictions <- read.csv("outputs/holdout_predictions.csv", stringsAsFactors = FALSE)
} else {
  holdout_predictions <- evaluate_holdout_once(
    protocol,
    function() fit_and_predict_models(development, holdout, feature_cols, "target_load", models),
    "outputs/HOLDOUT_EVALUATED.txt", reset = reset_holdout
  )
}
write.csv(holdout_predictions, "outputs/holdout_predictions.csv", row.names = FALSE)
holdout_comparison <- do.call(rbind, lapply(split(holdout_predictions, holdout_predictions$model), function(z) {
  data.frame(model = z$model[[1L]], rmse = rmse(z$actual, z$prediction), mae = mae(z$actual, z$prediction))
}))
rownames(holdout_comparison) <- NULL
write.csv(holdout_comparison, "outputs/holdout_model_comparison.csv", row.names = FALSE)

selected_pred <- holdout_predictions[holdout_predictions$model == selected, ]
energy_eval <- holdout[selected_pred$row_id, ]
peak_threshold <- stats::quantile(development$target_load, 0.90, na.rm = TRUE)
energy_eval$position <- as.numeric(selected_pred$prediction > peak_threshold)
energy_eval$energy_return <- energy_eval$target_price / energy_eval$current_price - 1
energy_eval$turnover <- abs(c(energy_eval$position[[1L]], diff(energy_eval$position)))
energy_eval$gross_strategy_return <- energy_eval$position * energy_eval$energy_return
energy_eval$net_strategy_return <- energy_eval$gross_strategy_return - energy_eval$turnover * 5 / 10000
write.csv(energy_eval, "outputs/energy_economic_signal.csv", row.names = FALSE)
strategy_rows <- rbind(
  strategy_rows,
  cbind(track = "energy_peak_risk", series = "gross", strategy_metrics(energy_eval$gross_strategy_return, energy_eval$turnover)),
  cbind(track = "energy_peak_risk", series = "net", strategy_metrics(energy_eval$net_strategy_return, energy_eval$turnover)),
  cbind(track = "energy_peak_risk", series = "benchmark", strategy_metrics(energy_eval$energy_return))
)
write.csv(strategy_rows, "outputs/strategy_metrics.csv", row.names = FALSE)

drift <- feature_drift_report(development[seq_len(floor(nrow(development) / 2)), ], holdout,
                              feature_cols, alert_threshold = 0.50)
write.csv(drift, "outputs/feature_drift.csv", row.names = FALSE)
write.csv(risk_limit_monitor(portfolio$net_return, portfolio$gross_exposure,
                             multi_bt$participation, drawdown_limit = -0.15,
                             gross_limit = 2, participation_limit = 0.10),
          "outputs/risk_limit_monitor.csv", row.names = FALSE)

# Registered family: one-sided moving-block bootstrap p-values preserve serial dependence.
pred_wide <- reshape(wf$predictions[, c("fold", "row_id", "actual", "model", "prediction")],
                     idvar = c("fold", "row_id", "actual"), timevar = "model", direction = "wide")
trend_net <- signal_portfolios$trend$net_return
composite_net <- signal_portfolios$composite$net_return
naive_loss <- (pred_wide$actual - pred_wide$prediction.naive)^2
linear_loss <- (pred_wide$actual - pred_wide$prediction.linear)^2
boost_loss <- (pred_wide$actual - pred_wide$prediction.boosted_stumps)^2
research_tests <- data.frame(
  id = c("MA-01", "MA-02", "MA-03", "EN-01", "EN-02", "EX-01"),
  effect = c(mean(trend_net), mean(composite_net - trend_net), NA_real_,
             mean(naive_loss - linear_loss), mean(linear_loss - boost_loss), NA_real_),
  p_value = c(moving_block_p_value(trend_net, seed = 20260801),
              moving_block_p_value(composite_net - trend_net, seed = 20260802),
              NA_real_,
              moving_block_p_value(naive_loss - linear_loss, seed = 20260803),
              moving_block_p_value(linear_loss - boost_loss, seed = 20260804),
              NA_real_)
)
write.csv(adjust_research_tests(research_tests), "outputs/multiple_testing.csv", row.names = FALSE)

# Native C++ execution is used when installed; the matching R reference keeps source-mode reproducible.
market <- list(prices = c(100, 100.03, 99.98, 100.05, 100.01, 100.08),
               volumes = c(10000, 14000, 12000, 16000, 11000, 15000))
native_package <- requireNamespace("systematicenergylab", quietly = TRUE)
native_manual <- "systematicenergylab" %in% names(getLoadedDLLs())
execution_engine <- if (native_package || native_manual) "cpp20_native" else "r_reference"
execution_function <- if (native_package) systematicenergylab::simulate_execution else if (native_manual) simulate_execution else simulate_execution_reference
execution <- lapply(c("market", "limit", "twap", "vwap"), function(kind) {
  execution_function(
    market$prices, market$volumes, kind, side = 1, quantity = 3000,
    limit_price = if (kind == "limit") 100.04 else NA_real_,
    params = list(latency_bars = 1, max_participation = 0.10))
})
names(execution) <- c("market", "limit", "twap", "vwap")
fills <- do.call(rbind, lapply(names(execution), function(kind) {
  cbind(engine = execution_engine, order_type = kind, execution[[kind]]$fills)
}))
summaries <- do.call(rbind, lapply(names(execution), function(kind) {
  data.frame(engine = execution_engine, order_type = kind, as.data.frame(execution[[kind]]$summary))
}))
write.csv(fills, "outputs/fill_log.csv", row.names = FALSE)
write.csv(summaries, "outputs/implementation_shortfall.csv", row.names = FALSE)

cat(sprintf("Reproduction complete. Selected energy model on validation: %s.\n", selected))
