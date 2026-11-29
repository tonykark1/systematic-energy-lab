#pragma once

#include <cstddef>
#include <string>
#include <vector>

namespace sel {

enum class OrderType { Market, Limit, TWAP, VWAP };

struct MarketBar {
  std::size_t index{};
  double mid{};
  double volume{};
};

struct Order {
  OrderType type{OrderType::Market};
  int side{1};
  double quantity{};
  double limit_price{};
};

struct ExecutionParams {
  double half_spread_bps{1.0};
  double fee_bps{0.15};
  double max_participation{0.10};
  double impact_bps_at_full_participation{12.0};
  std::size_t latency_bars{0};
};

struct Fill {
  std::size_t bar{};
  double quantity{};
  double price{};
  double mid{};
  double participation{};
  double fee{};
  double impact_bps{};
};

struct ExecutionResult {
  std::vector<Fill> fills;
  double arrival_price{};
  double filled_quantity{};
  double average_fill_price{};
  double implementation_shortfall{};
  double shortfall_bps{};
  double unfilled_quantity{};
};

OrderType parse_order_type(const std::string& value);
ExecutionResult simulate(const Order& order, const std::vector<MarketBar>& bars,
                         const ExecutionParams& params);

}  // namespace sel

