#!/usr/bin/env Rscript
# DEVELOPMENT ONLY: targets 2022-01-01 .. 2024-12-31. Walk-forward with quarterly expanding refits
# over 2023Q1-2024Q4 (8 folds x 2 pollutants). No 2025/2026 row is read.
#   Rscript 10_dev_walkforward.R --gate   : validation gate on a 3+3 area subset, two folds
#   Rscript 10_dev_walkforward.R          : full development run
args <- commandArgs(TRUE); gate <- "--gate" %in% args
src <- grep("^--file=", commandArgs(FALSE), value = TRUE)
source(file.path(dirname(sub("^--file=", "", src[1])), "aq_common.R"))
root <- aq_root(); out <- file.path(root, "outputs", if (gate) "gate" else "dev")
dir.create(out, recursive = TRUE, showWarnings = FALSE)

p <- load_panel(root, weather = FALSE)   # main spec: no weather (see EXPERIMENT_LOG D7)
p <- add_static_features(p[p$date <= as.Date("2024-12-31"), ])
stopifnot(max(p$date) <= as.Date("2024-12-31"))
pit_audit(p)
use_weather <- "tmax_fc" %in% names(p) && mean(is.finite(p$tmax_fc)) > 0.95
features <- c(AQ$base_features, if (use_weather) AQ$weather_features)
cat("weather features:", use_weather, " coverage:", if ("tmax_fc" %in% names(p)) mean(is.finite(p$tmax_fc)) else 0, "\n")

if (gate) {
  keep <- unlist(lapply(split(p, p$pollutant), function(d) head(unique(d$area_id), 3)))
  p <- p[p$area_id %in% keep, ]
  t0 <- Sys.time()
  wf <- run_expanding(p, "2023-01-01", "2023-06-30", features, "gate")
  st <- add_skill(score_table(wf$pred))
  print(st, digits = 3)
  # gate checks: probabilities valid, leakage guard ran, official_raw reproduces fc1 > 100
  stopifnot(all(wf$pred$p >= 0 & wf$pred$p <= 1), all(is.finite(wf$pred$p)))
  r <- wf$pred[wf$pred$model == "official_raw", ]
  stopifnot(all(r$p == as.numeric(r$fc1 > 100)))
  # determinism: a second run gives identical predictions
  wf2 <- run_expanding(p, "2023-01-01", "2023-03-31", features, "gate-rerun")
  a <- wf$pred[wf$pred$fold == "2023-01-01", ]
  stopifnot(isTRUE(all.equal(a$p, wf2$pred$p)))
  write_out(st, out, "gate_scores.csv")
  cat("GATE PASSED in", round(as.numeric(difftime(Sys.time(), t0, units = "secs"))), "s\n")
  quit(status = 0)
}

ck <- file.path(out, "dev_walkforward.rds")          # checkpoint: reuse if present
if (file.exists(ck) && "--resume" %in% args) wf <- readRDS(ck) else {
  wf <- run_expanding(p, "2023-01-01", "2024-12-31", features, "dev")
  saveRDS(wf, ck)
}
st <- add_skill(score_table(wf$pred))
write_out(st, out, "dev_scores.csv")
dm <- do.call(rbind, lapply(setdiff(AQ$models, c(AQ$benchmark, "official_raw")), function(m)
  rbind(dm_test(wf$pred, m, AQ$benchmark, "brier"), dm_test(wf$pred, m, AQ$benchmark, "log"))))
write_out(adjust_research_tests(dm, "p_one_sided_better"), out, "dev_dm_tests.csv")
# per-fold scores (stability across folds; used to choose nothing - the primary model is pre-specified)
fs <- do.call(rbind, lapply(split(wf$pred, wf$pred$fold), function(d) cbind(fold = d$fold[1], score_table(d))))
write_out(fs, out, "dev_fold_scores.csv")
write_out(decision_table(wf$pred), out, "dev_decisions.csv")
write_out(wf$gpd, out, "dev_gpd_fits.csv")
write_out(wf$coef, out, "dev_logit_coefficients.csv")
# historical residuals for conformal: QR median OOS residuals of the first dev year
q <- wf$quant
hist <- lapply(split(q[q$date < as.Date("2024-01-01"), ], q$pollutant[q$date < as.Date("2024-01-01")]),
               function(d) d$y - d$q50)
write_out(interval_eval(q[q$date >= as.Date("2024-01-01"), ], hist), out, "dev_intervals_2024.csv")
mcs <- do.call(rbind, lapply(c("PM2.5", "OZONE"), function(pol) {
  L <- sapply(setdiff(AQ$models, "official_raw"), function(m) {
    a <- daily_loss(wf$pred[wf$pred$pollutant == pol, ], m, "brier"); a$loss[order(a$date)] })
  cbind(pollutant = pol, model_confidence_set(L, alpha = 0.10, B = 2000L, block = 14L))
}))
write_out(mcs, out, "dev_mcs.csv")
print(st, digits = 3); print(dm, digits = 3); print(mcs)
