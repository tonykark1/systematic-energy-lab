#!/usr/bin/env Rscript

# Direct DLL differential test for environments where the package build driver is not
# available but a C++20 compiler is. Normal CI coverage runs this through R CMD check.
dll <- Sys.getenv("SEL_NATIVE_DLL")
if (!nzchar(dll) || !file.exists(dll)) {
  cat("SKIP manual DLL test: SEL_NATIVE_DLL is not set (normal package checks use tests/run_all.R).\n")
  quit(status = 0)
}
dyn.load(normalizePath(dll))
on.exit(dyn.unload(normalizePath(dll)), add = TRUE)
source("R/execution.R")

prices <- c(100, 100.03, 99.98, 100.05, 100.01, 100.08)
volumes <- c(10000, 14000, 12000, 16000, 11000, 15000)
for (kind in c("market", "limit", "twap", "vwap")) {
  args <- list(prices = prices, volumes = volumes, order_type = kind, side = 1,
               quantity = 3000, limit_price = if (kind == "limit") 100.04 else NA_real_,
               params = list(latency_bars = 1, max_participation = 0.10))
  native <- do.call(simulate_execution, args)
  reference <- do.call(simulate_execution_reference, args)
  stopifnot(
    isTRUE(all.equal(native$fills, reference$fills, tolerance = 1e-10, check.attributes = FALSE)),
    isTRUE(all.equal(native$summary, reference$summary, tolerance = 1e-10, check.attributes = FALSE)),
    all(native$fills$participation <= 0.10 + 1e-12)
  )
  cat(sprintf("PASS native/reference differential: %s\n", kind))
}
cat("All native C++20 differential tests passed.\n")
