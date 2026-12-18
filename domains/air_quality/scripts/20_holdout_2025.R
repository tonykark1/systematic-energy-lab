#!/usr/bin/env Rscript
# ONE-SHOT 2025 HOLDOUT. The protocol below is frozen before this script is first run; the
# guard file outputs/holdout/.holdout_guard stops a second evaluation (evaluate_holdout_once).
# Models are refitted quarterly on an expanding window (targets <= quarter start - 2 days),
# exactly as in development. Conformal history = 2023-2024 development OOS residuals.
src <- grep("^--file=", commandArgs(FALSE), value = TRUE)
source(file.path(dirname(sub("^--file=", "", src[1])), "aq_common.R"))
root <- aq_root(); out <- file.path(root, "outputs", "holdout")
dir.create(out, recursive = TRUE, showWarnings = FALSE)

protocol <- list(
  frozen = TRUE, frozen_at = "2026-12-18 (after dev walk-forward, before any 2025 scoring)",
  data = "data/processed/airnow_panel.csv.gz", panel_pairs = 65L,
  features = AQ$base_features, weather = FALSE, models = AQ$models, primary = AQ$primary,
  benchmark = AQ$benchmark, threshold = AQ$threshold, taus = AQ$taus, ratios = AQ$ratios,
  ridge = AQ$ridge, boost = c(AQ$boost_rounds, AQ$boost_lr), refit = "quarterly expanding",
  window = c("2025-01-01", "2025-12-31"),
  primary_hypothesis = "logit_full Brier < official_cal Brier, per pollutant, one-sided date-clustered DM, Holm over 2",
  decision_hypothesis = "logit_full newsvendor expense < official AQI>100 rule, per pollutant x ratio, Holm")
writeLines(protocol_fingerprint(protocol), file.path(out, "protocol_fingerprint.txt"))
verify_data_manifest(root, manifest = file.path(root, "data", "data_manifest.yml"))

res <- evaluate_holdout_once(protocol, function() {
  p <- add_static_features(load_panel(root, weather = FALSE))
  p <- p[p$date <= as.Date("2025-12-31"), ]
  pit_audit(p)
  wf <- run_expanding(p, "2025-01-01", "2025-12-31", protocol$features, "holdout")
  dev <- readRDS(file.path(root, "outputs", "dev", "dev_walkforward.rds"))
  hist <- lapply(split(dev$quant, dev$quant$pollutant), function(d) d$y - d$q50)
  full_evaluation(wf, hist, out, "holdout")
}, guard_path = file.path(out, ".holdout_guard"))
print(res$scores, digits = 3); print(res$dm[res$dm$family == "primary", ], digits = 3)
