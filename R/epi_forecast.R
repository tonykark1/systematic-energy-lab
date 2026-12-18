# Quantile-forecast scoring, recalibration and decision helpers (base R, dependency-free).
# Added for the flu-forecast domain track; generic for any quantile-set forecast
# (rows = forecast cases, columns = quantile levels `taus`, ascending).

# Sort each row so quantiles never cross. Keeps column names.
sort_quantile_rows <- function(Q) {
  Q <- as.matrix(Q); cn <- colnames(Q)
  out <- if (nrow(Q)) t(apply(Q, 1L, sort, method = "radix")) else Q
  out <- matrix(out, nrow = nrow(Q)); colnames(out) <- cn
  out
}

# Weighted interval score (Bracher, Ray, Gneiting & Reich 2021) per row.
# Requires a symmetric quantile set containing the median. Returns a data.frame with the
# total WIS and its dispersion / underprediction / overprediction decomposition.
wis_quantiles <- function(y, Q, taus) {
  Q <- as.matrix(Q); n <- nrow(Q)
  if (length(y) != n) stop("y and Q must have the same number of rows")
  if (ncol(Q) != length(taus)) stop("Q must have one column per tau")
  med <- which(abs(taus - 0.5) < 1e-9)
  if (length(med) != 1L) stop("taus must contain the median")
  lower <- which(taus < 0.5 - 1e-9)
  upper <- vapply(taus[lower], function(t) {
    j <- which(abs(taus - (1 - t)) < 1e-9); if (length(j) != 1L) stop("taus must be symmetric"); j
  }, integer(1))
  K <- length(lower)
  disp <- under <- over <- numeric(n)
  for (k in seq_len(K)) {
    a <- 2 * taus[lower[k]]; l <- Q[, lower[k]]; u <- Q[, upper[k]]
    disp <- disp + (a / 2) * (u - l)
    over <- over + (a / 2) * (2 / a) * pmax(l - y, 0)
    under <- under + (a / 2) * (2 / a) * pmax(y - u, 0)
  }
  m <- Q[, med]
  over <- over + 0.5 * pmax(m - y, 0); under <- under + 0.5 * pmax(y - m, 0)
  w <- 1 / (K + 0.5)
  data.frame(wis = w * (disp + under + over), dispersion = w * disp,
             underprediction = w * under, overprediction = w * over)
}

# Empirical coverage of the central interval with nominal level `level` (e.g. 0.5, 0.9).
interval_coverage <- function(y, Q, taus, level) {
  lo <- which(abs(taus - (1 - level) / 2) < 1e-9); hi <- which(abs(taus - (1 + level) / 2) < 1e-9)
  if (length(lo) != 1L || length(hi) != 1L) stop("level not available in taus")
  Q <- as.matrix(Q)
  as.numeric(y >= Q[, lo] & y <= Q[, hi])
}

# Probability integral transform from a quantile set (linear CDF interpolation; tails
# clamped to the outer levels). Useful for calibration histograms.
quantile_pit <- function(y, Q, taus) {
  Q <- as.matrix(Q)
  vapply(seq_along(y), function(i) {
    q <- Q[i, ]
    if (y[i] <= q[1]) return(taus[1] / 2)
    if (y[i] >= q[length(q)]) return((1 + taus[length(taus)]) / 2)
    stats::approx(q, taus, xout = y[i], ties = "ordered")$y
  }, numeric(1))
}

# Diebold-Mariano test with a panel loss differential d (e.g. location x week), clustered
# by `cluster` (e.g. forecast week): d is averaged within each cluster, then a Newey-West
# t-test is run on the ordered cluster means. Captures cross-sectional co-movement of
# losses within a week and serial correlation across weeks (overlapping horizons).
clustered_dm_test <- function(d, cluster, lag = 4L) {
  ok <- is.finite(d) & !is.na(cluster)
  dbar <- tapply(d[ok], cluster[ok], mean)
  dbar <- dbar[order(names(dbar))]
  n <- length(dbar)
  if (n < 3L) return(data.frame(n_clusters = n, mean_diff = mean(dbar), se = NA_real_,
                                statistic = NA_real_, p_value = NA_real_, p_less = NA_real_))
  lag <- min(as.integer(lag), n - 1L)
  v <- .nw_cov(matrix(dbar, ncol = 1L), lag)[1, 1] / n
  stat <- mean(dbar) / sqrt(v)
  data.frame(n_clusters = n, mean_diff = mean(dbar), se = sqrt(v), statistic = stat,
             p_value = 2 * stats::pt(-abs(stat), df = n - 1L),
             p_less = stats::pt(stat, df = n - 1L))   # H1: first model has lower loss
}

# Newsvendor order quantity: the critical-ratio quantile of each forecast row, by linear
# interpolation between the supplied levels; clamped to the outermost quantiles.
newsvendor_quantity <- function(Q, taus, critical_ratio) {
  Q <- as.matrix(Q)
  vapply(seq_len(nrow(Q)), function(i) {
    q <- Q[i, ]
    if (critical_ratio <= taus[1]) return(q[1])
    if (critical_ratio >= taus[length(taus)]) return(q[length(q)])
    stats::approx(taus, q, xout = critical_ratio, ties = "ordered")$y
  }, numeric(1))
}

# Cost of holding `reserve` units when demand is `actual`: unit_cost per reserved unit plus
# shortage_penalty per unit of unmet demand. Vectorised; returns per-case cost. The optimal
# reserve is the (1 - unit_cost / shortage_penalty) quantile, and the cost equals
# shortage_penalty * pinball_{1 - c/p}(actual, reserve) + unit_cost * actual, so the decision
# comparison is a pinball-loss comparison at that single level.
newsvendor_cost <- function(reserve, actual, unit_cost, shortage_penalty) {
  unit_cost * reserve + shortage_penalty * pmax(actual - reserve, 0)
}

# Quantile-linear recalibration: for each level tau, regress the outcome on the forecast
# quantile at tau with linear quantile regression (fit_quantile_linear) on a calibration
# set and apply to new forecasts. Extra regressors (`cal_x`, `new_x`) give QRA with
# exogenous inputs. Rows are sorted to remove crossings.
quantile_linear_recalibrate <- function(cal_Q, cal_y, new_Q, taus, cal_x = NULL, new_x = NULL,
                                        ridge = 1e-6) {
  cal_Q <- as.matrix(cal_Q); new_Q <- as.matrix(new_Q)
  out <- vapply(seq_along(taus), function(j) {
    xc <- cbind(q = cal_Q[, j], cal_x); xn <- cbind(q = new_Q[, j], new_x)
    predict(fit_quantile_linear(xc, cal_y, taus[j], ridge = ridge), xn)
  }, numeric(nrow(new_Q)))
  out <- matrix(out, nrow = nrow(new_Q)); colnames(out) <- format(taus)
  sort_quantile_rows(out)
}

# Conformity scores of conformalized quantile regression (Romano, Patterson & Candes 2019)
# for every symmetric interval of a quantile set: E = max(lower - y, y - upper).
cqr_scores <- function(y, Q, taus) {
  Q <- as.matrix(Q); lower <- which(taus < 0.5 - 1e-9)
  upper <- vapply(taus[lower], function(t) which(abs(taus - (1 - t)) < 1e-9), integer(1))
  S <- vapply(seq_along(lower), function(k) pmax(Q[, lower[k]] - y, y - Q[, upper[k]]), numeric(nrow(Q)))
  S <- matrix(S, nrow = nrow(Q)); colnames(S) <- format(2 * taus[lower]); S
}

# Apply interval-specific CQR corrections `corr` (one per lower level, i.e. per alpha) to a
# quantile set: lower quantiles move down and upper quantiles up by corr (negative corr
# narrows). The median is optionally shifted by `median_shift` (applied to all levels).
apply_cqr_correction <- function(Q, taus, corr, median_shift = 0) {
  Q <- as.matrix(Q) + median_shift; lower <- which(taus < 0.5 - 1e-9)
  upper <- vapply(taus[lower], function(t) which(abs(taus - (1 - t)) < 1e-9), integer(1))
  corr <- matrix(corr, nrow = nrow(Q), ncol = length(lower), byrow = !is.matrix(corr))
  Q[, lower] <- Q[, lower] - corr; Q[, upper] <- Q[, upper] + corr
  sort_quantile_rows(Q)
}

# Split-conformal CQR correction per interval: finite-sample (1 - alpha) quantile of scores.
cqr_correction <- function(scores, alphas) {
  scores <- as.matrix(scores); n <- nrow(scores)
  vapply(seq_along(alphas), function(k) {
    lev <- min(1, ceiling((n + 1) * (1 - alphas[k])) / n)
    stats::quantile(scores[, k], lev, names = FALSE, type = 1)
  }, numeric(1))
}

# Adaptive CQR with realistic outcome feedback, pooled over a cross-section (e.g. states).
# One row per (unit, step). The interval of a row at `step` is corrected before its outcome
# is known. The provisional outcome of a row becomes usable at `prov_step`, the settled one
# at `settled_step` (>= prov_step). alpha_t follows Gibbs & Candes (2021) with the miss rate
# averaged over the rows of each step; because the update is linear, alpha_t has the closed
# form alpha + gamma * sum_s (alpha - err_s) over steps whose outcomes are usable at t, using
# the best label usable at t. Regimes mirror adaptive_conformal_feedback():
#   oracle      settled label usable at prov_step (infeasible reference)
#   delayed     settled label only, from settled_step
#   provisional provisional label from prov_step, never corrected
#   corrected   provisional from prov_step, replaced by settled from settled_step
# Scores are CQR scores for a single interval (lower/upper columns). The score pool is
# `history` plus the scores of usable rows. alpha_t is clamped to [alpha_min, 1 - alpha_min]
# so that every interval stays finite (needed for WIS); this voids the exact long-run
# guarantee at the boundary and is reported as such.
adaptive_cqr_feedback <- function(lower, upper, step, settled, provisional = settled,
                                  prov_step, settled_step = prov_step, history = numeric(0),
                                  alpha = 0.10, gamma = 0.01,
                                  regime = c("corrected", "provisional", "delayed", "oracle"),
                                  alpha_min = 0.001, window = Inf) {
  regime <- match.arg(regime)
  if (any(settled_step < prov_step, na.rm = TRUE)) stop("settled_step must be >= prov_step")
  steps <- sort(unique(step))
  score <- function(y) pmax(lower - y, y - upper)
  s_set <- score(settled); s_prov <- score(provisional)
  corr <- rep(NA_real_, length(step)); a_path <- stats::setNames(numeric(length(steps)), steps)
  for (t in steps) {
    use_set <- switch(regime, oracle = prov_step <= t, delayed = settled_step <= t,
                      provisional = rep(FALSE, length(step)), corrected = settled_step <= t)
    use_prov <- switch(regime, oracle = rep(FALSE, length(step)), delayed = rep(FALSE, length(step)),
                       provisional = prov_step <= t, corrected = prov_step <= t & !use_set)
    use_set[is.na(use_set)] <- FALSE; use_prov[is.na(use_prov)] <- FALSE
    sc <- ifelse(use_set, s_set, ifelse(use_prov, s_prov, NA_real_))
    usable <- is.finite(sc) & step < t & (t - step) <= window
    # pooled miss rate per earlier step of the corrected interval (miss: score > correction)
    err <- tapply(as.numeric(sc[usable] > corr[usable]), step[usable], mean)
    a <- alpha + gamma * sum(alpha - err)
    a <- min(max(a, alpha_min), 1 - alpha_min); a_path[as.character(t)] <- a
    pool <- c(history, sc[usable])
    if (!length(pool)) { corr[step == t] <- 0; next }
    n <- length(pool); lev <- min(1, ceiling((n + 1) * (1 - a)) / n)
    corr[step == t] <- stats::quantile(pool, lev, names = FALSE, type = 1)
  }
  attr(corr, "alpha_path") <- a_path
  corr
}
