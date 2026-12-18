#!/usr/bin/env Rscript
# One-shot holdout (WY2026 up to the last NWM v3.0 issue) under the frozen protocol, guarded by
# evaluate_holdout_once(); then the fresh-data / out-of-version check on NWM v3.1 issues.
# Usage: Rscript 06_holdout_fresh.R <domain_root>
args <- commandArgs(trailingOnly = TRUE)
root <- if (length(args)) args[[1]] else "domains/river_flood"
source(file.path(root, "scripts", "river_lib.R"))
out <- file.path(root, "outputs")
protocol <- readRDS(file.path(out, "protocol_frozen.rds"))
stopifnot(isTRUE(protocol$frozen))
p <- read_panel(root)
TRAIN_FROM <- as.Date("2023-10-01")
HO_END <- as.Date("2026-08-17")

ho_starts <- seq(as.Date("2025-10-01"), as.Date("2026-08-01"), by = "month")
ho <- evaluate_holdout_once(protocol, function() {
  wf <- walk_forward_months(p[p$issue_date <= HO_END, ], ho_starts, TRAIN_FROM)
  wf$scores <- wf$scores[wf$scores$issue_date >= ho_starts[1], ]
  wf
}, guard_path = file.path(out, "holdout_guard.txt"))
saveRDS(ho, file.path(out, "holdout_walkforward.rds"))
cat("holdout rows:", nrow(ho$scores), "\n")

fr_starts <- c(as.Date("2026-08-18"), seq(as.Date("2026-09-01"), as.Date("2026-12-01"), by = "month"))
fr <- walk_forward_months(p, fr_starts, TRAIN_FROM)
fr$scores <- fr$scores[fr$scores$issue_date >= fr_starts[1], ]
saveRDS(fr, file.path(out, "fresh_walkforward.rds"))
cat("fresh rows:", nrow(fr$scores), " versions:", paste(unique(fr$scores$nwm_version), collapse = ","), "\n")
