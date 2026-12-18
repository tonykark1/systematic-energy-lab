# Tail (peaks-over-threshold) and probabilistic-scoring utilities (base R, dependency-free).
# Added for the river-flood track; additive, no existing function changed.

# Generalised Pareto distribution: quantile and survival functions.
# xi ~ 0 uses the exponential limit.
qgpd <- function(p, sigma, xi) {
  n <- max(length(p), length(sigma), length(xi))
  p <- rep_len(p, n); sigma <- rep_len(sigma, n); xi <- rep_len(xi, n)
  small <- abs(xi) < 1e-8
  out <- -sigma * log1p(-p)
  out[!small] <- sigma[!small] / xi[!small] * ((1 - p[!small])^(-xi[!small]) - 1)
  out
}

sgpd <- function(x, sigma, xi) {
  n <- max(length(x), length(sigma), length(xi))
  x <- pmax(rep_len(x, n), 0); sigma <- rep_len(sigma, n); xi <- rep_len(xi, n)
  small <- abs(xi) < 1e-8
  out <- exp(-x / sigma)
  z <- 1 + xi * x / sigma
  big <- !small
  out[big] <- ifelse(z[big] > 0, pmax(z[big], 0)^(-1 / xi[big]), 0)
  pmin(pmax(out, 0), 1)
}

# Maximum-likelihood GPD fit to positive exceedances `x` (Coles 2001, ch. 4).
# xi is bounded to [xi_bounds] for stability with short samples; the fit reports whether a
# bound is active so the caller can see when the tail is poorly identified.
fit_gpd <- function(x, xi_bounds = c(-0.5, 0.8)) {
  x <- x[is.finite(x) & x > 0]
  if (length(x) < 10L) stop("fit_gpd needs at least 10 positive exceedances")
  nll <- function(p) {
    sigma <- exp(p[1]); xi <- p[2]
    z <- 1 + xi * x / sigma
    if (any(z <= 0)) return(1e10)
    if (abs(xi) < 1e-8) return(length(x) * log(sigma) + sum(x) / sigma)
    length(x) * log(sigma) + (1 / xi + 1) * sum(log(z))
  }
  start <- c(log(mean(x)), 0.1)
  opt <- stats::optim(start, nll, method = "L-BFGS-B",
                      lower = c(log(mean(x)) - 10, xi_bounds[1]), upper = c(log(mean(x)) + 10, xi_bounds[2]))
  structure(list(sigma = exp(opt$par[1]), xi = opt$par[2], n = length(x), nll = opt$value,
                 at_bound = any(abs(opt$par[2] - xi_bounds) < 1e-6), converged = opt$convergence == 0),
            class = "sel_gpd")
}

# Replace quantiles above level u_tau by a GPD tail anchored at the u_tau quantile:
# q_tau = q_u + GPD^{-1}((tau - u) / (1 - u)). `quantiles` is n x length(taus).
gpd_tail_quantiles <- function(quantiles, taus, u_tau, sigma, xi) {
  Q <- as.matrix(quantiles); j <- which(abs(taus - u_tau) < 1e-12)
  if (length(j) != 1L) stop("u_tau must be one of taus")
  up <- which(taus > u_tau)
  for (k in up) Q[, k] <- Q[, j] + qgpd((taus[k] - u_tau) / (1 - u_tau), sigma, xi)
  Q
}

# Exceedance probability with a GPD upper tail. Below the u_tau quantile the CDF is
# interpolated linearly between quantiles (as prob_exceed); above it
# P(Y > t) = (1 - u) * S_GPD(t - q_u). threshold may be a vector (one per row).
prob_exceed_gpd <- function(quantiles, taus, threshold, u_tau, sigma, xi) {
  Q <- as.matrix(quantiles); n <- nrow(Q); threshold <- rep_len(threshold, n)
  j <- which(abs(taus - u_tau) < 1e-12)
  if (length(j) != 1L) stop("u_tau must be one of taus")
  sigma <- rep_len(sigma, n)
  vapply(seq_len(n), function(i) {
    t <- threshold[i]; q <- Q[i, ]
    if (t >= q[j]) return((1 - u_tau) * sgpd(t - q[j], sigma[i], xi))
    lo <- seq_len(j)
    if (t <= q[1]) return(1 - taus[1] / 2)
    1 - stats::approx(q[lo], taus[lo], xout = t, ties = "ordered")$y
  }, numeric(1))
}

# Per-row quantile score: 2 x mean pinball loss over the levels; approximates the CRPS
# when the levels are dense (Gneiting & Raftery 2007). Returns a vector (one per row).
quantile_score_rows <- function(y, quantiles, taus) {
  Q <- as.matrix(quantiles)
  U <- y - Q
  L <- sweep(pmax(U, 0), 2, taus, "*") + sweep(pmax(-U, 0), 2, 1 - taus, "*")
  2 * rowMeans(L)
}

# Brier score and a binned reliability table for binary events.
brier_score <- function(p, o) mean((p - o)^2)

reliability_table <- function(p, o, breaks = c(0, 0.02, 0.05, 0.1, 0.2, 0.35, 0.5, 0.75, 1)) {
  bin <- cut(p, breaks, include.lowest = TRUE)
  out <- do.call(rbind, lapply(split(seq_along(p), bin), function(i) {
    if (!length(i)) return(NULL)
    data.frame(n = length(i), mean_forecast = mean(p[i]), observed_freq = mean(o[i]))
  }))
  out$bin <- rownames(out); rownames(out) <- NULL
  out[, c("bin", "n", "mean_forecast", "observed_freq")]
}

# Cost-loss (newsvendor) expense of a protective-action rule: act -> pay `cost`; no action and
# event -> pay `loss`. Returns total expense. Mirrors reserve_decision_cost without switching.
cost_loss_expense <- function(action, event, cost, loss = 1) {
  sum(action * cost + (1 - action) * event * loss)
}
