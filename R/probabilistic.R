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
