#include "execution_engine.h"

#include <algorithm>
#include <cmath>
#include <numeric>
#include <stdexcept>

namespace sel {

OrderType parse_order_type(const std::string& value) {
  if (value == "market") return OrderType::Market;
  if (value == "limit") return OrderType::Limit;
  if (value == "twap") return OrderType::TWAP;
  if (value == "vwap") return OrderType::VWAP;
  throw std::invalid_argument("order_type must be market, limit, twap, or vwap");
}

ExecutionResult simulate(const Order& order, const std::vector<MarketBar>& bars,
                         const ExecutionParams& params) {
  if (order.side != 1 && order.side != -1) throw std::invalid_argument("side must be +1 or -1");
  if (!(order.quantity > 0.0)) throw std::invalid_argument("quantity must be positive");
  if (bars.empty()) throw std::invalid_argument("at least one market bar is required");
  if (!(params.max_participation > 0.0 && params.max_participation <= 1.0))
    throw std::invalid_argument("max_participation must be in (0, 1]");
  if (params.latency_bars >= bars.size()) throw std::invalid_argument("latency exceeds available bars");

  ExecutionResult result;
  const std::size_t start = params.latency_bars;
  result.arrival_price = bars.front().mid;
  double remaining = order.quantity;
  double notional = 0.0;
  double fees = 0.0;
  double remaining_volume = 0.0;
  for (std::size_t i = start; i < bars.size(); ++i) remaining_volume += std::max(0.0, bars[i].volume);

  for (std::size_t i = start; i < bars.size() && remaining > 1e-12; ++i) {
    const auto& bar = bars[i];
    if (!(bar.mid > 0.0) || !(bar.volume > 0.0)) continue;
    const std::size_t bars_left = bars.size() - i;
    const double cap = params.max_participation * bar.volume;
    double requested = remaining;

    if (order.type == OrderType::Limit) {
      const bool marketable = order.side > 0 ? bar.mid <= order.limit_price : bar.mid >= order.limit_price;
      if (!marketable) {
        remaining_volume -= bar.volume;
        continue;
      }
    } else if (order.type == OrderType::TWAP) {
      requested = remaining / static_cast<double>(bars_left);
    } else if (order.type == OrderType::VWAP) {
      requested = remaining_volume > 0.0 ? remaining * bar.volume / remaining_volume : remaining;
    }

    const double fill_quantity = std::min({remaining, cap, requested});
    if (!(fill_quantity > 0.0)) {
      remaining_volume -= bar.volume;
      continue;
    }
    const double participation = fill_quantity / bar.volume;
    const double impact_bps = params.impact_bps_at_full_participation *
                              std::sqrt(participation / params.max_participation);
    const double concession_bps = params.half_spread_bps + impact_bps;
    double fill_price = bar.mid * (1.0 + order.side * concession_bps / 10000.0);
    if (order.type == OrderType::Limit) {
      fill_price = order.side > 0 ? std::min(fill_price, order.limit_price)
                                  : std::max(fill_price, order.limit_price);
    }
    const double fee = fill_quantity * fill_price * params.fee_bps / 10000.0;
    result.fills.push_back(Fill{bar.index, fill_quantity, fill_price, bar.mid,
                                participation, fee, impact_bps});
    remaining -= fill_quantity;
    result.filled_quantity += fill_quantity;
    notional += fill_quantity * fill_price;
    fees += fee;
    remaining_volume -= bar.volume;
  }

  result.unfilled_quantity = std::max(0.0, remaining);
  if (result.filled_quantity > 0.0) {
    result.average_fill_price = notional / result.filled_quantity;
    result.implementation_shortfall =
        order.side * (result.average_fill_price - result.arrival_price) * result.filled_quantity + fees;
    result.shortfall_bps = 10000.0 * result.implementation_shortfall /
                           (result.arrival_price * result.filled_quantity);
  }
  return result;
}

}  // namespace sel

