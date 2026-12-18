# Binary-event (exceedance) forecasting tools: scoring, calibration, tail extrapolation
# and cost-loss decisions. Added for the air-quality track; domain-agnostic.

.clip_prob <- function(p, eps = 1e-4) pmin(pmax(p, eps), 1 - eps)

brier_score <- function(p, y) {
  y <- as.numeric(y)
  (p - y)^2
}

log_score_binary <- function(p, y, eps = 1e-4) {
  p <- .clip_prob(p, eps); y <- as.numeric(y)
  -(y * log(p) + (1 - y) * log(1 - p))
}

roc_auc <- function(p, y) {
  ok <- is.finite(p) & !is.na(y); p <- p[ok]; y <- as.logical(y[ok])
  n1 <- sum(y); n0 <- sum(!y)
  if (n1 == 0L || n0 == 0L) return(NA_real_)
  r <- rank(p)                                 # average ranks handle ties
  (sum(r[y]) - n1 * (n1 + 1) / 2) / (n1 * n0)
}

average_precision <- function(p, y) {
  ok <- is.finite(p) & !is.na(y); p <- p[ok]; y <- as.logical(y[ok])
  if (!any(y)) return(NA_real_)
  o <- order(-p); y <- y[o]; p <- p[o]
  # group tied scores so the result does not depend on row order
  grp <- cumsum(c(TRUE, diff(p) != 0))
  tp <- tapply(y, grp, sum); np <- tapply(y, grp, length)
  ctp <- cumsum(tp); cnp <- cumsum(np)
  sum((ctp / cnp) * tp) / sum(y)
}

reliability_table <- function(p, y, bins = c(0, 0.02, 0.05, 0.1, 0.2, 0.3, 0.5, 0.7, 1)) {
  ok <- is.finite(p) & !is.na(y)
  b <- cut(p[ok], bins, include.lowest = TRUE)
  out <- data.frame(bin = levels(b),
                    n = as.vector(table(b)),
                    mean_forecast = as.vector(tapply(p[ok], b, mean)),
                    observed_rate = as.vector(tapply(as.numeric(y[ok]), b, mean)))
  out[out$n > 0, , drop = FALSE]
}

# Ridge-penalised logistic regression by IRLS (deterministic, no separation failure).
fit_logistic_ridge <- function(x, y, ridge = 1e-2, max_iter = 100L, tol = 1e-10) {
  x <- as.matrix(x); y <- as.numeric(y)
  center <- colMeans(x); scale <- apply(x, 2, stats::sd)
  scale[!is.finite(scale) | scale == 0] <- 1
  z <- cbind(1, sweep(sweep(x, 2, center), 2, scale, "/"))
  pen <- diag(c(0, rep(ridge, ncol(z) - 1L)), ncol(z))
  pbar <- min(max(mean(y), 1e-4), 1 - 1e-4)
  beta <- c(stats::qlogis(pbar), rep(0, ncol(z) - 1L))
  obj <- function(b) {                         # penalised negative log-likelihood
    eta <- as.vector(z %*% b)
    sum(log1p(exp(-abs(eta))) + pmax(eta, 0) - y * eta) + 0.5 * sum(diag(pen) * b^2)
  }
  f <- obj(beta)
  for (i in seq_len(max_iter)) {
    mu <- stats::plogis(as.vector(z %*% beta))
    w <- pmax(mu * (1 - mu), 1e-10)
    grad <- crossprod(z, y - mu) - pen %*% beta
    hess <- crossprod(z, z * w) + pen
    step <- as.vector(solve(hess, grad))
    t <- 1                                     # damped Newton: halve until the objective falls
    repeat {
      f_new <- obj(beta + t * step)
      if (is.finite(f_new) && f_new <= f + 1e-12) break
      t <- t / 2
      if (t < 1e-8) break
    }
    beta <- beta + t * step; conv <- abs(f - f_new) < tol * (1 + abs(f)); f <- f_new
    if (conv || max(abs(t * step)) < tol) break
  }
  structure(list(beta = beta, center = center, scale = scale, columns = colnames(x)),
            class = "sel_logistic")
}

predict.sel_logistic <- function(object, newdata, ...) {
  x <- as.matrix(newdata)
  z <- cbind(1, sweep(sweep(x, 2, object$center), 2, object$scale, "/"))
  stats::plogis(as.vector(z %*% object$beta))
}

# Generalised Pareto fit to exceedances (x > 0) by maximum likelihood.
gpd_fit <- function(excess) {
  excess <- excess[is.finite(excess) & excess > 0]
  if (length(excess) < 10L) stop("gpd_fit needs at least 10 exceedances")
  nll <- function(par) {
    sigma <- exp(par[1]); xi <- par[2]
    if (abs(xi) < 1e-8) return(length(excess) * log(sigma) + sum(excess) / sigma)
    t <- 1 + xi * excess / sigma
    if (any(t <= 0)) return(1e10)
    length(excess) * log(sigma) + (1 + 1 / xi) * sum(log(t))
  }
  m <- mean(excess); v <- stats::var(excess)
  xi0 <- min(max(0.5 * (1 - m^2 / v), -0.4), 0.8)
  sigma0 <- max(m * (1 - xi0), 1e-6)
  opt <- stats::optim(c(log(sigma0), xi0), nll, method = "Nelder-Mead",
                      control = list(maxit = 2000, reltol = 1e-12))
  list(sigma = exp(opt$par[1]), xi = opt$par[2], n = length(excess),
       convergence = opt$convergence)
}

gpd_survival <- function(x, sigma, xi) {
  x <- pmax(x, 0)
  if (abs(xi) < 1e-8) return(exp(-x / sigma))
  pmax(1 + xi * x / sigma, 0)^(-1 / xi)
}

# Exceedance probability from predictive quantiles with a GPD upper tail:
# inside the quantile grid use prob_exceed(); beyond the top quantile q_top use
# (1 - tau_top) * S_GPD(threshold - q_top), with the GPD fitted to calibration
# exceedances y - q_top > 0.
prob_exceed_gpd <- function(quantiles, taus, threshold, gpd) {
  quantiles <- as.matrix(quantiles)
  base <- prob_exceed(quantiles, taus, threshold)
  top <- quantiles[, ncol(quantiles)]
  tail_p <- (1 - taus[length(taus)]) * gpd_survival(threshold - top, gpd$sigma, gpd$xi)
  ifelse(threshold >= top, tail_p, base)
}

# Cost-loss (newsvendor) expense: alert costs `cost` per alert; an unalerted event costs `loss`.
cost_loss_expense <- function(action, event, cost, loss = 1) {
  action <- as.numeric(action); event <- as.numeric(event)
  action * cost + (1 - action) * event * loss
}

# Relative economic value (Richardson-type): 1 = perfect, 0 = best of always/never.
relative_economic_value <- function(expense, event, cost, loss = 1) {
  base_rate <- mean(as.numeric(event))
  e_clim <- min(cost, base_rate * loss)
  e_perf <- base_rate * cost
  (e_clim - mean(expense)) / (e_clim - e_perf)
}
