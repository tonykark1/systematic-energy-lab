#!/usr/bin/env Rscript

args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
script_path <- if (length(file_arg)) sub("^--file=", "", file_arg[[1L]]) else "scripts/generate_sample_data.R"
root <- normalizePath(file.path(dirname(script_path), ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "DESCRIPTION"))) root <- normalizePath(".", mustWork = TRUE)
out_dir <- file.path(root, "data", "raw", "sample")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

set.seed(20260801)

all_dates <- seq.Date(as.Date("2017-01-01"), by = "day", length.out = 1700)
business_dates <- all_dates[as.POSIXlt(all_dates)$wday %in% 1:5][seq_len(1200)]
n <- length(business_dates)
assets <- c("EQ", "RATES", "FX", "CMDTY")
common <- stats::filter(rnorm(n, 0, 0.006), 0.15, method = "recursive")
common <- as.numeric(common)
rows <- vector("list", length(assets))
for (j in seq_along(assets)) {
  idio <- stats::filter(rnorm(n, 0, c(0.009, 0.005, 0.004, 0.010)[j]),
                        c(0.05, -0.03, 0.02, 0.08)[j], method = "recursive")
  regime <- sin(2 * pi * seq_len(n) / c(260, 420, 310, 190)[j])
  ret <- c(0.8, -0.2, -0.1, 0.5)[j] * common + as.numeric(idio) + 0.00012 * regime
  carry <- 0.01 * regime + stats::filter(rnorm(n, 0, 0.003), 0.95, method = "recursive")
  valuation <- stats::filter(ret, 0.98, method = "recursive")
  rows[[j]] <- data.frame(
    date = business_dates,
    asset = assets[j],
    return = round(ret, 10),
    carry_proxy = round(as.numeric(carry), 10),
    valuation_proxy = round(as.numeric(valuation), 10),
    adv = round(exp(log(c(1.5e8, 1.2e8, 2.0e8, 8.0e7)[j]) + rnorm(n, 0, 0.15)), 2),
    published_at = paste0(business_dates, " 22:00:00"),
    stringsAsFactors = FALSE
  )
}
multi <- do.call(rbind, rows)
multi <- multi[order(multi$date, multi$asset), ]
write.csv(multi, file.path(out_dir, "multi_asset_daily.csv"), row.names = FALSE, quote = FALSE)

dates <- seq.Date(as.Date("2019-01-01"), as.Date("2022-12-31"), by = "day")
n <- length(dates)
doy <- as.POSIXlt(dates)$yday + 1
dow <- as.POSIXlt(dates)$wday
temp <- 16 + 11 * sin(2 * pi * (doy - 172) / 365.25) + rnorm(n, 0, 2.2)
temp_next <- c(temp[-1], temp[n]) + rnorm(n, 0, 1.4)
gas <- 22 + as.numeric(stats::filter(rnorm(n, 0, 0.55), 0.97, method = "recursive"))
gas <- pmax(gas, 5)
weekday <- ifelse(dow %in% c(0, 6), -750, 0)
heating <- pmax(15 - temp, 0) * 150
cooling <- pmax(temp - 22, 0) * 190
load <- 8300 + weekday + heating + cooling + 140 * sin(2 * pi * doy / 365.25) + rnorm(n, 0, 260)
scarcity <- pmax(load - stats::quantile(load, 0.90), 0)
price <- 22 + 0.0032 * load + 0.45 * gas + 0.018 * scarcity + rnorm(n, 0, 4)
energy <- data.frame(
  date = dates,
  load_mwh = round(load, 3),
  temp_forecast_next_day = round(temp_next, 3),
  gas_price = round(gas, 3),
  price = round(pmax(price, 1), 3),
  stringsAsFactors = FALSE
)
write.csv(energy, file.path(out_dir, "energy_daily.csv"), row.names = FALSE, quote = FALSE)

multi_hash <- unname(tools::sha256sum(file.path(out_dir, "multi_asset_daily.csv")))
energy_hash <- unname(tools::sha256sum(file.path(out_dir, "energy_daily.csv")))
manifest_path <- file.path(root, "data", "raw", "data_manifest.yml")
manifest <- readLines(manifest_path, warn = FALSE)
hash_lines <- grep("    sha256:", manifest)
if (length(hash_lines) == 2L) {
  manifest[hash_lines] <- paste0("    sha256: ", c(multi_hash, energy_hash))
  writeLines(manifest, manifest_path)
}
cat(sprintf("Generated %d multi-asset rows and %d energy rows.\n", nrow(multi), nrow(energy)))

