#' Simulate executable fills with the native C++20 engine
#'
#' @param prices Bar mid-prices.
#' @param volumes Bar market volumes.
#' @param order_type market, limit, twap, or vwap.
#' @param side +1 for buy or -1 for sell.
#' @param quantity Positive parent-order quantity.
#' @param limit_price Required for a limit order.
#' @param params Named execution assumptions.
#' @return A list containing a fill log and implementation-shortfall summary.
simulate_execution <- function(prices, volumes,
                               order_type = c("market", "limit", "twap", "vwap"),
                               side = 1L, quantity, limit_price = NA_real_,
                               params = list()) {
  order_type <- match.arg(order_type)
  prices <- as.double(prices)
  volumes <- as.double(volumes)
  if (length(prices) != length(volumes) || !length(prices)) stop("prices and volumes must be non-empty and equal length")
  if (any(!is.finite(prices)) || any(prices <= 0) || any(!is.finite(volumes)) || any(volumes < 0)) {
    stop("prices must be positive and volumes non-negative finite values")
  }
  if (order_type == "limit" && !is.finite(limit_price)) stop("limit_price is required for a limit order")
  defaults <- list(half_spread_bps = 1, fee_bps = 0.15, max_participation = 0.10,
                   impact_bps_at_full_participation = 12, latency_bars = 0)
  params <- utils::modifyList(defaults, params)
  .Call("_systematicenergylab_simulate_execution", prices, volumes, order_type,
        as.integer(side), as.double(quantity), as.double(limit_price), params,
        PACKAGE = "systematicenergylab")
}

#' Base-R reference implementation of the compiled execution contract
#'
#' Used for source-mode reproducibility and differential tests. Installed package runs
#' should use `simulate_execution()`, whose calculations are performed by C++20.
simulate_execution_reference <- function(prices, volumes,
                                         order_type = c("market", "limit", "twap", "vwap"),
                                         side = 1L, quantity, limit_price = NA_real_, params = list()) {
  order_type <- match.arg(order_type)
  prices <- as.double(prices)
  volumes <- as.double(volumes)
  defaults <- list(half_spread_bps = 1, fee_bps = 0.15, max_participation = 0.10,
                   impact_bps_at_full_participation = 12, latency_bars = 0)
  p <- utils::modifyList(defaults, params)
  if (!length(prices) || length(prices) != length(volumes)) stop("prices and volumes must be non-empty and equal length")
  if (!side %in% c(-1L, 1L) || quantity <= 0) stop("side must be +/-1 and quantity positive")
  start <- as.integer(p$latency_bars) + 1L
  if (start > length(prices)) stop("latency exceeds available bars")
  remaining <- quantity
  remaining_volume <- sum(pmax(volumes[start:length(volumes)], 0))
  fills <- list()
  for (i in seq.int(start, length(prices))) {
    if (remaining <= 1e-12 || prices[[i]] <= 0 || volumes[[i]] <= 0) next
    bars_left <- length(prices) - i + 1L
    cap <- p$max_participation * volumes[[i]]
    requested <- remaining
    if (order_type == "limit") {
      marketable <- if (side > 0) prices[[i]] <= limit_price else prices[[i]] >= limit_price
      if (!marketable) { remaining_volume <- remaining_volume - volumes[[i]]; next }
    } else if (order_type == "twap") {
      requested <- remaining / bars_left
    } else if (order_type == "vwap") {
      requested <- if (remaining_volume > 0) remaining * volumes[[i]] / remaining_volume else remaining
    }
    fill_qty <- min(remaining, cap, requested)
    participation <- fill_qty / volumes[[i]]
    impact <- p$impact_bps_at_full_participation * sqrt(participation / p$max_participation)
    fill_price <- prices[[i]] * (1 + side * (p$half_spread_bps + impact) / 10000)
    if (order_type == "limit") fill_price <- if (side > 0) min(fill_price, limit_price) else max(fill_price, limit_price)
    fee <- fill_qty * fill_price * p$fee_bps / 10000
    fills[[length(fills) + 1L]] <- data.frame(bar = i, quantity = fill_qty, price = fill_price,
                                              mid = prices[[i]], participation = participation,
                                              fee = fee, impact_bps = impact)
    remaining <- remaining - fill_qty
    remaining_volume <- remaining_volume - volumes[[i]]
  }
  fill_frame <- if (length(fills)) do.call(rbind, fills) else data.frame(
    bar = numeric(), quantity = numeric(), price = numeric(), mid = numeric(),
    participation = numeric(), fee = numeric(), impact_bps = numeric())
  filled <- sum(fill_frame$quantity)
  average <- if (filled > 0) sum(fill_frame$quantity * fill_frame$price) / filled else 0
  fees <- sum(fill_frame$fee)
  shortfall <- if (filled > 0) side * (average - prices[[1L]]) * filled + fees else 0
  list(fills = fill_frame, summary = list(
    arrival_price = prices[[1L]], filled_quantity = filled, average_fill_price = average,
    implementation_shortfall = shortfall,
    shortfall_bps = if (filled > 0) 10000 * shortfall / (prices[[1L]] * filled) else 0,
    unfilled_quantity = max(0, remaining)
  ))
}
