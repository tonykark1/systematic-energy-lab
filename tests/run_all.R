#!/usr/bin/env Rscript

args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
script_path <- if (length(file_arg)) sub("^--file=", "", file_arg[[1L]]) else "tests/run_all.R"
root <- normalizePath(file.path(dirname(script_path), ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "DESCRIPTION"))) root <- normalizePath(".", mustWork = TRUE)
old <- setwd(root)
on.exit(setwd(old), add = TRUE)

installed <- requireNamespace("systematicenergylab", quietly = TRUE)
if (installed) {
  suppressPackageStartupMessages(library(systematicenergylab))
} else {
  preferred_order <- c("utils.R", "point_in_time.R", "features.R", "preprocess.R",
                       "models.R", "walk_forward.R", "portfolio.R", "risk.R",
                       "monitoring.R", "data_integrity.R", "pipeline.R", "execution.R", "probabilistic.R", "forecast_tests.R", "epi_forecast.R")
  for (f in file.path("R", preferred_order)) source(f)
}

tests_run <- 0L
failures <- character()

test_that <- function(label, code) {
  tests_run <<- tests_run + 1L
  error <- tryCatch({ force(code); NULL }, error = function(e) e)
  if (is.null(error)) {
    cat(sprintf("PASS %s\n", label))
  } else {
    failures <<- c(failures, sprintf("%s: %s", label, conditionMessage(error)))
    cat(sprintf("FAIL %s\n", label))
  }
}

expect_true <- function(x, message = "expect_true failed") if (!isTRUE(x)) stop(message)
expect_equal <- function(x, y, tolerance = 1e-8) {
  if (!isTRUE(all.equal(x, y, tolerance = tolerance, check.attributes = FALSE))) {
    stop(sprintf("not equal: %s vs %s", paste(x, collapse = ","), paste(y, collapse = ",")))
  }
}
expect_error <- function(code, pattern = NULL) {
  error <- tryCatch({ force(code); NULL }, error = function(e) e)
  if (is.null(error)) stop("expected an error")
  if (!is.null(pattern) && !grepl(pattern, conditionMessage(error), ignore.case = TRUE)) {
    stop(sprintf("error did not match '%s': %s", pattern, conditionMessage(error)))
  }
}

test_that("deliberately leaky feature fails the point-in-time gate", {
  leaky <- data.frame(
    decision_at = as.POSIXct("2026-01-01 18:00:00", tz = "UTC"),
    feature_published_at = as.POSIXct("2026-01-01 19:00:00", tz = "UTC")
  )
  expect_error(assert_point_in_time(leaky), "Point-in-time violation")
})

test_that("as-of join selects only observations published by decision time", {
  decisions <- data.frame(asset = "EQ", decision_at = as.POSIXct("2026-01-03 12:00:00", tz = "UTC"))
  observations <- data.frame(
    asset = c("EQ", "EQ"),
    observed_at = as.POSIXct(c("2026-01-01", "2026-01-02"), tz = "UTC"),
    published_at = as.POSIXct(c("2026-01-01 12:00:00", "2026-01-03 13:00:00"), tz = "UTC"),
    value = c(1, 999)
  )
  joined <- pit_asof_join(decisions, observations)
  expect_equal(joined$value, 1)
})

test_that("preprocessing statistics come from training data only", {
  train <- data.frame(x = 1:4, constant = 2)
  validation <- data.frame(x = c(100, 200), constant = 999)
  prep <- fit_preprocessor(train)
  expect_equal(prep$columns, "x")
  transformed <- apply_preprocessor(prep, validation)
  expect_true(abs(mean(transformed)) > 10, "validation was incorrectly recentered on itself")
})

test_that("signal normalization is expanding and unchanged by future observations", {
  base <- data.frame(asset = "EQ", carry = seq_len(40))
  extended <- rbind(base, data.frame(asset = "EQ", carry = rep(1e9, 10)))
  first <- multi_asset_signal(base, "carry", min_history = 5)
  second <- multi_asset_signal(extended, "carry", min_history = 5)
  expect_equal(first, head(second, nrow(base)))
})

test_that("walk-forward folds are chronological and non-overlapping", {
  splits <- walk_forward_splits(30, initial_train = 12, validation_size = 5, step_size = 5)
  expect_true(all(vapply(splits, function(s) max(s$train) < min(s$validation), logical(1))))
  expect_equal(splits[[1]]$train, 1:12)
})

test_that("all baseline and challenger models produce finite forecasts", {
  set.seed(1)
  d <- data.frame(x1 = rnorm(90), x2 = rnorm(90))
  d$y <- 2 + d$x1 - 0.5 * d$x2 + rnorm(90, sd = 0.2)
  wf <- walk_forward_predict(d, c("x1", "x2"), "y", 50, 20, 20,
                             c("naive", "technical", "linear", "boosted_stumps"),
                             boosting_rounds = 10)
  expect_equal(sort(unique(wf$predictions$model)),
               sort(c("naive", "technical", "linear", "boosted_stumps")))
  expect_true(all(is.finite(wf$predictions$prediction)))
  expect_true(wf$comparison$rmse[wf$comparison$model == "linear"] <
              wf$comparison$rmse[wf$comparison$model == "naive"])
})

test_that("portfolio constructors respect constraints", {
  sigma <- matrix(c(0.04, 0.01, 0.01, 0.09), 2)
  rp <- risk_parity_weights(sigma)
  mv <- projected_mean_variance(c(0.05, 0.07), sigma, lower = 0, upper = 0.60, gross_limit = 1)
  expect_equal(sum(rp), 1, tolerance = 1e-6)
  expect_true(all(rp >= 0))
  expect_true(sum(abs(mv)) <= 1 + 1e-8 && all(mv <= 0.60 + 1e-8))
})

test_that("cost-aware backtest delays positions and subtracts costs", {
  d <- data.frame(date = as.Date("2026-01-01") + 0:4, asset = "EQ",
                  signal = rep(0.5, 5), realized_return = rep(0.01, 5), adv = rep(1e9, 5))
  bt <- cost_aware_backtest(d, return_col = "realized_return", execution_delay = 1,
                            capital = 1e6)
  expect_equal(bt$position[[1]], 0)
  expect_equal(bt$position[[2]], 0.5)
  expect_true(all(bt$net_return <= bt$gross_return + 1e-15))
  expect_true(sum(bt$cost) > 0)
})

test_that("missing warm-up signals do not poison later executable positions", {
  d <- data.frame(date = as.Date("2026-01-01") + 0:3, asset = "EQ",
                  signal = c(NA, 0.4, 0.4, 0.4), realized_return = rep(0.01, 4), adv = rep(1e9, 4))
  bt <- cost_aware_backtest(d, return_col = "realized_return", execution_delay = 1, capital = 1e6)
  expect_true(all(is.finite(bt$position)))
  expect_true(bt$position[[3]] > 0)
})

test_that("holdout requires a frozen protocol and refuses a second look", {
  guard <- tempfile()
  on.exit(unlink(guard), add = TRUE)
  expect_error(evaluate_holdout_once(list(frozen = FALSE), function() 1, guard), "frozen")
  value <- evaluate_holdout_once(list(frozen = TRUE, model = "linear"), function() 42, guard)
  expect_equal(value, 42)
  expect_error(evaluate_holdout_once(list(frozen = TRUE, model = "linear"), function() 43, guard),
               "already evaluated")
})

test_that("multiple testing uses Benjamini-Hochberg adjustment", {
  adjusted <- adjust_research_tests(data.frame(id = letters[1:3], p_value = c(0.01, 0.04, 0.5)))
  expect_equal(adjusted$adjusted_p_value, stats::p.adjust(c(0.01, 0.04, 0.5), "BH"))
})

test_that("drift and risk monitoring surface material breaches", {
  reference <- data.frame(x = rnorm(100, 0, 1))
  current <- data.frame(x = rnorm(100, 2, 1))
  drift <- feature_drift_report(reference, current, "x", alert_threshold = 0.5)
  expect_true(drift$alert[[1L]])
  limits <- risk_limit_monitor(c(-0.20, 0), c(2.1, 1), c(0.11, 0.05))
  expect_true(all(limits$breached))
})

test_that("the versioned data snapshot matches its manifest", {
  if (file.exists("data/raw/sample/multi_asset_daily.csv")) {
    verified <- verify_data_manifest(".")
    expect_true(all(verified$verified))
  } else {
    expect_true(TRUE)
  }
})

test_that("real normalized panels are complete and point-in-time safe when present", {
  paths <- c("data/interim/real_energy_daily.csv", "data/interim/real_multi_asset_daily.csv")
  if (all(file.exists(paths))) {
    energy <- read.csv(paths[[1L]], stringsAsFactors = FALSE)
    market <- read.csv(paths[[2L]], stringsAsFactors = FALSE)
    energy$date <- as.Date(energy$date)
    issued <- as.Date(energy$neso_forecast_issued_at)
    expect_equal(nrow(energy), 1461)
    expect_true(all(diff(energy$date) == 1))
    expect_true(all(issued < energy$date), "a forecast was issued on/after its target day")
    expect_true(all(energy$settlement_periods >= 46 & energy$settlement_periods <= 50))
    expect_equal(sort(unique(market$asset)), sort(c("EQ", "RATES", "FX", "CMDTY")))
    expect_equal(sum(duplicated(market[c("date", "asset")])), 0)
  } else expect_true(TRUE)
})

test_that("reference execution supports market, limit, TWAP, and VWAP-style orders", {
  prices <- c(100, 100.02, 99.99, 100.04, 100.01)
  volumes <- c(10000, 12000, 11000, 13000, 14000)
  for (kind in c("market", "limit", "twap", "vwap")) {
    result <- simulate_execution_reference(prices, volumes, kind, side = 1, quantity = 2000,
                                           limit_price = if (kind == "limit") 100.03 else NA_real_,
                                           params = list(latency_bars = 1, max_participation = 0.10))
    expect_true(result$summary$filled_quantity > 0)
    expect_true(all(result$fills$participation <= 0.10 + 1e-12))
    expect_true(is.finite(result$summary$shortfall_bps))
  }
})


test_that("pinball loss is minimised at the true quantile", {
  set.seed(11); y <- rnorm(20000)
  q90 <- stats::qnorm(.9)
  expect_true(pinball_loss(y, q90, .9) < pinball_loss(y, q90 + .2, .9))
  expect_true(pinball_loss(y, q90, .9) < pinball_loss(y, q90 - .2, .9))
})

test_that("feedback ACI: correction with exact provisional data equals the oracle", {
  set.seed(31); n <- 300; p <- rnorm(n); y <- p + rnorm(n); h <- rnorm(200)
  o <- adaptive_conformal_feedback(p, y, y, h, "oracle", delay = 23)
  for (r in c("corrected", "debiased")) {
    z <- adaptive_conformal_feedback(p, y, y, h, r, delay = 23)
    expect_equal(z$lower, o$lower); expect_equal(z$alpha_t, o$alpha_t)
  }
})

test_that("feedback ACI: delayed regime uses nothing before the delay", {
  set.seed(32); n <- 100; p <- rnorm(n); y <- p + rnorm(n)
  z <- adaptive_conformal_feedback(p, y, y + 5, rnorm(100), "delayed", delay = 23)
  expect_true(all(z$alpha_t[1:23] == 0.10))
  expect_true(any(z$alpha_t[24:n] != 0.10))
})

test_that("feedback ACI: corrected regime keeps the coverage bound under adversarial revisions", {
  set.seed(33); n <- 3000; d <- 23; g <- 0.05; p <- rep(0, n)
  y <- rnorm(n) + rep(c(0, 2, -1), each = n / 3)          # level shifts
  prov <- y + ifelse(seq_len(n) %% 2 == 0, 4, -4)          # provisional labels wildly wrong
  for (r in c("corrected", "debiased")) {
    z <- adaptive_conformal_feedback(p, y, prov, rnorm(500), r, delay = d, gamma = g)
    gap <- abs(mean(1 - z$covered) - 0.10)
    expect_true(gap <= 1 / (g * n) + (2 * d + 3) / n, sprintf("%s gap %.4f", r, gap))
    expect_true(all(z$alpha_t >= -g * (1 + 0.9 * (d + 1)) - 1e-12 & z$alpha_t <= 1 + g * (1 + 0.1 * (d + 1)) + 1e-12))
  }
  naive <- adaptive_conformal_feedback(p, y, y + 3, rnorm(500), "provisional", delay = d, gamma = g)
  expect_true(abs(mean(1 - naive$covered) - 0.10) > 0.05)  # biased proxy breaks settled coverage
})

test_that("quantile regression recovers known coefficients", {
  set.seed(12); x <- matrix(rnorm(4000), ncol = 2); y <- 1 + 2 * x[, 1] - x[, 2] + rnorm(2000)
  fit <- fit_quantile_linear(x, y, .5)
  pred <- predict(fit, rbind(c(0, 0), c(1, 0), c(0, 1)))
  expect_true(abs(pred[1] - 1) < .1 && abs(pred[2] - pred[1] - 2) < .1 && abs(pred[3] - pred[1] + 1) < .1)
  q <- qra_predict(x, y, x[1:5, ], c(.1, .5, .9))
  expect_true(all(apply(q, 1, function(r) all(diff(r) >= 0))))
})

test_that("adaptive conformal restores coverage under a variance shift", {
  set.seed(13); hist <- rnorm(500); y <- c(rnorm(300), rnorm(700, sd = 3)); p <- rep(0, 1000)
  split_cov <- mean(abs(y) <= stats::quantile(abs(hist), .9))
  aci <- adaptive_conformal(p, y, hist, alpha = .1, gamma = .05)
  aci_cov <- mean(y >= aci$lower & y <= aci$upper)
  expect_true(abs(aci_cov - .9) < abs(split_cov - .9))
  expect_true(abs(aci_cov - .9) < .05)
})

test_that("newsvendor rule matches brute-force cost minimisation", {
  set.seed(14); actual <- rnorm(5000, 100, 10); thr <- 115
  p <- prob_exceed(t(vapply(rep(100, 5000), function(m) stats::qnorm(c(.05, .25, .5, .75, .95), m, 10), numeric(5))),
                   c(.05, .25, .5, .75, .95), thr)
  expect_true(all(p > 0 & p < 1))
  # with a cost ratio below P(exceed) always procuring is cheaper than never procuring
  ratio <- 0.5 * stats::pnorm(thr, 100, 10, lower.tail = FALSE)
  act <- newsvendor_action(p, ratio * 50000, 50000)
  expect_true(all(act == 1))
  expect_true(reserve_decision_cost(act, actual, thr, reserve_mw = 1, gbp_per_mw_day = ratio * 50000, switch_cost = 0) <
              reserve_decision_cost(0 * act, actual, thr, reserve_mw = 1, gbp_per_mw_day = ratio * 50000, switch_cost = 0))
})

test_that("Giacomini-White detects a conditional edge that averages out unconditionally", {
  set.seed(21); n <- 1500; winter <- rbinom(n, 1, .5)
  d <- ifelse(winter == 1, -1, 1) + rnorm(n)             # A wins in winter, B otherwise
  gw <- giacomini_white(d, cbind(const = 1, winter = winter))
  expect_true(gw$p_value < .001)
  expect_true(gw$coefficients[["winter"]] < -1.5)
  null <- giacomini_white(rnorm(n), cbind(const = 1, winter = winter))
  expect_true(null$p_value > .01)
})

test_that("model confidence set rejects a planted inferior model and keeps equal ones", {
  set.seed(22); n <- 600; base <- rnorm(n)^2
  L <- cbind(a = base + rnorm(n, 0, .2)^2, b = base + rnorm(n, 0, .2)^2, bad = base + 1 + rnorm(n, 0, .2)^2)
  mcs <- model_confidence_set(L, alpha = .10, B = 500, block = 5, seed = 3)
  expect_true(!mcs$in_mcs[mcs$model == "bad"])
  expect_true(all(mcs$in_mcs[mcs$model %in% c("a", "b")]))
})

test_that("deflated Sharpe penalises the best of many noise strategies", {
  set.seed(23); R <- matrix(rnorm(500 * 50, 0, .01), 500)
  sr <- apply(R, 2, function(x) mean(x) / sd(x)); best <- R[, which.max(sr)]
  ds <- deflated_sharpe(best, n_trials = 50, trial_sharpes = sr)
  expect_true(ds$psr_vs_zero > .9)        # naive test is fooled
  expect_true(ds$deflated_sharpe < .9)    # deflated test is not
})

test_that("PBO is high for pure noise and low for a genuinely better strategy", {
  set.seed(24); noise <- matrix(rnorm(1000 * 10, 0, .01), 1000)
  expect_true(pbo_cscv(noise, S = 8)$pbo > .25)
  good <- noise; good[, 1] <- good[, 1] + .002
  expect_true(pbo_cscv(good, S = 8)$pbo < .05)
})

if (installed) {
  test_that("native C++20 engine supports all order styles and fill accounting", {
    prices <- c(100, 100.02, 99.99, 100.04, 100.01)
    volumes <- c(10000, 12000, 11000, 13000, 14000)
    for (kind in c("market", "limit", "twap", "vwap")) {
      result <- simulate_execution(prices, volumes, kind, side = 1, quantity = 2000,
                                   limit_price = if (kind == "limit") 100.03 else NA_real_,
                                   params = list(latency_bars = 1, max_participation = 0.10))
      expect_true(is.data.frame(result$fills))
      expect_true(result$summary$filled_quantity > 0)
      expect_true(result$summary$filled_quantity + result$summary$unfilled_quantity <= 2000 + 1e-8)
      expect_true(all(result$fills$participation <= 0.10 + 1e-12))
    }
  })
}

# ---- epi_forecast.R (flu domain track); synthetic fixtures only ----
test_that("WIS equals the closed form for a single interval plus median", {
  taus <- c(0.25, 0.5, 0.75); Q <- matrix(c(8, 10, 12), 1)
  # y = 15: IS_0.5 = 4 + (2/0.5)*3 = 16; WIS = (0.5*5 + 0.25*16)/1.5
  expect_equal(wis_quantiles(15, Q, taus)$wis, (0.5 * 5 + 0.25 * 16) / 1.5)
  w <- wis_quantiles(c(9, 15), rbind(c(8, 10, 12), c(8, 10, 12)), taus)
  expect_equal(w$wis, w$dispersion + w$underprediction + w$overprediction)
})

test_that("WIS equals the summed pinball loss over a symmetric quantile set", {
  set.seed(3); taus <- c(0.01, 0.025, seq(0.05, 0.95, 0.05), 0.975, 0.99)
  Q <- t(apply(matrix(rnorm(23 * 50, 0, 3), 50), 1, sort)); y <- rnorm(50)
  pin <- rowMeans(sapply(seq_along(taus), function(j) {
    u <- y - Q[, j]; ifelse(u >= 0, taus[j] * u, (taus[j] - 1) * u) }))
  # (alpha/2) * IS_alpha = pinball at both ends; 0.5|y - m| = pinball at the median
  K <- 11
  pm <- sapply(seq_along(taus), function(j) { u <- y - Q[, j]; ifelse(u >= 0, taus[j] * u, (taus[j] - 1) * u) })
  expect_equal(wis_quantiles(y, Q, taus)$wis, rowSums(pm) / (K + 0.5))
})

test_that("interval coverage, PIT and quantile sorting behave", {
  taus <- c(0.05, 0.25, 0.5, 0.75, 0.95); Q <- rbind(1:5, 1:5)
  expect_equal(interval_coverage(c(3, 6), Q, taus, 0.9), c(1, 0))
  expect_equal(quantile_pit(3, matrix(1:5, 1), taus), 0.5)
  expect_true(all(diff(sort_quantile_rows(matrix(c(3, 1, 2), 1))[1, ]) >= 0))
})

test_that("clustered DM test detects a constant loss gain and averages within clusters", {
  set.seed(5); cl <- rep(1:40, each = 10); d <- -1 + rnorm(400, 0, 0.5) + rep(rnorm(40, 0, 0.5), each = 10)
  r <- clustered_dm_test(d, cl)
  expect_true(r$n_clusters == 40 && r$p_less < 0.01 && r$mean_diff < 0)
  expect_true(clustered_dm_test(rnorm(400), cl)$p_value > 0.001)
})

test_that("newsvendor quantity is the critical-ratio quantile and cost is pinball-linked", {
  taus <- c(0.1, 0.5, 0.9); Q <- matrix(c(10, 20, 30), 1)
  expect_equal(newsvendor_quantity(Q, taus, 0.7), 25)
  expect_equal(newsvendor_quantity(Q, taus, 0.99), 30)
  # c*R + p*(y-R)+ = p*pinball_tau(y,R) + c*y with tau = 1 - c/p (the critical ratio)
  c <- 1; p <- 4; tau <- 1 - c / p
  for (y in c(20, 27)) expect_equal(newsvendor_cost(25, y, c, p), p * pinball_loss(y, 25, tau) + c * y)
})

test_that("CQR correction attains nominal split-conformal coverage on exchangeable data", {
  set.seed(11); n <- 4000; taus <- c(0.05, 0.25, 0.5, 0.75, 0.95)
  Q <- matrix(rep(qnorm(taus, 0, 0.5), each = n), n)          # too narrow: true sd = 1
  y <- rnorm(n); cal <- 1:2000; tst <- 2001:4000
  corr <- cqr_correction(cqr_scores(y[cal], Q[cal, ], taus), c(0.1, 0.5))
  Qn <- apply_cqr_correction(Q[tst, ], taus, corr)
  expect_true(abs(mean(interval_coverage(y[tst], Qn, taus, 0.9)) - 0.9) < 0.02)
  expect_true(abs(mean(interval_coverage(y[tst], Qn, taus, 0.5)) - 0.5) < 0.03)
})

test_that("quantile-linear recalibration removes a multiplicative bias", {
  set.seed(2); n <- 3000; taus <- c(0.1, 0.5, 0.9); m <- runif(n, 1, 5)
  y <- 1.5 * m + rnorm(n, 0, 0.3); Q <- outer(m, qnorm(taus, 0, 0.2), "+")
  Qn <- quantile_linear_recalibrate(Q[1:2000, ], y[1:2000], Q[2001:3000, ], taus)
  expect_true(abs(mean(y[2001:3000] <= Qn[, 2]) - 0.5) < 0.05)
  expect_true(abs(mean(interval_coverage(y[2001:3000], Qn, taus, 0.8)) - 0.8) < 0.05)
})

test_that("adaptive CQR: regimes respect information timing and adapt toward nominal", {
  set.seed(7); steps <- rep(1:60, each = 20); n <- length(steps)
  lo <- rep(-0.5, n); hi <- rep(0.5, n); y <- rnorm(n)         # base interval far too narrow
  prov <- y + rnorm(n, 0, 0.2)
  c_cor <- adaptive_cqr_feedback(lo, hi, steps, y, prov, prov_step = steps + 1, settled_step = steps + 4,
                                 alpha = 0.1, gamma = 0.05, regime = "corrected")
  covd <- abs(y) <= 0.5 + c_cor
  expect_true(abs(mean(covd[steps > 20]) - 0.9) < 0.05)
  # no information at the first step: correction falls back to 0 (empty pool)
  expect_true(all(c_cor[steps == 1] == 0))
  # leakage guard: the correction at step t is unchanged by outcomes of steps >= t
  y2 <- y; y2[steps >= 30] <- 100
  c2 <- adaptive_cqr_feedback(lo, hi, steps, y2, prov_step = steps + 1, alpha = 0.1, gamma = 0.05, regime = "oracle")
  c1 <- adaptive_cqr_feedback(lo, hi, steps, y, prov_step = steps + 1, alpha = 0.1, gamma = 0.05, regime = "oracle")
  expect_equal(c1[steps <= 30], c2[steps <= 30])
  # delayed regime ignores provisional labels entirely
  c3 <- adaptive_cqr_feedback(lo, hi, steps, y, prov + 50, prov_step = steps + 1, settled_step = steps + 4,
                              alpha = 0.1, gamma = 0.05, regime = "delayed")
  c4 <- adaptive_cqr_feedback(lo, hi, steps, y, prov, prov_step = steps + 1, settled_step = steps + 4,
                              alpha = 0.1, gamma = 0.05, regime = "delayed")
  expect_equal(c3, c4)
})

test_that("sha256_file reproduces a known digest", {
  f <- tempfile(); writeBin(charToRaw("abc"), f)
  expect_equal(sha256_file(f), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
})

if (length(failures)) {
  cat("\nFailures:\n", paste0("- ", failures, collapse = "\n"), "\n", sep = "")
  quit(status = 1)
}
cat(sprintf("\nAll %d tests passed%s.\n", tests_run,
            if (installed) ", including native execution" else " (R source mode)"))
