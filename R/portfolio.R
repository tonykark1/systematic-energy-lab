volatility_scaled_weights <- function(signal, realized_vol, annual_target = 0.10,
                                      periods = 252, max_abs_weight = 0.60) {
  daily_target <- annual_target / sqrt(periods)
  clip(signal * daily_target / pmax(realized_vol, 1e-6), -max_abs_weight, max_abs_weight)
}

risk_parity_weights <- function(covariance, max_iter = 1000L, tolerance = 1e-8) {
  covariance <- as.matrix(covariance)
  n <- ncol(covariance)
  if (nrow(covariance) != n || n < 1L) stop("Covariance matrix must be square")
  w <- rep(1 / n, n)
  for (i in seq_len(max_iter)) {
    sigma_w <- drop(covariance %*% w)
    portfolio_var <- sum(w * sigma_w)
    contributions <- w * sigma_w / max(portfolio_var, 1e-12)
    target <- rep(1 / n, n)
    new_w <- w * target / pmax(abs(contributions), 1e-10)
    new_w <- pmax(new_w, 1e-10)
    new_w <- new_w / sum(new_w)
    if (max(abs(new_w - w)) < tolerance) break
    w <- 0.5 * w + 0.5 * new_w
  }
  as.numeric(w / sum(w))
}

projected_mean_variance <- function(expected_returns, covariance, risk_aversion = 5,
                                    lower = 0, upper = 0.60, gross_limit = 1,
                                    iterations = 2000L, learning_rate = 0.02) {
  mu <- as.numeric(expected_returns)
  covariance <- as.matrix(covariance)
  n <- length(mu)
  if (!all(dim(covariance) == c(n, n))) stop("Dimension mismatch in optimizer")
  lower <- rep(lower, length.out = n)
  upper <- rep(upper, length.out = n)
  w <- rep(min(gross_limit / n, upper), n)
  for (i in seq_len(iterations)) {
    gradient <- mu - risk_aversion * drop(covariance %*% w)
    w <- clip(w + learning_rate / sqrt(i) * gradient, lower, upper)
    gross <- sum(abs(w))
    if (gross > gross_limit) w <- w * gross_limit / gross
  }
  as.numeric(w)
}

#' Cost-aware delayed-execution backtest
cost_aware_backtest <- function(data, signal_col = "signal", return_col = "return",
                                asset_col = "asset", date_col = "date", adv_col = "adv",
                                capital = 1e6, execution_delay = 1L,
                                half_spread_bps = 1, fee_bps = 0.15,
                                slippage_bps = 0.5, impact_bps = 12,
                                max_participation = 0.10, max_abs_weight = 0.60) {
  data <- data[order(data[[asset_col]], data[[date_col]]), ]
  groups <- split(data, data[[asset_col]])
  result <- lapply(groups, function(g) {
    desired <- clip(g[[signal_col]], -max_abs_weight, max_abs_weight)
    desired[!is.finite(desired)] <- 0
    executed <- rep(0, nrow(g))
    turnover <- rep(0, nrow(g))
    participation <- rep(0, nrow(g))
    for (i in seq_len(nrow(g))) {
      requested <- if (i > execution_delay) desired[[i - execution_delay]] else 0
      previous <- if (i == 1L) 0 else executed[[i - 1L]]
      max_trade_weight <- max_participation * g[[adv_col]][[i]] / capital
      trade <- clip(requested - previous, -max_trade_weight, max_trade_weight)
      executed[[i]] <- previous + trade
      turnover[[i]] <- abs(trade)
      participation[[i]] <- if (g[[adv_col]][[i]] > 0) abs(trade) * capital / g[[adv_col]][[i]] else 0
    }
    linear_bps <- half_spread_bps + fee_bps + slippage_bps
    cost <- turnover * linear_bps / 10000 +
      turnover * impact_bps * sqrt(pmax(participation, 0) / max(max_participation, 1e-8)) / 10000
    g$desired_position <- desired
    g$position <- executed
    g$turnover <- turnover
    g$participation <- participation
    g$gross_return <- executed * g[[return_col]]
    g$cost <- cost
    g$net_return <- g$gross_return - cost
    g
  })
  out <- do.call(rbind, result)
  rownames(out) <- NULL
  out[order(out[[date_col]], out[[asset_col]]), ]
}
