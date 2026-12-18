#!/usr/bin/env Rscript
# Heat-mortality: validation gate (Greece, 2 seasons) then development walk-forward.
# Dev seasons 2017-2019 (+2023). Each season is predicted by models trained only on earlier
# non-COVID summers (expanding window). 2017-2019 have no archived as-issued forecasts, so they
# are scored with realised exposure ("perfect" = perfect-prognosis upper bound); 2023 is scored
# both ways when the Open-Meteo forecast archive is present.
# Usage: Rscript 03_dev_walkforward.R [--gate-only]
args <- commandArgs(trailingOnly = FALSE)
here <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", args, value = TRUE)[1])))
dom <- normalizePath(file.path(here, "..")); source(file.path(here, "hm_lib.R"))
out <- file.path(dom, "outputs"); dir.create(out, showWarnings = FALSE)
set.seed(20261218)

data <- hm_load(dom)
base <- hm_baselines(data$deaths, 2012:2026)
wreal <- hm_weekly_realised(data$daily)
has_fc <- !is.null(data$fc)
train_of <- function(S) setdiff(HM$first_season:(S - 1), HM$covid_years)

# ---------------------------------------------------------------- validation gate
gate <- do.call(rbind, lapply(c(2018, 2019), function(S) do.call(rbind, lapply(1:2, function(h)
  hm_fold(data, base, wreal, S, train_of(S), h, "perfect", geos = grep("^EL", unique(data$deaths$geo), value = TRUE))))))
gs <- hm_summary(gate)
checks <- c(
  rows_present = nrow(gate) > 300,
  finite_scores = all(is.finite(gate$wis)) && all(is.finite(gate$p_exceed)),
  probabilities_in_unit = all(gate$p_exceed >= 0 & gate$p_exceed <= 1),
  quantiles_ordered = all(gate$q_lo90 <= gate$q_med & gate$q_med <= gate$q_hi90),
  coverage90_plausible = all(gs$cov90 > 0.6 & gs$cov90 <= 1),
  baseline_level_ok = abs(mean(gate$deaths[gate$model == "baseline"] / gate$B[gate$model == "baseline"]) - 1) < 0.15)
gate_tab <- data.frame(check = names(checks), passed = checks)
write.csv(gate_tab, file.path(out, "validation_gate.csv"), row.names = FALSE)
print(gate_tab); print(gs)
if (!all(checks)) stop("Validation gate failed: ", paste(names(checks)[!checks], collapse = ", "))
if ("--gate-only" %in% commandArgs(TRUE)) quit(save = "no")

# ---------------------------------------------------------------- development walk-forward
dev_seasons <- c(2017, 2018, 2019, 2023)
res <- list()
for (S in dev_seasons) for (h in 1:2) {
  message(sprintf("dev season %d h=%d", S, h))
  res[[length(res) + 1]] <- hm_fold(data, base, wreal, S, train_of(S), h, "perfect")
  if (has_fc && S >= 2023) res[[length(res) + 1]] <- hm_fold(data, base, wreal, S, train_of(S), h, "asissued")
}
dev <- do.call(rbind, res)
write.csv(dev, file.path(out, "dev_predictions.csv"), row.names = FALSE)
summ <- hm_summary(dev); write.csv(summ, file.path(out, "dev_summary.csv"), row.names = FALSE)
by_season <- do.call(rbind, lapply(split(dev, list(dev$iso_year, dev$mode), drop = TRUE), function(z) cbind(season = z$iso_year[1], hm_summary(z))))
write.csv(by_season, file.path(out, "dev_summary_by_season.csv"), row.names = FALSE)
print(summ)

# Model selection on the dev perfect-prognosis seasons (primary metric: scaled WIS, h = 1).
sel <- summ[summ$mode == "perfect" & summ$h == 1 & summ$model != "baseline" & summ$model != "dlnm", ]
selected <- sel$model[which.min(sel$swis)]
writeLines(selected, file.path(out, "dev_selected_model.txt"))
message("Selected candidate: ", selected)
