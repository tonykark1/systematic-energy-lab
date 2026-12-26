#!/usr/bin/env Rscript
# Line coverage of the package from the unit-test suite (tests/run_all.R), using covr.
# Writes a shields.io endpoint file (.github/badges/coverage.json) for the README badge
# and, on GitHub Actions, a line in the job summary. Run from the repository root.
cov <- covr::package_coverage(
  type = "none",
  code = sprintf("source(\"%s\")", normalizePath("tests/run_all.R", winslash = "/"))
)
print(cov)
pct <- covr::percent_coverage(cov)
colour <- if (pct >= 80) "brightgreen" else if (pct >= 70) "green" else if (pct >= 60) "yellow" else "orange"
dir.create(".github/badges", recursive = TRUE, showWarnings = FALSE)
# Binary mode keeps LF line endings on Windows, so the file matches the one CI writes on Linux.
badge <- file(".github/badges/coverage.json", open = "wb")
writeLines(sprintf('{"schemaVersion": 1, "label": "coverage", "message": "%.0f%%", "color": "%s"}',
                   pct, colour), badge)
close(badge)
summary_file <- Sys.getenv("GITHUB_STEP_SUMMARY")
if (nzchar(summary_file)) {
  cat(sprintf("### Test coverage\n\n%.1f%% of package lines (R and C++) run by tests/run_all.R\n", pct),
      file = summary_file, append = TRUE)
}
cat(sprintf("TOTAL COVERAGE %.2f%%\n", pct))
