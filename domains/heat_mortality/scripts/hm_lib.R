# Heat-mortality domain library: data assembly, point-in-time features, models, scoring.
# Sourced by the domain scripts; relies on the systematicenergylab package for shared tools.
suppressPackageStartupMessages(library(systematicenergylab))

HM <- list(
  weeks = 22:37,                              # target ISO weeks (late May - mid September)
  covid_years = 2020:2022,                    # excluded from baselines and model training
  first_season = 2015,                        # temperature (GSOD) starts 2014; lag-2 needs May
  taus = c(0.025, 0.05, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 0.95, 0.975),
  baseline_weeks = c(16:25, 37:44),           # EuroMOMO fitting windows (spring, autumn)
  baseline_years = 5L,
  event_quantile = 0.90,                      # region-specific top decile of summer y/B
  exposure_knots = c(0, 1), exposure_bounds = c(-3.5, 4),
  boost_rounds = 150L, boost_lr = 0.1,
  models = c("baseline", "dlnm", "dlnm_lc", "qr", "boost_conf")
)

hm_paths <- function(dom) list(proc = file.path(dom, "data", "processed"), out = file.path(dom, "outputs"))

# ------------------------------------------------------------------ data
hm_load <- function(dom, use_forecasts = TRUE) {
  p <- hm_paths(dom)$proc
  d <- read.csv(file.path(p, "deaths_weekly.csv"), stringsAsFactors = FALSE)
  d$week_start <- as.Date(d$week_start)
  lag <- read.csv(file.path(p, "release_lag.csv"), stringsAsFactors = FALSE)
  g <- read.csv(file.path(p, "gsod_daily.csv"), stringsAsFactors = FALSE)
  g$date <- as.Date(g$date); g$source <- "gsod"
  fc <- NULL
  if (use_forecasts && file.exists(file.path(p, "forecast_daily.csv"))) {
    fc <- read.csv(file.path(p, "forecast_daily.csv"), stringsAsFactors = FALSE); fc$date <- as.Date(fc$date)
    g <- hm_extend_realised(g, fc)
  }
  list(deaths = d, lag = lag, daily = g, fc = fc)
}

# Fill realised days missing from GSOD (GSOD ends 2025-08-24) with the forecast system's day-0
# temperature mapped to the station by a per-region linear regression on overlapping days.
hm_extend_realised <- function(g, fc) {
  d0 <- unique(fc[fc$lead == 1 & is.finite(fc$tmean_day0), c("geo", "date", "tmean_day0", "tmax_day0")])
  out <- list()
  for (r in unique(g$geo)) {
    gr <- g[g$geo == r, ]; dr <- d0[d0$geo == r, ]
    ov <- merge(gr, dr, by = c("geo", "date"))
    ov <- ov[is.finite(ov$tmean) & is.finite(ov$tmean_day0), ]
    add <- dr[!dr$date %in% gr$date[is.finite(gr$tmean)], ]
    if (nrow(ov) >= 60 && nrow(add)) {
      a <- stats::coef(stats::lm(tmean ~ tmean_day0, ov)); b <- stats::coef(stats::lm(tmax ~ tmax_day0, ov[is.finite(ov$tmax), ]))
      out[[r]] <- data.frame(geo = r, station = NA, date = add$date, tmean = a[1] + a[2] * add$tmean_day0,
                             tmax = b[1] + b[2] * add$tmax_day0, n_obs = NA, source = "day0_mapped")
    }
  }
  g <- rbind(g[is.finite(g$tmean), ], do.call(rbind, out))
  g[order(g$geo, g$date), ]
}

monday <- function(x) x - (as.integer(format(x, "%u")) - 1L)

hm_weekly_realised <- function(daily) {
  daily$week_start <- monday(daily$date)
  a <- stats::aggregate(cbind(tmean, tmax) ~ geo + week_start, daily, function(z) c(mean(z), length(z)))
  w <- data.frame(geo = a$geo, week_start = a$week_start, T = a$tmean[, 1], Tmax = a$tmax[, 1], n = a$tmean[, 2])
  w <- w[w$n >= 5, ]
  w$T_published <- w$week_start + 6   # observed by the end of the week (synoptic reports)
  w
}

# As-issued forecast of week v from the runs issued on the Sunday before v: day j (0..6) at lead j+1.
# `bias` (geo, lead, bias) is subtracted when supplied (estimated from earlier seasons only).
hm_weekly_forecast <- function(fc, bias = NULL) {
  if (is.null(fc)) return(NULL)
  fc$week_start <- monday(fc$date)
  fc <- fc[fc$lead == as.integer(fc$date - fc$week_start) + 1L & is.finite(fc$tmean_fc), ]
  if (!is.null(bias)) {
    fc <- merge(fc, bias, by = c("geo", "lead"), all.x = TRUE); fc$bias[!is.finite(fc$bias)] <- 0
    fc$tmean_fc <- fc$tmean_fc - fc$bias
  }
  a <- stats::aggregate(tmean_fc ~ geo + week_start, fc, function(z) c(mean(z), length(z)))
  w <- data.frame(geo = a$geo, week_start = a$week_start, Tf = a$tmean_fc[, 1], n = a$tmean_fc[, 2])
  w <- w[w$n >= 6, ]
  w$Tf_published <- w$week_start - 1   # Sunday before the week
  w
}

hm_forecast_bias <- function(fc, daily, before_year) {
  if (is.null(fc)) return(NULL)
  x <- merge(fc[as.integer(format(fc$date, "%Y")) < before_year, c("geo", "date", "lead", "tmean_fc")],
             daily[daily$source == "gsod", c("geo", "date", "tmean")], by = c("geo", "date"))
  x <- x[is.finite(x$tmean_fc) & is.finite(x$tmean), ]
  if (!nrow(x)) return(NULL)
  stats::aggregate(cbind(bias = tmean_fc - tmean) ~ geo + lead, x, mean)
}

# ------------------------------------------------------------------ baseline (benchmark 1)
# EuroMOMO-style: per region, quasi-Poisson GLM with linear trend + annual harmonic, fitted on
# weeks 16-25 and 37-44 of the latest <= 5 complete years before `year`, COVID years excluded.
hm_baseline_year <- function(dr, year) {
  yrs <- sort(unique(dr$iso_year[dr$iso_year < year & !dr$iso_year %in% HM$covid_years]))
  yrs <- utils::tail(yrs, HM$baseline_years)
  if (length(yrs) < 2) return(NULL)
  tr <- dr[dr$iso_year %in% yrs & dr$iso_week %in% HM$baseline_weeks, ]
  tt <- function(z) as.numeric(z$week_start - as.Date("2015-01-05")) / 365.25
  f <- if (length(yrs) >= 3) deaths ~ t + s1 + c1 else deaths ~ s1 + c1
  mk <- function(z) data.frame(t = tt(z), s1 = sin(2 * pi * z$iso_week / 52.18), c1 = cos(2 * pi * z$iso_week / 52.18))
  fit <- stats::glm(f, family = stats::quasipoisson(), data = cbind(tr, mk(tr)))
  nw <- dr[dr$iso_year == year, ]
  if (!nrow(nw)) return(NULL)
  data.frame(geo = nw$geo, iso_year = nw$iso_year, iso_week = nw$iso_week, week_start = nw$week_start,
             B = as.numeric(stats::predict(fit, cbind(nw, mk(nw)), type = "response")),
             baseline_years = paste(range(yrs), collapse = "-"))
}

hm_baselines <- function(deaths, years) {
  do.call(rbind, lapply(split(deaths, deaths$geo), function(dr) do.call(rbind, lapply(years, function(y) hm_baseline_year(dr, y)))))
}

# ------------------------------------------------------------------ features
exposure_basis <- function(z) {
  b <- splines::ns(pmin(pmax(z, HM$exposure_bounds[1]), HM$exposure_bounds[2]),
                   knots = HM$exposure_knots, Boundary.knots = HM$exposure_bounds)
  matrix(as.numeric(b), ncol = ncol(b))
}
cross_basis <- function(e0, e1, e2) {
  cb <- cbind(exposure_basis(e0), exposure_basis(e1), exposure_basis(e2))
  colnames(cb) <- paste0("cb_l", rep(0:2, each = 3), "_k", rep(1:3, 3)); cb
}

# Build decision rows for `seasons` (ISO years) and horizon h.
# mode: "train"    all exposures realised (h = 2 lag 0 replaced by climatology for candidates)
#       "perfect"  realised exposures at every lag (perfect-prognosis upper bound)
#       "asissued" week after the decision from the as-issued forecast, later weeks climatology
# stats: list(mz = per-region mean/sd of weekly T, clim = per region-week climatology)
hm_rows <- function(data, base, wreal, wfc, seasons, h, mode, stats, lag_shift_weeks = 0) {
  d <- merge(data$deaths[data$deaths$iso_year %in% seasons & data$deaths$iso_week %in% HM$weeks, ],
             base[, c("geo", "iso_year", "iso_week", "B")], by = c("geo", "iso_year", "iso_week"))
  d <- merge(d, stats$mz, by = "geo")
  d$decision_at <- d$week_start - 7L * (h - 1L)            # Monday 00:00 of the decision week + 1
  Tof <- function(ws) { k <- match(paste(d$geo, ws), paste(wreal$geo, wreal$week_start)); wreal$T[k] }
  Tpub <- function(ws) { k <- match(paste(d$geo, ws), paste(wreal$geo, wreal$week_start)); wreal$T_published[k] }
  clim <- stats$clim$Tclim[match(paste(d$geo, d$iso_week), paste(stats$clim$geo, stats$clim$iso_week))]
  Tf_of <- function(ws) {
    if (is.null(wfc)) return(rep(NA_real_, nrow(d)))
    k <- match(paste(d$geo, ws), paste(wfc$geo, wfc$week_start)); wfc$Tf[k]
  }
  w0 <- d$week_start; w1 <- w0 - 7L; w2 <- w0 - 14L
  if (mode == "perfect") { e0 <- Tof(w0); e1 <- Tof(w1); e2 <- Tof(w2) }
  if (mode == "train") { e0 <- if (h == 1 || isTRUE(stats$perfect)) Tof(w0) else clim; e1 <- Tof(w1); e2 <- Tof(w2) }
  if (mode == "asissued") {
    if (h == 1) { e0 <- Tf_of(w0); e1 <- Tof(w1); e2 <- Tof(w2) }
    else { e0 <- clim; e1 <- Tf_of(w1); e2 <- Tof(w2) }
  }
  # realised-only exposures for the standard DLNM benchmark (h = 2 lag 0 is unknown -> climatology)
  r0 <- if (mode == "perfect" || (mode == "train")) Tof(w0) else e0
  if (mode == "asissued" && h == 2) r0 <- clim
  z <- function(x) (x - d$m) / d$s
  d$e0 <- z(e0); d$e1 <- z(e1); d$e2 <- z(e2); d$r0 <- z(r0)
  # Only as-issued rows are genuine decisions; train/perfect rows use realised future exposure by
  # design (fitting data / oracle bound), so their temperature timestamp is left NA.
  d$temp_published_at <- if (mode == "asissued") pmax(Tpub(if (h == 1) w1 else w2), d$decision_at - 1L) else as.Date(NA)
  # latest published deaths (release lag from the snapshot, optionally shifted)
  lagd <- data$lag$lag_days[match(d$country, data$lag$country)] + 7L * lag_shift_weeks
  dd <- merge(data$deaths[, c("geo", "iso_year", "iso_week", "week_start", "deaths")],
              base[, c("geo", "iso_year", "iso_week", "B")], by = c("geo", "iso_year", "iso_week"))
  dd <- dd[order(dd$geo, dd$week_start), ]
  byg <- split(dd, dd$geo)
  lc <- pub <- rep(NA_real_, nrow(d))
  for (i in seq_len(nrow(d))) {
    x <- byg[[d$geo[i]]]; ok <- which(x$week_start + 6L + lagd[i] <= d$decision_at[i] - 1L)
    if (length(ok) >= 4) { k <- utils::tail(ok, 4); lc[i] <- log(sum(x$deaths[k]) / sum(x$B[k])); pub[i] <- max(x$week_start[k]) + 6L + lagd[i] }
  }
  d$lc <- lc; d$deaths_published_at <- as.Date(pub, origin = "1970-01-01")
  d$invsqrtB <- 1 / sqrt(d$B)
  d$h <- h; d$mode <- mode
  d <- d[is.finite(d$e0) & is.finite(d$e1) & is.finite(d$e2) & is.finite(d$r0) & is.finite(d$lc) & is.finite(d$B), ]
  pit <- data.frame(decision_at = as.POSIXct(d$decision_at), deaths_published_at = as.POSIXct(d$deaths_published_at),
                    temp_published_at = as.POSIXct(d$temp_published_at))
  assert_point_in_time(pit)
  d[order(d$week_start, d$geo), ]
}

hm_stats <- function(wreal, train_seasons) {
  w <- wreal; w$iso_year <- as.integer(format(w$week_start + 3, "%G")); w$iso_week <- as.integer(format(w$week_start + 3, "%V"))
  w <- w[w$iso_year %in% train_seasons & w$iso_week %in% HM$weeks, ]
  mz <- stats::aggregate(T ~ geo, w, function(z) c(mean(z), stats::sd(z)))
  mz <- data.frame(geo = mz$geo, m = mz$T[, 1], s = mz$T[, 2])
  clim <- stats::aggregate(T ~ geo + iso_week, w, mean); names(clim)[3] <- "Tclim"
  list(mz = mz, clim = clim)
}

# ------------------------------------------------------------------ models
nb_theta <- function(y, mu) { k <- sum((y - mu)^2 - mu) / sum(mu^2); 1 / max(k, 1e-4) }
nb_quantiles <- function(mu, theta, taus) {
  q <- vapply(taus, function(t) stats::qnbinom(t, size = theta, mu = mu), numeric(length(mu)))
  matrix(q, ncol = length(taus))
}

# Fit every model on `tr` (training rows) and predict `te`. Returns list(Q = list of quantile
# matrices, P = list of exceedance probability vectors, mu = list of point forecasts).
hm_fit_predict <- function(tr, te, thr_te, models = HM$models, cal_season = NULL) {
  taus <- HM$taus; Q <- P <- MU <- list()
  pnb <- function(mu, theta) 1 - stats::pnbinom(floor(thr_te), size = theta, mu = mu)
  if ("baseline" %in% models) {
    th <- nb_theta(tr$deaths, tr$B)
    MU$baseline <- te$B; Q$baseline <- nb_quantiles(te$B, th, taus); P$baseline <- pnb(te$B, th)
  }
  cbx <- function(z, realised = TRUE) if (realised) cross_basis(z$r0, z$e1, z$e2) else cross_basis(z$e0, z$e1, z$e2)
  if ("dlnm" %in% models) {
    X <- cbx(tr); f <- stats::glm.fit(cbind(1, X), tr$deaths, offset = log(tr$B), family = stats::quasipoisson())
    mu_tr <- exp(cbind(1, X) %*% f$coefficients + log(tr$B)); th <- nb_theta(tr$deaths, mu_tr)
    mu <- as.vector(exp(cbind(1, cbx(te)) %*% f$coefficients + log(te$B)))
    MU$dlnm <- mu; Q$dlnm <- nb_quantiles(mu, th, taus); P$dlnm <- pnb(mu, th)
  }
  if ("dlnm_lc" %in% models) {
    X <- cbind(cbx(tr, FALSE), lc = tr$lc)
    f <- stats::glm.fit(cbind(1, X), tr$deaths, offset = log(tr$B), family = stats::quasipoisson())
    mu_tr <- exp(cbind(1, X) %*% f$coefficients + log(tr$B)); th <- nb_theta(tr$deaths, mu_tr)
    mu <- as.vector(exp(cbind(1, cbx(te, FALSE), te$lc) %*% f$coefficients + log(te$B)))
    MU$dlnm_lc <- mu; Q$dlnm_lc <- nb_quantiles(mu, th, taus); P$dlnm_lc <- pnb(mu, th)
  }
  if ("qr" %in% models) {
    xq <- function(z) cbind(cbx(z, FALSE), lc = z$lc, invsqrtB = z$invsqrtB)
    qq <- qra_predict(xq(tr), log(tr$deaths / tr$B), xq(te), taus)
    Qy <- te$B * exp(qq); MU$qr <- Qy[, which(taus == 0.5)]; Q$qr <- Qy
    P$qr <- vapply(seq_len(nrow(Qy)), function(i) prob_exceed(Qy[i, , drop = FALSE], taus, thr_te[i]), 0)
  }
  if ("boost_conf" %in% models) {
    xb <- function(z) cbind(e0 = z$e0, e1 = z$e1, e2 = z$e2, lc = z$lc, week = z$iso_week, invsqrtB = z$invsqrtB)
    sd_r <- function(z, k) sqrt(z$invsqrtB^2 + k)
    k0 <- 1 / nb_theta(tr$deaths, tr$B)
    cal <- if (is.null(cal_season)) max(tr$iso_year) else cal_season
    fit_b <- function(z) fit_boosted_stumps(xb(z), log(z$deaths / z$B), rounds = HM$boost_rounds, learning_rate = HM$boost_lr,
                                            candidate_quantiles = c(seq(0.1, 0.9, 0.1), 0.95, 0.98))
    inner <- tr[tr$iso_year != cal, ]; calr <- tr[tr$iso_year == cal, ]
    if (nrow(inner) < 200) { inner <- tr; calr <- tr }      # first fold: in-sample residuals (flagged)
    m1 <- fit_b(inner)
    res <- (log(calr$deaths / calr$B) - predict(m1, xb(calr))) / sd_r(calr, k0)
    m <- fit_b(tr); pt <- predict(m, xb(te))
    Qz <- conformal_quantiles(rep(0, nrow(te)), res, taus)
    Qy <- te$B * exp(pt + Qz * sd_r(te, k0)); MU$boost_conf <- te$B * exp(pt); Q$boost_conf <- Qy
    P$boost_conf <- vapply(seq_len(nrow(Qy)), function(i) prob_exceed(Qy[i, , drop = FALSE], taus, thr_te[i]), 0)
  }
  list(Q = Q, P = P, MU = MU)
}

# Region-specific event threshold: top decile of y/B over training summers.
hm_thresholds <- function(tr) {
  a <- stats::aggregate(cbind(r = deaths / B) ~ geo, tr, function(z) stats::quantile(z, HM$event_quantile, names = FALSE))
  a
}

# Score one prediction set -> long data frame (one row per region-week-model).
hm_score <- function(te, fp, thr_te) {
  taus <- HM$taus
  do.call(rbind, lapply(names(fp$Q), function(m) {
    Q <- fp$Q[[m]]
    data.frame(geo = te$geo, country = te$country, iso_year = te$iso_year, iso_week = te$iso_week,
               week_start = te$week_start, h = te$h, mode = te$mode, model = m, deaths = te$deaths, B = te$B,
               mu = fp$MU[[m]], wis = weighted_interval_score(te$deaths, Q, taus),
               cov60 = quantile_coverage(te$deaths, Q, taus, 0.6),
               cov80 = quantile_coverage(te$deaths, Q, taus, 0.8), cov90 = quantile_coverage(te$deaths, Q, taus, 0.9),
               cov95 = quantile_coverage(te$deaths, Q, taus, 0.95),
               pit_below_med = as.numeric(te$deaths < Q[, 7]),
               thr = thr_te, event = as.numeric(te$deaths > thr_te), p_exceed = fp$P[[m]],
               q_lo90 = Q[, 2], q_med = Q[, 7], q_hi90 = Q[, 12], stringsAsFactors = FALSE)
  }))
}

# One fold: train on `train_seasons`, predict `season` for horizon h in `mode`.
hm_fold <- function(data, base, wreal, season, train_seasons, h, mode, models = HM$models, lag_shift_weeks = 0,
                    geos = NULL) {
  st <- hm_stats(wreal, train_seasons); st$perfect <- mode == "perfect"
  bias <- if (mode == "asissued" && !isFALSE(HM$bias_correct)) hm_forecast_bias(data$fc, data$daily, season) else NULL
  wfc <- if (mode == "asissued") hm_weekly_forecast(data$fc, bias) else NULL
  tr <- hm_rows(data, base, wreal, NULL, train_seasons, h, "train", st, lag_shift_weeks)
  te <- hm_rows(data, base, wreal, wfc, season, h, mode, st, lag_shift_weeks)
  if (!is.null(geos)) { tr <- tr[tr$geo %in% geos, ]; te <- te[te$geo %in% geos, ] }
  th <- hm_thresholds(tr)
  te <- te[te$geo %in% th$geo, ]
  thr_te <- te$B * th$r[match(te$geo, th$geo)]
  fp <- hm_fit_predict(tr, te, thr_te, models)
  hm_score(te, fp, thr_te)
}

# ------------------------------------------------------------------ evaluation helpers
# Pearson-scaled WIS (WIS / sqrt(B)) so that large regions do not dominate (primary metric).
hm_summary <- function(s) {
  s$swis <- s$wis / sqrt(s$B); s$brier <- brier_score(s$p_exceed, s$event)
  a <- stats::aggregate(cbind(swis, wis, cov60, cov80, cov90, cov95, brier, event, p_exceed) ~ model + h + mode, s, mean)
  a$n <- stats::aggregate(swis ~ model + h + mode, s, length)$swis
  a[order(a$mode, a$h, a$swis), ]
}

# Week-clustered Diebold-Mariano: loss differentials summed over regions within each week,
# Newey-West variance across weeks (giacomini_white with a constant instrument).
hm_dm <- function(s, model, ref, metric = "swis") {
  s$swis <- s$wis / sqrt(s$B); s$brier <- (s$p_exceed - s$event)^2
  a <- s[s$model == model, ]; b <- s[s$model == ref, ]
  k <- match(paste(a$geo, a$week_start), paste(b$geo, b$week_start))
  d <- a[[metric]] - b[[metric]][k]
  wk <- stats::aggregate(d ~ week_start, data.frame(d = d, week_start = a$week_start), mean)
  wk <- wk[order(wk$week_start), ]
  if (stats::sd(wk$d) < 1e-12) return(data.frame(model = model, reference = ref, metric = metric, mean_diff = mean(d), n_rows = length(d),
                                                 n_weeks = nrow(wk), dm_stat = NA_real_, p_value = NA_real_, p_block = NA_real_))
  gw <- giacomini_white(wk$d, matrix(1, nrow(wk), 1, dimnames = list(NULL, "const")))
  data.frame(model = model, reference = ref, metric = metric, mean_diff = mean(d), n_rows = length(d), n_weeks = nrow(wk),
             dm_stat = sign(mean(wk$d)) * sqrt(gw$statistic), p_value = gw$p_value,
             p_block = systematicenergylab:::moving_block_p_value(wk$d, block_length = 4L, alternative = "two.sided"))
}

# Newsvendor decision cost for cost ratio c/L (L = 1): activate when p > c.
hm_decision <- function(s, ratios = c(0.02, 0.05, 0.1, 0.2, 0.3, 0.5)) {
  out <- list()
  for (cr in ratios) for (m in unique(s$model)) {
    z <- s[s$model == m, ]
    act <- newsvendor_action(z$p_exceed, cr, 1)
    cost <- sum(vapply(split(seq_len(nrow(z)), z$geo), function(i)
      reserve_decision_cost(act[i], z$event[i], 0.5, reserve_mw = 1, gbp_per_mw_day = cr, penalty = 1, switch_cost = 0), 0))
    out[[length(out) + 1]] <- data.frame(model = m, ratio = cr, cost = cost, activations = sum(act), n = nrow(z))
  }
  z <- s[s$model == s$model[1], ]
  for (cr in ratios) {
    out[[length(out) + 1]] <- data.frame(model = "never", ratio = cr, cost = sum(z$event), activations = 0, n = nrow(z))
    out[[length(out) + 1]] <- data.frame(model = "always", ratio = cr, cost = cr * nrow(z), activations = nrow(z), n = nrow(z))
    out[[length(out) + 1]] <- data.frame(model = "oracle", ratio = cr, cost = cr * sum(z$event), activations = sum(z$event), n = nrow(z))
  }
  do.call(rbind, out)
}

# Weekly cost differential (model minus reference) with a block-bootstrap p-value.
hm_decision_test <- function(s, model, ref, ratio) {
  wcost <- function(m) {
    z <- s[s$model == m, ]; a <- newsvendor_action(z$p_exceed, ratio, 1)
    stats::aggregate(c ~ week_start, data.frame(c = ratio * a + z$event * (1 - a), week_start = z$week_start), sum)
  }
  a <- wcost(model); b <- wcost(ref); d <- a$c - b$c[match(a$week_start, b$week_start)]
  data.frame(model = model, reference = ref, ratio = ratio, cost_diff = sum(d), rel_diff = sum(d) / sum(b$c),
             p_block = systematicenergylab:::moving_block_p_value(d, block_length = 4L, alternative = "two.sided"))
}
