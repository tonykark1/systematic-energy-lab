# Scoring helpers shared by the development, holdout, fresh and robustness scripts.
suppressPackageStartupMessages({ library(data.table); library(systematicenergylab) })
FC_DIR <- "domains/flu/outputs/fc"

load_fc <- function(ids) rbindlist(lapply(ids, function(i) readRDS(file.path(FC_DIR, paste0(i, ".rds")))), fill = TRUE)

# Score forecasts against an outcome column (`truth`: "y" settled/latest or "y_first").
score_fc <- function(F, P, truth = "y") {
  key <- P$ens[, .(reference_date, location, horizon, target_end_date, season, step, y, y_first)]
  S <- merge(F, key, by = c("reference_date", "location", "horizon"))
  S[, obs := get(truth)]
  S <- S[is.finite(obs)]
  Q <- as.matrix(S[, P$qcols, with = FALSE])
  w <- wis_quantiles(S$obs, Q, P$taus)
  S[, `:=`(wis = w$wis, dispersion = w$dispersion, under = w$underprediction, over = w$overprediction,
           log_wis = wis_quantiles(log1p(obs), log1p(Q), P$taus)$wis,
           ae_median = abs(obs - Q[, which(abs(P$taus - 0.5) < 1e-9)]),
           cov50 = interval_coverage(obs, Q, P$taus, 0.5), cov90 = interval_coverage(obs, Q, P$taus, 0.9),
           cov95 = interval_coverage(obs, Q, P$taus, 0.95), pit = quantile_pit(obs, Q, P$taus))]
  S
}

summ <- function(S, by = "variant") S[, .(n = .N, wis = mean(wis), log_wis = mean(log_wis), mae = mean(ae_median),
                                         cov50 = mean(cov50), cov90 = mean(cov90), cov95 = mean(cov95),
                                         dispersion = mean(dispersion), under = mean(under), over = mean(over)), by = by]

# Clustered-by-week DM of variant vs reference, per horizon. Loss column `loss`.
dm_table <- function(S, variants, ref = "ENS", loss = "wis", horizons = 0:3) {
  out <- list()
  for (v in variants) for (h in horizons) {
    a <- S[variant == v & horizon == h, .(reference_date, location, la = get(loss))]
    b <- S[variant == ref & horizon == h, .(reference_date, location, lb = get(loss))]
    m <- merge(a, b, by = c("reference_date", "location"))
    if (nrow(m) < 30) next
    t <- clustered_dm_test(m$la - m$lb, as.character(m$reference_date), lag = 4L)
    out[[length(out) + 1L]] <- data.table(variant = v, reference = ref, horizon = h, loss = loss,
      n = nrow(m), weeks = t$n_clusters, mean_loss = mean(m$la), mean_ref = mean(m$lb),
      rel = mean(m$la) / mean(m$lb), mean_diff = t$mean_diff, se = t$se, t = t$statistic,
      p_two_sided = t$p_value, p_better = t$p_less)
  }
  r <- rbindlist(out)
  if (nrow(r)) { r[, p_holm := p.adjust(p_two_sided, "holm")]; r[, p_bh := p.adjust(p_two_sided, "BH")] }
  r
}

# Model confidence set on the weekly (cross-location, cross-horizon) mean loss.
mcs_table <- function(S, variants, loss = "wis", alpha = 0.10) {
  W <- dcast(S[variant %in% variants, .(l = mean(get(loss))), by = .(reference_date, variant)],
             reference_date ~ variant, value.var = "l")
  W <- W[complete.cases(W)]
  L <- as.matrix(W[, -1]); res <- model_confidence_set(L, alpha = alpha, B = 2000L, block = 4L, seed = 1L)
  as.data.table(res)[, weeks := nrow(L)][]
}
