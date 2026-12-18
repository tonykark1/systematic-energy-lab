# Limitations

1. One station per region, not population-weighted exposure.
2. Release lag fixed at its 2026-12 value; revisions of provisional deaths unmeasured (no Eurostat vintages).
3. No as-issued forecast archive before 2022: development 2017-2019 is perfect-prognosis, and model selection relied on it.
4. Realised temperature after 2025-08-24 is a mapped forecast day-0 field (GSOD ends), checked only against one GHCN station (Sevilla).
5. Single holdout summer; weekly losses are cross-sectionally correlated, so tests are clustered by week (16 weeks per season) and have low power.
6. 2026 deaths are provisional; the 2026 failure may partly reflect incomplete counts.
7. All-age all-cause counts; no age structure, so the heat signal of the 75+ population is diluted.
8. Decision costs are scenario ratios, not measured health-system costs; the event threshold is statistical.
9. DLNM implemented in-house (base `splines`), not with the reference `dlnm` package.
10. Five models x two horizons x two modes x three samples: selection bias is controlled by freezing the selection on dev data and BH adjustment, but the candidate margins are within noise.
