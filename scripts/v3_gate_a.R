#!/usr/bin/env Rscript
# Protocol v3, Gate A: download Elexon INDO (provisional demand outturn) for the development
# period and run completeness and timing checks. Revision statistics (settled - provisional)
# are descriptive data properties allowed at Gate A; no v3 method is run here.
old <- setwd(normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), "..")))
on.exit(setwd(old), add = TRUE)
raw_dir <- "data/raw/real_v3"; dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)
start <- as.Date("2022-01-01"); end <- as.Date("2025-12-31")

# ---- Download in 28-day chunks (API limit), cached --------------------------------------------
from <- seq(start, end, by = 28)
files <- vapply(from, function(f) {
  t <- min(f + 27, end)
  dest <- file.path(raw_dir, sprintf("indo_%s_%s.csv", f, t))
  if (!file.exists(dest)) {
    url <- sprintf("https://data.elexon.co.uk/bmrs/api/v1/demand/outturn?settlementDateFrom=%s&settlementDateTo=%s&format=csv", f, t)
    utils::download.file(url, dest, mode = "wb", quiet = TRUE); Sys.sleep(0.2)
  }
  dest
}, "")
indo <- do.call(rbind, lapply(files, utils::read.csv))
indo$SettlementDate <- as.Date(indo$SettlementDate)
indo <- indo[!duplicated(indo[, c("SettlementDate", "SettlementPeriod")]), ]

# ---- Completeness: expected periods per day from the clock (46/48/50) ---------------------------
days <- seq(start, end, by = "day")
expected <- vapply(days, function(d) {
  as.integer(difftime(as.POSIXct(format(d + 1), tz = "Europe/London"), as.POSIXct(format(d), tz = "Europe/London"), units = "mins")) %/% 30L
}, 0)
got <- table(factor(format(indo$SettlementDate), levels = format(days)))
coverage <- sum(pmin(as.integer(got), expected)) / sum(expected)

# ---- Timing: is each day's provisional peak available at the 23:00 UTC decision on that day? ---
pub <- as.POSIXct(indo$PublishTime, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
decision_same_day <- as.POSIXct(paste(indo$SettlementDate, "23:00:00"), tz = "UTC")
indo$after_same_day_decision <- pub >= decision_same_day
late_share_periods <- mean(indo$after_same_day_decision)
decision_next_day <- decision_same_day + 86400
all_before_next_day <- all(pub < decision_next_day)

daily <- do.call(rbind, lapply(split(indo, indo$SettlementDate), function(z) {
  k <- which.max(z$InitialDemandOutturn)
  data.frame(date = z$SettlementDate[1], provisional_peak_mw = z$InitialDemandOutturn[k],
             provisional_peak_period = z$SettlementPeriod[k],
             provisional_peak_published_before_same_day_decision = !z$after_same_day_decision[k],
             full_day_available_same_day = !any(z$after_same_day_decision))
}))

# ---- Descriptive revisions vs settled NESO ND daily peak (frozen v1 panel) ----------------------
settled <- utils::read.csv("data/interim/real_energy_daily.csv")[, c("date", "peak_demand_mw")]
settled$date <- as.Date(settled$date)
m <- merge(daily, settled, by = "date")
m$revision_mw <- m$peak_demand_mw - m$provisional_peak_mw
r <- m$revision_mw
summary <- data.frame(
  indo_period_coverage = coverage, days = length(days), days_matched_to_settled = nrow(m),
  share_periods_published_after_same_day_decision = late_share_periods,
  share_days_full_day_available_same_day = mean(daily$full_day_available_same_day),
  share_days_peak_published_before_same_day_decision = mean(daily$provisional_peak_published_before_same_day_decision),
  all_periods_before_next_day_decision = all_before_next_day,
  revision_mean_mw = mean(r), revision_sd_mw = stats::sd(r), revision_t_stat = mean(r) / (stats::sd(r) / sqrt(length(r))),
  revision_mean_abs_mw = mean(abs(r)), revision_acf1 = stats::acf(r, plot = FALSE)$acf[2],
  revision_p05_mw = unname(stats::quantile(r, .05)), revision_p95_mw = unname(stats::quantile(r, .95)),
  corr_provisional_settled = stats::cor(m$provisional_peak_mw, m$peak_demand_mw),
  gate_A_coverage_pass = coverage >= 0.99)
by_year <- stats::aggregate(revision_mw ~ format(date, "%Y"), m, function(x) c(mean = mean(x), sd = stats::sd(x)))

hashes <- data.frame(file = basename(files), md5 = unname(tools::md5sum(files)))
utils::write.csv(hashes, file.path(raw_dir, "file_hashes_md5.csv"), row.names = FALSE)
utils::write.csv(m, "data/interim/real_v3_provisional_daily.csv", row.names = FALSE)
dir.create("outputs/real", showWarnings = FALSE)
utils::write.csv(summary, "outputs/real/v3_gate_a_summary.csv", row.names = FALSE)
print(t(summary)); print(by_year)
