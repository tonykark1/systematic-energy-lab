#!/usr/bin/env Rscript

args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
script_path <- if (length(file_arg)) sub("^--file=", "", file_arg[[1L]]) else "scripts/run_eda.R"
root <- normalizePath(file.path(dirname(script_path), ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "DESCRIPTION"))) root <- normalizePath(".", mustWork = TRUE)
old <- setwd(root)
on.exit(setwd(old), add = TRUE)

source("R/utils.R")
source("R/point_in_time.R")
source("R/features.R")
source("R/data_integrity.R")

set.seed(20260801)
table_dir <- file.path("outputs", "eda")
figure_dir <- file.path("reports", "synthetic", "figures", "eda")
dir.create(table_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(figure_dir, recursive = TRUE, showWarnings = FALSE)

palette <- c(navy = "#16324F", blue = "#246BCE", teal = "#17A398",
             orange = "#F59E0B", red = "#D64550", gray = "#8993A4",
             light = "#E8EEF5")
asset_colors <- c(EQ = palette[["blue"]], RATES = palette[["teal"]],
                  FX = palette[["orange"]], CMDTY = palette[["red"]])

finite_missing <- function(x) {
  if (is.numeric(x)) sum(!is.finite(x)) else sum(is.na(x) | trimws(as.character(x)) == "")
}

skewness <- function(x) {
  x <- x[is.finite(x)]
  if (length(x) < 3L || stats::sd(x) == 0) return(NA_real_)
  mean((x - mean(x))^3) / stats::sd(x)^3
}

excess_kurtosis <- function(x) {
  x <- x[is.finite(x)]
  if (length(x) < 4L || stats::sd(x) == 0) return(NA_real_)
  mean((x - mean(x))^4) / stats::sd(x)^4 - 3
}

safe_cor <- function(x, y) stats::cor(x, y, use = "complete.obs")

save_csv <- function(x, name) {
  write.csv(x, file.path(table_dir, name), row.names = FALSE, na = "")
}

draw_correlation <- function(matrix, title, path) {
  matrix <- as.matrix(matrix)
  n <- ncol(matrix)
  png(path, 1300, 1050, res = 150, bg = "white")
  par(mar = c(7, 7, 3, 2), family = "sans")
  colors <- grDevices::colorRampPalette(c("#B2182B", "#F7F7F7", "#2166AC"))(101)
  image(seq_len(n), seq_len(n), t(matrix[n:1, , drop = FALSE]), zlim = c(-1, 1),
        col = colors, axes = FALSE, xlab = "", ylab = "", main = title)
  axis(1, at = seq_len(n), labels = colnames(matrix), las = 2, tick = FALSE)
  axis(2, at = seq_len(n), labels = rev(rownames(matrix)), las = 2, tick = FALSE)
  for (i in seq_len(n)) for (j in seq_len(n)) {
    value <- matrix[n - j + 1L, i]
    text(i, j, sprintf("%.2f", value), col = if (abs(value) > 0.55) "white" else palette[["navy"]], cex = 1.05)
  }
  box()
  dev.off()
}

multi <- read.csv("data/raw/sample/multi_asset_daily.csv", stringsAsFactors = FALSE)
energy <- read.csv("data/raw/sample/energy_daily.csv", stringsAsFactors = FALSE)
multi$date <- as.Date(multi$date)
energy$date <- as.Date(energy$date)
multi$published_at <- as.POSIXct(multi$published_at, tz = "UTC")
integrity <- verify_data_manifest(".")

# Data quality and temporal coverage -----------------------------------------
multi_key_duplicates <- sum(duplicated(multi[c("date", "asset")]))
energy_date_duplicates <- sum(duplicated(energy$date))
energy_gap_days <- as.integer(diff(energy$date))
multi_counts <- table(multi$asset)
quality <- data.frame(
  dataset = c("manifest", rep("multi_asset", 7), rep("energy", 7)),
  check = c(
    "sha256_verified",
    "rows", "unique_dates", "key_duplicates", "missing_or_nonfinite_cells",
    "balanced_asset_panel", "publication_timestamps_present", "publication_after_observation",
    "rows", "unique_dates", "date_duplicates", "missing_or_nonfinite_cells",
    "daily_calendar_complete", "positive_load", "positive_price"
  ),
  observed = c(
    as.character(all(integrity$verified)),
    nrow(multi), length(unique(multi$date)), multi_key_duplicates,
    sum(vapply(multi, finite_missing, numeric(1))),
    as.character(length(unique(as.integer(multi_counts))) == 1L),
    sum(is.na(multi$published_at)),
    as.character(all(as.Date(multi$published_at) >= multi$date)),
    nrow(energy), length(unique(energy$date)), energy_date_duplicates,
    sum(vapply(energy, finite_missing, numeric(1))),
    as.character(all(energy_gap_days == 1L)),
    sum(energy$load_mwh <= 0), sum(energy$price <= 0)
  ),
  expected = c("TRUE", "4800", "1200", "0", "0", "TRUE", "0", "TRUE",
               "1461", "1461", "0", "0", "TRUE", "0", "0"),
  stringsAsFactors = FALSE
)
quality$status <- ifelse(quality$observed == quality$expected, "pass", "review")
save_csv(quality, "data_quality.csv")
if (any(quality$status != "pass")) stop("EDA data-quality gate failed; inspect outputs/eda/data_quality.csv")

# Chronological segments are descriptive labels only; the protocol stays frozen.
multi_cut <- sort(unique(multi$date))[floor(0.80 * length(unique(multi$date)))]
energy_cut <- energy$date[floor(0.80 * nrow(energy))]
multi$segment <- ifelse(multi$date <= multi_cut, "development", "final_holdout")
energy$segment <- ifelse(energy$date <= energy_cut, "development", "final_holdout")

# Multi-asset summaries ------------------------------------------------------
multi_groups <- split(multi, list(multi$asset, multi$segment), drop = TRUE)
multi_summary <- do.call(rbind, lapply(multi_groups, function(z) {
  x <- z$return
  data.frame(
    asset = z$asset[[1L]], segment = z$segment[[1L]], observations = length(x),
    start = min(z$date), end = max(z$date),
    annualized_mean_return = mean(x) * 252,
    annualized_volatility = stats::sd(x) * sqrt(252),
    sharpe_unscaled = annualized_sharpe(x), skewness = skewness(x),
    excess_kurtosis = excess_kurtosis(x),
    minimum = min(x), q01 = unname(stats::quantile(x, 0.01)),
    median = stats::median(x), q99 = unname(stats::quantile(x, 0.99)), maximum = max(x),
    positive_day_fraction = mean(x > 0), median_adv = stats::median(z$adv)
  )
}))
rownames(multi_summary) <- NULL
save_csv(multi_summary, "multi_asset_summary.csv")

wide <- reshape(multi[, c("date", "asset", "return")], idvar = "date", timevar = "asset", direction = "wide")
wide <- wide[order(wide$date), ]
return_matrix <- as.matrix(wide[, -1, drop = FALSE])
colnames(return_matrix) <- sub("return\\.", "", colnames(return_matrix))
asset_cor <- stats::cor(return_matrix, use = "pairwise.complete.obs")
save_csv(data.frame(asset = rownames(asset_cor), asset_cor, check.names = FALSE), "multi_asset_correlations.csv")

multi_diagnostics <- do.call(rbind, lapply(split(multi, multi$asset), function(z) {
  z <- z[order(z$date), ]
  data.frame(
    asset = z$asset[[1L]],
    return_acf_1 = safe_cor(head(z$return, -1), tail(z$return, -1)),
    return_acf_5 = safe_cor(head(z$return, -5), tail(z$return, -5)),
    return_acf_20 = safe_cor(head(z$return, -20), tail(z$return, -20)),
    carry_vs_next_return = safe_cor(head(z$carry_proxy, -1), tail(z$return, -1)),
    valuation_vs_next_return = safe_cor(head(z$valuation_proxy, -1), tail(z$return, -1)),
    adv_return_abs_correlation = safe_cor(z$adv, abs(z$return))
  )
}))
rownames(multi_diagnostics) <- NULL
save_csv(multi_diagnostics, "multi_asset_diagnostics.csv")

multi_yearly <- do.call(rbind, lapply(split(multi, list(multi$asset, format(multi$date, "%Y"))), function(z) {
  data.frame(asset = z$asset[[1L]], year = format(z$date[[1L]], "%Y"), observations = nrow(z),
             annualized_return = mean(z$return) * 252,
             annualized_volatility = stats::sd(z$return) * sqrt(252),
             worst_day = min(z$return), best_day = max(z$return))
}))
rownames(multi_yearly) <- NULL
save_csv(multi_yearly, "multi_asset_yearly.csv")

multi_extremes <- do.call(rbind, lapply(split(multi, multi$asset), function(z) {
  z <- z[order(abs(z$return), decreasing = TRUE), ]
  head(z[, c("date", "asset", "return", "adv", "segment")], 10)
}))
rownames(multi_extremes) <- NULL
save_csv(multi_extremes, "multi_asset_extremes.csv")

# Energy summaries and physical-driver diagnostics --------------------------
energy_variables <- c("load_mwh", "temp_forecast_next_day", "gas_price", "price")
energy_summary <- do.call(rbind, lapply(split(energy, energy$segment), function(z) {
  do.call(rbind, lapply(energy_variables, function(nm) {
    x <- z[[nm]]
    data.frame(segment = z$segment[[1L]], variable = nm, observations = length(x),
               mean = mean(x), sd = stats::sd(x), minimum = min(x),
               q01 = unname(stats::quantile(x, 0.01)), median = stats::median(x),
               q99 = unname(stats::quantile(x, 0.99)), maximum = max(x),
               skewness = skewness(x), excess_kurtosis = excess_kurtosis(x))
  }))
}))
rownames(energy_summary) <- NULL
save_csv(energy_summary, "energy_summary.csv")

energy_cor <- stats::cor(energy[, energy_variables], use = "pairwise.complete.obs")
save_csv(data.frame(variable = rownames(energy_cor), energy_cor, check.names = FALSE), "energy_correlations.csv")

energy$month <- factor(month.abb[as.integer(format(energy$date, "%m"))], levels = month.abb)
dow_levels <- c("Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat")
energy$weekday <- factor(dow_levels[as.POSIXlt(energy$date)$wday + 1L], levels = dow_levels)
monthly <- do.call(rbind, lapply(split(energy, energy$month), function(z) {
  data.frame(group_type = "month", group = as.character(z$month[[1L]]), observations = nrow(z),
             mean_load = mean(z$load_mwh), sd_load = stats::sd(z$load_mwh),
             mean_price = mean(z$price), mean_temperature = mean(z$temp_forecast_next_day),
             mean_gas = mean(z$gas_price))
}))
weekday <- do.call(rbind, lapply(split(energy, energy$weekday), function(z) {
  data.frame(group_type = "weekday", group = as.character(z$weekday[[1L]]), observations = nrow(z),
             mean_load = mean(z$load_mwh), sd_load = stats::sd(z$load_mwh),
             mean_price = mean(z$price), mean_temperature = mean(z$temp_forecast_next_day),
             mean_gas = mean(z$gas_price))
}))
energy_seasonality <- rbind(monthly, weekday)
rownames(energy_seasonality) <- NULL
save_csv(energy_seasonality, "energy_seasonality.csv")

temperature_breaks <- c(-Inf, 5, 10, 15, 20, 25, Inf)
energy$temp_band <- cut(energy$temp_forecast_next_day, breaks = temperature_breaks,
                        labels = c("<5", "5-10", "10-15", "15-20", "20-25", ">=25"), right = FALSE)
temperature_response <- do.call(rbind, lapply(split(energy, energy$temp_band), function(z) {
  data.frame(temp_band = as.character(z$temp_band[[1L]]), observations = nrow(z),
             mean_temperature = mean(z$temp_forecast_next_day), mean_load = mean(z$load_mwh),
             mean_price = mean(z$price), peak_load_fraction = mean(z$load_mwh > stats::quantile(energy$load_mwh, 0.90)))
}))
rownames(temperature_response) <- NULL
save_csv(temperature_response, "energy_temperature_response.csv")

energy_diagnostics <- data.frame(
  relationship = c("load_price", "gas_price", "temperature_load_linear",
                   "load_acf_1", "load_acf_7", "price_acf_1", "price_acf_7"),
  value = c(
    safe_cor(energy$load_mwh, energy$price),
    safe_cor(energy$gas_price, energy$price),
    safe_cor(energy$temp_forecast_next_day, energy$load_mwh),
    safe_cor(head(energy$load_mwh, -1), tail(energy$load_mwh, -1)),
    safe_cor(head(energy$load_mwh, -7), tail(energy$load_mwh, -7)),
    safe_cor(head(energy$price, -1), tail(energy$price, -1)),
    safe_cor(head(energy$price, -7), tail(energy$price, -7))
  )
)
save_csv(energy_diagnostics, "energy_diagnostics.csv")

energy_extremes <- rbind(
  cbind(extreme = "highest_load", head(energy[order(energy$load_mwh, decreasing = TRUE),
                                                c("date", "load_mwh", "temp_forecast_next_day", "gas_price", "price", "segment")], 10)),
  cbind(extreme = "highest_price", head(energy[order(energy$price, decreasing = TRUE),
                                                 c("date", "load_mwh", "temp_forecast_next_day", "gas_price", "price", "segment")], 10))
)
rownames(energy_extremes) <- NULL
save_csv(energy_extremes, "energy_extremes.csv")

# Charts ---------------------------------------------------------------------
png(file.path(figure_dir, "01-multi-asset-cumulative.png"), 1700, 950, res = 160, bg = "white")
par(mar = c(4.5, 5, 2.5, 1), las = 1, family = "sans")
cumulative <- apply(return_matrix, 2, function(x) cumprod(1 + x))
matplot(wide$date, cumulative, type = "l", lty = 1, lwd = 2,
        col = asset_colors[colnames(cumulative)], xlab = "", ylab = "Growth of 1",
        main = "Synthetic proxy cumulative returns")
abline(v = multi_cut, lty = 2, col = palette[["gray"]])
grid(col = palette[["light"]])
legend("topleft", legend = colnames(cumulative), col = asset_colors[colnames(cumulative)],
       lty = 1, lwd = 2, bty = "n", horiz = TRUE)
plot_bounds <- par("usr")
text(multi_cut, plot_bounds[[4]] - 0.035 * diff(plot_bounds[3:4]), " holdout",
     pos = 4, col = palette[["gray"]], cex = 0.8)
dev.off()

png(file.path(figure_dir, "02-multi-asset-distributions.png"), 1700, 1100, res = 160, bg = "white")
par(mfrow = c(2, 2), mar = c(4, 4.5, 3, 1), las = 1, family = "sans")
for (asset in names(split(multi, multi$asset))) {
  x <- multi$return[multi$asset == asset]
  hist(x * 100, breaks = 45, probability = TRUE, col = adjustcolor(asset_colors[[asset]], 0.55),
       border = "white", main = asset, xlab = "Daily return (%)", ylab = "Density")
  lines(stats::density(x * 100), col = asset_colors[[asset]], lwd = 2)
  abline(v = 0, col = palette[["navy"]], lty = 2)
}
dev.off()

draw_correlation(asset_cor, "Daily return correlation", file.path(figure_dir, "03-multi-asset-correlation.png"))

png(file.path(figure_dir, "04-multi-asset-rolling-volatility.png"), 1700, 1100, res = 160, bg = "white")
par(mfrow = c(2, 2), mar = c(4, 4.5, 3, 1), las = 1, family = "sans")
for (asset in names(split(multi, multi$asset))) {
  z <- multi[multi$asset == asset, ]
  vol <- rolling_sd(z$return, 63, min_obs = 42) * sqrt(252) * 100
  plot(z$date, vol, type = "l", col = asset_colors[[asset]], lwd = 1.7,
       main = asset, xlab = "", ylab = "Annualized volatility (%)")
  abline(v = multi_cut, lty = 2, col = palette[["gray"]])
  grid(col = palette[["light"]])
}
dev.off()

png(file.path(figure_dir, "05-energy-time-series.png"), 1700, 1150, res = 160, bg = "white")
par(mfrow = c(2, 1), mar = c(4, 5, 3, 1), las = 1, family = "sans")
plot(energy$date, energy$load_mwh, type = "l", col = palette[["blue"]], lwd = 1.2,
     xlab = "", ylab = "Load (MWh)", main = "Daily load")
abline(v = energy_cut, lty = 2, col = palette[["gray"]]); grid(col = palette[["light"]])
plot(energy$date, energy$price, type = "l", col = palette[["orange"]], lwd = 1.2,
     xlab = "", ylab = "Day-ahead price", main = "Daily price")
abline(v = energy_cut, lty = 2, col = palette[["gray"]]); grid(col = palette[["light"]])
dev.off()

png(file.path(figure_dir, "06-energy-distributions.png"), 1700, 1100, res = 160, bg = "white")
par(mfrow = c(2, 2), mar = c(4, 4.5, 3, 1), las = 1, family = "sans")
energy_labels <- c(load_mwh = "Load (MWh)", temp_forecast_next_day = "Temperature forecast",
                   gas_price = "Gas price", price = "Day-ahead price")
for (nm in energy_variables) {
  hist(energy[[nm]], breaks = 45, probability = TRUE, col = adjustcolor(palette[["teal"]], 0.55),
       border = "white", main = energy_labels[[nm]], xlab = energy_labels[[nm]], ylab = "Density")
  lines(stats::density(energy[[nm]]), col = palette[["navy"]], lwd = 2)
}
dev.off()

png(file.path(figure_dir, "07-energy-seasonality.png"), 1700, 1100, res = 160, bg = "white")
par(mfrow = c(2, 2), mar = c(5, 5, 3, 1), las = 1, family = "sans")
month_rows <- monthly[match(month.abb, monthly$group), ]
weekday_rows <- weekday[match(dow_levels, weekday$group), ]
plot(seq_len(12), month_rows$mean_load, type = "b", pch = 19, col = palette[["blue"]],
     axes = FALSE, xlab = "Month", ylab = "Mean load (MWh)", main = "Monthly load")
axis(1, 1:12, month.abb, las = 2); axis(2, las = 1); box(); grid(col = palette[["light"]])
plot(seq_len(12), month_rows$mean_price, type = "b", pch = 19, col = palette[["orange"]],
     axes = FALSE, xlab = "Month", ylab = "Mean price", main = "Monthly price")
axis(1, 1:12, month.abb, las = 2); axis(2, las = 1); box(); grid(col = palette[["light"]])
barplot(weekday_rows$mean_load, names.arg = dow_levels, col = palette[["blue"]], border = NA,
        ylab = "Mean load (MWh)", main = "Weekday load")
barplot(weekday_rows$mean_price, names.arg = dow_levels, col = palette[["orange"]], border = NA,
        ylab = "Mean price", main = "Weekday price")
dev.off()

png(file.path(figure_dir, "08-energy-relationships.png"), 1700, 1100, res = 160, bg = "white")
par(mfrow = c(2, 2), mar = c(4.5, 5, 3, 1), las = 1, family = "sans")
plot(energy$temp_forecast_next_day, energy$load_mwh, pch = 16, cex = 0.45,
     col = adjustcolor(palette[["blue"]], 0.28), xlab = "Next-day temperature forecast",
     ylab = "Load (MWh)", main = "Nonlinear weather-load response")
lines(stats::lowess(energy$temp_forecast_next_day, energy$load_mwh, f = 0.20), col = palette[["red"]], lwd = 3)
plot(energy$load_mwh, energy$price, pch = 16, cex = 0.45,
     col = adjustcolor(palette[["orange"]], 0.28), xlab = "Load (MWh)",
     ylab = "Price", main = "Load and scarcity pricing")
lines(stats::lowess(energy$load_mwh, energy$price, f = 0.25), col = palette[["red"]], lwd = 3)
plot(energy$gas_price, energy$price, pch = 16, cex = 0.45,
     col = adjustcolor(palette[["teal"]], 0.28), xlab = "Gas price",
     ylab = "Price", main = "Gas and day-ahead price")
lines(stats::lowess(energy$gas_price, energy$price, f = 0.25), col = palette[["navy"]], lwd = 3)
barplot(temperature_response$mean_load, names.arg = temperature_response$temp_band,
        col = palette[["blue"]], border = NA, xlab = "Temperature band",
        ylab = "Mean load (MWh)", main = "Mean load by temperature band")
dev.off()

png(file.path(figure_dir, "09-autocorrelation.png"), 1700, 1100, res = 160, bg = "white")
par(mfrow = c(2, 3), mar = c(4, 4, 3, 1), family = "sans")
for (asset in c("EQ", "RATES", "FX", "CMDTY")) {
  stats::acf(multi$return[multi$asset == asset], lag.max = 30, main = paste(asset, "return ACF"),
             col = asset_colors[[asset]])
}
stats::acf(energy$load_mwh, lag.max = 30, main = "Energy load ACF", col = palette[["blue"]])
stats::acf(energy$price, lag.max = 30, main = "Energy price ACF", col = palette[["orange"]])
dev.off()

# Generated EDA report -------------------------------------------------------
development_summary <- multi_summary[multi_summary$segment == "development", ]
highest_vol <- development_summary[which.max(development_summary$annualized_volatility), ]
highest_return <- development_summary[which.max(development_summary$annualized_mean_return), ]
off_diag <- asset_cor
diag(off_diag) <- NA_real_
max_pair <- which(abs(off_diag) == max(abs(off_diag), na.rm = TRUE), arr.ind = TRUE)[1, ]
max_pair_text <- sprintf("%s/%s (%.2f)", rownames(off_diag)[max_pair[[1L]]],
                         colnames(off_diag)[max_pair[[2L]]], off_diag[max_pair[[1L]], max_pair[[2L]]])
peak_month <- month_rows$group[[which.max(month_rows$mean_load)]]
quiet_month <- month_rows$group[[which.min(month_rows$mean_load)]]
peak_day <- energy[which.max(energy$load_mwh), ]
load_price_cor <- energy_diagnostics$value[energy_diagnostics$relationship == "load_price"]
gas_price_cor <- energy_diagnostics$value[energy_diagnostics$relationship == "gas_price"]
quality_pass <- sum(quality$status == "pass")

report <- c(
  "# Exploratory data analysis",
  "",
  "Generated from the immutable `2026-08-01-synthetic-v1` snapshot.",
  "",
  "> Governance note: this EDA is a post-freeze descriptive audit. Full-sample charts may",
  "> describe the already-evaluated holdout, but they must not be used to revise features,",
  "> hypotheses, thresholds, or model selection without registering a new experiment.",
  "",
  "## Executive findings",
  "",
  sprintf("- All %d automated data-quality checks passed; both SHA-256 hashes reconcile.", quality_pass),
  sprintf("- The multi-asset panel is balanced: %d assets x %d dates with no key duplicates or missing cells.",
          length(unique(multi$asset)), length(unique(multi$date))),
  sprintf("- In the development segment, %s has the highest annualized mean return (%.1f%%), while %s has the highest volatility (%.1f%%).",
          highest_return$asset, 100 * highest_return$annualized_mean_return,
          highest_vol$asset, 100 * highest_vol$annualized_volatility),
  sprintf("- Mean returns are regime-unstable: CMDTY rises from %.1f%% annualized in development to %.1f%% in holdout, while EQ moves from %.1f%% to %.1f%%; these synthetic shifts argue against extrapolating sample means.",
          100 * multi_summary$annualized_mean_return[multi_summary$asset == "CMDTY" & multi_summary$segment == "development"],
          100 * multi_summary$annualized_mean_return[multi_summary$asset == "CMDTY" & multi_summary$segment == "final_holdout"],
          100 * multi_summary$annualized_mean_return[multi_summary$asset == "EQ" & multi_summary$segment == "development"],
          100 * multi_summary$annualized_mean_return[multi_summary$asset == "EQ" & multi_summary$segment == "final_holdout"]),
  sprintf("- The largest absolute cross-asset return correlation is %s; diversification is present but not uniform.", max_pair_text),
  sprintf("- Energy load is strongly seasonal: mean load peaks in %s and is lowest in %s; weekends are visibly lower.", peak_month, quiet_month),
  sprintf("- The weather-load relationship is nonlinear (heating and cooling tails), so the simple linear temperature correlation is incomplete."),
  sprintf("- Load-price correlation is %.2f and gas-price correlation is %.2f, consistent with scarcity and marginal-fuel channels in the synthetic design.",
          load_price_cor, gas_price_cor),
  sprintf("- The maximum load observation is %.0f MWh on %s at a %.1f temperature forecast and %.1f price.",
          peak_day$load_mwh, peak_day$date, peak_day$temp_forecast_next_day, peak_day$price),
  "",
  "## Data quality and coverage",
  "",
  "The multi-asset snapshot has 4,800 rows from four liquid proxy classes. The energy",
  "snapshot has 1,461 consecutive daily rows. There are no missing/non-finite cells,",
  "duplicate keys, invalid non-positive load/price values, or manifest mismatches.",
  "",
  "Detailed evidence: `outputs/eda/data_quality.csv`.",
  "",
  "## Multi-asset EDA",
  "",
  "![Cumulative returns](figures/eda/01-multi-asset-cumulative.png)",
  "",
  "The dashed line marks the final chronological holdout. Divergent paths and changing",
  "risk regimes justify reporting subperiod dispersion rather than a single full-sample",
  "ratio.",
  "",
  "![Return distributions](figures/eda/02-multi-asset-distributions.png)",
  "",
  "![Return correlation](figures/eda/03-multi-asset-correlation.png)",
  "",
  "![Rolling volatility](figures/eda/04-multi-asset-rolling-volatility.png)",
  "",
  "The distribution and rolling-volatility panels support robust tail metrics and",
  "volatility scaling. Carry/value correlations with next-period return are reported as",
  "descriptive diagnostics only, not as evidence of a tradeable effect.",
  "",
  "Tables: `multi_asset_summary.csv`, `multi_asset_yearly.csv`,",
  "`multi_asset_diagnostics.csv`, and `multi_asset_extremes.csv` under `outputs/eda/`.",
  "",
  "## Energy EDA",
  "",
  "![Energy time series](figures/eda/05-energy-time-series.png)",
  "",
  "![Energy distributions](figures/eda/06-energy-distributions.png)",
  "",
  "![Energy seasonality](figures/eda/07-energy-seasonality.png)",
  "",
  "![Energy physical relationships](figures/eda/08-energy-relationships.png)",
  "",
  "The U-shaped weather response is physically more informative than its single Pearson",
  "correlation. The price-load curve steepens at high load, and gas retains a positive",
  "association with price. These relationships motivate lagged weather, load, and gas",
  "features while remaining subject to publication-lag controls.",
  "",
  "![Autocorrelation](figures/eda/09-autocorrelation.png)",
  "",
  "Load autocorrelation and the seven-day seasonal structure explain why a naive baseline",
  "must be difficult to beat. Asset returns are much less persistent than energy levels.",
  "",
  "## Risks and follow-ups",
  "",
  "- Synthetic structure can make physical relationships look cleaner than real markets.",
  "- Full-sample EDA is descriptive after holdout evaluation; any new research idea needs",
  "  a new versioned snapshot or future holdout.",
  "- Pearson correlations do not capture nonlinear weather response or establish causality.",
  "- Daily data hide intraday spikes, negative-price intervals, outages, and order-book effects.",
  "- Production work should replace proxies with licensed point-in-time contract, weather,",
  "  load, outage, and publication-calendar data.",
  "",
  "## Reproduce",
  "",
  "```text",
  "Rscript scripts/run_eda.R",
  "```"
)
writeLines(report, "reports/synthetic/EDA_REPORT.md")

expected_figures <- file.path(figure_dir, sprintf("%02d-%s.png", 1:9,
  c("multi-asset-cumulative", "multi-asset-distributions", "multi-asset-correlation",
    "multi-asset-rolling-volatility", "energy-time-series", "energy-distributions",
    "energy-seasonality", "energy-relationships", "autocorrelation")))
stopifnot(all(file.exists(expected_figures)), all(file.info(expected_figures)$size > 1000),
          length(list.files(table_dir, pattern = "[.]csv$")) == 12L,
          file.exists("reports/synthetic/EDA_REPORT.md"))

cat(sprintf("EDA complete: %d tables, 9 figures, and reports/synthetic/EDA_REPORT.md.\n",
            length(list.files(table_dir, pattern = "[.]csv$"))))
