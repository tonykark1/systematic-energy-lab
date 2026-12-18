#!/usr/bin/env Rscript
# Robustness checks on already-scored predictions. Nothing here re-selects a model. These
# slices are post-hoc and descriptive: they test whether the headline comparison depends on one
# region, one episode type, the clustering choice or the season.
src <- grep("^--file=", commandArgs(FALSE), value = TRUE)
source(file.path(dirname(sub("^--file=", "", src[1])), "aq_common.R"))
root <- aq_root(); out <- file.path(root, "outputs", "robustness")
dir.create(out, recursive = TRUE, showWarnings = FALSE)

load_pred <- function(sub, prefix) {
  f <- file.path(root, "outputs", sub, paste0(prefix, "_predictions.csv.gz"))
  if (!file.exists(f)) return(NULL)
  d <- read.csv(gzfile(f), stringsAsFactors = FALSE); d$date <- as.Date(d$date); d
}
sets <- list(dev = { w <- readRDS(file.path(root, "outputs/dev/dev_walkforward.rds")); w$pred },
             holdout = load_pred("holdout", "holdout"), fresh2026 = load_pred("fresh2026", "fresh2026"))
sets <- sets[!vapply(sets, is.null, TRUE)]

slice_rows <- list()
for (nm in names(sets)) {
  pr <- sets[[nm]]; pr$state <- sub(".*\\|", "", pr$area_id)
  pr$month <- as.integer(format(pr$date, "%m"))
  # dates in the top 2% of cross-area mean observed AQI = extreme/smoke episode days (per pollutant)
  dm_ <- aggregate(y ~ pollutant + date, pr[pr$model == "official_cal", ], mean)
  cut <- tapply(dm_$y, dm_$pollutant, quantile, 0.98)
  ext <- dm_[dm_$y > cut[dm_$pollutant], c("pollutant", "date")]
  ext$extreme <- TRUE
  pr <- merge(pr, ext, by = c("pollutant", "date"), all.x = TRUE); pr$extreme[is.na(pr$extreme)] <- FALSE
  slices <- list(
    all = rep(TRUE, nrow(pr)),
    excl_california = pr$state != "CA",
    california_only = pr$state == "CA",
    excl_extreme_dates = !pr$extreme,
    ozone_season_may_sep = pr$month %in% 5:9)
  for (s in names(slices)) {
    z <- pr[slices[[s]], ]
    if (!nrow(z)) next
    for (m in c("logit_full", "qr_gpd", "boosted")) {
      t <- tryCatch(dm_test(z, m, "official_cal", "brier"), error = function(e) NULL)
      if (is.null(t)) next
      ev <- aggregate(event ~ pollutant, z[z$model == m, ], sum)
      t <- merge(t, setNames(ev, c("pollutant", "events")), by = "pollutant")
      slice_rows[[length(slice_rows) + 1]] <- cbind(period = nm, slice = s, t)
    }
  }
}
sl <- do.call(rbind, slice_rows)
write_out(sl[, c("period", "slice", "pollutant", "model", "days", "events", "rel_change", "dm_stat",
                 "p_one_sided_better", "block_boot_p_better")], out, "robustness_slices.csv")

# Clustering matters: naive area-day i.i.d. test versus date-clustered HAC (holdout)
if (!is.null(sets$holdout)) {
  pr <- sets$holdout
  cl <- do.call(rbind, lapply(c("OZONE", "PM2.5"), function(pol) {
    a <- pr[pr$model == "logit_full" & pr$pollutant == pol, ]; b <- pr[pr$model == "official_cal" & pr$pollutant == pol, ]
    stopifnot(identical(a$date, b$date), identical(a$area_id, b$area_id))
    d <- brier_score(a$p, a$event) - brier_score(b$p, b$event)
    naive_t <- mean(d) / (sd(d) / sqrt(length(d)))
    dd <- dm_test(pr[pr$pollutant == pol, ], "logit_full", "official_cal", "brier")
    data.frame(pollutant = pol, area_days = length(d), naive_iid_t = naive_t,
               date_clustered_hac_t = dd$dm_stat, inflation = naive_t / dd$dm_stat)
  }))
  write_out(cl, out, "clustering_inflation_holdout.csv")
}

# Murphy decomposition of the Brier score (binned at 10 equal-width probability bins)
dec <- do.call(rbind, lapply(names(sets), function(nm) {
  pr <- sets[[nm]]
  do.call(rbind, lapply(split(pr, list(pr$pollutant, pr$model), drop = TRUE), function(d) {
    b <- cut(d$p, seq(0, 1, 0.1), include.lowest = TRUE); o <- mean(d$event)
    nk <- tapply(d$event, b, length); ok <- tapply(d$event, b, mean); fk <- tapply(d$p, b, mean)
    k <- !is.na(nk)
    data.frame(period = nm, pollutant = d$pollutant[1], model = d$model[1],
               reliability = sum(nk[k] * (fk[k] - ok[k])^2) / nrow(d),
               resolution = sum(nk[k] * (ok[k] - o)^2) / nrow(d), uncertainty = o * (1 - o))
  }))
}))
write_out(dec, out, "brier_decomposition.csv")
print(sl[sl$model == "logit_full", c("period", "slice", "pollutant", "events", "rel_change", "p_one_sided_better")], digits = 3)
if (exists("cl")) print(cl)
