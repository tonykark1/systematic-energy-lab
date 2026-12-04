#!/usr/bin/env Rscript
# Protocol v3, phase 2: simulation of feedback regimes for adaptive conformal inference.
# Vectorised over replications. Same update rules as adaptive_conformal_feedback(), with a
# fixed standard-normal score (interval = point +/- qnorm(1 - a/2)), so only the alpha_t
# feedback differs between regimes.
old <- setwd(normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), "..")))
on.exit(setwd(old), add = TRUE)
quick <- "--quick" %in% commandArgs(TRUE)
regimes <- c("oracle", "delayed", "provisional", "corrected", "debiased")
alpha <- 0.10; Tn <- if (quick) 600L else 2000L; R <- if (quick) 50L else 500L

run_regime <- function(Y, P, regime, d, gamma, window = 90L) {
  n <- nrow(Y); a <- rep(alpha, ncol(Y)); A <- MU <- matrix(NA_real_, n, ncol(Y))
  miss <- function(s, y) { as_ <- A[s, ]; z <- stats::qnorm(1 - pmin(pmax(as_, 1e-12), 1 - 1e-12) / 2)
    ifelse(as_ <= 0, 0, ifelse(as_ >= 1, 1, as.numeric(abs(y) > z))) }
  cs <- rbind(0, apply(Y - P, 2, cumsum))                 # for the trailing mean revision
  for (t in seq_len(n)) {
    s <- t - 1L
    if (s >= 1L) {
      if (regime == "oracle") a <- a + gamma * (alpha - miss(s, Y[s, ]))
      else if (regime != "delayed") {
        b <- 0
        if (regime == "debiased") { hi <- s - d; if (hi >= 1L) { lo <- max(1L, hi - window + 1L); b <- (cs[hi + 1L, ] - cs[lo, ]) / (hi - lo + 1L) } }
        MU[s, ] <- miss(s, P[s, ] + b); a <- a + gamma * (alpha - MU[s, ])
      }
    }
    s <- t - d
    if (s >= 1L && regime %in% c("delayed", "corrected", "debiased"))
      a <- a + if (regime == "delayed") gamma * (alpha - miss(s, Y[s, ])) else gamma * (MU[s, ] - miss(s, Y[s, ]))
    A[t, ] <- a
  }
  cov <- 1 - vapply(seq_len(n), function(t) miss(t, Y[t, ]), numeric(ncol(Y)))
  list(cov = t(cov), A = A)
}

simulate_cell <- function(phi, bias, noise, d, gamma, seed0 = 1L) {
  set.seed(seed0 + 1000L * round(10 * phi) + 7L * d)      # common random numbers across regimes
  shocks <- matrix(stats::rnorm(Tn * R), Tn, R)
  e <- shocks; for (t in 2:Tn) e[t, ] <- phi * e[t - 1L, ] + sqrt(1 - phi^2) * shocks[t, ]
  shift_at <- matrix(stats::runif(Tn * R) < 1 / 400, Tn, R)
  level <- apply(shift_at * matrix(stats::rnorm(Tn * R), Tn, R), 2, cumsum)
  Y <- e + level                                           # settled outcome minus point forecast
  P <- Y + bias + noise * matrix(stats::rnorm(Tn * R), Tn, R)
  out <- lapply(regimes, function(r) run_regime(Y, P, r, d, gamma))
  names(out) <- regimes
  roll <- function(cv) apply(cv, 2, function(x) stats::filter(x, rep(1 / 90, 90), sides = 1))[90:Tn, , drop = FALSE]
  r0 <- roll(out$oracle$cov)
  do.call(rbind, lapply(regimes, function(r) {
    cv <- out[[r]]$cov; rl <- roll(cv); A <- out[[r]]$A
    post <- vapply(seq_len(R), function(j) { k <- which(shift_at[, j]); k <- k[k <= Tn - 100L]
      if (!length(k)) NA else mean(vapply(k, function(i) mean(cv[(i + 1):(i + 100), j]), 0)) }, 0)
    long_gap <- abs(colMeans(cv) - (1 - alpha))
    data.frame(phi = phi, revision_bias = bias, revision_noise = noise, delay = d, gamma = gamma, regime = r,
               long_run_coverage = mean(cv), long_run_coverage_se = stats::sd(colMeans(cv)) / sqrt(R),
               mean_abs_rolling90_gap = mean(abs(rl - (1 - alpha))), mean_abs_rolling90_gap_se = stats::sd(colMeans(abs(rl - (1 - alpha)))) / sqrt(R),
               worst_rolling90 = mean(apply(rl, 2, min)), gap_to_oracle_rolling90 = mean(abs(rl - r0)),
               post_shift_100_coverage = mean(post, na.rm = TRUE),
               mean_halfwidth = mean(stats::qnorm(1 - pmin(pmax(A, 1e-4), .9999) / 2)),
               share_infinite_or_empty = mean(A <= 0 | A >= 1),
               max_long_run_gap = max(long_gap), bound = (1 + gamma * (d + 3)) / (gamma * Tn) + d / Tn)
  }))
}

grid <- expand.grid(phi = c(0, .5, .9), bias = c(0, .5, 1), noise = c(0, .25, .5, 1), d = c(1L, 7L, 23L, 60L),
                    gamma = c(.01, .05))
if (quick) grid <- grid[grid$d == 23L & grid$phi == .5 & grid$gamma == .05, ]
t0 <- Sys.time()
res <- do.call(rbind, lapply(seq_len(nrow(grid)), function(i) with(grid[i, ], simulate_cell(phi, bias, noise, d, gamma))))
message(sprintf("%d cells in %.1f min", nrow(grid), as.numeric(difftime(Sys.time(), t0, units = "mins"))))
if (!quick) {
  utils::write.csv(res, "outputs/real/v3_simulation_summary.csv", row.names = FALSE)
  k <- res$regime %in% c("corrected", "debiased")
  stopifnot(all(res$max_long_run_gap[k] <= res$bound[k] + 1e-12))   # theorem holds in every replication
}
print(format(res[, c("phi", "revision_bias", "revision_noise", "delay", "gamma", "regime", "long_run_coverage",
                     "mean_abs_rolling90_gap", "post_shift_100_coverage")], digits = 3), row.names = FALSE)
