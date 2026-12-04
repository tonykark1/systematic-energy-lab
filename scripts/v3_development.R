#!/usr/bin/env Rscript
# Protocol v3, phase 3 and Gate B. DEVELOPMENT DATA ONLY: walk-forward folds 2-8 (2022-2025),
# exactly the 630 days used for v2 Gate B. No 2026 and no final-holdout rows are read.
# Settled outcome = NESO ND daily peak (usable 23 days later); provisional = Elexon INDO peak over
# periods published before the 23:00 UTC decision (usable for the next target day).
args <- commandArgs(FALSE); file_arg <- grep("^--file=", args, value = TRUE)
root <- if (length(file_arg)) normalizePath(file.path(dirname(sub("^--file=", "", file_arg[1])), ".."), mustWork = TRUE) else "."
old <- setwd(root); on.exit(setwd(old), add = TRUE)
suppressPackageStartupMessages(library(systematicenergylab))
out <- "outputs/real"
taus <- c(.05, .10, .15, .20, .25, .30, .35, .40, .45, .50, .55, .60, .65, .70, .75, .80, .85, .90, .95)

wf <- read.csv(file.path(out, "energy_walk_forward_predictions.csv"), stringsAsFactors = FALSE)
wf <- wf[wf$model == "linear", ]; wf <- wf[order(wf$row_id), ]
daily <- read.csv("data/interim/real_energy_daily.csv", stringsAsFactors = FALSE)
energy <- build_real_energy_features(daily)
energy <- energy[is.finite(energy$target_peak_mw) & is.finite(energy$peak_mean28), ]
development <- energy[seq_len(floor(.80 * nrow(energy))), ]
wf$date <- as.Date(development$date[wf$row_id])
hist0 <- wf$actual[wf$fold == 1] - wf$prediction[wf$fold == 1]
test <- wf[wf$fold >= 2, ]
stopifnot(nrow(test) == 630L, all(diff(test$date) == 1), all(test$actual == development$target_peak_mw[test$row_id]))

prov <- read.csv("data/interim/real_v3_provisional_daily.csv"); prov$date <- as.Date(prov$date)
test <- merge(test, prov[, c("date", "provisional_peak_mw", "peak_demand_mw")], by = "date")
test <- test[order(test$date), ]
stopifnot(nrow(test) == 630L, all(test$actual == test$peak_demand_mw))
y <- test$actual; p <- test$linear <- test$prediction; yp <- test$provisional_peak_mw

regimes <- c("oracle", "delayed", "provisional", "corrected", "debiased")
roll90 <- function(hit) stats::filter(hit, rep(1 / 90, 90), sides = 1)[90:length(hit)]
run <- function(g) lapply(stats::setNames(regimes, regimes), function(r)
  adaptive_conformal_feedback(p, y, yp, hist0, r, delay = 23L, alpha = .10, gamma = g, taus = taus))
fits <- lapply(c(`0.01` = .01, `0.005` = .005, `0.05` = .05), run)

score <- function(z, oracle) {
  hit <- z$covered; rl <- roll90(hit); fin <- is.finite(z$lower) & is.finite(z$upper)
  data.frame(coverage_90 = mean(hit), mean_abs_rolling90_gap = mean(abs(rl - .9)), worst_rolling90 = min(rl),
             gap_to_oracle_rolling90 = mean(abs(rl - roll90(oracle$covered))),
             winkler_90_mw = if (all(fin)) interval_score(y, z$lower, z$upper, .10) else NA,
             mean_width_90_mw = if (all(fin)) mean(z$upper - z$lower) else NA, days_infinite_or_empty = sum(!fin))
}
res <- do.call(rbind, lapply(names(fits), function(g) do.call(rbind, lapply(regimes, function(r)
  cbind(gamma = as.numeric(g), regime = r, role = if (g == "0.01") "primary" else "sensitivity",
        score(fits[[g]][[r]], fits[[g]]$oracle))))))
v2 <- adaptive_conformal(p, y, hist0, alpha = .10, gamma = .01)   # v2 implementation (clamped, oracle feedback)
v2_cov <- mean(y >= v2$lower & y <= v2$upper)

# ---- Decisions: newsvendor on each regime's residual-pool quantiles, v2 60-scenario grid ----
grid <- expand.grid(threshold_pct = c(.80, .85, .90, .95), penalty_gbp = c(10000, 25000, 50000, 100000, 200000),
                    reserve_gbp_per_mw_day = c(25, 50, 100))
dec <- do.call(rbind, lapply(seq_len(nrow(grid)), function(i) {
  g <- grid[i, ]; thr <- stats::quantile(development$target_peak_mw, g$threshold_pct, names = FALSE)
  rc <- 500 * g$reserve_gbp_per_mw_day
  cost <- function(a) reserve_decision_cost(a, y, thr, gbp_per_mw_day = g$reserve_gbp_per_mw_day, penalty = g$penalty_gbp)
  cbind(g, point_linear = cost(as.integer(p > thr)), as.data.frame(lapply(stats::setNames(regimes, regimes), function(r)
    cost(newsvendor_action(prob_exceed(attr(fits[["0.01"]][[r]], "quantiles"), taus, thr), rc, g$penalty_gbp)))))
}))
dec_summary <- do.call(rbind, lapply(regimes[-2], function(r) data.frame(regime = r,
  cheaper_than_delayed = sum(dec[[r]] < dec$delayed), dearer_than_delayed = sum(dec[[r]] > dec$delayed),
  total_vs_delayed_gbp = sum(dec[[r]] - dec$delayed))))

# ---- Hypotheses and Gate B (protocol_v3.yml) ----------------------------------------------
P <- res[res$role == "primary", ]; get <- function(r, m) P[[m]][P$regime == r]
rev <- yp - y   # provisional minus settled
gate <- data.frame(
  item = c("H1 corrected primary < delayed", "H2 |cov(corrected) - cov(oracle)| <= 0.015",
           "H3 provisional coverage biased in direction of mean revision", "H4 debiased better than corrected (mean revision |t| > 2)",
           "Gate B corrected", "Gate B debiased"),
  value = c(sprintf("%.4f vs %.4f", get("corrected", "mean_abs_rolling90_gap"), get("delayed", "mean_abs_rolling90_gap")),
            sprintf("%.4f vs %.4f", get("corrected", "coverage_90"), get("oracle", "coverage_90")),
            sprintf("cov %.4f vs oracle %.4f; mean(prov - settled) %.1f MW", get("provisional", "coverage_90"), get("oracle", "coverage_90"), mean(rev)),
            sprintf("%.4f vs %.4f", get("debiased", "mean_abs_rolling90_gap"), get("corrected", "mean_abs_rolling90_gap")),
            sprintf("primary %.4f vs delayed %.4f; coverage %.4f", get("corrected", "mean_abs_rolling90_gap"), get("delayed", "mean_abs_rolling90_gap"), get("corrected", "coverage_90")),
            sprintf("primary %.4f vs delayed %.4f; coverage %.4f", get("debiased", "mean_abs_rolling90_gap"), get("delayed", "mean_abs_rolling90_gap"), get("debiased", "coverage_90"))),
  result = c(get("corrected", "mean_abs_rolling90_gap") < get("delayed", "mean_abs_rolling90_gap"),
             abs(get("corrected", "coverage_90") - get("oracle", "coverage_90")) <= .015,
             NA,  # judged in the write-up: provisional values are lower, so intervals look better centred or not
             get("debiased", "mean_abs_rolling90_gap") < get("corrected", "mean_abs_rolling90_gap"),
             get("corrected", "mean_abs_rolling90_gap") < get("delayed", "mean_abs_rolling90_gap") && abs(get("corrected", "coverage_90") - .9) <= .02,
             get("debiased", "mean_abs_rolling90_gap") < get("delayed", "mean_abs_rolling90_gap") && abs(get("debiased", "coverage_90") - .9) <= .02))

write.csv(res, file.path(out, "v3_dev_regimes.csv"), row.names = FALSE)
write.csv(dec, file.path(out, "v3_dev_reserve_grid.csv"), row.names = FALSE)
write.csv(dec_summary, file.path(out, "v3_dev_reserve_summary.csv"), row.names = FALSE)
write.csv(gate, file.path(out, "v3_gate_b.csv"), row.names = FALSE)
cat(sprintf("Development folds 2-8: %d days, %s to %s. v2 adaptive_conformal coverage on same days: %.4f\n\n",
            length(y), min(test$date), max(test$date), v2_cov))
print(format(res, digits = 4), row.names = FALSE); cat("\n"); print(dec_summary, row.names = FALSE)
cat("\n"); print(gate, row.names = FALSE)
