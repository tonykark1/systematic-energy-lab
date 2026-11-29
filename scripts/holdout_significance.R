#!/usr/bin/env Rscript
# Post-hoc significance of the frozen energy holdout result.
# Reads the one-shot holdout predictions (never refits) and runs Diebold-Mariano tests
# with a Newey-West (Bartlett) long-run variance and the Harvey-Leybourne-Newbold
# small-sample correction. Output: outputs/real/energy_holdout_dm_test.csv
args <- commandArgs(FALSE); file_arg <- grep("^--file=", args, value = TRUE)
root <- if (length(file_arg)) normalizePath(file.path(dirname(sub("^--file=", "", file_arg[1])), ".."), mustWork = TRUE) else "."
old <- setwd(root); on.exit(setwd(old), add = TRUE)

pred <- read.csv("outputs/real/energy_holdout_predictions.csv", stringsAsFactors = FALSE)
selected <- "linear"
benchmarks <- c("neso_official", "boosted_stumps", "technical", "naive")

dm_test <- function(e1, e2, h = 1L, loss = function(e) e^2) {
  d <- loss(e1) - loss(e2)
  n <- length(d)
  lag <- max(h - 1L, floor(4 * (n / 100)^(2 / 9)))  # Newey-West rule-of-thumb bandwidth
  dc <- d - mean(d)
  gamma <- vapply(0:lag, function(k) sum(dc[(k + 1):n] * dc[1:(n - k)]) / n, numeric(1))
  lrv <- gamma[1] + 2 * sum((1 - seq_len(lag) / (lag + 1)) * gamma[-1])
  stat <- mean(d) / sqrt(lrv / n)
  hln <- sqrt((n + 1 - 2 * h + h * (h - 1) / n) / n)
  stat <- stat * hln
  list(n = n, lag = lag, mean_loss_diff = mean(d), statistic = stat,
       p_two_sided = 2 * stats::pt(-abs(stat), df = n - 1),
       p_one_sided = stats::pt(stat, df = n - 1))
}

errors <- function(model) {
  x <- pred[pred$model == model, ]
  x <- x[order(x$row_id), ]
  stats::setNames(x$actual - x$prediction, x$row_id)
}

e_sel <- errors(selected)
rows <- lapply(benchmarks, function(b) {
  e_b <- errors(b)
  ids <- intersect(names(e_sel), names(e_b))
  r <- dm_test(e_sel[ids], e_b[ids])
  data.frame(selected = selected, benchmark = b, loss = "squared_error", n = r$n,
             nw_lag = r$lag,
             rmse_selected = sqrt(mean(e_sel[ids]^2)), rmse_benchmark = sqrt(mean(e_b[ids]^2)),
             mean_loss_diff = r$mean_loss_diff, dm_hln_statistic = r$statistic,
             p_two_sided = r$p_two_sided, p_one_sided_selected_better = r$p_one_sided)
})
out <- do.call(rbind, rows)
write.csv(out, "outputs/real/energy_holdout_dm_test.csv", row.names = FALSE)
print(format(out, digits = 4), row.names = FALSE)
