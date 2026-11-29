\name{systematicenergylab}
\alias{systematicenergylab}
\alias{adjust_research_tests}
\alias{apply_preprocessor}
\alias{assert_point_in_time}
\alias{boosting_importance}
\alias{build_energy_features}
\alias{build_real_energy_features}
\alias{build_multi_asset_features}
\alias{capacity_summary}
\alias{cost_aware_backtest}
\alias{evaluate_holdout_once}
\alias{factor_attribution}
\alias{feature_drift_report}
\alias{fit_boosted_stumps}
\alias{fit_preprocessor}
\alias{historical_es}
\alias{max_drawdown}
\alias{multi_asset_signal}
\alias{pit_asof_join}
\alias{projected_mean_variance}
\alias{risk_limit_monitor}
\alias{risk_parity_weights}
\alias{scenario_analysis}
\alias{simulate_execution}
\alias{simulate_execution_reference}
\alias{strategy_metrics}
\alias{subperiod_metrics}
\alias{verify_data_manifest}
\alias{volatility_scaled_weights}
\alias{walk_forward_predict}
\alias{walk_forward_splits}
\title{Systematic Multi-Asset and Energy Research Lab}
\description{
Public functions for point-in-time feature construction, fold-local preprocessing,
walk-forward baseline and boosted-stump comparison, cost-aware portfolio analysis,
risk reporting, data-integrity checks, and native C++20 execution simulation.
}
\details{
The package is intentionally dependency-light. See the repository README and frozen
research protocol for the timing contract, assumptions, and end-to-end reproduction.
}
\seealso{\code{simulate_execution}, \code{walk_forward_predict},
\code{cost_aware_backtest}}
