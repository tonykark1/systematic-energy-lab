# Shared helpers for the air-quality track. Sourced by the numbered scripts.
suppressPackageStartupMessages(library(systematicenergylab))

AQ <- list(
  threshold = 100,                       # AQI > 100 = "Unhealthy for Sensitive Groups" or worse
  taus = c(0.05, 0.10, 0.25, 0.50, 0.75, 0.90, 0.95),
  ratios = c(0.02, 0.05, 0.10, 0.15, 0.20, 0.30, 0.40, 0.50),   # alert cost / exposure loss
  ridge = 1e-2,
  boost_rounds = 150L, boost_lr = 0.10,
  models = c("climatology", "official_raw", "official_cal", "logit_full", "boosted", "qr_gpd"),
  primary = "logit_full", benchmark = "official_cal",
  base_features = c("fc1", "fc1_h100", "fc1_h50", "obs_lag2", "obs_lag3", "obs_max7", "obs_mean7",
                    "fc1_prev_err", "fc0_t", "fc1_lag1", "action_flag", "doy_sin", "doy_cos",
                    "area_rate", "area_mean"),
  weather_features = c("tmax_fc", "tmax_anom", "tmax_change")
)

aq_root <- function() {
  args <- commandArgs(FALSE); f <- grep("^--file=", args, value = TRUE)
  if (length(f)) normalizePath(file.path(dirname(sub("^--file=", "", f[1])), ".."), mustWork = TRUE)
  else normalizePath("domains/air_quality", mustWork = TRUE)
}

load_panel <- function(root, weather = TRUE) {
  p <- read.csv(gzfile(file.path(root, "data/processed/airnow_panel.csv.gz")), stringsAsFactors = FALSE)
  p$date <- as.Date(p$date); p$decision_date <- as.Date(p$decision_date)
  wpath <- file.path(root, "data/processed/weather_tmax_fc.csv.gz")
  if (weather && file.exists(wpath)) {
    w <- read.csv(gzfile(wpath), stringsAsFactors = FALSE); w$date <- as.Date(w$date)
    w <- w[order(w$area_id, w$date), ]
    w$tmax_lag1 <- ave(w$tmax_fc, w$area_id, FUN = function(z) c(NA, head(z, -1)))
    p <- merge(p, w[, c("area_id", "date", "tmax_fc", "tmax_lag1")], by = c("area_id", "date"), all.x = TRUE)
  }
  p[order(p$pollutant, p$area_id, p$date), ]
}

# Row-wise features that need no fitted parameters (all are known on decision day t = d - 1).
add_static_features <- function(p) {
  p$fc1_h100 <- pmax(p$fc1 - 100, 0)
  p$fc1_h50 <- pmax(p$fc1 - 50, 0)
  p$action_flag <- as.numeric(p$fc1_action %in% c("Yes", "Y"))
  doy <- as.numeric(format(p$date, "%j"))
  p$doy_sin <- sin(2 * pi * doy / 365.25); p$doy_cos <- cos(2 * pi * doy / 365.25)
  p$fc1_prev_err[!is.finite(p$fc1_prev_err)] <- 0
  if ("tmax_fc" %in% names(p)) p$tmax_change <- p$tmax_fc - p$tmax_lag1
  p$event <- as.numeric(p$y > AQ$threshold)
  p$month <- as.integer(format(p$date, "%m"))
  # Evaluation population: a numeric as-issued official forecast and a verifying observation.
  p[is.finite(p$fc1) & is.finite(p$y), ]
}

# Point-in-time audit: every input must be published no later than the end of decision day t.
pit_audit <- function(p) {
  dec <- as.POSIXct(paste(p$decision_date, "23:59:00"), tz = "UTC")
  f <- data.frame(decision_at = dec,
                  fc1_published_at = as.POSIXct(paste(p$decision_date, "23:00:00"), tz = "UTC"),
                  obs_lag2_published_at = as.POSIXct(paste(p$date - 2 + 1, "06:00:00"), tz = "UTC"),
                  obs_max7_published_at = as.POSIXct(paste(p$date - 2 + 1, "06:00:00"), tz = "UTC"),
                  fc0_published_at = as.POSIXct(paste(p$decision_date, "23:00:00"), tz = "UTC"),
                  weather_published_at = as.POSIXct(paste(p$date - 2, "23:59:00"), tz = "UTC"),
                  target_published_at = as.POSIXct(paste(p$date + 1, "06:00:00"), tz = "UTC"))
  assert_point_in_time(f[, setdiff(names(f), "target_published_at")])
  stopifnot(all(f$target_published_at > f$decision_at))   # target is never available at decision
  invisible(TRUE)
}

# Fold-local encodings fitted on training rows only.
fit_encodings <- function(train) {
  g <- mean(train$event); m <- 60
  a <- aggregate(cbind(event, y, n = 1) ~ area_id, data = train, FUN = sum)
  enc <- data.frame(area_id = a$area_id, area_rate = (a$event + m * g) / (a$n + m), area_mean = a$y / a$n)
  clim <- aggregate(cbind(event, n = 1) ~ area_id + month, data = train, FUN = sum)
  am <- merge(clim, enc[, c("area_id", "area_rate")], by = "area_id")
  am$clim_p <- (am$event + 20 * am$area_rate) / (am$n + 20)
  tm <- if ("tmax_fc" %in% names(train)) aggregate(tmax_fc ~ area_id + month, data = train, FUN = mean) else NULL
  list(global = g, area = enc, clim = am[, c("area_id", "month", "clim_p")], tmax = tm)
}

apply_encodings <- function(d, enc) {
  d <- merge(d, enc$area, by = "area_id", all.x = TRUE, sort = FALSE)
  d$area_rate[!is.finite(d$area_rate)] <- enc$global
  d$area_mean[!is.finite(d$area_mean)] <- mean(enc$area$area_mean)
  d <- merge(d, enc$clim, by = c("area_id", "month"), all.x = TRUE, sort = FALSE)
  d$clim_p[!is.finite(d$clim_p)] <- d$area_rate[!is.finite(d$clim_p)]
  if (!is.null(enc$tmax)) {
    names(enc$tmax)[3] <- "tmax_clim"
    d <- merge(d, enc$tmax, by = c("area_id", "month"), all.x = TRUE, sort = FALSE)
    d$tmax_anom <- d$tmax_fc - d$tmax_clim
  }
  d[order(d$area_id, d$date), ]
}

# Fit every pre-specified model on `train`, predict `test`. Returns a long data frame.
fit_predict_all <- function(train, test, features) {
  enc <- fit_encodings(train)
  train <- apply_encodings(train, enc); test <- apply_encodings(test, enc)
  prep <- fit_preprocessor(train[, features])
  xtr <- apply_preprocessor(prep, train[, features]); xte <- apply_preprocessor(prep, test[, features])
  off_cols <- c("fc1", "fc1_h100")
  prep_o <- fit_preprocessor(train[, off_cols])
  otr <- apply_preprocessor(prep_o, train[, off_cols]); ote <- apply_preprocessor(prep_o, test[, off_cols])
  p <- list()
  p$climatology <- test$clim_p
  p$official_raw <- as.numeric(test$fc1 > AQ$threshold)
  p$official_cal <- predict(fit_logistic_ridge(otr, train$event, AQ$ridge), ote)
  p$logit_full <- predict(fit_logistic_ridge(xtr, train$event, AQ$ridge), xte)
  bst <- fit_boosted_stumps(xtr, train$event, rounds = AQ$boost_rounds, learning_rate = AQ$boost_lr)
  p$boosted <- pmin(pmax(predict(bst, xte), 1e-3), 1 - 1e-3)
  # quantile regression on the AQI level + GPD upper tail fitted on training exceedances of q95
  qfits <- lapply(AQ$taus, function(tau) fit_quantile_linear(xtr, train$y, tau))
  qtr <- sapply(qfits, function(f) predict(f, xtr)); qte <- sapply(qfits, function(f) predict(f, xte))
  qtr <- t(apply(qtr, 1, sort)); qte <- t(apply(qte, 1, sort))
  gpd <- gpd_fit(train$y - qtr[, ncol(qtr)])
  p$qr_gpd <- prob_exceed_gpd(qte, AQ$taus, AQ$threshold + 0.5, gpd)
  out <- do.call(rbind, lapply(names(p), function(m)
    data.frame(area_id = test$area_id, pollutant = test$pollutant, date = test$date,
               model = m, p = p[[m]], event = test$event, y = test$y, fc1 = test$fc1,
               obs_lag2 = test$obs_lag2, stringsAsFactors = FALSE)))
  colnames(qte) <- paste0("q", AQ$taus * 100)
  qdf <- cbind(test[, c("area_id", "pollutant", "date", "y", "fc1")], as.data.frame(qte))
  list(pred = out, quant = qdf, gpd = gpd,
       coef = data.frame(feature = c("(intercept)", prep$columns),
                         beta = fit_logistic_ridge(xtr, train$event, AQ$ridge)$beta))
}

quarter_starts <- function(from, to) seq(as.Date(from), as.Date(to), by = "quarter")

# Expanding-window, quarterly-refit evaluation over [start, end]. Training uses targets with
# date <= fold_start - 2, i.e. outcomes known by the morning of the first decision day.
run_expanding <- function(p, start, end, features, label) {
  qs <- quarter_starts(start, end); res <- list(); qu <- list(); gp <- list(); co <- list()
  for (i in seq_along(qs)) {
    q0 <- qs[i]; q1 <- if (i < length(qs)) qs[i + 1] - 1 else as.Date(end)
    for (pol in unique(p$pollutant)) {
      tr <- p[p$pollutant == pol & p$date <= q0 - 2 & p$date >= as.Date("2022-01-01"), ]
      te <- p[p$pollutant == pol & p$date >= q0 & p$date <= q1, ]
      if (!nrow(te)) next
      stopifnot(max(tr$date) < min(te$decision_date))          # leakage guard
      fp <- fit_predict_all(tr, te, features)
      fp$pred$fold <- format(q0); fp$quant$fold <- format(q0)
      res[[length(res) + 1]] <- fp$pred; qu[[length(qu) + 1]] <- fp$quant
      gp[[length(gp) + 1]] <- data.frame(fold = format(q0), pollutant = pol, sigma = fp$gpd$sigma,
                                         xi = fp$gpd$xi, n_exc = fp$gpd$n)
      co[[length(co) + 1]] <- cbind(fold = format(q0), pollutant = pol, fp$coef)
    }
    cat(label, format(q0), "\n")
  }
  list(pred = do.call(rbind, res), quant = do.call(rbind, qu), gpd = do.call(rbind, gp),
       coef = do.call(rbind, co))
}

# ---------------- scoring ----------------
score_table <- function(pred) {
  do.call(rbind, lapply(split(pred, list(pred$pollutant, pred$model), drop = TRUE), function(d) {
    data.frame(pollutant = d$pollutant[1], model = d$model[1], n = nrow(d), events = sum(d$event),
               brier = mean(brier_score(d$p, d$event)),
               log_score = mean(log_score_binary(d$p, d$event, eps = 1e-3)),
               auc = roc_auc(d$p, d$event), avg_precision = average_precision(d$p, d$event))
  }))
}

add_skill <- function(st) {
  ref <- st[st$model == "climatology", c("pollutant", "brier")]; names(ref)[2] <- "brier_clim"
  st <- merge(st, ref, by = "pollutant"); st$bss_vs_clim <- 1 - st$brier / st$brier_clim
  st$brier_clim <- NULL; st
}

daily_loss <- function(pred, model, loss = c("brier", "log")) {
  loss <- match.arg(loss); d <- pred[pred$model == model, ]
  l <- if (loss == "brier") brier_score(d$p, d$event) else log_score_binary(d$p, d$event, eps = 1e-3)
  a <- aggregate(l, list(pollutant = d$pollutant, date = d$date), mean)
  names(a)[3] <- "loss"; a
}

# Date-clustered DM test: mean loss across areas per date, HAC (Newey-West) on the daily series.
dm_test <- function(pred, model, bench, loss = "brier") {
  a <- daily_loss(pred, model, loss); b <- daily_loss(pred, bench, loss)
  m <- merge(a, b, by = c("pollutant", "date"), suffixes = c("_m", "_b"))
  do.call(rbind, lapply(split(m, m$pollutant), function(z) {
    z <- z[order(z$date), ]; d <- z$loss_m - z$loss_b
    gw <- if (stats::sd(d) > 1e-12) giacomini_white(d, matrix(1, length(d), 1, dimnames = list(NULL, "const")))
          else list(statistic = 0, p_value = 1)
    data.frame(pollutant = z$pollutant[1], model = model, benchmark = bench, loss = loss,
               days = length(d), mean_diff = mean(d), rel_change = mean(d) / mean(z$loss_b),
               dm_stat = sign(mean(d)) * sqrt(gw$statistic),
               p_two_sided = gw$p_value,
               p_one_sided_better = if (mean(d) < 0) gw$p_value / 2 else 1 - gw$p_value / 2,
               block_boot_p_better = moving_block_p_value(d, block_length = 14L, reps = 999L,
                                                          alternative = "less"))
  }))
}

# ---------------- decisions ----------------
decision_table <- function(pred, ratios = AQ$ratios) {
  w <- reshape(pred[, c("area_id", "pollutant", "date", "model", "p", "event")],
               idvar = c("area_id", "pollutant", "date", "event"), timevar = "model", direction = "wide")
  names(w) <- sub("^p\\.", "", names(w))
  rows <- list()
  for (pol in unique(w$pollutant)) for (r in ratios) {
    z <- w[w$pollutant == pol, ]
    acts <- list(never = rep(0, nrow(z)), always = rep(1, nrow(z)), perfect = z$event,
                 official_rule = as.numeric(z$official_raw > 0.5),
                 official_cal_nv = newsvendor_action(z$official_cal, r, 1),
                 climatology_nv = newsvendor_action(z$climatology, r, 1),
                 logit_full_nv = newsvendor_action(z$logit_full, r, 1),
                 boosted_nv = newsvendor_action(z$boosted, r, 1),
                 qr_gpd_nv = newsvendor_action(z$qr_gpd, r, 1))
    for (nm in names(acts)) {
      e <- cost_loss_expense(acts[[nm]], z$event, cost = r)
      rows[[length(rows) + 1]] <- data.frame(pollutant = pol, ratio = r, rule = nm,
        alerts = sum(acts[[nm]]), hits = sum(acts[[nm]] * z$event), events = sum(z$event),
        expense_per_1000 = 1000 * mean(e), rev = relative_economic_value(e, z$event, r))
    }
  }
  do.call(rbind, rows)
}

decision_dm <- function(pred, rule_model, ratios = AQ$ratios, baseline = c("official_rule", "official_cal_nv")) {
  baseline <- match.arg(baseline)
  w <- reshape(pred[, c("area_id", "pollutant", "date", "model", "p", "event")],
               idvar = c("area_id", "pollutant", "date", "event"), timevar = "model", direction = "wide")
  names(w) <- sub("^p\\.", "", names(w))
  rows <- list()
  for (pol in unique(w$pollutant)) for (r in ratios) {
    z <- w[w$pollutant == pol, ]
    am <- newsvendor_action(z[[rule_model]], r, 1)
    ab <- if (baseline == "official_rule") as.numeric(z$official_raw > 0.5) else newsvendor_action(z$official_cal, r, 1)
    dd <- cost_loss_expense(am, z$event, r) - cost_loss_expense(ab, z$event, r)
    a <- aggregate(dd, list(date = z$date), sum); a <- a[order(a$date), ]
    gw <- if (stats::sd(a$x) > 1e-12) giacomini_white(a$x, matrix(1, nrow(a), 1)) else list(p_value = 1)
    rows[[length(rows) + 1]] <- data.frame(pollutant = pol, ratio = r, rule = paste0(rule_model, "_nv"),
      baseline = baseline, total_saving = -sum(dd),
      saving_pct = -sum(dd) / sum(cost_loss_expense(ab, z$event, r)),
      p_one_sided = if (mean(a$x) < 0) gw$p_value / 2 else 1 - gw$p_value / 2)
  }
  do.call(rbind, rows)
}

# ---------------- intervals ----------------
interval_eval <- function(quant, resid_hist) {
  # raw QR 90% interval, split-conformal (median + historical OOS residual quantiles) and
  # per-area adaptive conformal with a 2-day outcome delay.
  out <- list()
  for (pol in unique(quant$pollutant)) {
    z <- quant[quant$pollutant == pol, ]; z <- z[order(z$area_id, z$date), ]
    h <- resid_hist[[pol]]
    lo_s <- z$q50 + quantile(h, 0.05); hi_s <- z$q50 + quantile(h, 0.95)
    aci <- do.call(rbind, lapply(split(z, z$area_id), function(a)
      adaptive_conformal_feedback(a$q50, settled = a$y, history = h, regime = "delayed",
                                  delay = 2L, alpha = 0.10, gamma = 0.01)))
    ex <- z$y > AQ$threshold
    for (m in c("qr_raw", "split_conformal", "aci_delay2")) {
      lo <- switch(m, qr_raw = z$q5, split_conformal = lo_s, aci_delay2 = aci$lower)
      hi <- switch(m, qr_raw = z$q95, split_conformal = hi_s, aci_delay2 = aci$upper)
      fin <- is.finite(lo) & is.finite(hi)
      cov <- z$y >= lo & z$y <= hi
      out[[length(out) + 1]] <- data.frame(pollutant = pol, method = m, n = nrow(z),
        coverage_90 = mean(cov), coverage_on_exceedance_days = mean(cov[ex]),
        upper_miss_on_exceedance_days = mean(z$y[ex] > hi[ex]),
        mean_width = mean((hi - lo)[fin]),
        interval_score = mean(interval_score(z$y[fin], lo[fin], hi[fin], 0.10)),
        pinball_q50 = mean(pinball_loss(z$y, z$q50, 0.5)))
    }
  }
  do.call(rbind, out)
}

write_out <- function(x, dir, name) write.csv(x, file.path(dir, name), row.names = FALSE)

# ---------------- full evaluation bundle (holdout / fresh) ----------------
holm <- function(p) stats::p.adjust(p, "holm")

full_evaluation <- function(wf, hist, out, prefix) {
  pred <- wf$pred
  st <- add_skill(score_table(pred)); write_out(st, out, paste0(prefix, "_scores.csv"))
  # Primary hypotheses (pre-registered): logit_full beats official_cal on Brier, per pollutant.
  dm <- do.call(rbind, lapply(setdiff(AQ$models, c(AQ$benchmark, "official_raw")), function(m)
    rbind(dm_test(pred, m, AQ$benchmark, "brier"), dm_test(pred, m, AQ$benchmark, "log"))))
  dm$family <- ifelse(dm$model == AQ$primary & dm$loss == "brier", "primary", "secondary")
  dm$holm_p <- NA_real_
  for (f in unique(dm$family)) dm$holm_p[dm$family == f] <- holm(dm$p_one_sided_better[dm$family == f])
  dm <- adjust_research_tests(dm, "p_one_sided_better")
  write_out(dm, out, paste0(prefix, "_dm_tests.csv"))
  # official raw vs calibrated official (is calibration alone worth anything?)
  write_out(rbind(dm_test(pred, "official_cal", "official_raw", "brier"),
                  dm_test(pred, "official_cal", "climatology", "brier")), out, paste0(prefix, "_official_checks.csv"))
  dec <- decision_table(pred); write_out(dec, out, paste0(prefix, "_decisions.csv"))
  ddm <- rbind(decision_dm(pred, "logit_full", baseline = "official_rule"),
               decision_dm(pred, "logit_full", baseline = "official_cal_nv"),
               decision_dm(pred, "official_cal", baseline = "official_rule"))
  ddm$holm_p <- holm(ddm$p_one_sided)
  write_out(ddm, out, paste0(prefix, "_decision_tests.csv"))
  write_out(interval_eval(wf$quant, hist), out, paste0(prefix, "_intervals.csv"))
  rel <- do.call(rbind, lapply(split(pred, list(pred$pollutant, pred$model), drop = TRUE), function(d)
    cbind(pollutant = d$pollutant[1], model = d$model[1], reliability_table(d$p, d$event))))
  write_out(rel, out, paste0(prefix, "_reliability.csv"))
  # by area: Brier skill of primary vs calibrated official
  ba <- do.call(rbind, lapply(split(pred, list(pred$area_id, pred$pollutant), drop = TRUE), function(d) {
    b <- function(m) { z <- d[d$model == m, ]; mean(brier_score(z$p, z$event)) }
    data.frame(area_id = d$area_id[1], pollutant = d$pollutant[1], n = sum(d$model == "official_cal"),
               events = sum(d$event[d$model == "official_cal"]),
               brier_primary = b(AQ$primary), brier_official_cal = b("official_cal"),
               brier_official_raw = b("official_raw"))
  }))
  ba$skill_vs_official_cal <- 1 - ba$brier_primary / ba$brier_official_cal
  write_out(ba, out, paste0(prefix, "_by_area.csv"))
  # episode onset vs persistence (onset: obs at d-2 <= 100, event on d)
  on <- do.call(rbind, lapply(split(pred, pred$pollutant), function(d) {
    d$regime <- ifelse(is.finite(d$obs_lag2) & d$obs_lag2 > 100, "persistent (d-2 > 100)", "onset/clean (d-2 <= 100)")
    do.call(rbind, lapply(split(d, list(d$regime, d$model), drop = TRUE), function(z)
      data.frame(pollutant = z$pollutant[1], regime = z$regime[1], model = z$model[1], n = nrow(z),
                 events = sum(z$event), brier = mean(brier_score(z$p, z$event)),
                 pod_at_0.5 = if (sum(z$event)) mean(z$p[z$event == 1] > 0.5) else NA,
                 mean_p_on_events = if (sum(z$event)) mean(z$p[z$event == 1]) else NA)))
  }))
  write_out(on, out, paste0(prefix, "_regimes.csv"))
  write_out(wf$gpd, out, paste0(prefix, "_gpd_fits.csv"))
  write.csv(pred, gzfile(file.path(out, paste0(prefix, "_predictions.csv.gz"))), row.names = FALSE)
  write.csv(wf$quant, gzfile(file.path(out, paste0(prefix, "_quantiles.csv.gz"))), row.names = FALSE)
  list(scores = st, dm = dm, decisions = dec, decision_tests = ddm)
}
