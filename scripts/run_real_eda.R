#!/usr/bin/env Rscript

args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
script_path <- if (length(file_arg)) sub("^--file=", "", file_arg[[1L]]) else "scripts/run_real_eda.R"
root <- normalizePath(file.path(dirname(script_path), ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "DESCRIPTION"))) root <- normalizePath(".", mustWork = TRUE)
old <- setwd(root); on.exit(setwd(old), add = TRUE)

for (path in c("data/interim/real_energy_daily.csv", "data/interim/real_multi_asset_daily.csv"))
  if (!file.exists(path)) stop("Run scripts/download_real_data.R first: missing ", path)

out_dir <- "outputs/real_eda"; fig_dir <- "reports/figures/real_eda"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(fig_dir, recursive = TRUE, showWarnings = FALSE)
save_csv <- function(x, name) write.csv(x, file.path(out_dir, name), row.names = FALSE, na = "")
annual_sharpe <- function(x) mean(x, na.rm = TRUE) / sd(x, na.rm = TRUE) * sqrt(252)
skewness <- function(x) { x <- x[is.finite(x)]; mean((x - mean(x))^3) / sd(x)^3 }
kurtosis <- function(x) { x <- x[is.finite(x)]; mean((x - mean(x))^4) / sd(x)^4 - 3 }

energy <- read.csv("data/interim/real_energy_daily.csv", stringsAsFactors = FALSE)
market <- read.csv("data/interim/real_multi_asset_daily.csv", stringsAsFactors = FALSE)
energy$date <- as.Date(energy$date); market$date <- as.Date(market$date)
energy$forecast_error_mean_mw <- energy$neso_forecast_mean_mw - energy$mean_demand_mw
energy$forecast_error_peak_mw <- energy$neso_forecast_peak_mw - energy$peak_demand_mw
energy$year <- format(energy$date, "%Y")
energy$month <- factor(month.abb[as.integer(format(energy$date, "%m"))], levels = month.abb)
energy$weekday <- weekdays(energy$date)

quality <- data.frame(
  dataset = c("energy", "energy", "energy", "energy", "energy", "market", "market", "market"),
  check = c("rows", "date_duplicates", "calendar_complete", "settlement_period_range", "forecast_issued_before_target",
            "rows", "key_duplicates", "assets"),
  observed = c(nrow(energy), sum(duplicated(energy$date)), all(diff(energy$date) == 1),
               paste(range(energy$settlement_periods), collapse = "-"),
               all(as.Date(energy$neso_forecast_issued_at) < energy$date),
               nrow(market), sum(duplicated(market[c("date", "asset")])), paste(sort(unique(market$asset)), collapse = ",")),
  expected = c("1461", "0", "TRUE", "46-50", "TRUE", "3998", "0", "CMDTY,EQ,FX,RATES")
)
quality$status <- ifelse(quality$observed == quality$expected, "pass", "review")
save_csv(quality, "data_quality.csv")
if (any(quality$status == "review")) warning("Some real-data quality checks require review")

market_summary <- do.call(rbind, lapply(split(market, market$asset), function(z) {
  x <- z$return[is.finite(z$return)]
  data.frame(asset = z$asset[1], series = z$series[1], start = min(z$date), end = max(z$date),
             observations = length(x), annualized_return = mean(x) * 252,
             annualized_volatility = sd(x) * sqrt(252), sharpe = annual_sharpe(x),
             skewness = skewness(x), excess_kurtosis = kurtosis(x),
             q01 = quantile(x, .01), worst_day = min(x), best_day = max(x))
}))
rownames(market_summary) <- NULL; save_csv(market_summary, "market_summary.csv")

market_yearly <- do.call(rbind, lapply(split(market, list(market$asset, format(market$date, "%Y"))), function(z) {
  x <- z$return[is.finite(z$return)]
  data.frame(asset = z$asset[1], year = format(z$date[1], "%Y"), observations = length(x),
             annualized_return = mean(x) * 252, annualized_volatility = sd(x) * sqrt(252),
             worst_day = min(x), best_day = max(x))
}))
rownames(market_yearly) <- NULL; save_csv(market_yearly, "market_yearly.csv")

wide <- reshape(market[, c("date", "asset", "return")], idvar = "date", timevar = "asset", direction = "wide")
return_cols <- grep("^return\\.", names(wide), value = TRUE)
cor_mat <- cor(wide[return_cols], use = "pairwise.complete.obs")
colnames(cor_mat) <- rownames(cor_mat) <- sub("return\\.", "", colnames(cor_mat))
save_csv(data.frame(asset = rownames(cor_mat), cor_mat, check.names = FALSE), "market_correlations.csv")

energy_summary <- data.frame(
  variable = c("mean_demand_mw", "peak_demand_mw", "neso_forecast_mean_mw", "neso_forecast_peak_mw",
               "gb_temp_mean_c", "forecast_error_mean_mw", "forecast_error_peak_mw"),
  mean = NA_real_, sd = NA_real_, minimum = NA_real_, q01 = NA_real_, median = NA_real_, q99 = NA_real_, maximum = NA_real_
)
for (i in seq_len(nrow(energy_summary))) {
  x <- energy[[energy_summary$variable[i]]]
  energy_summary[i, -1] <- c(mean(x, na.rm=TRUE), sd(x, na.rm=TRUE), min(x, na.rm=TRUE),
                             quantile(x, .01, na.rm=TRUE), median(x, na.rm=TRUE),
                             quantile(x, .99, na.rm=TRUE), max(x, na.rm=TRUE))
}
save_csv(energy_summary, "energy_summary.csv")

forecast_skill <- do.call(rbind, lapply(split(energy, energy$year), function(z) {
  data.frame(year = z$year[1], observations = nrow(z),
             mean_bias_mw = mean(z$forecast_error_mean_mw), mean_mae_mw = mean(abs(z$forecast_error_mean_mw)),
             mean_rmse_mw = sqrt(mean(z$forecast_error_mean_mw^2)),
             peak_bias_mw = mean(z$forecast_error_peak_mw), peak_mae_mw = mean(abs(z$forecast_error_peak_mw)),
             peak_rmse_mw = sqrt(mean(z$forecast_error_peak_mw^2)),
             peak_direction_accuracy = mean(sign(diff(z$neso_forecast_peak_mw)) == sign(diff(z$peak_demand_mw))))
}))
forecast_skill <- rbind(forecast_skill, data.frame(year = "ALL", observations = nrow(energy),
  mean_bias_mw = mean(energy$forecast_error_mean_mw), mean_mae_mw = mean(abs(energy$forecast_error_mean_mw)),
  mean_rmse_mw = sqrt(mean(energy$forecast_error_mean_mw^2)), peak_bias_mw = mean(energy$forecast_error_peak_mw),
  peak_mae_mw = mean(abs(energy$forecast_error_peak_mw)), peak_rmse_mw = sqrt(mean(energy$forecast_error_peak_mw^2)),
  peak_direction_accuracy = mean(sign(diff(energy$neso_forecast_peak_mw)) == sign(diff(energy$peak_demand_mw)))))
save_csv(forecast_skill, "neso_forecast_skill.csv")

seasonality <- do.call(rbind, lapply(split(energy, energy$month), function(z) data.frame(
  month = as.character(z$month[1]), observations = nrow(z), mean_demand_mw = mean(z$mean_demand_mw),
  peak_demand_mw = mean(z$peak_demand_mw), temp_mean_c = mean(z$gb_temp_mean_c, na.rm=TRUE),
  peak_forecast_mae_mw = mean(abs(z$forecast_error_peak_mw)))))
rownames(seasonality) <- NULL; save_csv(seasonality, "energy_monthly_seasonality.csv")

extremes <- head(energy[order(energy$peak_demand_mw, decreasing = TRUE),
  c("date", "peak_demand_mw", "neso_forecast_peak_mw", "forecast_error_peak_mw", "gb_temp_mean_c")], 20)
save_csv(extremes, "peak_demand_extremes.csv")

energy_cor_vars <- c("mean_demand_mw", "peak_demand_mw", "neso_forecast_peak_mw", "gb_temp_mean_c", "gb_temp_min_c", "gb_temp_max_c")
energy_cor <- cor(energy[energy_cor_vars], use = "pairwise.complete.obs")
save_csv(data.frame(variable = rownames(energy_cor), energy_cor, check.names = FALSE), "energy_correlations.csv")

# Charts use base R only so the EDA remains reproducible without extra packages.
colors <- c(EQ = "#246BCE", RATES = "#17A398", FX = "#F59E0B", CMDTY = "#D64550")
png(file.path(fig_dir, "01-market-cumulative.png"), 1700, 950, res = 160)
growth <- sapply(return_cols, function(nm) { x <- wide[[nm]]; x[!is.finite(x)] <- 0; exp(cumsum(x)) })
matplot(wide$date, growth, type = "l", lty = 1, lwd = 2, col = colors[sub("return\\.", "", return_cols)],
        xlab = "", ylab = "Growth of 1", main = "Real public market proxies (2022–2025)")
legend("topleft", sub("return\\.", "", return_cols), col = colors[sub("return\\.", "", return_cols)], lty = 1, lwd = 2, bty = "n"); grid(); dev.off()

png(file.path(fig_dir, "02-market-correlation.png"), 1100, 1000, res = 160)
image(seq_len(ncol(cor_mat)), seq_len(nrow(cor_mat)), t(cor_mat[nrow(cor_mat):1, ]), zlim = c(-1,1),
      col = colorRampPalette(c("#B2182B", "white", "#2166AC"))(101), axes = FALSE, xlab = "", ylab = "", main = "Daily return correlations")
axis(1, seq_len(ncol(cor_mat)), colnames(cor_mat)); axis(2, seq_len(nrow(cor_mat)), rev(rownames(cor_mat)))
for(i in seq_len(nrow(cor_mat))) for(j in seq_len(ncol(cor_mat))) text(j, nrow(cor_mat)-i+1, sprintf("%.2f", cor_mat[i,j])); dev.off()

png(file.path(fig_dir, "03-demand-and-forecast.png"), 1800, 950, res = 160)
plot(energy$date, energy$peak_demand_mw, type = "l", col = "#16324F", lwd = 1.4, xlab = "", ylab = "MW", main = "NESO actual and day-ahead peak-demand proxy")
lines(energy$date, energy$neso_forecast_peak_mw, col = "#F59E0B", lwd = 1); legend("topright", c("Actual peak", "Day-ahead cardinal-point max"), col = c("#16324F", "#F59E0B"), lty = 1, bty = "n"); grid(); dev.off()

png(file.path(fig_dir, "04-demand-temperature.png"), 1300, 1000, res = 160)
weather_ok <- is.finite(energy$gb_temp_mean_c) & is.finite(energy$mean_demand_mw)
smooth <- stats::lowess(energy$gb_temp_mean_c[weather_ok], energy$mean_demand_mw[weather_ok], f = .2)
plot(energy$gb_temp_mean_c[weather_ok], energy$mean_demand_mw[weather_ok], pch = 16, cex = .45, col = adjustcolor("#246BCE", .28), xlab = "GB three-city day-1 forecast temperature proxy (°C)", ylab = "Mean national demand (MW)", main = "Demand has a nonlinear weather relationship")
lines(smooth, col = "#D64550", lwd = 3); grid(); dev.off()

png(file.path(fig_dir, "05-forecast-errors.png"), 1500, 950, res = 160)
hist(energy$forecast_error_peak_mw, breaks = 55, col = "#17A398", border = "white", xlab = "Forecast minus actual peak (MW)", main = "NESO day-ahead peak forecast errors")
abline(v = c(0, mean(energy$forecast_error_peak_mw)), lty = c(1,2), col = c("#16324F", "#D64550"), lwd = 2); grid(); dev.off()

png(file.path(fig_dir, "06-monthly-seasonality.png"), 1500, 950, res = 160)
barplot(seasonality$mean_demand_mw, names.arg = seasonality$month, col = "#246BCE", border = NA,
        ylab = "Mean national demand (MW)", main = "Real GB electricity-demand seasonality"); grid(nx = NA); dev.off()

all_skill <- forecast_skill[forecast_skill$year == "ALL", ]
report <- c(
  "# Real-data exploratory analysis",
  "", "**Snapshot:** 2022-01-01 through 2025-12-31 (frozen).  ",
  "**Energy:** NESO half-hourly National Demand and timestamped day-ahead cardinal-point forecasts.  ",
  "**Weather:** Open-Meteo GFS Previous Runs forecasts made 24 hours before valid time for London, Manchester, and Edinburgh.  ",
  "**Markets:** FRED S&P 500, 10-year Treasury yield, broad dollar index, and WTI spot proxies.",
  "", "## Main findings", "",
  sprintf("- The energy panel contains **%s complete calendar days**. Day-ahead forecast timestamps precede every target date.", nrow(energy)),
  sprintf("- NESO's cardinal-point peak proxy has **%.0f MW MAE**, **%.0f MW RMSE**, and **%.0f MW bias** over the frozen sample.", all_skill$peak_mae_mw, all_skill$peak_rmse_mw, all_skill$peak_bias_mw),
  sprintf("- Actual peak demand ranges from **%.0f MW to %.0f MW**; the cold-weather relationship is visibly nonlinear.", min(energy$peak_demand_mw), max(energy$peak_demand_mw)),
  sprintf("- The largest absolute market-proxy correlation is **%.2f** outside the diagonal, supporting cross-asset diversification but not independence.", max(abs(cor_mat[upper.tri(cor_mat)]))),
  "- FRED series are public market/macro proxies, not executable total-return instruments. Treasury returns use a disclosed duration approximation; capacity inputs remain explicit assumptions.",
  "", "## Leakage and interpretation", "",
  "The day-ahead NESO forecast is filtered to records issued before the target day. Open-Meteo uses the Previous Runs `temperature_2m_previous_day1` field, not retrospective reanalysis. NESO actual demand is treated as available only after the documented 21-day publication lag. EDA holdout labels are descriptive only and are not used to select a final model.",
  "", "## Figures", "",
  "![Market proxies](figures/real_eda/01-market-cumulative.png)", "",
  "![Demand and forecast](figures/real_eda/03-demand-and-forecast.png)", "",
  "![Demand and temperature](figures/real_eda/04-demand-temperature.png)", "",
  "![Forecast errors](figures/real_eda/05-forecast-errors.png)",
  "", "## Reproduction", "", "Run `Rscript scripts/download_real_data.R`, then `Rscript scripts/run_real_eda.R`. Detailed tables are in `outputs/real_eda/`."
)
writeLines(report, "reports/REAL_DATA_EDA_REPORT.md")
cat(sprintf("Real-data EDA complete: %d tables and 6 figures.\n", length(list.files(out_dir, "csv$"))))
