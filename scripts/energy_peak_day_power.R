#!/usr/bin/env Rscript
# Exploratory, post hoc checks on already-scored energy predictions (no refitting).
#  1. Ex-ante peak days: out-of-sample days whose NESO day-ahead peak forecast exceeds the
#     90th percentile of that forecast over the development sample. Unlike ranking days by
#     actual demand, this selects days on information available before the outcome.
#  2. Power of the 285-day holdout Diebold-Mariano test at the observed effect size, using
#     the same Newey-West long-run variance as scripts/holdout_significance.R.
# Needs data/interim/real_energy_daily.csv (scripts/download_real_data.R) for the threshold.
# Output: outputs/real/energy_peak_day_power.csv
args <- commandArgs(FALSE); file_arg <- grep("^--file=", args, value = TRUE)
root <- if (length(file_arg)) normalizePath(file.path(dirname(sub("^--file=", "", file_arg[1])), ".."), mustWork = TRUE) else "."
old <- setwd(root); on.exit(setwd(old), add = TRUE)
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

raw <- read.csv("data/interim/real_energy_daily.csv", stringsAsFactors = FALSE)
energy <- build_real_energy_features(raw)
energy <- energy[is.finite(energy$target_peak_mw) & is.finite(energy$peak_mean28), ]
development <- energy[seq_len(floor(.80 * nrow(energy))), ]  # same split as reproduce_real.R
threshold <- unname(stats::quantile(development$neso_peak_forecast, .90))

wf <- read.csv("outputs/real/energy_walk_forward_predictions.csv", stringsAsFactors = FALSE)
ho <- read.csv("outputs/real/energy_holdout_predictions.csv", stringsAsFactors = FALSE)
pick <- function(d, m, tag) { x <- d[d$model == m, c("row_id", "actual", "prediction")]; x$key <- paste(tag, x$row_id); x[order(x$key), ] }
lin <- rbind(pick(wf, "linear", "wf"), pick(ho, "linear", "ho"))
neso <- rbind(pick(wf, "neso_official", "wf"), pick(ho, "neso_official", "ho"))
stopifnot(identical(lin$key, neso$key))
peak <- neso$prediction > threshold
err_l <- lin$actual - lin$prediction; err_n <- neso$actual - neso$prediction

# Holdout DM power (normal approximation, two-sided 5% test).
h <- ho$model == "linear"; hn <- ho$model == "neso_official"
hl <- ho[h, ][order(ho$row_id[h]), ]; hnn <- ho[hn, ][order(ho$row_id[hn]), ]
d <- (hl$actual - hl$prediction)^2 - (hnn$actual - hnn$prediction)^2
n <- length(d); lag <- floor(4 * (n / 100)^(2 / 9)); dc <- d - mean(d)
gam <- vapply(0:lag, function(k) sum(dc[(k + 1):n] * dc[1:(n - k)]) / n, numeric(1))
lrv <- gam[1] + 2 * sum((1 - seq_len(lag) / (lag + 1)) * gam[-1])
ncp <- abs(mean(d)) / sqrt(lrv / n); z <- stats::qnorm(.975)
power <- stats::pnorm(ncp - z) + stats::pnorm(-ncp - z)
n80 <- ceiling(((z + stats::qnorm(.80)) * sqrt(lrv) / abs(mean(d)))^2)

out <- data.frame(
  item = c("ex_ante_peak_threshold_mw", "ex_ante_peak_days", "ex_ante_peak_rmse_linear_mw",
           "ex_ante_peak_rmse_neso_mw", "ex_ante_peak_mean_error_linear_mw",
           "holdout_dm_power_two_sided_5pct", "holdout_days_for_80pct_power"),
  value = c(threshold, sum(peak), sqrt(mean(err_l[peak]^2)), sqrt(mean(err_n[peak]^2)),
            mean(err_l[peak]), power, n80),
  note = c("P90 of NESO peak forecast over development rows", "walk-forward + holdout days",
           "", "", "actual minus forecast; negative = over-forecast",
           "normal approximation at observed mean loss gap, Newey-West variance", ""))
write.csv(out, "outputs/real/energy_peak_day_power.csv", row.names = FALSE)
print(format(out, digits = 4), row.names = FALSE)
