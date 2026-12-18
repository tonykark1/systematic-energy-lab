#!/usr/bin/env Rscript
# Deterministic tests for the heat-mortality domain (synthetic fixtures only, labelled as such).
args <- commandArgs(trailingOnly = FALSE)
here <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", args, value = TRUE)[1])))
dom <- normalizePath(file.path(here, "..")); source(file.path(dom, "scripts", "hm_lib.R"))
n_fail <- 0L
check <- function(label, ok) { cat(if (isTRUE(ok)) "PASS" else "FAIL", label, "\n"); if (!isTRUE(ok)) n_fail <<- n_fail + 1L }

# Synthetic fixture: one region, Poisson deaths with a known trend and season, no heat effect.
set.seed(1)
ws <- seq(as.Date("2014-12-29"), as.Date("2025-12-29"), by = 7)
iso_y <- as.integer(format(ws + 3, "%G")); iso_w <- as.integer(format(ws + 3, "%V"))
mu <- 5000 * exp(0.01 * as.numeric(ws - ws[1]) / 365.25 + 0.15 * cos(2 * pi * iso_w / 52.18))
fx <- data.frame(geo = "XX01", country = "XX", iso_year = iso_y, iso_week = iso_w, week_start = ws, deaths = rpois(length(ws), mu))

b <- hm_baseline_year(fx, 2019)
truth <- mu[fx$iso_year == 2019]
check("baseline recovers the synthetic expected count (mean abs error < 3%)", mean(abs(b$B / truth - 1)) < 0.03)
check("baseline never uses the target year or COVID years",
      !grepl("2019", b$baseline_years[1]) && is.null(hm_baseline_year(fx[fx$iso_year %in% 2020:2022, ], 2023)))
b23 <- hm_baseline_year(fx, 2023)
check("2023 baseline is fitted on 2015-2019 only", b23$baseline_years[1] == "2015-2019")

cb <- cross_basis(c(-1, 0, 2), c(0, 0, 0), c(1, 1, 1))
check("cross-basis has 3 lags x 3 exposure columns", all(dim(cb) == c(3, 9)))
check("exposure basis is clamped outside the boundary knots",
      isTRUE(all.equal(exposure_basis(10), exposure_basis(HM$exposure_bounds[2]))))

q <- nb_quantiles(c(100, 1000), theta = 50, taus = HM$taus)
check("NB quantiles are ordered and widen with the mean", all(diff(q[1, ]) >= 0) && (q[2, 13] - q[2, 1]) > (q[1, 13] - q[1, 1]))
check("NB theta moment estimator recovers Poisson as very large theta", nb_theta(rpois(5000, 300), rep(300, 5000)) > 500)

# As-issued weekly forecast must use lead j + 1 for day j of the week (Sunday-issued run).
days <- seq(as.Date("2024-07-08"), by = 1, length.out = 7)
fc <- do.call(rbind, lapply(1:7, function(k) data.frame(geo = "XX01", date = days, lead = k, tmean_fc = 20 + k,
                                                        tmax_fc = NA, tmean_day0 = NA, tmax_day0 = NA)))
wf <- hm_weekly_forecast(fc)
check("weekly forecast averages leads 1..7 across Monday..Sunday", isTRUE(all.equal(wf$Tf, 24)) && wf$Tf_published == as.Date("2024-07-07"))

# Point-in-time: a leaky timestamp must stop the pipeline.
leak <- data.frame(decision_at = as.POSIXct("2024-07-08"), deaths_published_at = as.POSIXct("2024-07-09"))
check("assert_point_in_time rejects a feature published after the decision",
      inherits(tryCatch(assert_point_in_time(leak), error = function(e) e), "error"))

# Week-clustered DM: identical forecasts give a zero differential.
s <- data.frame(geo = rep(c("A", "B"), 20), week_start = rep(ws[1:20], each = 2), B = 100, wis = 1, p_exceed = 0.1, event = 0)
s2 <- rbind(transform(s, model = "m1"), transform(s, model = "m2", wis = 2 + rnorm(40, sd = 0.1)))
d <- hm_dm(s2, "m1", "m2")
check("week-clustered DM detects a uniformly better forecast", d$mean_diff < -0.09 && d$p_value < 0.01 && d$n_weeks == 20)

# Decision rule: oracle never costs more than never/always on a fixture.
s3 <- data.frame(geo = "A", week_start = ws[1:50], event = rbinom(50, 1, 0.2), p_exceed = runif(50), model = "m")
dec <- hm_decision(s3, ratios = 0.2)
check("oracle cost is a lower bound", all(dec$cost[dec$model == "oracle"] <= dec$cost))

if (n_fail) quit(status = 1)
cat("All heat-mortality tests passed\n")
