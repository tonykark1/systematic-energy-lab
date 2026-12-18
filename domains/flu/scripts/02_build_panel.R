#!/usr/bin/env Rscript
# Build the point-in-time forecast panel from the frozen snapshot (run from repo root).
# Output: domains/flu/outputs/panel.rds (+ revision profile CSV, vintage map CSV).
suppressPackageStartupMessages({ library(data.table); library(systematicenergylab) })
D <- "domains/flu"; OUT <- file.path(D, "outputs"); dir.create(OUT, showWarnings = FALSE)
invisible(verify_data_manifest(".", manifest = file.path(D, "data", "data_manifest.yml")))
TAUS <- c(0.01, 0.025, seq(0.05, 0.95, 0.05), 0.975, 0.99)
QC <- paste0("q", format(TAUS))

fc <- fread(file.path(D, "data/processed/forecasts.csv.gz"), colClasses = list(character = "location"))
vin <- fread(file.path(D, "data/processed/vintages.csv.gz"), colClasses = list(character = "location"))
lat <- fread(file.path(D, "data/processed/target_latest.csv.gz"), colClasses = list(character = "location"))
ili <- fread(file.path(D, "data/processed/ilinet_lagged.csv.gz"))
for (x in list(fc, vin, lat)) for (cc in intersect(c("reference_date", "target_end_date", "as_of"), names(x)))
  set(x, j = cc, value = as.IDate(x[[cc]]))

# ---- information timing -------------------------------------------------------------
# Forecast round r (reference_date, a Saturday) is submitted on Wednesday r - 3 (23:00 ET).
# Hub vintages: Wednesday as_of = the date of NHSN release (2024-25 onward); Saturday as_of
# (2023-24) is labelled by the last week it contains, so we conservatively treat it as
# available on the following Wednesday (as_of + 4). Vintage usable at round r iff avail <= r - 3.
vin[, avail := as_of + fifelse(wday(as_of) == 7L, 4L, 0L)]
vmap <- unique(vin[, .(as_of, avail)])
rounds <- sort(unique(fc$reference_date))
rmap <- data.table(reference_date = rounds, decision = rounds - 3L)
rmap[, as_of := vapply(decision, function(d) { a <- suppressWarnings(vmap[avail <= d, max(as_of)]); if (is.finite(a)) a else NA_integer_ }, 1L)]
rmap[, as_of := as.IDate(as_of)]
rmap[, last_obs := vin[, .(m = max(target_end_date)), by = as_of][.(rmap$as_of), on = "as_of", m]]
rmap[, data_gap_days := as.integer(reference_date - last_obs)]
stopifnot(all(!is.na(rmap$as_of)), all(rmap$data_gap_days >= 7L))
rmap[, season := fifelse(reference_date < as.IDate("2024-07-01"), "2023-24",
                 fifelse(reference_date < as.IDate("2025-07-01"), "2024-25",
                 fifelse(reference_date < as.IDate("2026-07-01"), "2025-26", "2026-27")))]
rmap[, step := .I]
fwrite(rmap, file.path(OUT, "vintage_map.csv"))

# ---- provisional (first report) and settled outcomes ---------------------------------
first <- vin[order(as_of), .SD[1L], by = .(location, target_end_date)][, .(location, target_end_date,
            first_value = observation, first_avail = avail)]
# first round whose decision time sees the first report
first[, prov_step := vapply(first_avail, function(a) { s <- suppressWarnings(rmap[decision >= a, min(step)]); if (is.finite(s)) s else NA_integer_ }, 1L)]

# revision profile: |log1p(v_k) - log1p(final)| by weeks since first report (states only)
rev <- merge(vin, first[, .(location, target_end_date, first_avail)], by = c("location", "target_end_date"))
rev[, k := as.integer(round((avail - first_avail) / 7))]
rev <- merge(rev, lat[, .(location, target_end_date, final = value)], by = c("location", "target_end_date"))
rev <- rev[is.finite(observation) & is.finite(final) & target_end_date >= as.IDate("2023-10-01") & target_end_date <= max(target_end_date) - 70]
prof <- rev[k <= 10, .(n = .N, med_abs_logrev = median(abs(log1p(observation) - log1p(final))),
                       p90_abs_logrev = quantile(abs(log1p(observation) - log1p(final)), 0.9),
                       med_rel_rev = median((final - observation) / pmax(observation, 1))),
            by = .(k, scope = fifelse(location == "US", "national", "state"))][order(scope, k)]
fwrite(prof, file.path(OUT, "revision_profile.csv"))
# Pre-specified rule: settled lag = smallest k with state-level p90 |log revision| < 0.05
SETTLE_K <- prof[scope == "state" & p90_abs_logrev < 0.05, min(k)]
if (!is.finite(SETTLE_K)) SETTLE_K <- 4L
cat("settle lag (weeks after first report):", SETTLE_K, "\n")
first[, settled_avail := first_avail + 7L * SETTLE_K]
first[, settled_step := vapply(settled_avail, function(a) { s <- suppressWarnings(rmap[decision >= a, min(step)]); if (is.finite(s)) s else NA_integer_ }, 1L)]

# ---- forecasts wide ---------------------------------------------------------------------
fc[, qc := paste0("q", format(tau))]
stopifnot(setequal(unique(fc$qc), QC))
W <- dcast(fc, model + reference_date + location + horizon + target_end_date ~ qc, value.var = "value")
setcolorder(W, c("model", "reference_date", "location", "horizon", "target_end_date", QC))
W <- merge(W, rmap[, .(reference_date, step, season, as_of, decision)], by = "reference_date")
W <- merge(W, lat[, .(location, target_end_date, y = value)], by = c("location", "target_end_date"), all.x = TRUE)
W <- merge(W, first[, .(location, target_end_date, y_first = first_value, prov_step, settled_step)],
           by = c("location", "target_end_date"), all.x = TRUE)

# ---- point-in-time features (from the vintage usable at the round) -------------------
obs_at <- function(asof, loc, ted) vin[.(asof, loc, ted), on = .(as_of, location, target_end_date), observation]
feat <- unique(W[, .(reference_date, location, as_of)])
feat[, `:=`(z_last = log1p(obs_at(as_of, location, reference_date - 7L)),
            z_prev = log1p(obs_at(as_of, location, reference_date - 14L)))]
feat[, g_obs := z_last - z_prev]
# ILINet: latest epiweek whose lag-1 release precedes the decision; previous week at lag 2.
fips <- c("01"="al","02"="ak","04"="az","05"="ar","06"="ca","08"="co","09"="ct","10"="de","11"="dc","12"="fl",
  "13"="ga","15"="hi","16"="id","17"="il","18"="in","19"="ia","20"="ks","21"="ky","22"="la","23"="me","24"="md",
  "25"="ma","26"="mi","27"="mn","28"="ms","29"="mo","30"="mt","31"="ne","32"="nv","33"="nh","34"="nj","35"="nm",
  "36"="ny","37"="nc","38"="nd","39"="oh","40"="ok","41"="or","42"="pa","44"="ri","45"="sc","46"="sd","47"="tn",
  "48"="tx","49"="ut","50"="vt","51"="va","53"="wa","54"="wv","55"="wi","56"="wy","72"="pr","US"="nat")
ili[, release_date := as.IDate(release_date)]
feat[, region := fips[location]]
feat[, decision := reference_date - 3L]
ili_feat <- feat[, {
  l1 <- ili[lag == 1L & region == .BY$region & release_date <= decision]
  if (!nrow(l1)) list(g_ili = NA_real_, ili_published = as.IDate(NA)) else {
    e <- l1[which.max(epiweek)]
    l2 <- ili[lag == 2L & region == .BY$region & release_date <= decision & epiweek < e$epiweek]
    p <- if (nrow(l2)) l2[which.max(epiweek)] else NULL
    list(g_ili = if (is.null(p)) NA_real_ else log(e$wili + 0.1) - log(p$wili + 0.1),
         ili_published = if (is.null(p)) e$release_date else max(e$release_date, p$release_date))
  }
}, by = .(reference_date, location, region, decision)]
feat <- merge(feat, ili_feat[, .(reference_date, location, g_ili, ili_published)], by = c("reference_date", "location"))
feat[, vintage_published := vmap[.(feat$as_of), on = "as_of", avail]]
# leakage gate (repository function): every input published by the Wednesday decision time
ts_utc <- function(d, hour) as.POSIXct(as.Date(d), tz = "UTC") + hour * 3600
pit <- data.frame(decision_at = ts_utc(feat$decision, 23),
                  vintage_published_at = ts_utc(feat$vintage_published, 12),
                  ili_published_at = ts_utc(feat$ili_published, 12))
assert_point_in_time(pit)
cat(sprintf("ILI growth missing for %.1f%% of round-locations (set to 0 in models)\n", 100 * mean(is.na(feat$g_ili))))
W <- merge(W, feat[, .(reference_date, location, z_last, g_obs, g_ili)], by = c("reference_date", "location"), all.x = TRUE)

setorder(W, model, reference_date, location, horizon)
saveRDS(list(panel = W, taus = TAUS, qcols = QC, rounds = rmap, settle_k = SETTLE_K,
             vintages = vin[, .(as_of, location, target_end_date, observation)]), file.path(OUT, "panel.rds"))
cat("panel rows:", nrow(W), " rounds:", nrow(rmap), " locations:", uniqueN(W$location), "\n")
print(W[model == "FluSight-ensemble", .(rounds = uniqueN(reference_date), with_truth = sum(!is.na(y))), by = season])
print(prof)
