#!/usr/bin/env bash
# Full reproduction of the air-quality track from the repository root.
# Steps 1-2 re-download and rebuild the snapshot. Skip them to use the committed frozen
# snapshot; the manifest check fails if a rebuilt file differs from it.
set -euo pipefail
D=domains/air_quality
SCRATCH=${SCRATCH:-/tmp/aq_scratch}
R CMD INSTALL .
Rscript tests/run_all.R
if [[ "${REBUILD:-0}" == "1" ]]; then
  python3 -I $D/scripts/01_download_airnow.py "$SCRATCH/airnow" 2021-12-01 2026-12-17   # ~3 GB streamed, ~8 min
  python3 -I $D/scripts/02_build_panel.py "$SCRATCH/airnow/days" "$SCRATCH/proc"
  cp "$SCRATCH/proc/airnow_panel.csv.gz" "$SCRATCH/proc/panel_selection.csv" $D/data/processed/
fi
Rscript $D/tests/test_air_quality.R
Rscript $D/scripts/10_dev_walkforward.R --gate
Rscript $D/scripts/10_dev_walkforward.R            # ~35 min
Rscript $D/scripts/20_holdout_2025.R               # one-shot; refuses to run twice (guard file)
Rscript $D/scripts/30_fresh_2026.R
Rscript $D/scripts/40_robustness.R
python3 -I $D/scripts/50_charts.py $D
python3 -I $D/scripts/60_build_report.py $D
