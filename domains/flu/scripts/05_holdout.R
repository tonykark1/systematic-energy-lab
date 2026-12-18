#!/usr/bin/env Rscript
# One-shot holdout evaluation on the 2025-26 season under the frozen protocol.
# evaluate_holdout_once() refuses to run twice (guard file committed with the results).
source("domains/flu/scripts/flu_methods.R"); source("domains/flu/scripts/flu_eval.R")
OUT <- "domains/flu/outputs"; P <- load_panel()
protocol <- readRDS(file.path(OUT, "protocol.rds"))
guard <- file.path(OUT, "holdout_guard.txt")

res <- evaluate_holdout_once(protocol, function() {
  ids <- unique(c("ENS", "BASE", unlist(protocol$candidates), "ACIRES_h0_corrected"))
  hold <- P$rounds[season == protocol$holdout_season, reference_date]
  S <- score_fc(load_fc(ids)[reference_date %in% hold], P, "y")
  cands <- unlist(protocol$candidates)
  list(S = S,
       summary = summ(S)[, rel_wis_vs_ens := wis / wis[variant == "ENS"]][, rel_wis_vs_base := wis / wis[variant == "BASE"]][order(wis)],
       by_h = summ(S, c("variant", "horizon"))[order(horizon, wis)],
       dm_ens = dm_table(S, cands, "ENS"),
       dm_base = dm_table(S, c("ENS", cands), "BASE"),
       dm_ens_log = dm_table(S, cands, "ENS", loss = "log_wis"),
       aci_h0 = dm_table(S, "ACIRES_h0_corrected", "ENS", horizons = 0L),
       mcs = mcs_table(S[variant %in% c("ENS", "BASE", cands)], c("ENS", "BASE", cands)))
}, guard_path = guard)

saveRDS(res, file.path(OUT, "holdout_results.rds"))
fwrite(res$summary, file.path(OUT, "holdout_summary.csv"))
fwrite(res$by_h, file.path(OUT, "holdout_by_horizon.csv"))
fwrite(rbind(res$dm_ens, res$dm_base, res$dm_ens_log, res$aci_h0), file.path(OUT, "holdout_dm_tests.csv"))
fwrite(res$mcs, file.path(OUT, "holdout_mcs.csv"))
print(res$summary, digits = 4); print(res$dm_ens[, .(variant, horizon, rel, p_two_sided, p_holm)], digits = 3)
print(res$dm_base[, .(variant, horizon, rel, p_two_sided, p_holm)], digits = 3); print(res$mcs)

# success rule from the frozen protocol
ok <- res$dm_ens[, .(wins = sum(rel < 1 & p_holm < 0.05)), by = variant]
cov <- res$summary[, .(variant, cov90)]; ens_cov <- cov[variant == "ENS", cov90]
ok <- merge(ok, cov, by = "variant")[, success := wins >= 2 & cov90 >= ens_cov - 0.02]
fwrite(ok, file.path(OUT, "holdout_success_rule.csv")); print(ok)
