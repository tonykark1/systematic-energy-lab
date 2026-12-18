#!/usr/bin/env bash
# Wait until the Open-Meteo quota of this egress IP is available again (one tiny probe every
# 20 minutes, at most 6 probes per invocation), then run the paced forecast download.
cd "$(dirname "$0")/../../.."
for i in $(seq 1 6); do
  code=$(curl -s -o /dev/null -w "%{http_code}" "https://previous-runs-api.open-meteo.com/v1/forecast?latitude=37.98&longitude=23.73&hourly=temperature_2m&start_date=2024-07-10&end_date=2024-07-10")
  echo "$(date -u +%FT%TZ) probe $i -> $code"
  if [ "$code" = "200" ]; then
    Rscript domains/heat_mortality/scripts/01_download.R --only=forecast
    n=$(ls domains/heat_mortality/data/raw | grep -c prevruns)
    echo "$(date -u +%FT%TZ) prevruns files: $n"
    [ "$n" -ge 280 ] && exit 0
  fi
  sleep 1200
done
