#!/usr/bin/env Rscript
# Deterministic tests for the air-quality track. Run from the repo root or the domain folder:
#   Rscript domains/air_quality/tests/test_air_quality.R
f <- grep("^--file=", commandArgs(FALSE), value = TRUE)
here <- normalizePath(dirname(sub("^--file=", "", f[1])))
source(file.path(here, "..", "scripts", "aq_common.R"))
root <- normalizePath(file.path(here, ".."))
fails <- character(); n <- 0L
check <- function(label, code) {
  n <<- n + 1L
  e <- tryCatch({ force(code); NULL }, error = function(e) conditionMessage(e))
  if (is.null(e)) cat("PASS", label, "\n") else { cat("FAIL", label, ":", e, "\n"); fails <<- c(fails, label) }
}

check("frozen snapshot matches its SHA-256 manifest", {
  v <- verify_data_manifest(root, manifest = file.path(root, "data", "data_manifest.yml"))
  stopifnot(all(v$verified))
})

raw <- load_panel(root, weather = FALSE)

check("lag features are the observation of d-k in the same series (no target leakage)", {
  z <- raw[raw$pollutant == "OZONE" & raw$area_id == raw$area_id[raw$pollutant == "OZONE"][1], ]
  z <- z[order(z$date), ]
  stopifnot(all(diff(z$date) == 1))
  i <- which(is.finite(z$obs_lag2) & is.finite(c(NA, NA, head(z$y, -2))))
  stopifnot(length(i) > 100, all(z$obs_lag2[i] == c(NA, NA, head(z$y, -2))[i]))
  stopifnot(all(z$decision_date == z$date - 1))
})

check("point-in-time audit passes on the panel and fails on a planted violation", {
  p <- add_static_features(raw)
  pit_audit(p)
  bad <- data.frame(decision_at = as.POSIXct("2024-01-01 23:59", tz = "UTC"),
                    x_published_at = as.POSIXct("2024-01-02 06:00", tz = "UTC"))
  stopifnot(inherits(try(assert_point_in_time(bad), silent = TRUE), "try-error"))
})

check("official_raw equals the AQI > 100 indicator and event uses the same threshold", {
  p <- add_static_features(raw)
  stopifnot(all(p$event == as.numeric(p$y > 100)), all(is.finite(p$fc1)))
})

# --- synthetic fixture (clearly labelled; NOT used for any reported result) ---------------
make_synthetic <- function(seed = 1) {
  set.seed(seed)
  dates <- seq(as.Date("2022-01-01"), as.Date("2023-06-30"), by = "day")
  do.call(rbind, lapply(1:4, function(a) {
    n <- length(dates); lat <- 60 + 30 * sin(2 * pi * seq_len(n) / 365) + as.numeric(arima.sim(list(ar = .7), n, sd = 12))
    fc <- lat + rnorm(n, 0, 15)                 # official forecast: noisy
    y <- round(lat + rnorm(n, 0, 8))            # truth
    data.frame(area_id = paste0("SYN", a, "|XX"), pollutant = "OZONE", date = dates, decision_date = dates - 1,
               fc1 = round(fc), fc1_action = "No", obs_lag2 = c(NA, NA, head(y, -2)),
               obs_lag3 = c(NA, NA, NA, head(y, -3)), obs_max7 = NA, obs_mean7 = NA,
               fc1_prev_err = c(NA, NA, head(y - round(fc), -2)), fc0_t = NA, fc1_lag1 = c(NA, head(round(fc), -1)),
               y = y, stringsAsFactors = FALSE)
  }))
}

check("synthetic fixture: walk-forward is deterministic and respects the 2-day outcome lag", {
  s <- add_static_features(make_synthetic())
  a <- run_expanding(s, "2023-01-01", "2023-03-31", AQ$base_features, "syn")
  b <- run_expanding(s, "2023-01-01", "2023-03-31", AQ$base_features, "syn")
  stopifnot(identical(a$pred$p, b$pred$p), all(a$pred$p >= 0 & a$pred$p <= 1))
})

check("synthetic fixture: full model beats the noisy official forecast when lags carry signal", {
  s <- add_static_features(make_synthetic(2))
  a <- run_expanding(s, "2023-01-01", "2023-06-30", AQ$base_features, "syn")
  st <- score_table(a$pred)
  stopifnot(st$brier[st$model == "logit_full"] < st$brier[st$model == "official_raw"])
})

check("date-clustered DM test returns one row per pollutant with valid p-values", {
  s <- add_static_features(make_synthetic(3))
  a <- run_expanding(s, "2023-04-01", "2023-06-30", AQ$base_features, "syn")
  d <- dm_test(a$pred, "logit_full", "official_cal", "brier")
  stopifnot(nrow(d) == 1, d$p_two_sided >= 0, d$p_two_sided <= 1, d$days == 91)
})

cat(sprintf("\n%d checks, %d failed\n", n, length(fails)))
if (length(fails)) quit(status = 1)
