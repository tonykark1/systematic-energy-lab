#!/usr/bin/env Rscript
# Scores, tests, calibration, decision value and robustness tables for dev / holdout / fresh.
# Usage: Rscript 07_analysis.R <domain_root>
args <- commandArgs(trailingOnly = TRUE)
root <- if (length(args)) args[[1]] else "domains/river_flood"
source(file.path(root, "scripts", "river_lib.R"))
out <- file.path(root, "outputs")
tab <- file.path(out, "tables"); dir.create(tab, showWarnings = FALSE)
protocol <- readRDS(file.path(out, "protocol_frozen.rds"))
PRIM <- protocol$primary_forecast; PEX <- protocol$primary_exceedance
sites <- read.csv(file.path(root, "data", "processed", "sites_final.csv"), colClasses = c(site_no = "character", huc2 = "character"))
runs <- list(dev = readRDS(file.path(out, "dev_walkforward.rds")),
             holdout = readRDS(file.path(out, "holdout_walkforward.rds")),
             fresh = readRDS(file.path(out, "fresh_walkforward.rds")))
wcsv <- function(x, name) write.csv(x, file.path(tab, paste0(name, ".csv")), row.names = FALSE)
set.seed(2026)

summarise <- function(z) data.frame(
  n = nrow(z), qs = mean(z$qs), qs_tail = mean(z$qs_tail), mae_median = mean(abs(z$y - z$q50)),
  bias_median = mean(z$q50 - z$y),
  cover80 = mean(z$y >= z$q10 & z$y <= z$q90), cover90 = mean(z$y >= z$q05 & z$y <= z$q95),
  width90 = mean(z$q95 - z$q05), cover_q99 = mean(z$y <= z$q99),
  brier95 = brier_score(z$p95, z$ev95), brier99 = brier_score(z$p99, z$ev99),
  base_rate99 = mean(z$ev99), base_rate95 = mean(z$ev95))

all_summ <- list(); all_lead <- list(); all_dm <- list(); all_mcs <- list(); all_dec <- list()
all_rel <- list(); all_site <- list(); all_aci <- list(); all_kge <- list(); all_rob <- list()
dev_rate <- mean(runs$dev$scores$ev99[runs$dev$scores$method == "nwm_raw"])

for (per in names(runs)) {
  sc <- runs[[per]]$scores
  # ---------------- overall and by lead --------------------------------------------------
  s <- do.call(rbind, lapply(split(sc, sc$method), function(z) cbind(period = per, method = z$method[1], summarise(z))))
  ref_d <- s$qs[s$method == "nwm_dressed"]; ref_r <- s$qs[s$method == "nwm_raw"]
  s$qss_vs_dressed <- 1 - s$qs / ref_d; s$qss_vs_raw <- 1 - s$qs / ref_r
  s$bss99_vs_dressed <- 1 - s$brier99 / s$brier99[s$method == "nwm_dressed"]
  s$bss99_vs_raw <- 1 - s$brier99 / s$brier99[s$method == "nwm_raw"]
  all_summ[[per]] <- s
  bl <- do.call(rbind, lapply(split(sc, list(sc$method, sc$lead)), function(z)
    cbind(period = per, method = z$method[1], lead = z$lead[1], summarise(z))))
  all_lead[[per]] <- bl

  # ---------------- DM tests, clustered by issue date -----------------------------------
  key <- paste(sc$site_no, sc$issue_date, sc$lead)
  get <- function(m, col) { z <- sc[sc$method == m, ]; setNames(z[[col]], paste(z$site_no, z$issue_date, z$lead)) }
  for (L in 1:7) for (ref in c("nwm_dressed", "nwm_raw", "persist_dressed")) {
    for (what in c("qs", "brier99", "qs_tail")) {
      cand <- if (what == "brier99") PEX else PRIM
      zc <- sc[sc$method == cand & sc$lead == L, ]
      k <- paste(zc$site_no, zc$issue_date, zc$lead)
      lc <- if (what == "brier99") (zc$p99 - zc$ev99)^2 else zc[[what]]
      zr <- sc[sc$method == ref & sc$lead == L, ]; zr <- zr[match(k, paste(zr$site_no, zr$issue_date, zr$lead)), ]
      lr <- if (what == "brier99") (zr$p99 - zr$ev99)^2 else zr[[what]]
      d <- lc - lr
      all_dm[[length(all_dm) + 1]] <- cbind(period = per, lead = L, metric = what, candidate = cand, reference = ref,
                                            loss_cand = mean(lc), loss_ref = mean(lr), skill = 1 - mean(lc) / mean(lr),
                                            dm_by_date(d, zc$issue_date, L))
    }
  }
  # ---------------- MCS on daily mean QS (all leads pooled) -----------------------------
  dmat <- sapply(METHODS, function(m) { z <- sc[sc$method == m, ]; tapply(z$qs, z$issue_date, mean) })
  mc <- model_confidence_set(dmat, alpha = 0.10, B = 2000L, block = 10L, seed = 11L)
  all_mcs[[per]] <- cbind(period = per, mc)

  # ---------------- reliability for the Q99 event ----------------------------------------
  for (m in c(PEX, "nwm_dressed", "persist_dressed", "qra_B", "qra_B_gpd")) {
    z <- sc[sc$method == m, ]
    all_rel[[length(all_rel) + 1]] <- cbind(period = per, method = m, event = "Q99", reliability_table(z$p99, z$ev99))
    all_rel[[length(all_rel) + 1]] <- cbind(period = per, method = m, event = "Q95", reliability_table(z$p95, z$ev95))
  }
  all_rel <- unique(all_rel)

  # ---------------- decision value (Richardson V, block-bootstrap CI over dates) --------
  ratios <- protocol$decision_ratios
  dec_methods <- unique(c("nwm_raw", "nwm_dressed", "persist_dressed", PEX))
  for (L in 1:7) {
    zz <- lapply(dec_methods, function(m) { z <- sc[sc$method == m & sc$lead == L, ]; z[order(z$issue_date, z$site_no), ] })
    names(zz) <- dec_methods
    ev <- zz[[1]]$ev99; dates <- zz[[1]]$issue_date; ud <- sort(unique(dates)); di <- match(dates, ud)
    for (a in ratios) {
      acts <- lapply(dec_methods, function(m) if (m == "nwm_raw") as.integer(zz[[m]]$p99 > 0.5) else newsvendor_action(zz[[m]]$p99, a, 1))
      names(acts) <- dec_methods
      V <- sapply(acts, function(ac) relative_value(ac, ev, a, dev_rate))
      # per-date expense difference PEX vs nwm_dressed / nwm_raw (paired, moving-block p-value)
      exp_d <- function(m) tapply(acts[[m]] * a + (1 - acts[[m]]) * ev, dates, sum)
      dd_dr <- exp_d(PEX) - exp_d("nwm_dressed"); dd_raw <- exp_d(PEX) - exp_d("nwm_raw")
      # block bootstrap CI for V(PEX) - V(nwm_raw)
      nb <- 300; blk <- 10; nd <- length(ud)
      bootdiff <- replicate(nb, {
        st <- sample.int(nd, ceiling(nd / blk), replace = TRUE)
        idx <- ((as.vector(outer(0:(blk - 1), st, "+")) - 1) %% nd + 1)[seq_len(nd)]
        rows <- unlist(split(seq_along(dates), di)[idx], use.names = FALSE)
        relative_value(acts[[PEX]][rows], ev[rows], a, dev_rate) - relative_value(acts[["nwm_raw"]][rows], ev[rows], a, dev_rate)
      })
      all_dec[[length(all_dec) + 1]] <- data.frame(period = per, lead = L, cost_loss = a, method = dec_methods, V = V,
        expense_per_gauge_day = sapply(acts, function(ac) cost_loss_expense(ac, ev, a) / length(ev)),
        action_rate = sapply(acts, mean), event_rate = mean(ev),
        p_vs_dressed = moving_block_p_value(-dd_dr, block_length = 10, alternative = "two.sided"),
        p_vs_raw = moving_block_p_value(-dd_raw, block_length = 10, alternative = "two.sided"),
        dV_vs_raw_lo = quantile(bootdiff, 0.05, na.rm = TRUE), dV_vs_raw_hi = quantile(bootdiff, 0.95, na.rm = TRUE))
    }
  }

  # ---------------- per-site skill --------------------------------------------------------
  ps <- do.call(rbind, lapply(split(sc, sc$site_no), function(z) {
    q <- tapply(z$qs, z$method, mean)
    data.frame(period = per, site_no = z$site_no[1], huc2 = z$huc2[1], qs_prim = q[[PRIM]], qs_dressed = q[["nwm_dressed"]],
               qs_raw = q[["nwm_raw"]], qss_vs_dressed = 1 - q[[PRIM]] / q[["nwm_dressed"]], qss_vs_raw = 1 - q[[PRIM]] / q[["nwm_raw"]],
               n_ev99 = sum(z$ev99[z$method == "nwm_raw"]))
  }))
  all_site[[per]] <- ps

  # ---------------- KGE / NSE in flow units (hydrology convention, context only) --------
  kg <- do.call(rbind, lapply(split(sc[sc$method %in% c("nwm_raw", PRIM), ], list(sc$site_no[sc$method %in% c("nwm_raw", PRIM)], sc$lead[sc$method %in% c("nwm_raw", PRIM)]), drop = TRUE), function(z) {
    r <- z[z$method == "nwm_raw", ]; c2 <- z[z$method == PRIM, ]
    data.frame(period = per, site_no = z$site_no[1], lead = z$lead[1],
               kge_raw = kge(exp(r$f), exp(r$y)), kge_prim = kge(exp(c2$q50), exp(c2$y)),
               nse_raw = nse(exp(r$f), exp(r$y)), nse_prim = nse(exp(c2$q50), exp(c2$y)))
  }))
  all_kge[[per]] <- kg

  # ---------------- ACI coverage --------------------------------------------------------
  for (g in c(0.002, 0.005, 0.01)) {
    ac <- aci_intervals(sc, runs[[per]]$resid, alpha = 0.10, gamma = g)
    ok <- is.finite(ac$lower) & is.finite(ac$upper)
    b <- sc[sc$method == "qra_B", ]
    all_aci[[length(all_aci) + 1]] <- rbind(
      data.frame(period = per, interval = sprintf("ACI on qra_B median (gamma %.3f)", g), lead = c(1:7, 0),
                 coverage90 = c(tapply(ac$covered, ac$lead, mean), mean(ac$covered)),
                 width90 = c(tapply(ifelse(ok, ac$upper - ac$lower, NA), ac$lead, mean, na.rm = TRUE), mean(ac$upper[ok] - ac$lower[ok])),
                 infinite_share = c(tapply(!ok, ac$lead, mean), mean(!ok))))
  }
  for (m in c("qra_B", "nwm_dressed", PRIM)) {
    b <- sc[sc$method == m, ]
    all_aci[[length(all_aci) + 1]] <- data.frame(period = per, interval = paste(m, "q05-q95"), lead = c(1:7, 0),
      coverage90 = c(tapply(b$y >= b$q05 & b$y <= b$q95, b$lead, mean), mean(b$y >= b$q05 & b$y <= b$q95)),
      width90 = c(tapply(b$q95 - b$q05, b$lead, mean), mean(b$q95 - b$q05)), infinite_share = 0)
  }

  # ---------------- robustness slices (primary vs nwm_dressed QS skill) ----------------
  slice <- function(lbl, keep) {
    z <- sc[keep, ]
    a <- mean(z$qs[z$method == PRIM]); b <- mean(z$qs[z$method == "nwm_dressed"]); r <- mean(z$qs[z$method == "nwm_raw"])
    zp <- z[z$method == PEX, ]; zd <- z[z$method == "nwm_dressed", ]
    data.frame(period = per, slice = lbl, n = sum(z$method == PRIM), qss_vs_dressed = 1 - a / b, qss_vs_raw = 1 - a / r,
               bss99_vs_dressed = 1 - brier_score(zp$p99, zp$ev99) / brier_score(zd$p99, zd$ev99))
  }
  da <- sites$da_km2[match(sc$site_no, sites$site_no)]
  fl <- sites$flash[match(sc$site_no, sites$site_no)]
  season <- ifelse(as.integer(format(sc$issue_date, "%m")) %in% c(12, 1, 2, 3, 4, 5), "Dec-May", "Jun-Nov")
  rob <- list(slice("all", rep(TRUE, nrow(sc))),
              slice("drainage < median", da < median(sites$da_km2)), slice("drainage >= median", da >= median(sites$da_km2)),
              slice("flashiness top tercile", fl >= quantile(sites$flash, 2 / 3)), slice("flashiness bottom 2/3", fl < quantile(sites$flash, 2 / 3)),
              slice("season Dec-May", season == "Dec-May"), slice("season Jun-Nov", season == "Jun-Nov"),
              slice("target approved", is.finite(sc$y_approved) & sc$y_approved >= 1),
              slice("target provisional", is.finite(sc$y_approved) & sc$y_approved < 1),
              slice("NWM forecast high (f > Q95 thr)", sc$f > sc$log_t95))
  for (h in sort(unique(sc$huc2))) rob[[length(rob) + 1]] <- slice(paste("HUC2", h), sc$huc2 == h)
  all_rob[[per]] <- do.call(rbind, rob)
}

summ <- do.call(rbind, all_summ); wcsv(summ, "summary_by_period")
wcsv(do.call(rbind, all_lead), "summary_by_lead")
dm <- do.call(rbind, all_dm)
# BH across the confirmatory family: holdout, primary vs {nwm_raw, nwm_dressed, persist_dressed}, QS and Brier99, 7 leads = 42 tests
fam <- dm$period == "holdout" & dm$metric %in% c("qs", "brier99")
dm$p_bh_confirmatory <- NA; dm$p_bh_confirmatory[fam] <- p.adjust(dm$p_value[fam], "BH")
dm$p_bh_all_in_period <- ave(dm$p_value, dm$period, FUN = function(p) p.adjust(p, "BH"))
wcsv(dm, "dm_tests")
wcsv(do.call(rbind, all_mcs), "mcs")
wcsv(do.call(rbind, all_rel), "reliability")
wcsv(do.call(rbind, all_dec), "decision_value")
wcsv(do.call(rbind, all_site), "site_skill")
wcsv(do.call(rbind, all_kge), "kge_nse")
wcsv(do.call(rbind, all_aci), "interval_coverage")
wcsv(do.call(rbind, all_rob), "robustness_slices")
gp <- rbind(cbind(period = "dev", runs$dev$gpd), cbind(period = "holdout", runs$holdout$gpd), cbind(period = "fresh", runs$fresh$gpd))
wcsv(gp, "gpd_params")

# feature drift: dev vs holdout vs fresh (shared feature_drift_report)
p <- read_panel(root)
ref <- p[p$issue_date <= as.Date("2025-09-30"), ]
drift <- rbind(cbind(period = "holdout", feature_drift_report(ref, p[p$issue_date > as.Date("2025-09-30") & p$issue_date <= as.Date("2026-08-17"), ], FEATS_B)),
               cbind(period = "fresh_v3.1", feature_drift_report(ref, p[p$issue_date >= as.Date("2026-08-18"), ], FEATS_B)))
wcsv(drift, "feature_drift")

# timeseries example data for the report: largest Q99 event gauge in holdout, lead 3
ho <- runs$holdout$scores
evs <- ho[ho$method == "nwm_raw" & ho$lead == 3, ]
top <- names(sort(tapply(evs$ev99, evs$site_no, sum), decreasing = TRUE))[1:3]
ex <- ho[ho$site_no %in% top & ho$lead == 3 & ho$method %in% c("nwm_raw", PRIM, PEX, "nwm_dressed"), ]
wcsv(ex[, c("site_no", "issue_date", "lead", "method", "y", "f", "q05", "q50", "q95", "q99", "p99", "log_t99")], "example_series")
cat("analysis done; primary =", PRIM, "exceedance =", PEX, "\n")
print(summ[, c("period", "method", "qs", "qss_vs_dressed", "qss_vs_raw", "cover90", "brier99", "bss99_vs_dressed", "bss99_vs_raw")])
