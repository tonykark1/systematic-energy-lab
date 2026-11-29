#include "execution_engine.h"

#include <cstdlib>
#include <iostream>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

namespace {
std::vector<double> parse_csv(const std::string& value) {
  std::vector<double> out;
  std::stringstream stream(value);
  std::string item;
  while (std::getline(stream, item, ',')) out.push_back(std::stod(item));
  return out;
}

sel::OrderType parse_type(const std::string& value) {
  if (value == "market") return sel::OrderType::Market;
  if (value == "limit") return sel::OrderType::Limit;
  if (value == "twap") return sel::OrderType::TWAP;
  if (value == "vwap") return sel::OrderType::VWAP;
  throw std::invalid_argument("order type must be market, limit, twap, or vwap");
}
}  // namespace

int main(int argc, char** argv) {
  const bool json_mode = argc > 1;
  if (json_mode && argc < 7) {
    std::cerr << "usage: execution_demo TYPE SIDE QTY LIMIT PRICES_CSV VOLUMES_CSV [LATENCY PARTICIPATION SPREAD FEE IMPACT]\n";
    return 2;
  }
  std::vector<double> prices = json_mode ? parse_csv(argv[5]) : std::vector<double>{100.00, 100.03, 99.98, 100.05};
  std::vector<double> volumes = json_mode ? parse_csv(argv[6]) : std::vector<double>{10000, 14000, 12000, 16000};
  if (prices.size() != volumes.size() || prices.empty()) return 2;
  std::vector<sel::MarketBar> bars;
  for (std::size_t i = 0; i < prices.size(); ++i) bars.push_back({i, prices[i], volumes[i]});
  sel::Order order{json_mode ? parse_type(argv[1]) : sel::OrderType::VWAP,
                   json_mode ? std::stoi(argv[2]) : 1,
                   json_mode ? std::stod(argv[3]) : 3000,
                   json_mode ? std::stod(argv[4]) : 0.0};
  sel::ExecutionParams params;
  if (json_mode && argc > 7) params.latency_bars = std::stoi(argv[7]);
  if (json_mode && argc > 8) params.max_participation = std::stod(argv[8]);
  if (json_mode && argc > 9) params.half_spread_bps = std::stod(argv[9]);
  if (json_mode && argc > 10) params.fee_bps = std::stod(argv[10]);
  if (json_mode && argc > 11) params.impact_bps_at_full_participation = std::stod(argv[11]);
  const auto result = sel::simulate(order, bars, params);
  if (json_mode) {
    std::cout << "{\"fills\":[";
    for (std::size_t i = 0; i < result.fills.size(); ++i) {
      const auto& fill = result.fills[i];
      if (i) std::cout << ',';
      std::cout << "{\"bar\":" << fill.bar << ",\"quantity\":" << fill.quantity
                << ",\"price\":" << fill.price << ",\"participation\":" << fill.participation
                << ",\"fee\":" << fill.fee << ",\"impact_bps\":" << fill.impact_bps << '}';
    }
    std::cout << "],\"summary\":{\"filled_quantity\":" << result.filled_quantity
              << ",\"unfilled_quantity\":" << result.unfilled_quantity
              << ",\"average_price\":" << result.average_fill_price
              << ",\"shortfall_bps\":" << result.shortfall_bps << "}}\n";
    return result.filled_quantity > 0 ? 0 : 1;
  }
  std::cout << "bar,quantity,price,participation,fee,impact_bps\n";
  for (const auto& fill : result.fills) {
    std::cout << fill.bar << ',' << fill.quantity << ',' << fill.price << ','
              << fill.participation << ',' << fill.fee << ',' << fill.impact_bps << '\n';
  }
  std::cout << "shortfall_bps," << result.shortfall_bps << '\n';
  return result.filled_quantity > 0 ? 0 : 1;
}
