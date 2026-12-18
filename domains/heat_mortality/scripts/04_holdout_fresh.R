#!/usr/bin/env Rscript
# Heat-mortality: one-shot holdout (summer 2024) and fresh-data checks (2025, 2026).
# The protocol (models, features, taus, selected candidate, metrics) is frozen before the holdout
# is touched; evaluate_holdout_once() refuses a second evaluation. On re-runs the saved holdout
# predictions are re-scored (reproduction), never re-fitted.
args <- commandArgs(trailingOnly = FALSE)
here <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", args, value = TRUE)[1])))
dom <- normalizePath(file.path(here, "..")); source(file.path(here, "hm_lib.R"))
out <- file.path(dom, "outputs")
data <- hm_load(dom)
if (is.null(data$fc)) stop("As-issued forecasts are required for the holdout")
base <- hm_baselines(data$deaths, 2012:2026)
wreal <- hm_weekly_realised(data$daily)
train_of <- function(S) setdiff(HM$first_season:(S - 1), HM$covid_years)
selected <- readLines(file.path(out, "dev_selected_model.txt"))

protocol <- list(frozen = TRUE, frozen_at = "2026-12-18", holdout_season = 2024, fresh_seasons = c(2025, 2026),
                 weeks = HM$weeks, taus = HM$taus, models = HM$models, selected = selected,
                 primary_metric = "WIS / sqrt(baseline), h = 1, as-issued", event_quantile = HM$event_quantile,
                 cost_ratios = c(0.02, 0.05, 0.1, 0.2, 0.3, 0.5), excluded_training_years = HM$covid_years)

eval_season <- function(S) do.call(rbind, lapply(1:2, function(h) rbind(
  hm_fold(data, base, wreal, S, train_of(S), h, "asissued"),
  hm_fold(data, base, wreal, S, train_of(S), h, "perfect"))))

hold_file <- file.path(out, "holdout_predictions.csv")
guard <- file.path(out, "holdout_guard.txt")
if (!file.exists(guard)) {
  hold <- evaluate_holdout_once(protocol, function() eval_season(2024), guard)
  write.csv(hold, hold_file, row.names = FALSE)
} else {
  message("Holdout already evaluated (", readLines(guard)[1], "): re-scoring saved predictions")
  hold <- read.csv(hold_file, stringsAsFactors = FALSE); hold$week_start <- as.Date(hold$week_start)
}

fresh <- do.call(rbind, lapply(protocol$fresh_seasons, eval_season))
write.csv(fresh, file.path(out, "fresh_predictions.csv"), row.names = FALSE)

# ---------------------------------------------------------------- adaptive conformal layer
# Pearson residuals of the selected model, outcomes fed back only once published
# (delay = release lag + horizon, in region-week steps). History = dev residuals.
dev <- read.csv(file.path(out, "dev_predictions.csv"), stringsAsFactors = FALSE)
aci_layer <- function(s) {
  do.call(rbind, lapply(split(s, list(s$h, s$mode, s$country), drop = TRUE), function(z) {
    z <- z[z$model == selected, ]; z <- z[order(z$week_start, z$geo), ]
    if (!nrow(z)) return(NULL)
    hist <- with(dev[dev$model == selected & dev$h == z$h[1] & dev$country == z$country[1], ], (deaths - mu) / sqrt(mu))
    lagw <- ceiling(data$lag$lag_days[data$lag$country == z$country[1]] / 7) + z$h[1]
    nreg <- length(unique(z$geo))
    a <- adaptive_conformal_feedback(rep(0, nrow(z)), settled = (z$deaths - z$mu) / sqrt(z$mu), history = hist,
                                     regime = "delayed", delay = lagw * nreg, alpha = 0.10, gamma = 0.005)
    data.frame(geo = z$geo, week_start = z$week_start, h = z$h, mode = z$mode, iso_year = z$iso_year,
               covered_aci = a$covered, covered_static = z$cov90)
  }))
}

# ---------------------------------------------------------------- scoring
score_block <- function(s, tag) {
  summ <- hm_summary(s); summ$sample <- tag
  tests <- do.call(rbind, lapply(1:2, function(h) do.call(rbind, lapply(c("asissued", "perfect"), function(md) {
    z <- s[s$h == h & s$mode == md, ]
    do.call(rbind, lapply(setdiff(HM$models, "baseline"), function(m) rbind(
      cbind(hm_dm(z, m, "baseline"), h = h, mode = md),
      if (m != "dlnm") cbind(hm_dm(z, m, "dlnm"), h = h, mode = md),
      cbind(hm_dm(z, m, "baseline", "brier"), h = h, mode = md))))
  }))))
  tests <- adjust_research_tests(tests); tests$sample <- tag
  mcs <- do.call(rbind, lapply(1:2, function(h) {
    z <- s[s$h == h & s$mode == "asissued", ]; z$swis <- z$wis / sqrt(z$B)
    L <- stats::xtabs(swis ~ week_start + model, stats::aggregate(swis ~ week_start + model, z, mean))
    cbind(model_confidence_set(unclass(L), alpha = 0.10, block = 4L), h = h, sample = tag)
  }))
  dec <- do.call(rbind, lapply(1:2, function(h) cbind(hm_decision(s[s$h == h & s$mode == "asissued", ]), h = h, sample = tag)))
  dtest <- do.call(rbind, lapply(1:2, function(h) do.call(rbind, lapply(protocol$cost_ratios, function(cr) {
    z <- s[s$h == h & s$mode == "asissued", ]
    rbind(cbind(hm_decision_test(z, selected, "baseline", cr), h = h), cbind(hm_decision_test(z, "dlnm", "baseline", cr), h = h),
          cbind(hm_decision_test(z, selected, "dlnm", cr), h = h))
  }))))
  dtest <- adjust_research_tests(dtest, "p_block"); dtest$sample <- tag
  aci <- aci_layer(s)
  aci_s <- stats::aggregate(cbind(covered_aci, covered_static) ~ h + mode, aci, mean); aci_s$sample <- tag
  list(summary = summ, tests = tests, mcs = mcs, decision = dec, decision_tests = dtest, aci = aci_s)
}
blocks <- list(holdout_2024 = score_block(hold, "holdout_2024"),
               fresh_2025 = score_block(fresh[fresh$iso_year == 2025, ], "fresh_2025"),
               fresh_2026 = score_block(fresh[fresh$iso_year == 2026, ], "fresh_2026"))
for (k in c("summary", "tests", "mcs", "decision", "decision_tests", "aci"))
  write.csv(do.call(rbind, lapply(blocks, `[[`, k)), file.path(out, paste0("eval_", k, ".csv")), row.names = FALSE)

# Per-country skill on the holdout (as-issued, h = 1)
hc <- hold[hold$mode == "asissued" & hold$h == 1, ]
pc <- do.call(rbind, lapply(split(hc, hc$country), function(z) cbind(country = z$country[1], hm_summary(z))))
write.csv(pc, file.path(out, "holdout_by_country.csv"), row.names = FALSE)

# Feature drift of the forecast exposure: dev seasons vs 2024-2026
st <- hm_stats(wreal, train_of(2024))
ref <- hm_rows(data, base, wreal, NULL, train_of(2024), 1, "train", st)
cur <- hm_rows(data, base, wreal, hm_weekly_forecast(data$fc, hm_forecast_bias(data$fc, data$daily, 2024)), 2024:2026, 1, "asissued", st)
write.csv(feature_drift_report(ref, cur, c("e0", "e1", "e2", "lc")), file.path(out, "feature_drift.csv"), row.names = FALSE)
print(blocks$holdout_2024$summary)
