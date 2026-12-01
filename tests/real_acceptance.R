#!/usr/bin/env Rscript
args <- commandArgs(FALSE); file_arg <- grep("^--file=", args, value=TRUE)
root <- normalizePath(file.path(dirname(sub("^--file=", "", file_arg[1])), ".."), mustWork=TRUE)
old <- setwd(root); on.exit(setwd(old), add=TRUE)

required <- c(
  "outputs/real/multi_asset_signal_metrics.csv", "outputs/real/multi_asset_subperiod_metrics.csv",
  "outputs/real/portfolio_construction_weights.csv", "outputs/real/scenario_analysis.csv",
  "outputs/real/factor_attribution.csv", "outputs/real/energy_validation_model_comparison.csv",
  "outputs/real/energy_holdout_model_comparison.csv", "outputs/real/energy_fold_dispersion.csv",
  "outputs/real/energy_boosting_importance.csv",
  "outputs/real/energy_economic_value.csv", "outputs/real/multiple_testing.csv",
  "outputs/real/execution_fill_log.csv", "outputs/real/execution_shortfall.csv",
  "outputs/real/energy_holdout_dm_test.csv", "outputs/real/energy_pooled_dm_test.csv",
  "outputs/real/energy_regime_errors.csv", "outputs/real/energy_reserve_sensitivity.csv",
  "outputs/real/energy_interval_coverage.csv", "outputs/real/ENERGY_ADDENDUM_PROTOCOL.txt",
  "outputs/real/v2_gate_b.csv", "outputs/real/energy_giacomini_white.csv",
  "outputs/real/energy_model_confidence_set.csv", "outputs/real/multi_asset_deflated_sharpe.csv",
  "outputs/real/multi_asset_pbo.csv", "outputs/real/FRESH_2026_EVALUATED.txt",
  "outputs/real/fresh_2026_predictions.csv", "outputs/real/fresh_2026_point_scores.csv",
  "outputs/real/fresh_2026_intervals.csv", "outputs/real/fresh_2026_reserve_decisions.csv",
  "outputs/real/REAL_HOLDOUT_EVALUATED.txt", "outputs/real/MULTI_ASSET_HOLDOUT_EVALUATED.txt",
  "reports/REAL_RESEARCH_REPORT.md", "reports/REAL_RESEARCH_PAPER.pdf",
  "python/systematic_energy_execution.py"
)
missing <- required[!file.exists(required)]
if (length(missing)) stop("Missing real acceptance artifacts: ", paste(missing, collapse=", "))

signals <- read.csv(required[1]); stopifnot(all(c("development","final_holdout") %in% signals$sample))
weights <- read.csv("outputs/real/portfolio_construction_weights.csv")
stopifnot(abs(sum(weights$risk_parity)-1) < 1e-6, all(weights$constrained_mean_variance >= 0), sum(abs(weights$constrained_mean_variance)) <= 1.000001)
models <- read.csv("outputs/real/energy_holdout_model_comparison.csv")
stopifnot(all(c("naive","technical","linear","boosted_stumps","neso_official") %in% models$model), sum(models$selected_on_validation)==1)
folds <- read.csv("outputs/real/energy_fold_dispersion.csv"); stopifnot(length(unique(folds$fold)) >= 3)
tests <- read.csv("outputs/real/multiple_testing.csv"); stopifnot(nrow(tests) >= 4, all(tests$adjusted_p_value >= tests$p_value))
fills <- read.csv("outputs/real/execution_fill_log.csv"); shortfall <- read.csv("outputs/real/execution_shortfall.csv")
stopifnot(all(c("market","limit","twap","vwap") %in% shortfall$order_type), all(fills$participation <= .1000001), all(shortfall$engine == "cpp20_native"))
real_script <- paste(readLines("scripts/reproduce_real.R", warn=FALSE), collapse="\n")
stopifnot(!grepl("data/raw/sample", real_script, fixed=TRUE))
cat("PASS full real-data acceptance audit\n")
