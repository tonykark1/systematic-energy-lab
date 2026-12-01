# Forecast comparison and backtest-overfitting tests (base R, dependency-free).

# Newey-West (Bartlett) long-run covariance of the rows of matrix z.
.nw_cov <- function(z, lag) {
  z <- sweep(as.matrix(z), 2, colMeans(z)); n <- nrow(z)
  s <- crossprod(z) / n
  for (k in seq_len(lag)) {
    g <- crossprod(z[(k + 1):n, , drop = FALSE], z[1:(n - k), , drop = FALSE]) / n
    s <- s + (1 - k / (lag + 1)) * (g + t(g))
  }
  s
}

# Giacomini-White (2006) test of conditional predictive ability.
# d: loss differential (loss_a - loss_b); instruments: matrix known before each forecast
# (include a column of ones). H0: E[d | instruments] = 0. A Newey-West covariance guards
# against serial correlation in daily losses. Also returns the regression of d on the
# instruments, which shows where each model wins.
giacomini_white <- function(d, instruments, lag = NULL) {
  h <- as.matrix(instruments); ok <- is.finite(d) & rowSums(!is.finite(h)) == 0
  d <- d[ok]; h <- h[ok, , drop = FALSE]; n <- length(d)
  if (is.null(lag)) lag <- floor(4 * (n / 100)^(2 / 9))
  z <- h * d
  zbar <- colMeans(z)
  stat <- n * as.numeric(t(zbar) %*% solve(.nw_cov(z, lag), zbar))
  coef <- solve(crossprod(h), crossprod(h, d))
  list(n = n, df = ncol(h), statistic = stat,
       p_value = stats::pchisq(stat, df = ncol(h), lower.tail = FALSE),
       coefficients = stats::setNames(as.vector(coef), colnames(h)))
}

# Circular block bootstrap indices: B columns of length n.
.block_indices <- function(n, B, block) {
  k <- ceiling(n / block)
  vapply(seq_len(B), function(b) {
    starts <- sample.int(n, k, replace = TRUE)
    (as.vector(outer(0:(block - 1L), starts, "+")) - 1L) %% n + 1L
  }, integer(k * block))[seq_len(n), , drop = FALSE]
}

# Model confidence set (Hansen, Lunde & Nason 2011), T_max statistic, block bootstrap.
# losses: n x m matrix (columns = models). Returns each model's MCS p-value; models with
# p-value >= alpha form the (1 - alpha) confidence set of best models.
model_confidence_set <- function(losses, alpha = 0.10, B = 2000L, block = 10L, seed = 1L) {
  L <- as.matrix(losses); n <- nrow(L)
  if (is.null(colnames(L))) colnames(L) <- paste0("m", seq_len(ncol(L)))
  set.seed(seed); idx <- .block_indices(n, B, block)
  boot_means <- apply(idx, 2L, function(i) colMeans(L[i, , drop = FALSE]))  # m x B
  boot_means <- matrix(boot_means, nrow = ncol(L))
  live <- seq_len(ncol(L)); pvals <- stats::setNames(rep(NA_real_, ncol(L)), colnames(L))
  running <- 0; order_out <- character(0)
  while (length(live) > 1L) {
    lbar <- colMeans(L[, live, drop = FALSE])
    dbar <- lbar - mean(lbar)
    bm <- boot_means[live, , drop = FALSE]
    dboot <- sweep(bm, 2, colMeans(bm))            # bootstrap d_i. for each draw
    v <- rowMeans((dboot - dbar)^2)
    t_i <- dbar / sqrt(v)
    t_boot <- apply((dboot - dbar) / sqrt(v), 2L, max)
    p <- mean(t_boot >= max(t_i))
    worst <- live[which.max(t_i)]
    running <- max(running, p); pvals[worst] <- running
    order_out <- c(order_out, colnames(L)[worst]); live <- setdiff(live, worst)
  }
  pvals[live] <- 1
  data.frame(model = names(pvals), mean_loss = colMeans(L), mcs_p_value = as.vector(pvals),
             in_mcs = as.vector(pvals) >= alpha, row.names = NULL)
}

# Probabilistic and deflated Sharpe ratio (Bailey & Lopez de Prado 2012, 2014).
# returns: per-period returns of the reported strategy; n_trials: strategies tried;
# trial_sharpes: per-period Sharpe ratios of the trials (for their variance).
deflated_sharpe <- function(returns, n_trials, trial_sharpes) {
  x <- returns[is.finite(returns)]; n <- length(x)
  sr <- mean(x) / stats::sd(x)
  m <- x - mean(x); skew <- mean(m^3) / mean(m^2)^1.5; kurt <- mean(m^4) / mean(m^2)^2
  denom <- sqrt(1 - skew * sr + (kurt - 1) / 4 * sr^2)
  psr <- function(sr0) stats::pnorm((sr - sr0) * sqrt(n - 1) / denom)
  em <- 0.5772156649
  sr0 <- sqrt(stats::var(trial_sharpes)) *
    ((1 - em) * stats::qnorm(1 - 1 / n_trials) + em * stats::qnorm(1 - 1 / (n_trials * exp(1))))
  data.frame(n = n, sharpe_per_period = sr, sharpe_annual = sr * sqrt(252), skewness = skew,
             kurtosis = kurt, n_trials = n_trials, expected_max_sharpe_annual = sr0 * sqrt(252),
             psr_vs_zero = psr(0), deflated_sharpe = psr(sr0))
}

# Probability of backtest overfitting by combinatorially symmetric cross-validation
# (Bailey, Borwein, Lopez de Prado & Zhu 2017). returns: T x N matrix of strategy returns.
# The rows are cut into S blocks; every half of the blocks serves once as in-sample.
pbo_cscv <- function(returns, S = 10L) {
  M <- as.matrix(returns); N <- ncol(M); if (S %% 2L) stop("S must be even")
  blocks <- split(seq_len(nrow(M)), cut(seq_len(nrow(M)), S, labels = FALSE))
  sharpe <- function(rows) unname(apply(M[rows, , drop = FALSE], 2L, function(x) mean(x) / stats::sd(x)))
  combos <- utils::combn(S, S / 2L)
  res <- apply(combos, 2L, function(is) {
    sr_is <- sharpe(unlist(blocks[is])); sr_oos <- sharpe(unlist(blocks[-is]))
    best <- which.max(sr_is)
    w <- rank(sr_oos)[best] / (N + 1)
    c(logit = log(w / (1 - w)), oos_sharpe_best = sr_oos[best], oos_median = stats::median(sr_oos))
  })
  list(pbo = mean(res["logit", ] <= 0), n_splits = ncol(combos), n_strategies = N,
       prob_oos_loss = mean(res["oos_sharpe_best", ] < 0),
       logits = res["logit", ])
}
