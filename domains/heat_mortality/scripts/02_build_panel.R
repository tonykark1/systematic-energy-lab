#!/usr/bin/env Rscript
# Heat-mortality domain: raw JSON -> frozen processed snapshot (CSV) + SHA-256 manifest.
# Outputs (data/processed/):
#   deaths_weekly.csv      geo, country, iso_year, iso_week, week_start (Monday), deaths, provisional
#   population.csv         geo, year, population (1 January)
#   era5_daily.csv         geo, date, tmean, tmax            (realised exposure, ERA5, local days)
#   forecast_daily.csv     geo, date, lead (1..7 days), tmean_fc, tmax_fc, tmean_day0, tmax_day0
#   release_lag.csv        country, last_week_published, snapshot_date, lag_weeks
#   MANIFEST.sha256 / manifest.yml
suppressPackageStartupMessages(library(jsonlite))
args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
here <- if (length(file_arg)) dirname(normalizePath(sub("^--file=", "", file_arg[[1L]]))) else "domains/heat_mortality/scripts"
dom <- normalizePath(file.path(here, ".."))
raw <- file.path(dom, "data", "raw"); out <- file.path(dom, "data", "processed")
dir.create(out, recursive = TRUE, showWarnings = FALSE)
regions <- read.csv(file.path(dom, "data", "regions.csv"), stringsAsFactors = FALSE)

jsonstat_long <- function(path) {
  d <- fromJSON(path, simplifyVector = FALSE)
  ids <- unlist(d$id); size <- unlist(d$size)
  cats <- lapply(ids, function(k) { ix <- unlist(d$dimension[[k]]$category$index); names(sort(ix)) })
  names(cats) <- ids
  keys <- as.integer(names(d$value)); vals <- as.numeric(unlist(d$value))
  st <- d$status; stat <- rep("", length(keys))
  if (length(st)) { m <- match(as.character(keys), names(st)); stat[!is.na(m)] <- unlist(st)[m[!is.na(m)]] }
  # row-major decoding of the flat index
  res <- data.frame(value = vals, status = stat, stringsAsFactors = FALSE)
  rem <- keys
  for (j in rev(seq_along(ids))) { res[[ids[j]]] <- cats[[j]][rem %% size[j] + 1L]; rem <- rem %/% size[j] }
  attr(res, "updated") <- d$updated
  res
}
iso_monday <- function(y, w) {  # Monday of ISO week w in ISO year y
  jan4 <- as.Date(sprintf("%d-01-04", y)); wd <- as.integer(format(jan4, "%u"))
  jan4 - (wd - 1L) + 7L * (w - 1L)
}

# ---------------------------------------------------------------- deaths
d <- jsonstat_long(file.path(raw, "eurostat_demo_r_mwk2_ts.json"))
updated <- attr(d, "updated")
d$iso_year <- as.integer(substr(d$time, 1, 4)); d$iso_week <- as.integer(substr(d$time, 7, 8))
d <- d[d$iso_week <= 53, ]
# Portugal: the NUTS 2024 split (PT16/17/18 -> PT19/1A/1B/1C/1D) covers the same territory, so the
# sum is a consistent series 2010-2026 ("PTXC").
pt_old <- c("PT16", "PT17", "PT18"); pt_new <- c("PT19", "PT1A", "PT1B", "PT1C", "PT1D")
ptx <- d[d$geo %in% c(pt_old, pt_new), ]
ptx$grp <- ifelse(ptx$geo %in% pt_old, "old", "new")
agg <- aggregate(value ~ time + iso_year + iso_week + grp, ptx, sum)
cnt <- aggregate(value ~ time + grp, ptx, length)
agg <- merge(agg, setNames(cnt, c("time", "grp", "n")))
agg <- agg[(agg$grp == "old" & agg$n == 3) | (agg$grp == "new" & agg$n == 5), ]
agg <- agg[!duplicated(agg$time), ]  # one complete set per week
pst <- aggregate(status ~ time, ptx, function(s) if (any(s == "p")) "p" else "")
agg <- merge(agg, pst)
ptxc <- data.frame(value = agg$value, status = agg$status, time = agg$time, geo = "PTXC",
                   iso_year = agg$iso_year, iso_week = agg$iso_week)
d <- rbind(d[d$geo %in% regions$geo, c("value", "status", "time", "geo", "iso_year", "iso_week")], ptxc)
deaths <- data.frame(geo = d$geo, country = substr(d$geo, 1, 2), iso_year = d$iso_year,
                     iso_week = d$iso_week, week_start = iso_monday(d$iso_year, d$iso_week),
                     deaths = d$value, provisional = as.integer(d$status == "p"))
deaths <- deaths[order(deaths$geo, deaths$week_start), ]
write.csv(deaths, file.path(out, "deaths_weekly.csv"), row.names = FALSE)

snap <- as.Date(substr(updated, 1, 10))
lag <- do.call(rbind, lapply(split(deaths, deaths$country), function(z) {
  last <- max(z$week_start)
  data.frame(country = z$country[1], last_week_published = format(last),
             snapshot_date = format(snap), eurostat_updated = updated,
             lag_days = as.integer(snap - (last + 6)),
             lag_weeks = as.integer(floor(as.numeric(snap - (last + 6)) / 7)) + 1L)
}))
write.csv(lag, file.path(out, "release_lag.csv"), row.names = FALSE)

# ---------------------------------------------------------------- population
p <- jsonstat_long(file.path(raw, "eurostat_demo_r_d2jan.json"))
p$year <- as.integer(p$time)
pp <- p[p$geo %in% c(regions$geo, pt_old, pt_new), c("geo", "year", "value")]
px <- aggregate(value ~ year, pp[pp$geo %in% pt_old, ], sum); px2 <- aggregate(value ~ year, pp[pp$geo %in% pt_new, ], sum)
px <- merge(px, px2, by = "year", all = TRUE); px$value <- ifelse(is.na(px$value.y), px$value.x, px$value.y)
pop <- rbind(pp[pp$geo %in% regions$geo, ], data.frame(geo = "PTXC", year = px$year, value = px$value))
names(pop)[3] <- "population"
write.csv(pop[order(pop$geo, pop$year), ], file.path(out, "population.csv"), row.names = FALSE)

# ---------------------------------------------------------------- NOAA GSOD (realised exposure)
st <- read.csv(file.path(dom, "data", "stations.csv"), colClasses = c(station = "character"))
gs_files <- list.files(raw, "^gsod_\\d{4}_\\d+\\.csv$", full.names = TRUE)
gs_files <- gs_files[sub("^gsod_\\d{4}_(\\d+)\\.csv$", "\\1", basename(gs_files)) %in% st$station]
gs <- do.call(rbind, lapply(gs_files, function(f) {
  x <- read.csv(f, colClasses = "character")
  data.frame(station = x$STATION, date = x$DATE, tmean = as.numeric(x$TEMP),
             n_obs = as.integer(x$TEMP_ATTRIBUTES), tmax = as.numeric(x$MAX))
}))
gs$tmean[gs$tmean > 9000 | gs$n_obs < 4] <- NA; gs$tmax[gs$tmax > 9000] <- NA
gs$tmean <- round((gs$tmean - 32) * 5 / 9, 2); gs$tmax <- round((gs$tmax - 32) * 5 / 9, 2)
gs <- merge(st[, c("geo", "station")], gs, by = "station")
gs <- gs[order(gs$geo, gs$date), c("geo", "station", "date", "tmean", "tmax", "n_obs")]
gs <- gs[substr(gs$date, 6, 7) %in% sprintf("%02d", 5:9), ]   # summer months only (all the analysis uses)
write.csv(gs, file.path(out, "gsod_daily.csv"), row.names = FALSE)

# ---------------------------------------------------------------- Open-Meteo
geo_of <- function(f) sub("^.*_\\d{4}_([A-Z0-9]+)\\.json$", "\\1", f)
read_om <- function(f) list(list(geo = geo_of(f), x = fromJSON(f, simplifyVector = FALSE)))
era_files <- sort(list.files(raw, "^era5_\\d{4}_[A-Z0-9]+\\.json$", full.names = TRUE))
era <- do.call(rbind, lapply(era_files, function(f) {
  do.call(rbind, lapply(read_om(f), function(e) data.frame(
    geo = e$geo, date = unlist(e$x$daily$time),
    tmean = as.numeric(sapply(e$x$daily$temperature_2m_mean, function(v) if (is.null(v)) NA else v)),
    tmax = as.numeric(sapply(e$x$daily$temperature_2m_max, function(v) if (is.null(v)) NA else v)))))
}))
if (!is.null(era)) write.csv(era[order(era$geo, era$date), ], file.path(out, "era5_daily.csv"), row.names = FALSE)

num <- function(v) as.numeric(vapply(v, function(z) if (is.null(z)) NA_real_ else z, 0))
fc_files <- sort(list.files(raw, "^prevruns_\\d{4}_[A-Z0-9]+\\.json$", full.names = TRUE))
fc <- do.call(rbind, lapply(fc_files, function(f) {
  do.call(rbind, lapply(read_om(f), function(e) {
    h <- e$x$hourly; day <- substr(unlist(h$time), 1, 10)
    t0 <- num(h$temperature_2m)
    do.call(rbind, lapply(1:7, function(k) {
      v <- num(h[[paste0("temperature_2m_previous_day", k)]])
      ag <- function(fun, x) tapply(x, day, function(z) if (sum(is.finite(z)) >= 20) fun(z, na.rm = TRUE) else NA_real_)
      data.frame(geo = e$geo, date = sort(unique(day)), lead = k,
                 tmean_fc = as.vector(ag(mean, v)), tmax_fc = as.vector(ag(max, v)),
                 tmean_day0 = as.vector(ag(mean, t0)), tmax_day0 = as.vector(ag(max, t0)))
    }))
  }))
}))
if (!is.null(fc)) for (k in c("tmean_fc", "tmax_fc", "tmean_day0", "tmax_day0")) fc[[k]] <- round(fc[[k]], 2)
if (!is.null(fc)) write.csv(fc[order(fc$geo, fc$date, fc$lead), ], file.path(out, "forecast_daily.csv"), row.names = FALSE)

# ---------------------------------------------------------------- manifest
files <- sort(list.files(out, "\\.csv$", full.names = TRUE))
sha256 <- function(f) if (exists("sha256sum", asNamespace("tools"))) unname(tools::sha256sum(f)) else sub(" .*", "", system2("sha256sum", shQuote(f), stdout = TRUE))
sha <- vapply(files, sha256, "")
rows <- vapply(files, function(f) length(readLines(f)) - 1L, 0L)
writeLines(paste(sha, basename(files)), file.path(out, "MANIFEST.sha256"))
yml <- c(sprintf('snapshot_version: "heat-mortality-%s"', format(snap)),
         sprintf('eurostat_updated: "%s"', updated),
         sprintf('retrieved_at: "%s"', readLines(file.path(raw, "retrieved_at.txt"))[1]),
         "licence: Eurostat (reuse permitted with attribution); Open-Meteo CC BY 4.0",
         "generator: domains/heat_mortality/scripts/01_download.R + 02_build_panel.R", "files:",
         unlist(Map(function(f, s, r) c(sprintf("  - path: domains/heat_mortality/data/processed/%s", basename(f)),
                                        sprintf("    sha256: %s", s), sprintf("    rows: %d", r)), files, sha, rows)))
writeLines(yml, file.path(out, "manifest.yml"))
print(lag); cat("rows:", rows, "\n")
