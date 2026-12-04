# Probabilistic forecasting and decision utilities (base R, dependency-free).

# Mean pinball (quantile) loss of predictions `q` for observations `y` at level `tau`.
pinball_loss <- function(y, q, tau) {
  u <- y - q
  mean(ifelse(u >= 0, tau * u, (tau - 1) * u))
}

# Linear quantile regression by iteratively reweighted least squares.
# x: numeric matrix of regressors (an intercept is added); y: response; tau in (0, 1).
fit_quantile_linear <- function(x, y, tau, ridge = 1e-6, max_iter = 200L, tol = 1e-9, eps = 1e-6) {
  x <- as.matrix(x)
  if (tau <= 0 || tau >= 1) stop("tau must lie strictly between 0 and 1")
  if (nrow(x) != length(y)) stop("x and y must have the same number of rows")
  center <- colMeans(x); scale <- apply(x, 2, stats::sd); scale[!is.finite(scale) | scale == 0] <- 1
  z <- cbind(1, sweep(sweep(x, 2, center), 2, scale, "/"))
  pen <- diag(c(0, rep(ridge, ncol(z) - 1L)), ncol(z))
  beta <- solve(crossprod(z) + pen, crossprod(z, y))
  for (i in seq_len(max_iter)) {
    r <- as.vector(y - z %*% beta)
    w <- ifelse(r >= 0, tau, 1 - tau) / pmax(abs(r), eps)
    beta_new <- solve(crossprod(z, z * w) + pen, crossprod(z, w * y))
    if (max(abs(beta_new - beta)) < tol * (1 + max(abs(beta)))) { beta <- beta_new; break }
    beta <- beta_new
  }
  structure(list(beta = as.vector(beta), center = center, scale = scale, tau = tau,
                 columns = colnames(x)), class = "sel_quantile_linear")
}

predict.sel_quantile_linear <- function(object, newdata, ...) {
  x <- as.matrix(newdata)
  z <- cbind(1, sweep(sweep(x, 2, object$center), 2, object$scale, "/"))
  as.vector(z %*% object$beta)
}

# Quantile regression averaging: one quantile regression per level on sister forecasts.
# Returns a matrix (rows = newdata, columns = taus), sorted row-wise to remove crossings.
qra_predict <- function(train_x, train_y, new_x, taus) {
  out <- vapply(taus, function(tau) predict(fit_quantile_linear(train_x, train_y, tau), new_x),
                numeric(nrow(as.matrix(new_x))))
  out <- matrix(out, ncol = length(taus))
  out <- t(apply(out, 1L, sort))
  colnames(out) <- format(taus)
  out
}

# Split-conformal quantiles: point forecast plus empirical residual quantiles.
conformal_quantiles <- function(point, residuals, taus) {
  off <- stats::quantile(residuals, taus, names = FALSE, type = 7)
  out <- outer(point, off, "+")
  colnames(out) <- format(taus)
  out
}

# Adaptive conformal inference (Gibbs & Candes, 2021) for a central interval.
# residual quantiles are taken from a growing history; alpha_t is updated online.
adaptive_conformal <- function(point, actual, history, alpha = 0.10, gamma = 0.01) {
  n <- length(point); lo <- hi <- numeric(n); a <- alpha; res <- history
  for (t in seq_len(n)) {
    at <- min(max(a, 1e-4), 0.9999)
    q <- stats::quantile(res, c(at / 2, 1 - at / 2), names = FALSE, type = 7)
    lo[t] <- point[t] + q[1]; hi[t] <- point[t] + q[2]
    err <- as.numeric(actual[t] < lo[t] || actual[t] > hi[t])
    a <- a + gamma * (alpha - err)
    res <- c(res, actual[t] - point[t])  # outcome becomes known before the next decision
  }
  data.frame(lower = lo, upper = hi)
}

# Interval score (Winkler) for a central (1 - alpha) interval.
interval_score <- function(y, lower, upper, alpha) {
  mean((upper - lower) + (2 / alpha) * (lower - y) * (y < lower) + (2 / alpha) * (y - upper) * (y > upper))
}

# Probability that the outcome exceeds `threshold`, from a row of quantiles at levels `taus`.
# Linear interpolation of the CDF between quantiles; flat tails beyond the outer levels.
prob_exceed <- function(quantiles, taus, threshold) {
  quantiles <- as.matrix(quantiles)
  apply(quantiles, 1L, function(q) {
    if (threshold <= q[1]) return(1 - taus[1] / 2)
    if (threshold >= q[length(q)]) return((1 - taus[length(taus)]) / 2)
    1 - stats::approx(q, taus, xout = threshold, ties = "ordered")$y
  })
}

# Newsvendor reserve rule: procure when P(exceed) exceeds the cost ratio.
newsvendor_action <- function(p_exceed, reserve_cost, shortage_penalty) {
  as.integer(p_exceed > reserve_cost / shortage_penalty)
}

# Reserve decision cost used throughout the energy track.
reserve_decision_cost <- function(action, actual, threshold, reserve_mw = 500,
                                  gbp_per_mw_day = 50, penalty = 50000, switch_cost = 1000) {
  shortfall <- actual > threshold & action == 0
  sum(action * reserve_mw * gbp_per_mw_day + shortfall * penalty +
        c(action[1], abs(diff(action))) * switch_cost)
}

# Adaptive conformal inference with realistic outcome feedback (protocol v3).
# The interval for target t is formed before outcome t. Provisional outcome s becomes usable at
# step s + 1; settled outcome s at step s + delay. Regimes:
#   oracle       settled outcome used at s + 1 (infeasible when delay > 1; reference)
#   delayed      settled outcome used at s + delay; nothing earlier
#   provisional  provisional outcome used at s + 1 as if final; never corrected
#   corrected    provisional used at s + 1; at s + delay its contribution to alpha_t and to the
#                residual pool is replaced exactly by the settled outcome
#   debiased     as corrected, but the provisional outcome is first shifted by the mean revision
#                (settled - provisional) over the last `debias_window` already-settled steps
# Unlike adaptive_conformal(), alpha_t is not clamped: alpha_t <= 0 gives the whole real line and
# alpha_t >= 1 an empty interval (coded lower = upper = NA, always a miss). This boundary
# behaviour is what the coverage guarantee needs. Set update_pool = FALSE to keep the residual
# pool fixed at `history`.
adaptive_conformal_feedback <- function(point, settled, provisional = settled, history,
                                        regime = c("oracle", "delayed", "provisional", "corrected", "debiased"),
                                        delay = 1L, alpha = 0.10, gamma = 0.01, debias_window = 90L,
                                        update_pool = TRUE, taus = NULL) {
  regime <- match.arg(regime); n <- length(point); delay <- as.integer(delay)
  Qm <- if (length(taus)) matrix(NA_real_, n, length(taus)) else NULL
  if (delay < 1L) stop("delay must be at least 1 step")
  lo <- hi <- a_path <- rep(NA_real_, n); miss_used <- rep(NA_real_, n)
  pool <- rep(NA_real_, n)                       # residual of step s currently in the pool
  a <- alpha
  miss <- function(s, y) if (is.na(lo[s]) && is.na(hi[s])) {
    if (a_path[s] <= 0) 0 else 1 } else as.numeric(y < lo[s] || y > hi[s])
  bias_at <- function(t) {
    k <- seq_len(max(0L, t - delay)); k <- utils::tail(k, debias_window)
    if (length(k)) mean(settled[k] - provisional[k]) else 0
  }
  for (t in seq_len(n)) {
    s <- t - 1L
    if (s >= 1L) {
      if (regime == "oracle") {
        e <- miss(s, settled[s]); a <- a + gamma * (alpha - e); pool[s] <- settled[s] - point[s]
      } else if (regime != "delayed") {
        y_p <- provisional[s] + if (regime == "debiased") bias_at(s) else 0
        miss_used[s] <- miss(s, y_p); a <- a + gamma * (alpha - miss_used[s]); pool[s] <- y_p - point[s]
      }
    }
    s <- t - delay
    if (s >= 1L && regime %in% c("delayed", "corrected", "debiased")) {
      e <- miss(s, settled[s])
      a <- a + if (regime == "delayed") gamma * (alpha - e) else gamma * (miss_used[s] - e)
      pool[s] <- settled[s] - point[s]
    }
    a_path[t] <- a
    res <- if (update_pool) c(history, pool[!is.na(pool)]) else history
    if (length(taus)) Qm[t, ] <- point[t] + stats::quantile(res, taus, names = FALSE, type = 7)
    if (a <= 0) { lo[t] <- -Inf; hi[t] <- Inf }
    else if (a < 1) {
      q <- stats::quantile(res, c(a / 2, 1 - a / 2), names = FALSE, type = 7)
      lo[t] <- point[t] + q[1]; hi[t] <- point[t] + q[2]
    }
  }
  covered <- vapply(seq_len(n), function(t) 1 - miss(t, settled[t]), 0)
  out <- data.frame(lower = lo, upper = hi, alpha_t = a_path, covered = covered)
  if (length(taus)) attr(out, "quantiles") <- Qm   # point + pool quantiles at `taus` (decision use)
  out
}
