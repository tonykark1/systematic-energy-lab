#' Build point-in-time multi-asset signal features
build_multi_asset_features <- function(raw, trend_windows = c(20L, 60L, 120L),
                                       vol_window = 20L, value_window = 252L) {
  needed <- c("date", "asset", "return", "carry_proxy", "valuation_proxy", "published_at")
  if (!all(needed %in% names(raw))) stop("Multi-asset input is missing required columns")
  raw$date <- as.Date(raw$date)
  raw$published_at <- as.POSIXct(raw$published_at, tz = "UTC")
  raw <- raw[order(raw$asset, raw$date), ]
  groups <- split(raw, raw$asset)
  out <- lapply(groups, function(g) {
    known_return <- lag_vec(g$return, 1L)
    known_carry <- lag_vec(g$carry_proxy, 1L)
    known_value <- lag_vec(g$valuation_proxy, 1L)
    feature_source <- lag_vec(g$published_at, 1L)
    z <- data.frame(
      decision_at = as.POSIXct(g$date, tz = "UTC") + 21 * 3600,
      date = g$date,
      realized_return = g$return,
      asset = g$asset,
      target_return = lead_vec(g$return, 1L),
      carry = known_carry,
      value = -known_value,
      defensive = -rolling_sd(known_return, vol_window, min_obs = max(5L, vol_window %/% 2L)),
      adv = g$adv,
      feature_published_at = feature_source,
      stringsAsFactors = FALSE
    )
    for (w in trend_windows) {
      z[[paste0("trend_", w)]] <- rolling_mean(known_return, w, min_obs = max(5L, w %/% 2L))
    }
    z
  })
  out <- do.call(rbind, out)
  rownames(out) <- NULL
  assert_point_in_time(out, "decision_at", "feature_published_at")
  out
}

#' Build next-day energy load features with explicit publication lags
build_energy_features <- function(raw, load_lags = c(2L, 7L, 14L), rolling_window = 28L) {
  needed <- c("date", "load_mwh", "temp_forecast_next_day", "gas_price", "price")
  if (!all(needed %in% names(raw))) stop("Energy input is missing required columns")
  raw$date <- as.Date(raw$date)
  raw <- raw[order(raw$date), ]
  decision <- as.POSIXct(raw$date, tz = "UTC") + 18 * 3600
  out <- data.frame(
    decision_at = decision,
    date = raw$date,
    target_date = lead_vec(raw$date, 1L),
    target_load = lead_vec(raw$load_mwh, 1L),
    target_price = lead_vec(raw$price, 1L),
    current_price = raw$price,
    temp_forecast = raw$temp_forecast_next_day,
    gas_lag1 = lag_vec(raw$gas_price, 1L),
    load_mean28 = rolling_mean(lag_vec(raw$load_mwh, 2L), rolling_window,
                               min_obs = max(7L, rolling_window %/% 2L)),
    stringsAsFactors = FALSE
  )
  for (k in load_lags) out[[paste0("load_lag", k)]] <- lag_vec(raw$load_mwh, k)
  target_dow <- as.POSIXlt(out$target_date)$wday
  out$dow_sin <- sin(2 * pi * target_dow / 7)
  out$dow_cos <- cos(2 * pi * target_dow / 7)
  out$annual_sin <- sin(2 * pi * as.POSIXlt(out$target_date)$yday / 365.25)
  out$annual_cos <- cos(2 * pi * as.POSIXlt(out$target_date)$yday / 365.25)
  out$load_published_at <- as.POSIXct(lag_vec(raw$date, 2L), tz = "UTC") + 24 * 3600 + 6 * 3600
  out$gas_published_at <- as.POSIXct(lag_vec(raw$date, 1L), tz = "UTC") + 16 * 3600
  out$weather_published_at <- decision - 3600
  assert_point_in_time(out, "decision_at",
                       c("load_published_at", "gas_published_at", "weather_published_at"))
  out
}

#' Build leakage-controlled features from the real NESO/Open-Meteo daily panel
#'
#' Decisions occur at 23:00 UTC before the target date. The day-1 temperature
#' forecast and NESO forecast are known; demand actuals use a conservative 23-day
#' lag because NESO states that historic demand is populated 21 days in arrears.
build_real_energy_features <- function(raw, load_lags = c(23L, 30L, 37L), rolling_window = 28L) {
  needed <- c("date", "peak_demand_mw", "mean_demand_mw", "neso_forecast_peak_mw",
              "neso_forecast_mean_mw", "neso_forecast_issued_at", "gb_temp_mean_c")
  if (!all(needed %in% names(raw))) stop("Real energy input is missing required columns")
  raw$date <- as.Date(raw$date)
  raw <- raw[order(raw$date), ]
  decision <- as.POSIXct(raw$date, tz = "UTC") - 3600
  issued <- as.POSIXct(raw$neso_forecast_issued_at, tz = "UTC")
  out <- data.frame(
    decision_at = decision,
    date = raw$date,
    target_peak_mw = raw$peak_demand_mw,
    target_mean_mw = raw$mean_demand_mw,
    neso_peak_forecast = raw$neso_forecast_peak_mw,
    neso_mean_forecast = raw$neso_forecast_mean_mw,
    temp_day1_mean = raw$gb_temp_mean_c,
    temp_day1_min = raw$gb_temp_min_c,
    temp_day1_max = raw$gb_temp_max_c,
    neso_forecast_published_at = issued,
    weather_published_at = decision,
    stringsAsFactors = FALSE
  )
  for (k in load_lags) out[[paste0("peak_lag", k)]] <- lag_vec(raw$peak_demand_mw, k)
  out$peak_mean28 <- rolling_mean(lag_vec(raw$peak_demand_mw, min(load_lags)), rolling_window,
                                  min_obs = 14L)
  out$forecast_bias_lag23 <- lag_vec(raw$peak_demand_mw - raw$neso_forecast_peak_mw, min(load_lags))
  dow <- as.POSIXlt(raw$date)$wday
  doy <- as.POSIXlt(raw$date)$yday
  out$dow_sin <- sin(2 * pi * dow / 7); out$dow_cos <- cos(2 * pi * dow / 7)
  out$annual_sin <- sin(2 * pi * doy / 365.25); out$annual_cos <- cos(2 * pi * doy / 365.25)
  out$load_published_at <- as.POSIXct(lag_vec(raw$date, min(load_lags)), tz = "UTC") + 22 * 86400
  assert_point_in_time(out, "decision_at",
                       c("neso_forecast_published_at", "weather_published_at", "load_published_at"))
  out
}

multi_asset_signal <- function(features, columns = NULL, min_history = 20L) {
  if (is.null(columns)) columns <- c("trend_20", "trend_60", "trend_120", "carry", "value", "defensive")
  cols <- intersect(columns, names(features))
  if (!length(cols)) stop("No requested signal columns are present")
  x <- matrix(NA_real_, nrow(features), length(cols), dimnames = list(NULL, cols))
  groups <- if ("asset" %in% names(features)) split(seq_len(nrow(features)), features$asset) else list(seq_len(nrow(features)))
  for (idx in groups) {
    for (j in seq_along(cols)) x[idx, j] <- expanding_zscore(features[[cols[[j]]]][idx], min_history)
  }
  x[!is.finite(x)] <- 0
  rowMeans(x)
}
