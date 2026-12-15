#!/usr/bin/env Rscript
# Timing of the C++20 execution engine against the base-R reference implementation,
# for a VWAP buy order over synthetic random-walk bars. Median of 5 runs per cell (the C++ call is repeated inside each run).
# Writes outputs/real/execution_timing.csv. Machine-dependent: for scale only.
suppressPackageStartupMessages(library(systematicenergylab))
set.seed(42)
# Each timing repeats the call `inner` times so that fast calls are above the clock resolution.
time_med <- function(f, inner = 1L, reps = 5L) stats::median(vapply(seq_len(reps), function(i)
  system.time(for (k in seq_len(inner)) f())[["elapsed"]] / inner, 0))
rows <- lapply(c(1e3, 1e4, 1e5), function(n) {
  prices <- 100 * exp(cumsum(rnorm(n, 0, 1e-3))); volumes <- rpois(n, 5000)
  q <- 0.05 * sum(volumes)
  cpp <- function() simulate_execution(prices, volumes, "vwap", side = 1, quantity = q)
  ref <- function() simulate_execution_reference(prices, volumes, "vwap", side = 1, quantity = q)
  a <- cpp(); b <- ref()
  same <- isTRUE(all.equal(a$summary, b$summary, tolerance = 1e-9, check.attributes = FALSE)) &&
    isTRUE(all.equal(a$fills, b$fills, tolerance = 1e-9, check.attributes = FALSE))
  t_cpp <- time_med(cpp, inner = max(1L, as.integer(2e6 / n))); t_ref <- time_med(ref)
  data.frame(bars = n, cpp_ms = 1000 * t_cpp, r_reference_ms = 1000 * t_ref,
             speedup = t_ref / t_cpp, fills_and_summary_equal = same)
})
out <- do.call(rbind, rows)
utils::write.csv(out, "outputs/real/execution_timing.csv", row.names = FALSE)
print(out, row.names = FALSE)
cat(R.version.string, "\n")
