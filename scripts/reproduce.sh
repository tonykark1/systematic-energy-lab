#!/usr/bin/env sh
# Usage: ./scripts/reproduce.sh [--download]
# Reuses the frozen, hash-verified snapshot unless --download is given.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
R CMD INSTALL .
if [ "${1:-}" = "--download" ] || [ ! -f data/interim/real_energy_daily.csv ]; then
  Rscript scripts/download_real_data.R
else
  echo ">> Reusing frozen snapshot in data/raw/real (pass --download to refresh)"
fi
Rscript scripts/reproduce_real.R
Rscript scripts/holdout_significance.R
Rscript scripts/energy_robustness.R
Rscript scripts/energy_peak_day_power.R
Rscript scripts/energy_probabilistic_dev.R
Rscript scripts/research_tests.R
# The fresh 2026 test needs the local 2026 snapshot; it reuses the one-shot score.
if [ -f data/interim/real_2026_energy_daily.csv ]; then Rscript scripts/energy_fresh_2026.R; fi
Rscript scripts/run_real_eda.R
Rscript tests/run_all.R
Rscript tests/real_acceptance.R
Rscript scripts/build_real_charts.R
python3 -m pip install --quiet -r requirements-report.txt
python3 scripts/build_real_research_paper.py
