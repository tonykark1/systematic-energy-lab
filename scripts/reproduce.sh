#!/usr/bin/env sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
R CMD INSTALL .
Rscript scripts/download_real_data.R
Rscript scripts/reproduce_real.R
Rscript scripts/holdout_significance.R
Rscript scripts/run_real_eda.R
Rscript tests/run_all.R
Rscript tests/real_acceptance.R
Rscript scripts/build_real_charts.R
python3 scripts/build_real_research_paper.py
