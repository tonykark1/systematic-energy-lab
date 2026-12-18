#!/usr/bin/env Rscript
# Build the frozen forecast panel: one row per (gauge, 00Z issue day, lead day 1..7).
# Inputs (data/raw): sites_candidates.csv, nwm_mr_mem1_t00z_lead1-7.csv.gz, usgs/dv_1994_2023.csv.gz, usgs/iv_hourly_*.csv.gz
# Outputs (data/processed): sites_final.csv, panel.csv.gz ; plus data/manifest.yml (SHA-256)
#
# Clock (all UTC). Issue day d, NWM 00Z medium-range cycle. Files appear on the public archive at
# ~06:15-06:30Z (GCS object timeCreated), so decision_at = d 07:00Z. USGS real-time IV is treated
# as published 2 h after the observation time. Target = hourly-mean observed flow at d+L 00Z
# (the NWM valid time). Every feature carries a *_published_at stamp checked by
# assert_point_in_time() from the shared package.
suppressPackageStartupMessages(library(systematicenergylab))
args <- commandArgs(trailingOnly = TRUE)
root <- if (length(args)) args[[1]] else "domains/river_flood"
set.seed(1)
EPS <- 0.01                     # m3/s added before logs (zero-flow guard; all panel rivers >2000 km2)
N_PER_HUC2 <- 3L                # final panel: first 3 passing candidates per HUC2 region (seeded order)
DEV_START <- as.Date("2023-10-01")

rd <- function(...) file.path(root, "data", ...)
cand <- read.csv(rd("raw", "sites_candidates.csv"), colClasses = c(site_no = "character", huc2 = "character", huc_cd = "character"))

## --- pre-sample thresholds and flashiness from daily values, WY1994-WY2023 ---------------
dv <- read.csv(rd("raw", "usgs", "dv_1994_2023.csv.gz"), colClasses = c(site_no = "character"))
dv$date <- as.Date(dv$date)
thr <- do.call(rbind, lapply(split(dv, dv$site_no), function(z) {
  z <- z[order(z$date), ]; q <- z$q_cms
  lag1 <- c(NA, diff(z$date)) == 1
  dl <- diff(log(q + EPS)); dl <- dl[lag1[-1]]
  data.frame(site_no = z$site_no[1], dv_days = sum(is.finite(q)),
             q95 = unname(quantile(q, 0.95, na.rm = TRUE)), q99 = unname(quantile(q, 0.99, na.rm = TRUE)),
             q50 = median(q, na.rm = TRUE), flash = sd(dl, na.rm = TRUE))
}))

## --- hourly IV -> 00Z observations --------------------------------------------------------
ivf <- list.files(rd("raw", "usgs"), pattern = "^iv_hourly_.*csv.gz$", full.names = TRUE)
iv <- read.csv(ivf[[1]], colClasses = c(site_no = "character"))
iv$time <- as.POSIXct(iv$time_utc, format = "%Y-%m-%dT%H:%MZ", tz = "UTC")
iv <- iv[format(iv$time, "%H") == "00", ]
iv$date <- as.Date(iv$time)
obs <- iv[, c("site_no", "date", "q_cms", "approved")]
obs$q_cms[obs$q_cms < 0] <- NA

## --- NWM extraction -------------------------------------------------------------------------
nwm <- read.csv(rd("raw", "nwm_mr_mem1_t00z_lead1-7.csv.gz"))   # consolidated output of 02_download_nwm.py
nwm$issue_date <- as.Date(substr(nwm$issue_time, 1, 10))
nwm$lead <- nwm$lead_h / 24
nwm <- merge(nwm, cand[, c("site_no", "feature_id")], by = "feature_id")

## --- screening (no outcome information about the forecast period is used beyond data
## availability) -------------------------------------------------------------------------------
dev_obs <- obs[obs$date >= DEV_START & obs$date < as.Date("2025-10-01"), ]
cov_iv <- tapply(is.finite(dev_obs$q_cms), dev_obs$site_no, sum) / 731
cov_nwm <- tapply(is.finite(nwm$nwm_cms), nwm$site_no, mean)
cand$dv_ok <- cand$site_no %in% thr$site_no[thr$dv_days >= 0.9 * 10957]
cand$iv_ok <- cand$site_no %in% names(cov_iv)[cov_iv >= 0.85]
cand$nwm_ok <- cand$site_no %in% names(cov_nwm)[cov_nwm >= 0.99]
nonpos <- tapply(dev_obs$q_cms <= 0, dev_obs$site_no, mean, na.rm = TRUE)   # tidal / reversing flow
cand$flow_ok <- !(cand$site_no %in% names(nonpos)[nonpos > 0.01])
cand$pass <- cand$dv_ok & cand$iv_ok & cand$nwm_ok & cand$flow_ok
cand <- cand[order(cand$rank_in_huc2, cand$huc2), ]
cand$keep <- FALSE
for (h in unique(cand$huc2)) {
  i <- which(cand$huc2 == h & cand$pass)
  cand$keep[head(i, N_PER_HUC2)] <- TRUE
}
write.csv(cand, rd("processed", "site_screening.csv"), row.names = FALSE)
sites <- merge(cand[cand$keep, ], thr, by = "site_no")
write.csv(sites, rd("processed", "sites_final.csv"), row.names = FALSE)
cat(sprintf("candidates %d, passing %d, kept %d sites in %d HUC2 regions\n",
            nrow(cand), sum(cand$pass), nrow(sites), length(unique(sites$huc2))))

## --- panel ----------------------------------------------------------------------------------
nwm <- nwm[nwm$site_no %in% sites$site_no, ]
key <- function(s, d) paste(s, format(d))
oq <- setNames(obs$q_cms, key(obs$site_no, obs$date))
lo <- function(s, d) log(oq[key(s, d)] + EPS)
nk <- setNames(nwm$nwm_cms, paste(nwm$site_no, format(nwm$issue_date), nwm$lead))
lnwm <- function(s, d, L) log(nk[paste(s, format(d), L)] + EPS)

p <- data.frame(site_no = nwm$site_no, issue_date = nwm$issue_date, lead = nwm$lead,
                nwm_version = nwm$nwm_version, stringsAsFactors = FALSE)
p$valid_date <- p$issue_date + p$lead
p$y <- unname(lo(p$site_no, p$valid_date))
ap <- setNames(obs$approved, key(obs$site_no, obs$date))
p$y_approved <- unname(ap[key(p$site_no, p$valid_date)])          # share of approved IV values at target hour
p$f <- unname(log(nwm$nwm_cms + EPS))
p$o0 <- unname(lo(p$site_no, p$issue_date))
p$o1 <- unname(lo(p$site_no, p$issue_date - 1))
p$f1 <- unname(lnwm(p$site_no, p$issue_date, 1))
# realised error of the NWM forecast at the same lead whose valid time is the issue time
# (issued d-L, valid d 00Z): fully known at decision time. 7-day mean of such errors.
err_k <- function(k) unname(lo(p$site_no, p$issue_date - k) - lnwm(p$site_no, p$issue_date - k - p$lead, p$lead))
E <- sapply(0:6, err_k)
p$err_last <- E[, 1]
p$err7 <- rowMeans(E, na.rm = TRUE); p$err7[!is.finite(p$err7)] <- NA
doy <- as.numeric(format(p$issue_date, "%j"))
p$sin_doy <- sin(2 * pi * doy / 365.25); p$cos_doy <- cos(2 * pi * doy / 365.25)
m <- match(p$site_no, sites$site_no)
p$flash <- sites$flash[m]; p$huc2 <- sites$huc2[m]
p$log_t95 <- log(sites$q95[m] + EPS); p$log_t99 <- log(sites$q99[m] + EPS)
p$ev95 <- as.integer(p$y > p$log_t95); p$ev99 <- as.integer(p$y > p$log_t99)

# timestamps for the point-in-time gate
p$decision_at <- as.POSIXct(paste(p$issue_date, "07:00:00"), tz = "UTC")
p$obs_published_at <- as.POSIXct(paste(p$issue_date, "02:00:00"), tz = "UTC")          # o0 (00Z + 2h)
p$nwm_published_at <- as.POSIXct(paste(p$issue_date, "06:30:00"), tz = "UTC")
p$err_published_at <- p$obs_published_at                                                  # uses obs <= d 00Z
p$target_published_at <- as.POSIXct(paste(p$valid_date, "02:00:00"), tz = "UTC")
assert_point_in_time(p, "decision_at", c("obs_published_at", "nwm_published_at", "err_published_at"))
stopifnot(all(p$target_published_at > p$decision_at))

p <- p[is.finite(p$f) & is.finite(p$o0), ]
p <- p[order(p$issue_date, p$lead, p$site_no), ]
out <- rd("processed", "panel.csv.gz")
con <- gzfile(out, "w"); write.csv(p, con, row.names = FALSE); close(con)
cat(sprintf("panel rows %d (with target %d), issues %s..%s, versions: %s\n", nrow(p), sum(is.finite(p$y)),
            min(p$issue_date), max(p$issue_date), paste(names(table(p$nwm_version)), table(p$nwm_version), collapse = " ")))
print(aggregate(issue_date ~ nwm_version, p, range))

## --- manifest -------------------------------------------------------------------------------
files <- c(list.files(rd("raw"), recursive = TRUE, full.names = TRUE), list.files(rd("processed"), full.names = TRUE))
files <- files[!grepl("/nwm/", files)]          # per-day extraction checkpoints are not part of the snapshot
rel <- sub(paste0("^", root, "/"), "", files)
lines <- c("# SHA-256 manifest of the frozen river_flood data snapshot", paste0("created: ", Sys.time()), "files:")
for (i in seq_along(files)) lines <- c(lines, paste0("  - path: ", rel[i]), paste0("    sha256: ", sha256_file(files[i])))
writeLines(lines, rd("manifest.yml"))
cat("manifest written:", length(files), "files\n")
