#!/usr/bin/env Rscript
# Deterministic tests for the river_flood track. Synthetic data here are TEST FIXTURES ONLY.
# Usage: Rscript domains/river_flood/tests/test_river_flood.R [domain_root]
args <- commandArgs(trailingOnly = TRUE)
root <- if (length(args)) args[[1]] else "domains/river_flood"
source(file.path(root, "scripts", "river_lib.R"))
options(river.cores = 1L)   # the embargo test overrides fit_predict in this process
n_run <- 0L; fails <- character()
test <- function(label, code) {
  n_run <<- n_run + 1L
  e <- tryCatch({ force(code); NULL }, error = function(e) e)
  if (is.null(e)) cat("PASS", label, "\n") else { fails <<- c(fails, paste(label, conditionMessage(e))); cat("FAIL", label, "\n") }
}
ok <- function(x, msg = "check failed") if (!isTRUE(x)) stop(msg)

# synthetic fixture: 4 gauges, 400 days, lead 1-2; NWM = truth + bias + noise
fixture <- function(seed = 1) {
  set.seed(seed)
  rows <- list()
  for (s in sprintf("S%02d", 1:4)) {
    lq <- cumsum(rnorm(420, 0, 0.1)) + 3
    for (L in 1:2) {
      d <- seq(as.Date("2023-10-01"), by = "day", length.out = 400)
      i <- seq_along(d) + 10
      rows[[length(rows) + 1]] <- data.frame(site_no = s, issue_date = d, lead = L, valid_date = d + L,
        nwm_version = "v3.0", y_approved = 1, huc2 = "01", y = lq[i + L], o0 = lq[i], o1 = lq[i - 1],
        f = lq[i + L] + 0.2 + rnorm(400, 0, 0.15), f1 = lq[i + 1] + 0.2, err7 = -0.2, sin_doy = 0, cos_doy = 1,
        flash = 0.1, log_t95 = 3.5, log_t99 = 3.8)
    }
  }
  p <- do.call(rbind, rows)
  p$ev95 <- as.integer(p$y > p$log_t95); p$ev99 <- as.integer(p$y > p$log_t99)
  p$z <- p$y - p$o0; p$x_f <- p$f - p$o0; p$x_absf <- abs(p$x_f); p$x_trend <- p$o0 - p$o1; p$x_d1 <- p$f1 - p$o0
  p
}

test("walk-forward never trains on a target observed on/after the fold start (embargo)", {
  p <- fixture()
  starts <- as.Date(c("2024-06-01", "2024-07-01"))
  seen <- list()
  fp <- fit_predict
  assign("fit_predict", function(tr, te, methods) { seen[[length(seen) + 1]] <<- list(maxv = max(tr$valid_date), s = min(te$issue_date)); fp(tr, te, methods) }, envir = globalenv())
  on.exit(assign("fit_predict", fp, envir = globalenv()))
  wf <- walk_forward_months(p, starts, as.Date("2023-10-01"), methods = c("nwm_dressed", "qra_A"), log = function(...) NULL)
  for (x in seen) ok(x$maxv < x$s, "training target at/after the first forecast issue")
})

test("QRA removes a known additive NWM bias and is close to nominal coverage (fixture)", {
  p <- fixture(2)
  tr <- p[p$issue_date < as.Date("2024-08-01") & p$lead == 1, ]; te <- p[p$issue_date >= as.Date("2024-08-10") & p$lead == 1, ]
  fc <- fit_predict(tr, te, c("nwm_raw", "qra_A"))
  ok(abs(mean(fc$qra_A$Q[, TAUS == 0.5] - te$y)) < 0.05, "median still biased")
  cov90 <- mean(te$y >= fc$qra_A$Q[, TAUS == 0.05] & te$y <= fc$qra_A$Q[, TAUS == 0.95])
  ok(cov90 > 0.8 && cov90 < 0.98, sprintf("coverage %.2f", cov90))
  ok(mean(quantile_score_rows(te$y, fc$qra_A$Q, TAUS)) < mean(quantile_score_rows(te$y, fc$nwm_raw$Q, TAUS)))
})

test("GPD-tail exceedance probabilities lie in [0, 0.1] above the anchor and agree with the body below", {
  p <- fixture(3)
  tr <- p[p$issue_date < as.Date("2024-08-01"), ]; te <- p[p$issue_date >= as.Date("2024-08-10"), ]
  fc <- fit_predict(tr, te, c("qra_B", "qra_B_gpd"))
  Qg <- fc$qra_B_gpd$Q; j90 <- which(TAUS == 0.9)
  above <- te$log_t99 >= Qg[, j90]
  ok(all(fc$qra_B_gpd$p99[above] <= 0.1 + 1e-12 & fc$qra_B_gpd$p99[above] >= 0))
  ok(all(abs(fc$qra_B_gpd$p99[!above] - fc$qra_B$p99[!above]) < 1e-12) || !any(!above))
  ok(all(apply(Qg, 1, function(q) all(diff(q) >= -1e-9))), "GPD tail broke quantile monotonicity")
})

test("DM-by-date returns a valid p-value and detects a large constant loss gap", {
  set.seed(4); d <- rnorm(2000, 0.3, 1); dates <- rep(as.Date("2024-01-01") + 0:399, each = 5)
  r <- dm_by_date(d, dates, lead = 3)
  ok(r$p_value < 0.01 && r$n_dates == 400)
  r0 <- dm_by_date(rnorm(2000), dates, lead = 3); ok(r0$p_value > 0 && r0$p_value <= 1)
})

test("relative economic value is 1 for perfect and 0 for climatology", {
  ev <- c(rep(1, 10), rep(0, 90))
  ok(abs(relative_value(ev, ev, a = 0.2, s = 0.1) - 1) < 1e-12)
  ok(abs(relative_value(rep(0, 100), ev, a = 0.2, s = 0.1) - 0) < 1e-12)
})

test("one-shot holdout guard refuses a second evaluation", {
  g <- tempfile(); pr <- list(frozen = TRUE, x = 1)
  evaluate_holdout_once(pr, function() 1, g)
  err <- tryCatch({ evaluate_holdout_once(pr, function() 1, g); NULL }, error = function(e) conditionMessage(e))
  ok(!is.null(err) && grepl("already evaluated", err))
})

panel_path <- file.path(root, "data", "processed", "panel.csv.gz")
if (file.exists(panel_path)) {
  test("frozen panel passes the point-in-time gate and targets are after decisions", {
    p <- read.csv(panel_path)
    for (nm in c("decision_at", "obs_published_at", "nwm_published_at", "err_published_at", "target_published_at"))
      p[[nm]] <- as.POSIXct(p[[nm]], tz = "UTC")
    assert_point_in_time(p, "decision_at", c("obs_published_at", "nwm_published_at", "err_published_at"))
    ok(all(p$target_published_at > p$decision_at))
    ok(all(p$lead %in% 1:7))
  })
  test("data snapshot matches its SHA-256 manifest", {
    h <- read_manifest_hashes(file.path(root, "data", "manifest.yml"))
    present <- file.exists(file.path(root, names(h)))
    # large raw files may be absent from a git checkout (re-downloadable); the panel must exist
    ok(present[names(h) == "data/processed/panel.csv.gz"], "frozen panel missing")
    act <- vapply(names(h)[present], function(f) sha256_file(file.path(root, f)), "")
    ok(all(act == h[present]), paste("hash mismatch:", paste(names(h)[present][act != h[present]], collapse = ", ")))
  })
}

if (length(fails)) { cat("\nFailures:\n", paste("-", fails, collapse = "\n"), "\n"); quit(status = 1) }
cat(sprintf("\nAll %d river_flood tests passed.\n", n_run))
