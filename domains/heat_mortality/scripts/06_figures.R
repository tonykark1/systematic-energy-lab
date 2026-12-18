#!/usr/bin/env Rscript
# Heat-mortality report figures (consistent Okabe-Ito palette, labelled axes with units).
suppressPackageStartupMessages(library(ggplot2))
args <- commandArgs(trailingOnly = FALSE)
here <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", args, value = TRUE)[1])))
dom <- normalizePath(file.path(here, "..")); out <- file.path(dom, "outputs"); fig <- file.path(dom, "reports", "figures")
dir.create(fig, recursive = TRUE, showWarnings = FALSE)
pal <- c(baseline = "#999999", dlnm = "#0072B2", dlnm_lc = "#56B4E9", qr = "#D55E00", boost_conf = "#009E73",
         never = "#000000", always = "#CC79A7", oracle = "#E69F00")
lab <- c(baseline = "Seasonal baseline (EuroMOMO-style)", dlnm = "DLNM (benchmark)", dlnm_lc = "DLNM + level correction",
         qr = "Quantile regression", boost_conf = "Boosted stumps + conformal")
th <- theme_minimal(base_size = 10) + theme(legend.position = "bottom", panel.grid.minor = element_blank(),
                                            plot.title = element_text(face = "bold"), plot.title.position = "plot")
save <- function(p, name, w = 7.5, h = 4.2) ggsave(file.path(fig, name), p, width = w, height = h, dpi = 200, bg = "white")
slev <- c("dev 2017-19, 2023", "holdout_2024", "fresh_2025", "fresh_2026")
slab <- c("Dev 2017-19, 2023", "Holdout 2024", "Fresh 2025", "Fresh 2026")
rd <- function(f) { x <- read.csv(file.path(out, f), stringsAsFactors = FALSE); if ("week_start" %in% names(x)) x$week_start <- as.Date(x$week_start)
  if ("sample" %in% names(x)) x$sample <- factor(x$sample, slev, slab); x }
sel <- readLines(file.path(out, "dev_selected_model.txt"))

# 1. timing diagram ------------------------------------------------------------
tl <- data.frame(
  task = factor(c("Deaths published (Eurostat, ES)", "Deaths published (Eurostat, EL/IT/PT/CY)", "Realised temperature (lags 1-2)",
                  "As-issued forecast (leads 1-7 d)", "Target week, h = 1", "Target week, h = 2"),
                levels = rev(c("Deaths published (Eurostat, ES)", "Deaths published (Eurostat, EL/IT/PT/CY)", "Realised temperature (lags 1-2)",
                               "As-issued forecast (leads 1-7 d)", "Target week, h = 1", "Target week, h = 2"))),
  start = c(-120, -120, -14, 0, 0, 7), end = c(-45, -73, 0, 7, 7, 14),
  kind = c("known", "known", "known", "forecast", "target", "target"))
p <- ggplot(tl) + geom_segment(aes(x = start, xend = end, y = task, yend = task, colour = kind), linewidth = 6) +
  geom_vline(xintercept = 0, linetype = 2) + annotate("text", x = -2, y = 6.45, label = "Decision: Sunday night", hjust = 1, size = 3) +
  scale_colour_manual(values = c(known = "#0072B2", forecast = "#E69F00", target = "#D55E00"), name = NULL) +
  labs(x = "Days relative to the decision (Sunday 24:00 local)", y = NULL,
       title = "What is known when the weekly decision is taken",
       subtitle = "Eurostat lags measured on the 2026-12-16 release: 45 days (ES), 73 days (others)") + th
save(p, "fig_timing.png", h = 3.2)

# 2. holdout forecast vs baseline ---------------------------------------------
ho <- rd("holdout_predictions.csv")
z <- ho[ho$mode == "asissued" & ho$h == 1 & ho$geo %in% c("EL30", "EL52", "ITI4", "ES30") & ho$model %in% c("baseline", sel), ]
z$region <- c(EL30 = "Attiki (Athens)", EL52 = "Kentriki Makedonia (Thessaloniki)", ITI4 = "Lazio (Rome)", ES30 = "Madrid")[z$geo]
p <- ggplot(z, aes(week_start)) +
  geom_ribbon(data = z[z$model == sel, ], aes(ymin = q_lo90, ymax = q_hi90), fill = pal[sel], alpha = 0.18) +
  geom_line(aes(y = q_med, colour = model), linewidth = 0.8) + geom_point(aes(y = deaths), size = 1.2) +
  facet_wrap(~region, scales = "free_y") + scale_colour_manual(values = pal, labels = lab, name = NULL) +
  labs(x = NULL, y = "Deaths per week", title = "Summer 2024 holdout: one-week-ahead forecasts from as-issued temperature forecasts",
       subtitle = "Points = Eurostat deaths; lines = forecast medians; band = 90% interval of the selected model") + th
save(p, "fig_holdout_regions.png", h = 5)

# 3. skill relative to baseline -----------------------------------------------
sm <- rd("eval_summary.csv"); dv <- rd("dev_summary.csv"); dv$sample <- "dev 2017-19, 2023"
dv$sample <- factor(dv$sample, slev, slab); all <- rbind(dv[, names(sm)], sm)
rel <- do.call(rbind, lapply(split(all, list(all$sample, all$h, all$mode), drop = TRUE), function(x) {
  x$rel <- 1 - x$swis / x$swis[x$model == "baseline"]; x }))
rel <- rel[rel$model != "baseline", ]
rel$panel <- paste0(ifelse(rel$mode == "asissued", "As-issued forecasts", "Perfect prognosis (realised)"), ", h = ", rel$h)
p <- ggplot(rel, aes(sample, 100 * rel, fill = model)) + geom_col(position = position_dodge(0.8), width = 0.75) +
  facet_wrap(~panel, nrow = 1) + geom_hline(yintercept = 0) + scale_fill_manual(values = pal, labels = lab, name = NULL) +
  labs(x = NULL, y = "Skill vs baseline (%)", title = "Probabilistic skill against the seasonal baseline",
       subtitle = "Scaled WIS = weighted interval score / sqrt(baseline deaths); positive = better than baseline") +
  th + theme(axis.text.x = element_text(angle = 30, hjust = 1)) + guides(fill = guide_legend(nrow = 2))
save(p, "fig_skill.png", w = 9, h = 4.6)

# 4. coverage -------------------------------------------------------------------
cv <- sm[sm$mode == "asissued", ]
cl <- do.call(rbind, lapply(c(60, 80, 90, 95), function(l) data.frame(cv[, c("model", "h", "sample")], nominal = l, empirical = 100 * cv[[paste0("cov", l)]])))
p <- ggplot(cl, aes(nominal, empirical, colour = model)) + geom_abline(linetype = 2) + geom_line() + geom_point() +
  facet_grid(paste("h =", h) ~ sample) + scale_colour_manual(values = pal, labels = lab, name = NULL) +
  labs(x = "Nominal central-interval coverage (%)", y = "Empirical coverage (%)", title = "Interval calibration (as-issued forecasts)") +
  th + guides(colour = guide_legend(nrow = 2))
save(p, "fig_coverage.png", w = 8, h = 5)

# 5. by country -----------------------------------------------------------------
pc <- rd("holdout_by_country.csv")
pc <- do.call(rbind, lapply(split(pc, pc$country), function(x) { x$rel <- 1 - x$swis / x$swis[x$model == "baseline"]; x }))
p <- ggplot(pc[pc$model != "baseline", ], aes(country, 100 * rel, fill = model)) + geom_col(position = position_dodge(0.8), width = 0.75) +
  geom_hline(yintercept = 0) + scale_fill_manual(values = pal, labels = lab, name = NULL) +
  labs(x = NULL, y = "Skill vs baseline (%)", title = "Holdout 2024 skill by country (h = 1, as-issued)") + th + guides(fill = guide_legend(nrow = 2))
save(p, "fig_skill_country.png", h = 4)

# 6. decision cost --------------------------------------------------------------
dc <- rd("eval_decision.csv")
dc <- do.call(rbind, lapply(split(dc, list(dc$sample, dc$h, dc$ratio), drop = TRUE), function(x) {
  x$rel <- x$cost / x$cost[x$model == "baseline"]; x }))
dc <- dc[dc$model %in% c("dlnm", sel, "never", "always", "oracle"), ]
p <- ggplot(dc, aes(ratio, rel, colour = model)) + geom_hline(yintercept = 1, linetype = 2) + geom_line() + geom_point(size = 1.2) +
  facet_grid(paste("h =", h) ~ sample) + scale_x_log10(breaks = c(0.02, 0.05, 0.1, 0.2, 0.5)) +
  scale_colour_manual(values = pal, labels = c(lab, never = "Never activate", always = "Always activate", oracle = "Oracle"), name = NULL) +
  coord_cartesian(ylim = c(0, 2)) +
  labs(x = "Cost ratio c/L (activation cost / loss from an unprepared excess week)", y = "Total cost relative to seasonal-baseline rule",
       title = "Newsvendor heat-health activation rule: cost across scenarios", subtitle = "Below 1 = cheaper than acting on the seasonal baseline alone") +
  th + guides(colour = guide_legend(nrow = 2))
save(p, "fig_decision.png", w = 8.5, h = 5)

# 7. reliability ----------------------------------------------------------------
fr <- rd("fresh_predictions.csv"); ev <- rbind(ho, fr)
ev <- ev[ev$mode == "asissued" & ev$h == 1 & ev$model %in% c("baseline", "dlnm", sel), ]
ev$bin <- cut(ev$p_exceed, c(0, 0.05, 0.1, 0.2, 0.3, 0.5, 1), include.lowest = TRUE)
rl <- aggregate(cbind(p = p_exceed, o = event) ~ model + bin, ev, mean); rl$n <- aggregate(event ~ model + bin, ev, length)$event
p <- ggplot(rl, aes(p, o, colour = model)) + geom_abline(linetype = 2) + geom_line() + geom_point(aes(size = n)) +
  scale_colour_manual(values = pal, labels = lab, name = NULL) + scale_size_area(max_size = 4, name = "region-weeks") +
  labs(x = "Forecast probability of a top-decile excess week", y = "Observed frequency",
       title = "Reliability of exceedance probabilities (2024-2026, h = 1, as-issued)") + th
save(p, "fig_reliability.png", w = 6.5, h = 4.6)
cat("figures written to", fig, "\n")
