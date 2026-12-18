#!/usr/bin/env Rscript
# Generate causal (walk-forward) forecasts for every registered variant over all rounds.
# Forecast generation never reads outcomes beyond the vintage usable at each round, so the
# holdout and fresh rounds are produced by the same code; they are *scored* only later
# (04 for development selection, 05 for the one-shot holdout, 06 for the fresh season).
# Checkpointed: each variant is saved to outputs/fc/<id>.rds and skipped if present.
source("domains/flu/scripts/flu_methods.R")
`%||%` <- function(x, y) if (is.null(x)) y else x
OUT <- "domains/flu/outputs"; FC <- file.path(OUT, "fc"); dir.create(FC, showWarnings = FALSE)
P <- load_panel()

# Registered variants (frozen before any holdout scoring; see EXPERIMENT_LOG.md).
V <- list(
  ENS            = list(fun = "raw"),
  BASE           = list(fun = "baseline"),
  QLC_all        = list(fun = "qlc", cfg = list(window = Inf)),
  QLC_w8         = list(fun = "qlc", cfg = list(window = 8L)),
  QRAX_obs       = list(fun = "qlc", cfg = list(window = Inf, exog = c("g_obs"))),
  QRAX_obs_ili   = list(fun = "qlc", cfg = list(window = Inf, exog = c("g_obs", "g_ili"))),
  CQR_all        = list(fun = "cqr", cfg = list(window = Inf, shift = FALSE)),
  CQR_all_shift  = list(fun = "cqr", cfg = list(window = Inf, shift = TRUE)),
  CQR_w8         = list(fun = "cqr", cfg = list(window = 8L, shift = FALSE)),
  CQR_w8_shift   = list(fun = "cqr", cfg = list(window = 8L, shift = TRUE)),
  ACQR_g01_corrected   = list(fun = "acqr", gamma = 0.01, regime = "corrected"),
  ACQR_g05_corrected   = list(fun = "acqr", gamma = 0.05, regime = "corrected"),
  ACQR_g01_provisional = list(fun = "acqr", gamma = 0.01, regime = "provisional"),
  ACQR_g05_provisional = list(fun = "acqr", gamma = 0.05, regime = "provisional"),
  ACQR_g01_delayed     = list(fun = "acqr", gamma = 0.01, regime = "delayed"),
  ACQR_g05_delayed     = list(fun = "acqr", gamma = 0.05, regime = "delayed"),
  ACQR_g01_oracle      = list(fun = "acqr", gamma = 0.01, regime = "oracle"),
  ACQR_g05_oracle      = list(fun = "acqr", gamma = 0.05, regime = "oracle"),
  ACIRES_h0_corrected  = list(fun = "acires", regime = "corrected"),
  # robustness only (leaky labels: final revised series instead of the vintage at the round)
  QLC_all_FINALLABELS  = list(fun = "qlc", cfg = list(window = Inf, labels = "final")),
  CQR_all_FINALLABELS  = list(fun = "cqr", cfg = list(window = Inf, shift = FALSE, labels = "final"))
)

run_variant <- function(v, rounds = P$rounds$reference_date) {
  switch(v$fun,
    raw = run_per_round(P, method_raw, list(), rounds),
    baseline = run_per_round(P, method_baseline, list(), rounds),
    qlc = run_per_round(P, method_qlc, v$cfg, rounds),
    cqr = run_per_round(P, method_cqr, v$cfg, rounds),
    acqr = rbindlist(lapply(0:3, function(h) run_acqr(P, h, v$gamma, v$regime)))[reference_date %in% rounds],
    acires = run_aci_residual(P, regime = v$regime)[reference_date %in% rounds])
}

# ---- validation gate on a small subset before scaling --------------------------------
gate_rounds <- P$rounds$reference_date[8:11]
for (id in c("ENS", "QLC_all", "CQR_all_shift", "QRAX_obs_ili")) {
  g <- run_variant(V[[id]], gate_rounds)
  Q <- as.matrix(g[, P$qcols, with = FALSE])
  stopifnot(nrow(g) == 4L * 4L * 53L, all(is.finite(Q)), all(Q >= 0),
            all(apply(Q, 1L, function(q) all(diff(q) >= -1e-9))))
  e <- merge(g, P$ens[, .(reference_date, location, horizon, y)], by = c("reference_date", "location", "horizon"))
  e <- e[is.finite(y)]
  cat(sprintf("gate %-14s rows=%d meanWIS=%.2f cov90=%.2f\n", id, nrow(g),
              mean(wis_quantiles(e$y, as.matrix(e[, P$qcols, with = FALSE]), P$taus)$wis),
              mean(interval_coverage(e$y, as.matrix(e[, P$qcols, with = FALSE]), P$taus, 0.9))))
}
cat("validation gate passed\n")

for (id in names(V)) {
  f <- file.path(FC, paste0(id, ".rds"))
  if (file.exists(f)) { cat("skip (checkpoint)", id, "\n"); next }
  t0 <- Sys.time(); out <- run_variant(V[[id]]); out[, variant := id]
  saveRDS(out, f)
  cat(sprintf("%-22s rows=%6d  %.1fs\n", id, nrow(out), as.numeric(Sys.time() - t0, units = "secs")))
}
saveRDS(V, file.path(OUT, "variants.rds"))
