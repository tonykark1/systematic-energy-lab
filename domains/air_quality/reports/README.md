# Reports: air-quality track

* `air_quality_exceedance_report.html` is self-contained (images embedded). `air_quality_exceedance_report.pdf` is the same report printed with headless Chromium.
* `report_template.md` is the source. `scripts/60_build_report.py` fills every `{{ }}` placeholder from `outputs/*.csv`, so the numbers in the text are computed rather than typed. Figures are built by `scripts/50_charts.py`.
* Quarto was not available in the build container. The Markdown → HTML → Chromium-PDF pipeline gives the same outputs: one self-contained HTML file and one PDF.

## Design inspiration (what was borrowed)

| Source | Borrowed |
|---|---|
| EEA, *Europe's air quality status 2024* briefing | Key messages up front: a key-numbers box followed by a one-paragraph plain verdict before any method. |
| ECMWF, *Evaluation of ECMWF forecasts* (Tech. Memo. 918, 2024) | Headline-score table of skill relative to a reference forecast for each period, with the reference stated explicitly. |
| U.S. EPA, *Our Nation's Air: Trends through 2023* | Large-figure KPI tiles and a context chart of the hit rate and false-alarm ratio by year. |
| Richardson (2000), relative economic value plots | The decision chart: value against the cost–loss ratio on a log axis, with the categorical rule shown dashed. |
| Our World in Data and Okabe–Ito | A colour-blind-safe palette, direct units on every axis and short captions that state the takeaway. |
