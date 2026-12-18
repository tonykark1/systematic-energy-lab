# Limitations - river_flood
1. **The event is a high-flow percentile, not an NWS flood category.** Station Q99 of daily flow (1994-2023) was exceeded at 0.55% of 00Z gauge-days in the holdout, about 70 event gauge-days per lead, and fewer independent events because exceedances cluster in time and space. Event-level power is low, so Brier differences versus persistence are mostly not significant.
2. **Daily 00Z snapshots** of an hourly forecast miss intra-day peaks. Flashy basins are underrepresented by design (drainage ≥ 2,000 km²).
3. **Observation vintage**: USGS values are today's revised or approved values, not the real-time ones. Robustness by approval status shows no material effect, but real-time skill could be slightly lower.
4. **Deterministic member only**: the NWM medium-range ensemble (members 2-6) was not used. An ensemble-based exceedance probability might beat both the raw and corrected deterministic rules. This is the most important follow-up.
5. **Fresh window is short and seasonal** (Aug-Dec 2026), so the v3.1 results are indicative only.
6. **Costs are stylised** (C/L grid, no switching cost, gauges treated independently). Real barrier deployment has fixed mobilisation costs and spatially correlated decisions.
7. **Pooled linear QR across gauges**: gauge heterogeneity enters only through features (flashiness, recent error). Gauge-specific models were not tried, to keep the method set small.
8. **Regulated rivers stay in the panel.** Part of the correction learns reservoir operations that the NWM does not model, and could break if operations change.
