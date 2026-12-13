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
\alias{adaptive_conformal}
\alias{adaptive_conformal_feedback}
\alias{conformal_quantiles}
\alias{fit_quantile_linear}
\alias{interval_score}
\alias{newsvendor_action}
\alias{pinball_loss}
\alias{prob_exceed}
\alias{qra_predict}
\alias{reserve_decision_cost}
\alias{predict.sel_quantile_linear}
\alias{giacomini_white}
\alias{model_confidence_set}
\alias{deflated_sharpe}
\alias{pbo_cscv}
\title{Systematic Multi-Asset and Energy Research Lab}
\description{
Public functions for point-in-time feature construction, fold-local preprocessing,
walk-forward baseline and boosted-stump comparison, cost-aware portfolio analysis,
risk reporting, data-integrity checks, native C++20 execution simulation, and
probabilistic forecasting utilities (quantile regression averaging, split and adaptive
conformal intervals, adaptive conformal updating with provisional-then-settled feedback, pinball and interval scores, and a newsvendor reserve rule), and
forecast-comparison and overfitting tests (Giacomini-White, model confidence set,
deflated Sharpe ratio, probability of backtest overfitting).
}
\details{
The package is intentionally dependency-light. See the repository README and frozen
research protocol for the timing contract, assumptions, and end-to-end reproduction.
}
\seealso{\code{simulate_execution}, \code{walk_forward_predict},
\code{cost_aware_backtest}}
