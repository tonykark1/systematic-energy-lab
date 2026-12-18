#!/usr/bin/env Rscript
# Development (walk-forward) evaluation on 2023-24 and 2024-25, selection within each method
# family, and protocol freeze. Holdout (2025-26) and fresh (2026-27) rounds are NOT scored here.
source("domains/flu/scripts/flu_methods.R"); source("domains/flu/scripts/flu_eval.R")
OUT <- "domains/flu/outputs"; P <- load_panel()
V <- readRDS(file.path(OUT, "variants.rds"))
WARMUP <- 5L   # first five 2023-24 rounds excluded: methods have < 200 labelled rows there
dev_rounds <- P$rounds[season %in% c("2023-24", "2024-25") & step > WARMUP, reference_date]

F <- load_fc(names(V))[reference_date %in% dev_rounds]
S <- score_fc(F, P, "y")
stopifnot(!any(S$season %in% c("2025-26", "2026-27")))

dev_all <- summ(S[variant != "ACIRES_h0_corrected"])[order(wis)]
dev_all[, `:=`(rel_wis_vs_ens = wis / wis[variant == "ENS"], rel_wis_vs_base = wis / wis[variant == "BASE"],
               rel_logwis_vs_ens = log_wis / log_wis[variant == "ENS"])]
fwrite(dev_all[order(wis)], file.path(OUT, "dev_summary.csv"))
fwrite(summ(S, c("variant", "season", "horizon"))[order(variant, season, horizon)], file.path(OUT, "dev_by_season_horizon.csv"))
# h0-only comparison for the residual ACI (it only exists for horizon 0)
fwrite(summ(S[horizon == 0L])[order(wis)], file.path(OUT, "dev_summary_h0.csv"))
print(dev_all[order(wis)], digits = 4)

families <- list(QLC = c("QLC_all", "QLC_w8"), QRAX = c("QRAX_obs", "QRAX_obs_ili"),
                 CQR = c("CQR_all", "CQR_all_shift", "CQR_w8", "CQR_w8_shift"),
                 ACQR = c("ACQR_g01_corrected", "ACQR_g05_corrected"))
sel <- vapply(families, function(f) dev_all[variant %in% f][which.min(wis), variant], "")
primary <- names(sel)[which.min(dev_all[match(sel, variant), wis])]
cat("family winners:", paste(names(sel), sel, sep = "=", collapse = ", "), "\nprimary:", primary, "\n")

# development-period DM tests of the winners vs ENS (selection-biased: winners chosen here)
dev_dm <- dm_table(S, sel, "ENS")
fwrite(dev_dm, file.path(OUT, "dev_dm_vs_ens.csv"))
print(dev_dm[, .(variant, horizon, rel, p_two_sided, p_holm)], digits = 3)

protocol <- list(
  frozen = TRUE, frozen_at = "2026-12-18 (before any 2025-26 scoring)",
  snapshot_manifest_sha256 = sha256_file("domains/flu/data/data_manifest.yml"),
  holdout_season = "2025-26", fresh_season = "2026-27",
  candidates = as.list(sel), primary_family = primary, primary_variant = unname(sel[primary]),
  benchmarks = c("ENS", "BASE"), extra_reference = "ACIRES_h0_corrected (horizon 0 only)",
  primary_metric = "mean WIS on counts over all 53 locations, horizons 0-3, settled (latest) NHSN values",
  tests = "clustered-by-week Diebold-Mariano (Newey-West, lag 4) per horizon; Holm and BH over all candidate x horizon tests; MCS (block bootstrap, alpha 0.10) on weekly mean WIS",
  success_rule = "a candidate improves on ENS if relative WIS < 1 and Holm-adjusted p < 0.05 at >= 2 horizons, with 90% coverage not below ENS minus 0.02",
  decision = "per-state reserve sized at the (1 - c/p) quantile, c/p in {1/2, 1/4, 1/10, 1/20, 1/50}; horizons 1 and 2; cost relative to ENS; clustered DM on cost",
  settle_lag_weeks = P$settle_k, warmup_rounds = WARMUP)
saveRDS(protocol, file.path(OUT, "protocol.rds"))
writeLines(jsonlite::toJSON(protocol, auto_unbox = TRUE, pretty = TRUE), file.path(OUT, "protocol.json"))
cat("protocol fingerprint:", protocol_fingerprint(protocol), "\n")
