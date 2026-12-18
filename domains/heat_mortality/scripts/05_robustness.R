#!/usr/bin/env Rscript
# Heat-mortality robustness (post-holdout, labelled as such: none of these changes the frozen
# protocol or the reported headline). Each variant re-runs 2024-2026, h = 1, as-issued.
args <- commandArgs(trailingOnly = FALSE)
here <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", args, value = TRUE)[1])))
dom <- normalizePath(file.path(here, "..")); source(file.path(here, "hm_lib.R"))
out <- file.path(dom, "outputs")
data <- hm_load(dom); base <- hm_baselines(data$deaths, 2012:2026); wreal <- hm_weekly_realised(data$daily)
train_of <- function(S, covid = HM$covid_years) setdiff(HM$first_season:(S - 1), covid)
run <- function(tag, train = train_of, lag_shift = 0, h = 1) {
  s <- do.call(rbind, lapply(2024:2026, function(S) hm_fold(data, base, wreal, S, train(S), h, "asissued", lag_shift_weeks = lag_shift)))
  x <- hm_summary(s); x$variant <- tag; x
}
HM0 <- HM
res <- list(run("reference"))
res[[length(res) + 1]] <- run("release lag -4 weeks", lag_shift = -4)
res[[length(res) + 1]] <- run("release lag +4 weeks", lag_shift = 4)
res[[length(res) + 1]] <- run("train incl. 2022 summer", train = function(S) train_of(S, 2020:2021))
HM$bias_correct <- FALSE; res[[length(res) + 1]] <- run("no forecast bias correction"); HM <- HM0
HM$event_quantile <- 0.80; res[[length(res) + 1]] <- run("event = top 20%"); HM <- HM0
HM$event_quantile <- 0.95; res[[length(res) + 1]] <- run("event = top 5%"); HM <- HM0
r <- do.call(rbind, res)
write.csv(r, file.path(out, "robustness.csv"), row.names = FALSE)
print(r[, c("variant", "model", "swis", "cov90", "brier", "event")], digits = 3)
