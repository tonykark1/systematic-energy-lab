# Shared helpers for the river_flood track. Generic pieces live in the package (R/);
# this file holds the domain-specific model set and the walk-forward driver.
suppressPackageStartupMessages(library(systematicenergylab))

TAUS <- c(0.01, 0.025, 0.05, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 0.95, 0.975, 0.99)
U_TAU <- 0.9                         # GPD anchor level
FEATS_A <- c("x_f")                  # NWM-only conditional correction (Weerts et al. 2011 style)
FEATS_B <- c("x_f", "x_absf", "x_trend", "x_d1", "err7", "sin_doy", "cos_doy", "flash")
METHODS <- c("nwm_raw", "nwm_dressed", "persist_dressed", "qra_A", "qra_B", "qra_B_gpd")
BENCH <- c("nwm_raw", "nwm_dressed", "persist_dressed")

read_panel <- function(root) {
  p <- read.csv(file.path(root, "data", "processed", "panel.csv.gz"), colClasses = c(site_no = "character", huc2 = "character"))
  p$issue_date <- as.Date(p$issue_date); p$valid_date <- as.Date(p$valid_date)
  p <- p[is.finite(p$y), ]
  p$z <- p$y - p$o0                       # target: log change since the issue-time observation
  p$x_f <- p$f - p$o0                     # NWM-implied log change
  p$x_absf <- abs(p$x_f)
  p$x_trend <- ifelse(is.finite(p$o1), p$o0 - p$o1, 0)
  p$x_d1 <- ifelse(is.finite(p$f1), p$f1 - p$o0, 0)   # day-1 NWM vs obs: initial-state mismatch
  p$err7 <- ifelse(is.finite(p$err7), p$err7, 0)
  p
}

# Exceedance probability per row (threshold varies by site): linear CDF interpolation between
# quantiles with flat tails (shared prob_exceed), applied site by site.
pex_rows <- function(Q, thr) {
  out <- numeric(nrow(Q))
  for (t in unique(thr)) { i <- which(thr == t); out[i] <- prob_exceed(Q[i, , drop = FALSE], TAUS, t) }
  out
}

# Fit on `tr`, forecast `te` for one lead. Returns list(method -> list(Q (log-flow), p95, p99)).
fit_predict <- function(tr, te, methods = METHODS) {
  res <- list()
  if ("nwm_raw" %in% methods) {
    Q <- matrix(te$f, nrow(te), length(TAUS))
    res$nwm_raw <- list(Q = Q, p95 = as.numeric(te$f > te$log_t95), p99 = as.numeric(te$f > te$log_t99))
  }
  if ("nwm_dressed" %in% methods) {
    Q <- conformal_quantiles(te$f, tr$y - tr$f, TAUS)
    res$nwm_dressed <- list(Q = Q, p95 = pex_rows(Q, te$log_t95), p99 = pex_rows(Q, te$log_t99))
  }
  if ("persist_dressed" %in% methods) {
    Q <- conformal_quantiles(te$o0, tr$y - tr$o0, TAUS)
    res$persist_dressed <- list(Q = Q, p95 = pex_rows(Q, te$log_t95), p99 = pex_rows(Q, te$log_t99))
  }
  if ("qra_A" %in% methods) {
    Z <- qra_predict(as.matrix(tr[, FEATS_A, drop = FALSE]), tr$z, as.matrix(te[, FEATS_A, drop = FALSE]), TAUS)
    Q <- Z + te$o0
    res$qra_A <- list(Q = Q, p95 = pex_rows(Q, te$log_t95), p99 = pex_rows(Q, te$log_t99))
  }
  if (any(c("qra_B", "qra_B_gpd") %in% methods)) {
    xtr <- as.matrix(tr[, FEATS_B]); xte <- as.matrix(te[, FEATS_B])
    both <- qra_predict(xtr, tr$z, rbind(xtr, xte), TAUS)
    Ztr <- both[seq_len(nrow(tr)), , drop = FALSE]; Z <- both[-seq_len(nrow(tr)), , drop = FALSE]
    Q <- Z + te$o0
    res$qra_B <- list(Q = Q, p95 = pex_rows(Q, te$log_t95), p99 = pex_rows(Q, te$log_t99),
                      train_resid = tr$z - Ztr[, TAUS == 0.5], train_site = tr$site_no)
    if ("qra_B_gpd" %in% methods) {
      j90 <- which(TAUS == U_TAU); j50 <- which(TAUS == 0.5)
      s_tr <- pmax(Ztr[, j90] - Ztr[, j50], 0.01)                 # conditional scale = upper spread
      e <- (tr$z - Ztr[, j90]) / s_tr
      g <- fit_gpd(e[e > 0])
      s_te <- pmax(Z[, j90] - Z[, j50], 0.01)
      Zg <- Z
      for (k in which(TAUS > U_TAU)) Zg[, k] <- Z[, j90] + s_te * qgpd((TAUS[k] - U_TAU) / (1 - U_TAU), g$sigma, g$xi)
      Qg <- Zg + te$o0
      res$qra_B_gpd <- list(Q = Qg,
                            p95 = prob_exceed_gpd(Qg, TAUS, te$log_t95, U_TAU, g$sigma * s_te, g$xi),
                            p99 = prob_exceed_gpd(Qg, TAUS, te$log_t99, U_TAU, g$sigma * s_te, g$xi),
                            gpd = g)
    }
  }
  res
}

score_rows <- function(te, fc, method, fold) {
  Q <- fc$Q
  data.frame(site_no = te$site_no, issue_date = te$issue_date, lead = te$lead, huc2 = te$huc2,
             nwm_version = te$nwm_version, y_approved = te$y_approved, fold = fold, method = method, y = te$y, o0 = te$o0, f = te$f,
             q05 = Q[, TAUS == 0.05], q10 = Q[, TAUS == 0.1], q50 = Q[, TAUS == 0.5],
             q90 = Q[, TAUS == 0.9], q95 = Q[, TAUS == 0.95], q99 = Q[, TAUS == 0.99],
             qs = quantile_score_rows(te$y, Q, TAUS),
             qs_tail = quantile_score_rows(te$y, Q[, TAUS >= 0.9, drop = FALSE], TAUS[TAUS >= 0.9]),
             pin99 = (te$y - Q[, TAUS == 0.99]) * (0.99 - (te$y < Q[, TAUS == 0.99])),
             pin95 = (te$y - Q[, TAUS == 0.95]) * (0.95 - (te$y < Q[, TAUS == 0.95])),
             p95 = fc$p95, p99 = fc$p99, ev95 = te$ev95, ev99 = te$ev99,
             log_t95 = te$log_t95, log_t99 = te$log_t99, stringsAsFactors = FALSE)
}

# Monthly expanding-window walk-forward. A row may enter training only if its target was
# observed before the fold start (valid_date < fold start): embargo of `lead` days by construction.
walk_forward_months <- function(p, starts, train_from, methods = METHODS, log = message,
                                cores = getOption("river.cores", 4L)) {
  out <- list(); gpd <- list(); resid <- list()
  for (i in seq_along(starts)) {
    s <- starts[i]; e <- if (i < length(starts)) starts[i + 1] - 1 else max(p$issue_date)
    one_lead <- function(L) {
      tr <- p[p$lead == L & p$issue_date >= train_from & p$valid_date < s, ]
      te <- p[p$lead == L & p$issue_date >= s & p$issue_date <= e, ]
      if (!nrow(te)) return(NULL)
      fc <- fit_predict(tr, te, methods)
      r <- list(scores = do.call(rbind, lapply(names(fc), function(m) score_rows(te, fc[[m]], m, i))))
      if (!is.null(fc$qra_B_gpd)) r$gpd <- data.frame(fold = i, start = s, lead = L,
          sigma = fc$qra_B_gpd$gpd$sigma, xi = fc$qra_B_gpd$gpd$xi, n_exc = fc$qra_B_gpd$gpd$n,
          at_bound = fc$qra_B_gpd$gpd$at_bound, n_train = nrow(tr))
      if (i == 1 && !is.null(fc$qra_B)) r$resid <- data.frame(lead = L, site_no = fc$qra_B$train_site, r = fc$qra_B$train_resid)
      r
    }
    leads <- sort(unique(p$lead))
    # leads are independent fits with no random numbers -> parallel results equal serial ones
    rs <- if (cores > 1L && .Platform$OS.type == "unix") parallel::mclapply(leads, one_lead, mc.cores = cores) else lapply(leads, one_lead)
    for (r in rs) {
      if (is.null(r)) next
      if (inherits(r, "try-error")) stop(r)
      out[[length(out) + 1]] <- r$scores
      if (!is.null(r$gpd)) gpd[[length(gpd) + 1]] <- r$gpd
      if (!is.null(r$resid)) resid[[length(resid) + 1]] <- r$resid
    }
    log(sprintf("fold %d (%s .. %s) done", i, s, e))
  }
  list(scores = do.call(rbind, out), gpd = do.call(rbind, gpd), resid = do.call(rbind, resid))
}

# Adaptive conformal interval (shared adaptive_conformal_feedback, 'delayed' regime: the outcome
# of a lead-L forecast is known L days later) around the qra_B median, per site and lead.
aci_intervals <- function(sc, resid, alpha = 0.10, gamma = 0.005) {
  b <- sc[sc$method == "qra_B", ]
  b <- b[order(b$site_no, b$lead, b$issue_date), ]
  out <- lapply(split(b, list(b$site_no, b$lead), drop = TRUE), function(z) {
    h <- resid$r[resid$site_no == z$site_no[1] & resid$lead == z$lead[1]]
    if (length(h) < 30) h <- resid$r[resid$lead == z$lead[1]]
    a <- adaptive_conformal_feedback(z$q50, settled = z$y, history = h, regime = "delayed",
                                     delay = z$lead[1], alpha = alpha, gamma = gamma)
    data.frame(site_no = z$site_no, lead = z$lead, issue_date = z$issue_date, y = z$y,
               lower = a$lower, upper = a$upper, covered = a$covered)
  })
  do.call(rbind, out)
}

# Diebold-Mariano style test, clustered by issue date: average the loss differential across
# gauges for each date, then HAC (Newey-West) t-test via the shared giacomini_white with a
# constant instrument. lag >= lead because lead-L errors overlap.
dm_by_date <- function(d, dates, lead = 1) {
  dd <- tapply(d, dates, mean)
  n <- length(dd)
  lag <- max(as.integer(lead), floor(4 * (n / 100)^(2 / 9)))
  gw <- giacomini_white(as.numeric(dd), matrix(1, n, 1, dimnames = list(NULL, "const")), lag = lag)
  data.frame(n_dates = n, mean_diff = mean(dd), stat = gw$statistic, p_value = gw$p_value)
}

# Relative economic value (Richardson 2000) of a binary-action rule for cost/loss ratio a:
# V = (E_clim - E_rule) / (E_clim - E_perfect), losses normalised to L = 1; climatological rule
# uses base rate `s` from the training sample.
relative_value <- function(action, event, a, s) {
  n <- length(event)
  e_rule <- cost_loss_expense(action, event, cost = a) / n
  e_perf <- mean(event) * a
  e_clim <- min(a, s)
  (e_clim - e_rule) / (e_clim - e_perf)
}

kge <- function(sim, obs) {
  r <- cor(sim, obs); a <- sd(sim) / sd(obs); b <- mean(sim) / mean(obs)
  1 - sqrt((r - 1)^2 + (a - 1)^2 + (b - 1)^2)
}
nse <- function(sim, obs) 1 - sum((sim - obs)^2) / sum((obs - mean(obs))^2)
