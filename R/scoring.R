# Scoring rules for quantile forecasts and binary event probabilities (base R).

#' Weighted interval score (Bracher, Ray, Gneiting & Reich 2021)
#'
#' @param y Observations (length n).
#' @param quantiles n x K matrix of predictive quantiles at levels `taus`.
#' @param taus Quantile levels. Must contain 0.5 and symmetric pairs (tau, 1 - tau).
#' @return Vector of per-observation WIS values: (|y - m| / 2 + sum_k alpha_k / 2 * IS_alpha_k) / (K + 1/2).
weighted_interval_score <- function(y, quantiles, taus) {
  Q <- as.matrix(quantiles); if (ncol(Q) != length(taus)) stop("quantiles and taus do not match")
  med <- which(abs(taus - 0.5) < 1e-9); if (!length(med)) stop("taus must contain 0.5")
  low <- which(taus < 0.5 - 1e-9)
  hi <- vapply(taus[low], function(t) { j <- which(abs(taus - (1 - t)) < 1e-9); if (!length(j)) NA_integer_ else j }, 1L)
  if (anyNA(hi)) stop("taus must contain symmetric pairs (tau, 1 - tau)")
  total <- 0.5 * abs(y - Q[, med])
  for (k in seq_along(low)) {
    a <- 2 * taus[low[k]]; l <- Q[, low[k]]; u <- Q[, hi[k]]
    is <- (u - l) + (2 / a) * (l - y) * (y < l) + (2 / a) * (y - u) * (y > u)
    total <- total + a / 2 * is
  }
  total / (length(low) + 0.5)
}

#' Brier score and its Murphy decomposition-free skill against a reference probability
brier_score <- function(p, event) {
  if (length(p) != length(event)) stop("p and event must have the same length")
  (p - as.numeric(event))^2
}

#' Empirical coverage of central intervals implied by a quantile matrix
quantile_coverage <- function(y, quantiles, taus, level) {
  lo <- which(abs(taus - (1 - level) / 2) < 1e-9); hi <- which(abs(taus - (1 + level) / 2) < 1e-9)
  if (!length(lo) || !length(hi)) stop("level not available in taus")
  Q <- as.matrix(quantiles)
  as.numeric(y >= Q[, lo] & y <= Q[, hi])
}
