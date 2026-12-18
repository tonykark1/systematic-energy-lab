#!/usr/bin/env Rscript
# Heat-mortality domain: download raw public data (exact, re-runnable, cached per file).
#
# Sources
#   Eurostat dissemination API (JSON-stat 2.0)
#     demo_r_mwk2_ts  deaths by ISO week, sex = T, NUTS 2 regions of EL, IT, ES, PT, CY
#     demo_r_mwk_ts   deaths by ISO week, sex = T, national totals (reporting only)
#     demo_r_d2jan    population on 1 January, NUTS 2 (descriptive rates only)
#   Open-Meteo
#     archive-api      models=era5, daily Tmean/Tmax in local time  -> realised exposure
#     previous-runs-api hourly temperature_2m_previous_day1..7 (best_match) -> as-issued forecasts
#
# Open-Meteo weights requests by locations x days, and the free daily quota is shared by the
# egress IP, so only summer windows (10 May - 20 Sep) are requested, one location per request,
# requests are paced (~1 per minute), every response is cached on disk and a failed request is retried at most 3 times.
#
# Usage: Rscript domains/heat_mortality/scripts/01_download.R [--only=eurostat|gsod|era5|forecast]

suppressPackageStartupMessages(library(jsonlite))
args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
here <- if (length(file_arg)) dirname(normalizePath(sub("^--file=", "", file_arg[[1L]]))) else "domains/heat_mortality/scripts"
dom <- normalizePath(file.path(here, ".."))
raw <- file.path(dom, "data", "raw"); dir.create(raw, recursive = TRUE, showWarnings = FALSE)
only <- sub("^--only=", "", grep("^--only=", commandArgs(TRUE), value = TRUE))
want <- function(x) !length(only) || only == x

options(timeout = 600)
pace <- 8  # seconds between Open-Meteo requests: ~10 weighted calls each, hourly quota 5000
regions <- read.csv(file.path(dom, "data", "regions.csv"), stringsAsFactors = FALSE)

fetch <- function(url, dest, tries = 3L) {
  if (file.exists(dest) && file.size(dest) > 200) return(invisible(TRUE))
  for (k in seq_len(tries)) {
    tmp <- paste0(dest, ".part")
    ok <- tryCatch({ utils::download.file(url, tmp, mode = "wb", quiet = TRUE); TRUE },
                   error = function(e) { message("  ", conditionMessage(e)); FALSE },
                   warning = function(w) { message("  ", conditionMessage(w)); FALSE })
    if (ok) {
      txt <- readChar(tmp, min(file.size(tmp), 400))
      if (!grepl('"error":true', txt, fixed = TRUE)) {
        file.rename(tmp, dest); if (grepl("open-meteo", url)) Sys.sleep(pace); return(invisible(TRUE)) }
      message("  API error: ", substr(txt, 1, 120))
    }
    unlink(tmp); Sys.sleep(if (grepl("open-meteo", url)) 120 * k else 2)
  }
  message("FAILED ", basename(dest)); invisible(FALSE)
}

# ---------------------------------------------------------------- Eurostat
if (want("eurostat")) {
  es <- "https://ec.europa.eu/eurostat/api/dissemination/statistics/1.0/data/"
  nuts_codes <- c(regions$geo[regions$geo != "PTXC"],
                  "PT16", "PT17", "PT18", "PT19", "PT1A", "PT1B", "PT1C", "PT1D")
  geo_q <- paste0("&geo=", nuts_codes, collapse = "")
  fetch(paste0(es, "demo_r_mwk2_ts?format=JSON&lang=EN&sex=T&sinceTimePeriod=2010-W01", geo_q),
        file.path(raw, "eurostat_demo_r_mwk2_ts.json"))
  fetch(paste0(es, "demo_r_mwk_ts?format=JSON&lang=EN&sex=T&sinceTimePeriod=2010-W01",
               paste0("&geo=", c("EL", "IT", "ES", "PT", "CY"), collapse = "")),
        file.path(raw, "eurostat_demo_r_mwk_ts.json"))
  fetch(paste0(es, "demo_r_d2jan?format=JSON&lang=EN&sex=T&age=TOTAL&sinceTimePeriod=2014", geo_q),
        file.path(raw, "eurostat_demo_r_d2jan.json"))
}

# ---------------------------------------------------------------- NOAA GSOD (realised exposure)
# Open-Meteo's ERA5 archive returned HTTP 429 (daily quota of the shared egress IP exhausted) on
# 2026-12-18, so realised temperature comes from NOAA NCEI Global Summary of the Day: for each
# region the nearest station below 700 m elevation in the same country with records spanning 2014-01-01..2025-08-01 (isd-history.csv was last updated 2025-08-24).
if (want("gsod")) {
  isd <- file.path(raw, "isd-history.csv")
  fetch("https://www.ncei.noaa.gov/pub/data/noaa/isd-history.csv", isd)
  h <- read.csv(isd, colClasses = "character")
  h$lat <- as.numeric(h$LAT); h$lon <- as.numeric(h$LON)
  ctry <- c(CY = "CY", EL = "GR", ES = "SP", IT = "IT", PT = "PO")
  pick <- do.call(rbind, lapply(seq_len(nrow(regions)), function(i) {
    r <- regions[i, ]
    c <- h[h$CTRY == ctry[[r$country]] & !is.na(h$lat) & h$BEGIN <= "20140101" & h$END >= "20250801" &
              suppressWarnings(as.numeric(h$ELEV.M.)) < 700, ]
    dkm <- 6371 * acos(pmin(1, sin(r$lat * pi / 180) * sin(c$lat * pi / 180) +
                              cos(r$lat * pi / 180) * cos(c$lat * pi / 180) * cos((r$lon - c$lon) * pi / 180)))
    j <- which.min(dkm)
    data.frame(geo = r$geo, station = paste0(c$USAF[j], c$WBAN[j]), station_name = c$STATION.NAME[j],
               st_lat = c$lat[j], st_lon = c$lon[j], dist_km = round(dkm[j], 1))
  }))
  write.csv(pick, file.path(dom, "data", "stations.csv"), row.names = FALSE)
  for (y in 2014:2026) for (st in unique(pick$station)) {
    fetch(sprintf("https://www.ncei.noaa.gov/data/global-summary-of-the-day/access/%d/%s.csv", y, st),
          file.path(raw, sprintf("gsod_%d_%s.csv", y, st)), tries = 2L)
  }
}

# ---------------------------------------------------------------- Open-Meteo
om_url <- function(base, idx, extra) paste0(base, "?latitude=", paste(regions$lat[idx], collapse = ","),
                                          "&longitude=", paste(regions$lon[idx], collapse = ","), extra)
win <- function(y) sprintf("&start_date=%d-05-10&end_date=%d-09-20", y, y)

if (want("era5")) {
  for (y in c(2015:2019, 2023:2026, 2022)) for (i in seq_len(nrow(regions))) {
    fetch(om_url("https://archive-api.open-meteo.com/v1/archive", i,
                 paste0(win(y), "&daily=temperature_2m_mean,temperature_2m_max&models=era5&timezone=auto")),
          file.path(raw, sprintf("era5_%d_%s.json", y, regions$geo[i])))
  }
}
if (want("forecast")) {
  hv <- paste0("temperature_2m,", paste0("temperature_2m_previous_day", 1:7, collapse = ","))
  for (y in c(2023:2026, 2022)) for (i in seq_len(nrow(regions))) {
    fetch(om_url("https://previous-runs-api.open-meteo.com/v1/forecast", i,
                 paste0(win(y), "&hourly=", hv, "&timezone=auto")),
          file.path(raw, sprintf("prevruns_%d_%s.json", y, regions$geo[i])))
  }
}
writeLines(format(Sys.time(), tz = "UTC", usetz = TRUE), file.path(raw, "retrieved_at.txt"))
