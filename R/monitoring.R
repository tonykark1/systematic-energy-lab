feature_drift_report <- function(reference, current, feature_cols, alert_threshold = 0.50) {
  rows <- lapply(feature_cols, function(nm) {
    ref <- reference[[nm]][is.finite(reference[[nm]])]
    cur <- current[[nm]][is.finite(current[[nm]])]
    scale <- safe_sd(ref)
    shift <- if (length(ref) && length(cur)) (mean(cur) - mean(ref)) / scale else NA_real_
    ratio <- if (length(ref) > 1L && length(cur) > 1L) stats::sd(cur) / scale else NA_real_
    data.frame(feature = nm, standardized_mean_shift = shift, volatility_ratio = ratio,
               alert = is.finite(shift) && abs(shift) > alert_threshold)
  })
  do.call(rbind, rows)
}

risk_limit_monitor <- function(portfolio_returns, gross_exposure, participation,
                               drawdown_limit = -0.15, gross_limit = 2,
                               participation_limit = 0.10) {
  data.frame(
    check = c("drawdown", "gross_exposure", "participation"),
    observed = c(max_drawdown(portfolio_returns), max(gross_exposure, na.rm = TRUE),
                 max(participation, na.rm = TRUE)),
    limit = c(drawdown_limit, gross_limit, participation_limit),
    breached = c(max_drawdown(portfolio_returns) < drawdown_limit,
                 max(gross_exposure, na.rm = TRUE) > gross_limit + 1e-12,
                 max(participation, na.rm = TRUE) > participation_limit + 1e-12)
  )
}
