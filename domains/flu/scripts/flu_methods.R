# Candidate recalibration methods for FluSight-ensemble quantile forecasts.
# Every method produces, for forecast round r, a full 23-quantile set for each
# (location, horizon) using only information usable at the Wednesday decision time r - 3:
# past ensemble forecasts and NHSN outcome values *as they stood in the vintage usable at r*
# (never the later, revised series). Fitting is done on the log1p scale and pooled across
# locations; quantiles are back-transformed and clamped at 0.
suppressPackageStartupMessages({ library(data.table); library(systematicenergylab) })
`%||%` <- function(x, y) if (is.null(x)) y else x

MIN_TRAIN_ROWS <- 200L

load_panel <- function(path = "domains/flu/outputs/panel.rds") {
  P <- readRDS(path)
  P$ens <- P$panel[model == "FluSight-ensemble"]
  P$base <- P$panel[model == "FluSight-baseline"]
  setkey(P$vintages, as_of, location, target_end_date)
  P
}

z <- function(x) log1p(pmax(x, 0))
unz <- function(x) pmax(expm1(x), 0)

# Training rows usable at round r: ensemble forecasts with target week <= r - 7 whose label is
# the value in the vintage usable at r (label_source = "pit"), or the final revised series
# (label_source = "final", a deliberately leaky reference used only in robustness checks).
training_rows <- function(P, r, h, window = Inf, label_source = c("pit", "final")) {
  label_source <- match.arg(label_source)
  rr <- P$rounds[reference_date == r]
  tr <- P$ens[horizon == h & target_end_date <= r - 7L & reference_date < r]
  if (!nrow(tr)) return(tr)
  if (label_source == "pit") {
    lab <- P$vintages[.(rr$as_of, tr$location, tr$target_end_date), observation]
    tr <- copy(tr)[, label := lab]
  } else tr <- copy(tr)[, label := y]
  tr <- tr[is.finite(label)]
  if (is.finite(window)) {
    keep <- utils::tail(sort(unique(tr$step)), window)
    tr <- tr[step %in% keep]
  }
  tr
}

method_raw <- function(P, r, h, cfg) {
  te <- P$ens[reference_date == r & horizon == h]
  list(rows = te, Q = as.matrix(te[, P$qcols, with = FALSE]))
}

method_baseline <- function(P, r, h, cfg) {
  te <- P$ens[reference_date == r & horizon == h, .(location)]
  b <- P$base[reference_date == r & horizon == h][te, on = "location"]
  list(rows = P$ens[reference_date == r & horizon == h][b[, .(location)], on = "location"],
       Q = as.matrix(b[, P$qcols, with = FALSE]))
}

# Quantile-linear correction (QLC) and QRA with exogenous regressors (QRAX).
method_qlc <- function(P, r, h, cfg) {
  base <- method_raw(P, r, h, cfg)
  tr <- training_rows(P, r, h, cfg$window %||% Inf, cfg$labels %||% "pit")
  if (nrow(tr) < MIN_TRAIN_ROWS) return(c(base, fallback = TRUE))
  xc <- xn <- NULL
  if (length(cfg$exog)) {
    xc <- as.matrix(tr[, cfg$exog, with = FALSE]); xc[!is.finite(xc)] <- 0
    xn <- as.matrix(base$rows[, cfg$exog, with = FALSE]); xn[!is.finite(xn)] <- 0
  }
  Zq <- quantile_linear_recalibrate(z(as.matrix(tr[, P$qcols, with = FALSE])), z(tr$label),
                                    z(base$Q), P$taus, cal_x = xc, new_x = xn)
  list(rows = base$rows, Q = unz(Zq), fallback = FALSE)
}

# Split-conformal CQR on the log scale, optional median (bias) shift.
method_cqr <- function(P, r, h, cfg) {
  base <- method_raw(P, r, h, cfg)
  tr <- training_rows(P, r, h, cfg$window %||% Inf, cfg$labels %||% "pit")
  if (nrow(tr) < MIN_TRAIN_ROWS) return(c(base, fallback = TRUE))
  Zt <- z(as.matrix(tr[, P$qcols, with = FALSE])); yt <- z(tr$label)
  shift <- if (isTRUE(cfg$shift)) stats::median(yt - Zt[, which(abs(P$taus - 0.5) < 1e-9)]) else 0
  alphas <- 2 * P$taus[P$taus < 0.5 - 1e-9]
  corr <- cqr_correction(cqr_scores(yt - shift, Zt, P$taus), alphas)
  list(rows = base$rows, Q = unz(apply_cqr_correction(z(base$Q), P$taus, corr, shift)), fallback = FALSE)
}

# Settled label: the value in the vintage usable at the settled step (not the final series).
settled_labels <- function(P, E) {
  st <- P$rounds[match(E$settled_step, P$rounds$step)]
  P$vintages[.(st$as_of, E$location, E$target_end_date), observation]
}

# Adaptive CQR with delayed/provisional feedback, run sequentially over all rounds at once.
# Returns a data.table of quantiles for every ensemble row of horizon h.
run_acqr <- function(P, h, gamma, regime, window = Inf) {
  E <- P$ens[horizon == h][order(step, location)]
  Z <- z(as.matrix(E[, P$qcols, with = FALSE]))
  y_set <- z(settled_labels(P, E)); y_prov <- z(E$y_first)
  # rounds after the snapshot end have no settled label yet -> step beyond the sample
  far <- max(P$rounds$step) + 1L
  ps <- fifelse(is.na(E$prov_step), far, E$prov_step)
  ss <- fifelse(is.na(E$settled_step) | !is.finite(y_set), far, E$settled_step)
  y_set[!is.finite(y_set)] <- 0; y_prov[!is.finite(y_prov)] <- 0
  lower <- which(P$taus < 0.5 - 1e-9)
  upper <- vapply(P$taus[lower], function(t) which(abs(P$taus - (1 - t)) < 1e-9), integer(1))
  C <- vapply(seq_along(lower), function(k) adaptive_cqr_feedback(
    Z[, lower[k]], Z[, upper[k]], E$step, y_set, y_prov, prov_step = ps, settled_step = pmax(ss, ps),
    alpha = 2 * P$taus[lower[k]], gamma = gamma, regime = regime, window = window), numeric(nrow(E)))
  Q <- unz(apply_cqr_correction(Z, P$taus, C))
  colnames(Q) <- P$qcols
  cbind(E[, .(reference_date, location, horizon)], as.data.table(Q))
}

# Residual ACI around the ensemble median (reuses adaptive_conformal_feedback), h = 0 only:
# for h = 0 the first report of round s arrives by round s + 1, matching the function's clock.
run_aci_residual <- function(P, gamma = 0.05, regime = "corrected", warmup = 4L) {
  E <- P$ens[horizon == 0L][order(location, step)]
  med <- which(abs(P$taus - 0.5) < 1e-9); lower <- which(P$taus < 0.5 - 1e-9)
  E[, zm := z(get(P$qcols[med]))]
  E[, y_set := z(settled_labels(P, E))]
  hist0 <- E[step <= warmup & is.finite(y_first), z(y_first) - zm]   # first-report residuals of warm-up rounds
  out <- E[, {
    pt <- zm; ys <- y_set; yp <- z(y_first)
    ys[!is.finite(ys)] <- yp[!is.finite(ys)]; ys[!is.finite(ys)] <- pt[!is.finite(ys)]
    yp[!is.finite(yp)] <- ys[!is.finite(yp)]
    Qz <- matrix(NA_real_, .N, length(P$taus))
    for (k in seq_along(lower)) {
      a <- 2 * P$taus[lower[k]]
      res <- adaptive_conformal_feedback(pt, ys, yp, history = hist0, regime = regime,
                                         delay = 1L + 5L, alpha = a, gamma = gamma, taus = 0.5)
      lo <- res$lower; hi <- res$upper
      lo[!is.finite(lo) | is.na(lo)] <- pt[!is.finite(lo) | is.na(lo)] + min(hist0)
      hi[!is.finite(hi) | is.na(hi)] <- pt[!is.finite(hi) | is.na(hi)] + max(hist0)
      Qz[, lower[k]] <- lo; Qz[, length(P$taus) + 1L - lower[k]] <- hi
      if (k == 1L) Qz[, med] <- attr(res, "quantiles")[, 1]
    }
    Qz <- unz(sort_quantile_rows(Qz)); colnames(Qz) <- P$qcols
    c(list(reference_date = reference_date), as.list(as.data.table(Qz)))
  }, by = location]
  out[, horizon := 0L]
  out
}

# Run a per-round method over all rounds and horizons.
run_per_round <- function(P, fun, cfg, rounds = P$rounds$reference_date, horizons = 0:3) {
  res <- list()
  for (r in as.list(rounds)) for (h in horizons) {
    o <- fun(P, as.IDate(r), h, cfg)
    if (!nrow(o$rows)) next
    q <- as.data.table(o$Q); setnames(q, P$qcols)
    res[[length(res) + 1L]] <- cbind(o$rows[, .(reference_date, location, horizon)], q,
                                     fallback = isTRUE(o$fallback))
  }
  rbindlist(res)
}
