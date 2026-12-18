#!/usr/bin/env Rscript
# FRESH-DATA CHECK on 2026 (targets 2026-01-01 .. 2026-12-16), run once after the 2025 holdout,
# with the identical frozen protocol (quarterly expanding refits, including 2025 in training).
src <- grep("^--file=", commandArgs(FALSE), value = TRUE)
source(file.path(dirname(sub("^--file=", "", src[1])), "aq_common.R"))
root <- aq_root(); out <- file.path(root, "outputs", "fresh2026")
dir.create(out, recursive = TRUE, showWarnings = FALSE)
stopifnot(file.exists(file.path(root, "outputs", "holdout", ".holdout_guard")))
p <- add_static_features(load_panel(root, weather = FALSE))
p <- p[p$date <= as.Date("2026-12-16"), ]
pit_audit(p)
wf <- run_expanding(p, "2026-01-01", "2026-12-16", AQ$base_features, "fresh")
dev <- readRDS(file.path(root, "outputs", "dev", "dev_walkforward.rds"))
hist <- lapply(split(dev$quant, dev$quant$pollutant), function(d) d$y - d$q50)
res <- full_evaluation(wf, hist, out, "fresh2026")
print(res$scores, digits = 3); print(res$dm[res$dm$family == "primary", ], digits = 3)
