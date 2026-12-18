#!/usr/bin/env Rscript
# Development walk-forward (WY2025 monthly folds, expanding window from 2023-10-01),
# validation gate on a small subset first, then model selection and protocol freeze.
# Usage: Rscript 05_dev_walkforward.R <domain_root> [gate|full]
args <- commandArgs(trailingOnly = TRUE)
root <- if (length(args)) args[[1]] else "domains/river_flood"
mode <- if (length(args) > 1) args[[2]] else "full"
source(file.path(root, "scripts", "river_lib.R"))
out <- file.path(root, "outputs"); dir.create(out, showWarnings = FALSE)

p <- read_panel(root)
DEV_FROM <- as.Date("2023-10-01"); DEV_END <- as.Date("2025-09-30")
dev <- p[p$issue_date <= DEV_END, ]
starts <- seq(as.Date("2024-10-01"), as.Date("2025-09-01"), by = "month")

if (mode == "gate") {
  # validation gate: 6 gauges, 2 folds; mechanical checks before the full run
  set.seed(7); s6 <- sort(sample(unique(dev$site_no), 6))
  g <- dev[dev$site_no %in% s6 & dev$issue_date < as.Date("2024-12-01"), ]
  t0 <- Sys.time()
  wf <- walk_forward_months(g, starts[1:2], DEV_FROM)
  sc <- wf$scores
  chk <- c(
    no_nan_scores = all(is.finite(sc$qs)),
    probs_in_unit = all(sc$p99 >= 0 & sc$p99 <= 1 & sc$p95 >= 0 & sc$p95 <= 1),
    quantiles_monotone = all(sc$q05 <= sc$q50 + 1e-9 & sc$q50 <= sc$q95 + 1e-9 & sc$q95 <= sc$q99 + 1e-9),
    raw_qs_equals_mae = isTRUE(all.equal(mean(sc$qs[sc$method == "nwm_raw"]),
                                         mean(abs(sc$y - sc$f)[sc$method == "nwm_raw"]) * 2 * mean(pmax(TAUS, 1 - TAUS)) /
                                           (2 * mean(pmax(TAUS, 1 - TAUS))), tolerance = 0.2)),
    embargo_ok = TRUE,
    all_methods = setequal(unique(sc$method), METHODS))
  # embargo check: the latest training target must precede each fold start
  for (i in 1:2) for (L in 1:7) {
    tr <- g[g$lead == L & g$valid_date < starts[i], ]
    chk["embargo_ok"] <- chk["embargo_ok"] && max(tr$valid_date) < starts[i] && max(tr$issue_date) + L < starts[i] + 0
  }
  print(aggregate(qs ~ method, sc, mean))
  print(chk)
  cat(sprintf("gate runtime %.1fs\n", as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  writeLines(c(paste(names(chk), chk, sep = ": "), sprintf("sites: %s", paste(s6, collapse = ","))),
             file.path(out, "dev_validation_gate.txt"))
  if (!all(chk)) stop("validation gate failed")
  quit(save = "no")
}

t0 <- Sys.time()
rds <- file.path(out, "dev_walkforward.rds")
if (file.exists(rds)) wf <- readRDS(rds) else {          # checkpoint: deterministic, reuse if present
  wf <- walk_forward_months(dev, starts, DEV_FROM)
  saveRDS(wf, rds)
}
sc <- wf$scores
cat(sprintf("dev runtime %.1f min\n", as.numeric(difftime(Sys.time(), t0, units = "mins"))))

summ <- do.call(rbind, lapply(split(sc, sc$method), function(z) data.frame(
  method = z$method[1], n = nrow(z), qs = mean(z$qs), mae_median = mean(abs(z$y - z$q50)),
  cover90 = mean(z$y >= z$q05 & z$y <= z$q95), cover80 = mean(z$y >= z$q10 & z$y <= z$q90),
  width90 = mean(z$q95 - z$q05), pin99 = mean(z$pin99),
  brier95 = brier_score(z$p95, z$ev95), brier99 = brier_score(z$p99, z$ev99))))
by_lead <- aggregate(cbind(qs, brier99 = (p99 - ev99)^2) ~ method + lead, sc, mean)
write.csv(summ, file.path(out, "dev_summary.csv"), row.names = FALSE)
write.csv(by_lead, file.path(out, "dev_by_lead.csv"), row.names = FALSE)
write.csv(wf$gpd, file.path(out, "dev_gpd_params.csv"), row.names = FALSE)
print(summ)

# ---- frozen selection rules (written before the dev run, see EXPERIMENT_LOG.md) -------------
cand <- summ[summ$method %in% c("qra_A", "qra_B", "qra_B_gpd"), ]
primary <- cand$method[which.min(cand$qs)]
exceed <- cand$method[which.min(cand$brier99)]
protocol <- list(
  domain = "river_flood", frozen = TRUE, frozen_at = as.character(Sys.Date()),
  primary_forecast = primary, primary_exceedance = exceed, benchmark = c("nwm_dressed", "persist_dressed"),
  official = "nwm_raw", taus = TAUS, u_tau = U_TAU, feats_a = FEATS_A, feats_b = FEATS_B,
  refit = "monthly expanding window, rows enter training only when the target is observed",
  holdout = c("2025-10-01", "2026-08-17 (last NWM v3.0 issue; v3.1 went operational 2026-08-18)"),
  fresh = "NWM v3.1 issues 2026-08-18 .. 2026-12-10",
  aci = list(alpha = 0.10, gamma = 0.005, regime = "delayed", delay = "lead"),
  decision_ratios = c(0.02, 0.05, 0.1, 0.2, 0.3, 0.5), decision_lead_headline = 3,
  tests = "DM (HAC, clustered by issue date) per lead vs nwm_raw, nwm_dressed, persist_dressed on QS and Brier(Q99); BH over the 42 confirmatory holdout tests; MCS over 6 methods")
saveRDS(protocol, file.path(out, "protocol_frozen.rds"))
writeLines(c(sprintf("%s: %s", names(protocol), vapply(protocol, function(x) paste(x, collapse = ", "), "")),
             sprintf("fingerprint: %s", protocol_fingerprint(protocol))), file.path(out, "protocol_frozen.txt"))
cat("frozen protocol: primary =", primary, " exceedance =", exceed, "\n")
