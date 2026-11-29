#include "execution_engine.h"

#include <R.h>
#include <Rinternals.h>

#include <exception>
#include <string>
#include <vector>

namespace {

double named_real(SEXP list, const char* name, double fallback) {
  SEXP names = Rf_getAttrib(list, R_NamesSymbol);
  if (Rf_isNull(names)) return fallback;
  for (R_xlen_t i = 0; i < XLENGTH(list); ++i) {
    if (std::string(CHAR(STRING_ELT(names, i))) == name) return Rf_asReal(VECTOR_ELT(list, i));
  }
  return fallback;
}

SEXP make_data_frame(const std::vector<sel::Fill>& fills) {
  const R_xlen_t n = static_cast<R_xlen_t>(fills.size());
  SEXP frame = PROTECT(Rf_allocVector(VECSXP, 7));
  SEXP names = PROTECT(Rf_allocVector(STRSXP, 7));
  const char* labels[] = {"bar", "quantity", "price", "mid", "participation", "fee", "impact_bps"};
  for (int j = 0; j < 7; ++j) SET_STRING_ELT(names, j, Rf_mkChar(labels[j]));
  for (int j = 0; j < 7; ++j) SET_VECTOR_ELT(frame, j, Rf_allocVector(REALSXP, n));
  for (R_xlen_t i = 0; i < n; ++i) {
    const auto& f = fills[static_cast<std::size_t>(i)];
    REAL(VECTOR_ELT(frame, 0))[i] = static_cast<double>(f.bar + 1);
    REAL(VECTOR_ELT(frame, 1))[i] = f.quantity;
    REAL(VECTOR_ELT(frame, 2))[i] = f.price;
    REAL(VECTOR_ELT(frame, 3))[i] = f.mid;
    REAL(VECTOR_ELT(frame, 4))[i] = f.participation;
    REAL(VECTOR_ELT(frame, 5))[i] = f.fee;
    REAL(VECTOR_ELT(frame, 6))[i] = f.impact_bps;
  }
  Rf_setAttrib(frame, R_NamesSymbol, names);
  SEXP row_names = PROTECT(Rf_allocVector(INTSXP, 2));
  INTEGER(row_names)[0] = NA_INTEGER;
  INTEGER(row_names)[1] = -static_cast<int>(n);
  Rf_setAttrib(frame, R_RowNamesSymbol, row_names);
  Rf_setAttrib(frame, R_ClassSymbol, Rf_mkString("data.frame"));
  UNPROTECT(3);
  return frame;
}

}  // namespace

extern "C" SEXP sel_simulate_execution(SEXP prices_sexp, SEXP volumes_sexp,
                                        SEXP type_sexp, SEXP side_sexp,
                                        SEXP quantity_sexp, SEXP limit_sexp,
                                        SEXP params_sexp) {
  try {
    const R_xlen_t n = XLENGTH(prices_sexp);
    if (XLENGTH(volumes_sexp) != n) Rf_error("prices and volumes must have equal length");
    std::vector<sel::MarketBar> bars;
    bars.reserve(static_cast<std::size_t>(n));
    for (R_xlen_t i = 0; i < n; ++i) {
      bars.push_back(sel::MarketBar{static_cast<std::size_t>(i), REAL(prices_sexp)[i],
                                    REAL(volumes_sexp)[i]});
    }
    sel::Order order;
    order.type = sel::parse_order_type(CHAR(STRING_ELT(type_sexp, 0)));
    order.side = Rf_asInteger(side_sexp);
    order.quantity = Rf_asReal(quantity_sexp);
    order.limit_price = Rf_asReal(limit_sexp);
    sel::ExecutionParams params;
    params.half_spread_bps = named_real(params_sexp, "half_spread_bps", 1.0);
    params.fee_bps = named_real(params_sexp, "fee_bps", 0.15);
    params.max_participation = named_real(params_sexp, "max_participation", 0.10);
    params.impact_bps_at_full_participation =
        named_real(params_sexp, "impact_bps_at_full_participation", 12.0);
    params.latency_bars = static_cast<std::size_t>(named_real(params_sexp, "latency_bars", 0));
    const auto result = sel::simulate(order, bars, params);

    SEXP out = PROTECT(Rf_allocVector(VECSXP, 2));
    SEXP out_names = PROTECT(Rf_allocVector(STRSXP, 2));
    SET_STRING_ELT(out_names, 0, Rf_mkChar("fills"));
    SET_STRING_ELT(out_names, 1, Rf_mkChar("summary"));
    SET_VECTOR_ELT(out, 0, make_data_frame(result.fills));

    SEXP summary = PROTECT(Rf_allocVector(VECSXP, 6));
    SEXP summary_names = PROTECT(Rf_allocVector(STRSXP, 6));
    const char* labels[] = {"arrival_price", "filled_quantity", "average_fill_price",
                            "implementation_shortfall", "shortfall_bps", "unfilled_quantity"};
    const double values[] = {result.arrival_price, result.filled_quantity, result.average_fill_price,
                             result.implementation_shortfall, result.shortfall_bps,
                             result.unfilled_quantity};
    for (int i = 0; i < 6; ++i) {
      SET_STRING_ELT(summary_names, i, Rf_mkChar(labels[i]));
      SET_VECTOR_ELT(summary, i, Rf_ScalarReal(values[i]));
    }
    Rf_setAttrib(summary, R_NamesSymbol, summary_names);
    SET_VECTOR_ELT(out, 1, summary);
    Rf_setAttrib(out, R_NamesSymbol, out_names);
    UNPROTECT(4);
    return out;
  } catch (const std::exception& ex) {
    Rf_error("execution simulator: %s", ex.what());
  } catch (...) {
    Rf_error("execution simulator: unknown C++ exception");
  }
  return R_NilValue;
}

