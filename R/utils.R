lag_vec <- function(x, k = 1L) {
  n <- length(x)
  k <- as.integer(k)
  if (k <= 0L) return(x)
  if (k >= n) return(rep(NA, n))
  c(rep(NA, k), head(x, n - k))
}

lead_vec <- function(x, k = 1L) {
  n <- length(x)
  k <- as.integer(k)
  if (k <= 0L) return(x)
  if (k >= n) return(rep(NA, n))
  c(tail(x, n - k), rep(NA, k))
}

rolling_apply <- function(x, width, fun, min_obs = width) {
  n <- length(x)
  out <- rep(NA_real_, n)
  for (i in seq_len(n)) {
    lo <- max(1L, i - width + 1L)
    z <- x[lo:i]
    z <- z[is.finite(z)]
    if (length(z) >= min_obs) out[i] <- fun(z)
  }
  out
}

rolling_mean <- function(x, width, min_obs = width) {
  rolling_apply(x, width, mean, min_obs)
}

rolling_sd <- function(x, width, min_obs = width) {
  rolling_apply(x, width, stats::sd, min_obs)
}

safe_sd <- function(x) {
  z <- stats::sd(x, na.rm = TRUE)
  if (!is.finite(z) || z < 1e-12) 1 else z
}

expanding_zscore <- function(x, min_obs = 20L) {
  out <- rep(NA_real_, length(x))
  for (i in seq_along(x)) {
    history <- x[seq_len(i)]
    history <- history[is.finite(history)]
    if (length(history) >= min_obs) out[[i]] <- (x[[i]] - mean(history)) / safe_sd(history)
  }
  out
}

clip <- function(x, lower, upper) pmax(lower, pmin(upper, x))

annualized_sharpe <- function(x, periods = 252) {
  x <- x[is.finite(x)]
  if (length(x) < 2L || stats::sd(x) == 0) return(NA_real_)
  sqrt(periods) * mean(x) / stats::sd(x)
}

max_drawdown <- function(x) {
  x <- x[is.finite(x)]
  if (!length(x)) return(NA_real_)
  wealth <- c(1, cumprod(1 + x))
  min(wealth / cummax(wealth) - 1)
}

historical_es <- function(x, level = 0.975) {
  x <- x[is.finite(x)]
  if (!length(x)) return(NA_real_)
  q <- stats::quantile(x, probs = 1 - level, names = FALSE, type = 8)
  mean(x[x <= q])
}

rmse <- function(actual, predicted) {
  ok <- is.finite(actual) & is.finite(predicted)
  if (!any(ok)) return(NA_real_)
  sqrt(mean((actual[ok] - predicted[ok])^2))
}

mae <- function(actual, predicted) {
  ok <- is.finite(actual) & is.finite(predicted)
  if (!any(ok)) return(NA_real_)
  mean(abs(actual[ok] - predicted[ok]))
}
