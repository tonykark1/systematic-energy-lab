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
                       "monitoring.R", "data_integrity.R", "pipeline.R", "execution.R", "probabilistic.R", "forecast_tests.R", "binary_events.R")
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

test_that("binary scores match hand calculations and are order invariant", {
  p <- c(0.9, 0.2, 0.6, 0.1); y <- c(1, 0, 1, 0)
  expect_equal(mean(brier_score(p, y)), mean(c(0.01, 0.04, 0.16, 0.01)))
  expect_equal(log_score_binary(0.5, 1), log(2))
  expect_equal(roc_auc(p, y), 1)
  expect_equal(roc_auc(c(0.5, 0.5), c(1, 0)), 0.5)
  expect_equal(average_precision(p, y), 1)
  o <- c(3, 1, 4, 2)
  expect_equal(average_precision(p[o], y[o]), average_precision(p, y))
  rt <- reliability_table(c(0.01, 0.01, 0.6, 0.6), c(0, 0, 1, 0))
  expect_equal(rt$observed_rate, c(0, 0.5))
})

test_that("ridge logistic recovers a planted coefficient and handles separation", {
  set.seed(11); x <- matrix(rnorm(4000), ncol = 1); colnames(x) <- "x"
  y <- rbinom(4000, 1, plogis(-1 + 1.5 * x[, 1]))
  m <- fit_logistic_ridge(x, y, ridge = 1e-6)
  expect_true(abs(m$beta[2] / m$scale - 1.5) < 0.15)
  # badly scaled, skewed design where undamped Newton diverges: must match glm
  set.seed(12); z <- cbind(a = rexp(3000, 1 / 40), b = 0); z[, "b"] <- pmax(z[, "a"] - 100, 0)
  yy <- rbinom(3000, 1, plogis(-8 + 0.08 * z[, "a"]))
  pg <- fitted(glm(yy ~ z, family = binomial))
  pr <- predict(fit_logistic_ridge(z, yy, ridge = 1e-8), z)
  expect_true(max(abs(pr - pg)) < 1e-4)
  sep <- fit_logistic_ridge(matrix(c(-2, -1, 1, 2), ncol = 1), c(0, 0, 1, 1), ridge = 1)
  pr <- predict(sep, matrix(c(-2, 2), ncol = 1))
  expect_true(all(is.finite(pr)) && pr[1] < 0.5 && pr[2] > 0.5)
})

test_that("GPD fit recovers exponential tail and tail probabilities are monotone", {
  set.seed(5); g <- gpd_fit(rexp(5000, rate = 1 / 10))
  expect_true(abs(g$sigma - 10) < 1 && abs(g$xi) < 0.06)
  q <- matrix(c(10, 20, 30), nrow = 1); taus <- c(0.1, 0.5, 0.9)
  p <- sapply(c(25, 35, 60), function(th) prob_exceed_gpd(q, taus, th, list(sigma = 10, xi = 0)))
  expect_true(all(diff(p) < 0))
  expect_equal(p[2], 0.1 * exp(-0.5))
})

test_that("cost-loss expense and relative value are 1 for perfect and 0 for climatology", {
  ev <- c(1, 0, 0, 0, 1, 0, 0, 0, 0, 0)
  perfect <- cost_loss_expense(ev, ev, cost = 0.1)
  expect_equal(relative_economic_value(perfect, ev, 0.1), 1)
  always <- cost_loss_expense(rep(1, 10), ev, cost = 0.1)
  expect_equal(relative_economic_value(always, ev, 0.1), 0)
  expect_equal(newsvendor_action(c(0.05, 0.2), 0.1, 1), c(0L, 1L))
})

if (length(failures)) {
  cat("\nFailures:\n", paste0("- ", failures, collapse = "\n"), "\n", sep = "")
  quit(status = 1)
}
cat(sprintf("\nAll %d tests passed%s.\n", tests_run,
            if (installed) ", including native execution" else " (R source mode)"))
