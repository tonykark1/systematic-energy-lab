#!/usr/bin/env Rscript

args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
script_path <- if (length(file_arg)) sub("^--file=", "", file_arg[[1L]]) else "scripts/download_real_data.R"
root <- normalizePath(file.path(dirname(script_path), ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "DESCRIPTION"))) root <- normalizePath(".", mustWork = TRUE)
old <- setwd(root); on.exit(setwd(old), add = TRUE)

# Usage: Rscript scripts/download_real_data.R [--start=YYYY-MM-DD --end=YYYY-MM-DD --tag=NAME]
# With no arguments this rebuilds the frozen v1 snapshot (2022-2025) exactly as before.
# With --tag (e.g. --tag=2026) raw files go to data/raw/real_<tag>/ and panels to
# data/interim/real_<tag>_*.csv, so the frozen v1 snapshot is never touched.
opt <- function(name, default) {
  hit <- grep(paste0("^--", name, "="), commandArgs(trailingOnly = TRUE), value = TRUE)
  if (length(hit)) sub(paste0("^--", name, "="), "", hit[[1L]]) else default
}
cutoff_start <- as.Date(opt("start", "2022-01-01"))
cutoff_end <- as.Date(opt("end", "2025-12-31"))
tag <- opt("tag", "")
raw_dir <- if (nzchar(tag)) file.path("data/raw", paste0("real_", tag)) else "data/raw/real"
interim_prefix <- if (nzchar(tag)) paste0("real_", tag, "_") else "real_"
manifest_path <- if (nzchar(tag)) file.path(raw_dir, "real_data_manifest.csv") else "data/raw/real_data_manifest.csv"
dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)
dir.create("data/interim", recursive = TRUE, showWarnings = FALSE)
retrieved_at <- format(Sys.time(), tz = "UTC", usetz = TRUE)

download <- function(url, destination) {
  if (!file.exists(destination)) {
    message("Downloading ", basename(destination))
    utils::download.file(url, destination, mode = "wb", quiet = FALSE)
  }
  destination
}

# NESO: package metadata is queried so annual resource URLs are not hard-coded.
package_url <- "https://api.neso.energy/api/3/action/datapackage_show?id=historic-demand-data"
metadata_file <- download(package_url, file.path(raw_dir, "neso_historic_demand_package.json"))
metadata_text <- paste(readLines(metadata_file, warn = FALSE), collapse = "")
resource_url <- function(year) {
  name <- paste0("historic_demand_data_", year)
  marker <- paste0('"name": "', name, '"')
  pos <- regexpr(marker, metadata_text, fixed = TRUE)[1]
  if (pos < 1) stop("NESO resource missing: ", name)
  block <- substr(metadata_text, max(1, pos - 2500), min(nchar(metadata_text), pos + 2500))
  hits <- regmatches(block, gregexpr("https://api\\.neso\\.energy/[^\" ]+\\.csv", block))[[1]]
  hits <- hits[grepl(paste0("demand.*", year, "|", year, ".*csv"), hits, ignore.case = TRUE)]
  if (!length(hits)) stop("Could not parse URL for ", name)
  hits[[1L]]
}

years <- as.integer(format(cutoff_start, "%Y")):as.integer(format(cutoff_end, "%Y"))
actual_files <- vapply(years, function(year) {
  download(resource_url(year), file.path(raw_dir, paste0("neso_demand_", year, ".csv")))
}, character(1))

forecast_url <- paste0(
  "https://api.neso.energy/dataset/8fbc8a09-06af-4c90-886f-d3025d38a349/",
  "resource/9847e7bb-986e-49be-8138-717b25933fbb/download/archive_1dayahead.csv"
)
forecast_file <- download(forecast_url, file.path(raw_dir, "neso_day_ahead_forecast.csv"))

# Open-Meteo Previous Runs returns the value actually predicted 24 hours before
# valid time. GFS is explicit because its temperature archive spans 2022-2025.
# Three population centres provide a transparent GB temperature proxy.
locations <- data.frame(location = c("London", "Manchester", "Edinburgh"),
                        latitude = c(51.5074, 53.4808, 55.9533),
                        longitude = c(-0.1278, -2.2426, -3.1883))
weather_files <- character(nrow(locations))
for (i in seq_len(nrow(locations))) {
  url <- paste0(
    "https://previous-runs-api.open-meteo.com/v1/forecast?latitude=", locations$latitude[i],
    "&longitude=", locations$longitude[i],
    "&start_date=", cutoff_start, "&end_date=", cutoff_end,
    "&hourly=temperature_2m_previous_day1&models=gfs_global&timezone=Europe%2FLondon&format=csv"
  )
  weather_files[i] <- download(url, file.path(raw_dir, paste0("open_meteo_day1_", tolower(locations$location[i]), ".csv")))
}

# FRED public market/macro proxies. The fixed end date makes the snapshot reproducible.
fred <- c(EQ = "SP500", RATES = "DGS10", FX = "DTWEXBGS", CMDTY = "DCOILWTICO")
fred_files <- vapply(names(fred), function(asset) {
  url <- paste0("https://fred.stlouisfed.org/graph/fredgraph.csv?id=", fred[[asset]],
                "&cosd=", cutoff_start, "&coed=", cutoff_end)
  download(url, file.path(raw_dir, paste0("fred_", fred[[asset]], ".csv")))
}, character(1))

# Normalize half-hourly actual demand into daily mean and peak MW.
actual <- do.call(rbind, lapply(actual_files, function(path) {
  x <- read.csv(path, check.names = FALSE)
  names(x) <- toupper(names(x))
  x[, intersect(c("SETTLEMENT_DATE", "SETTLEMENT DATE", "DATE", "SETTLEMENT_PERIOD", "ND"), names(x)), drop = FALSE]
}))
names(actual) <- toupper(names(actual))
date_col <- intersect(c("SETTLEMENT_DATE", "SETTLEMENT DATE", "DATE"), names(actual))[[1L]]
if (!"ND" %in% names(actual)) stop("NESO actual files do not contain ND")
raw_dates <- actual[[date_col]]
is_iso <- grepl("^[0-9]{4}-", raw_dates)
actual$date <- rep(as.Date(NA), length(raw_dates))
actual$date[is_iso] <- as.Date(raw_dates[is_iso])
non_iso <- which(!is_iso)
four_digit_year <- grepl("[0-9]{4}$", raw_dates[non_iso])
actual$date[non_iso[four_digit_year]] <- as.Date(raw_dates[non_iso[four_digit_year]], "%d-%b-%Y")
actual$date[non_iso[!four_digit_year]] <- as.Date(raw_dates[non_iso[!four_digit_year]], "%d-%b-%y")
actual <- actual[actual$date >= cutoff_start & actual$date <= cutoff_end & is.finite(actual$ND), ]
daily_actual <- do.call(rbind, lapply(split(actual$ND, actual$date), function(x) {
  data.frame(mean_demand_mw = mean(x), peak_demand_mw = max(x), settlement_periods = length(x))
}))
daily_actual$date <- as.Date(rownames(daily_actual)); rownames(daily_actual) <- NULL

# Cardinal-point forecasts contain several intraday points; daily mean and maximum
# are useful published-before-target baselines and avoid interpolating fictional bars.
fc <- read.csv(forecast_file, stringsAsFactors = FALSE)
fc$date <- as.Date(fc$TARGETDATE)
fc$issued_at <- as.POSIXct(fc$FORECAST_TIMESTAMP, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
fc <- fc[fc$DAYSAHEAD == 1 & fc$date >= cutoff_start & fc$date <= cutoff_end &
           as.Date(fc$issued_at) < fc$date & is.finite(fc$FORECASTDEMAND), ]
daily_fc <- do.call(rbind, lapply(split(seq_len(nrow(fc)), fc$date), function(idx) {
  data.frame(neso_forecast_mean_mw = mean(fc$FORECASTDEMAND[idx]),
             neso_forecast_peak_mw = max(fc$FORECASTDEMAND[idx]),
             neso_forecast_issued_at = format(max(fc$issued_at[idx]), tz = "UTC", usetz = TRUE),
             forecast_cardinal_points = length(idx))
}))
daily_fc$date <- as.Date(rownames(daily_fc)); rownames(daily_fc) <- NULL

read_weather <- function(path, location) {
  x <- read.csv(path, skip = 3, stringsAsFactors = FALSE)
  if (!all(c("time", "temperature_2m..C.") %in% names(x))) {
    # Header metadata length can change; find the row beginning with time.
    lines <- readLines(path, warn = FALSE)
    header <- which(startsWith(lines, "time,"))[1L]
    x <- read.csv(path, skip = header - 1L, stringsAsFactors = FALSE)
  }
  temp_col <- grep("temperature_2m_previous_day1", names(x), value = TRUE)[1L]
  x$date <- as.Date(substr(x$time, 1, 10)); x$temperature <- x[[temp_col]]
  dates <- sort(unique(x$date))
  finite_mean <- function(v) { v <- v[is.finite(v)]; if (length(v)) mean(v) else NA_real_ }
  finite_min <- function(v) { v <- v[is.finite(v)]; if (length(v)) min(v) else NA_real_ }
  finite_max <- function(v) { v <- v[is.finite(v)]; if (length(v)) max(v) else NA_real_ }
  out <- data.frame(
    date = dates,
    temp_mean_c = vapply(dates, function(d) finite_mean(x$temperature[x$date == d]), numeric(1)),
    temp_min_c = vapply(dates, function(d) finite_min(x$temperature[x$date == d]), numeric(1)),
    temp_max_c = vapply(dates, function(d) finite_max(x$temperature[x$date == d]), numeric(1))
  )
  names(out)[-1L] <- paste0(names(out)[-1L], "_", tolower(location))
  out
}
weather <- Reduce(function(x, y) merge(x, y, by = "date", all = TRUE),
                  Map(read_weather, weather_files, locations$location))
mean_cols <- grep("^temp_mean", names(weather), value = TRUE)
min_cols <- grep("^temp_min", names(weather), value = TRUE)
max_cols <- grep("^temp_max", names(weather), value = TRUE)
weather$gb_temp_mean_c <- rowMeans(weather[mean_cols], na.rm = TRUE)
weather$gb_temp_min_c <- rowMeans(weather[min_cols], na.rm = TRUE)
weather$gb_temp_max_c <- rowMeans(weather[max_cols], na.rm = TRUE)

message("Daily actual by year: ", paste(names(table(format(daily_actual$date, "%Y"))), table(format(daily_actual$date, "%Y")), collapse = ", "))
message("Daily forecasts by year: ", paste(names(table(format(daily_fc$date, "%Y"))), table(format(daily_fc$date, "%Y")), collapse = ", "))
message("Weather by year: ", paste(names(table(format(weather$date, "%Y"))), table(format(weather$date, "%Y")), collapse = ", "))
energy <- Reduce(function(x, y) merge(x, y, by = "date", all = FALSE), list(daily_actual, daily_fc, weather))
energy <- energy[order(energy$date), ]
energy$actual_published_at <- format(as.POSIXct(energy$date, tz = "UTC") + 22 * 86400, tz = "UTC", usetz = TRUE)
energy$weather_available_at <- format(as.POSIXct(energy$date, tz = "UTC") - 3600,
                                      tz = "UTC", usetz = TRUE)
write.csv(energy, file.path("data/interim", paste0(interim_prefix, "energy_daily.csv")), row.names = FALSE)

read_fred <- function(path, asset, series) {
  x <- read.csv(path, na.strings = c(".", "NA"), stringsAsFactors = FALSE)
  names(x)[1:2] <- c("date", "level")
  x$date <- as.Date(x$date); x$level <- as.numeric(x$level)
  x <- x[is.finite(x$level), ]
  x$asset <- asset; x$series <- series
  x
}
market <- do.call(rbind, Map(read_fred, fred_files, names(fred), unname(fred)))
market <- do.call(rbind, lapply(split(market, market$asset), function(x) {
  x <- x[order(x$date), ]
  x$return <- if (x$asset[1] == "RATES") c(NA, -7 * diff(x$level) / 100) else c(NA, diff(log(x$level)))
  x$carry_proxy <- if (x$asset[1] == "RATES") x$level / 100 else c(NA, rep(NA, nrow(x) - 1L))
  x$valuation_proxy <- if (nrow(x) >= 252) as.numeric(x$level / stats::filter(x$level, rep(1 / 252, 252), sides = 1) - 1) else NA_real_
  x$published_at <- format(as.POSIXct(x$date, tz = "UTC") + 23 * 3600, tz = "UTC", usetz = TRUE)
  x$adv <- c(EQ = 1e9, RATES = 5e8, FX = 5e8, CMDTY = 2e8)[x$asset[1]]
  x
}))
rownames(market) <- NULL
write.csv(market, file.path("data/interim", paste0(interim_prefix, "multi_asset_daily.csv")), row.names = FALSE)

manifest <- data.frame(
  dataset = c("NESO historic demand", "NESO day-ahead forecast", "Open-Meteo previous-runs day-1 forecast", paste("FRED", unname(fred))),
  source = c(package_url, forecast_url, "https://previous-runs-api.open-meteo.com/v1/forecast",
             paste0("https://fred.stlouisfed.org/series/", unname(fred))),
  license = c("NESO Open Data Licence", "NESO Open Data Licence", "CC BY 4.0", rep("Source-specific; citation retained", length(fred))),
  retrieved_at = retrieved_at,
  snapshot_start = as.character(cutoff_start), snapshot_end = as.character(cutoff_end),
  stringsAsFactors = FALSE
)
if (nzchar(tag)) {
  files <- list.files(raw_dir, pattern = "[.](csv|json)$", full.names = TRUE)
  files <- files[basename(files) != "real_data_manifest.csv" & basename(files) != "file_hashes_md5.csv"]
  write.csv(data.frame(file = basename(files), md5 = unname(tools::md5sum(files)), bytes = file.size(files)),
            file.path(raw_dir, "file_hashes_md5.csv"), row.names = FALSE)
} else {
  # v1 behaviour unchanged: the frozen manifest keeps its original retrieval timestamp.
  if (!file.exists(manifest_path)) write.csv(manifest, manifest_path, row.names = FALSE)
}
if (nzchar(tag)) write.csv(manifest, manifest_path, row.names = FALSE)
cat(sprintf("Real snapshot ready: %d energy days and %d market observations.\n", nrow(energy), nrow(market)))
