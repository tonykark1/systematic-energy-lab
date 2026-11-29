#!/usr/bin/env Rscript

args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
script_path <- if (length(file_arg)) sub("^--file=", "", file_arg[[1L]]) else "scripts/build_charts.R"
root <- normalizePath(file.path(dirname(script_path), ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "DESCRIPTION"))) root <- normalizePath(".", mustWork = TRUE)
old <- setwd(root)
on.exit(setwd(old), add = TRUE)
dir.create("tmp/pdfs", recursive = TRUE, showWarnings = FALSE)

colors <- c(navy = "#16324F", blue = "#246BCE", teal = "#17A398", orange = "#F59E0B",
            red = "#D64550", gray = "#8993A4")

returns <- read.csv("outputs/multi_asset_returns.csv")
png("tmp/pdfs/wealth.png", 1600, 850, res = 160, bg = "white")
par(mar = c(4.5, 5, 2.2, 1), las = 1, family = "sans")
wealth <- cbind(Net = cumprod(1 + returns$net_return), Gross = cumprod(1 + returns$gross_return),
                Benchmark = cumprod(1 + returns$benchmark_return))
matplot(as.Date(returns$date), wealth, type = "l", lty = 1, lwd = c(3, 2, 2),
        col = c(colors[["blue"]], colors[["teal"]], colors[["gray"]]),
        xlab = "", ylab = "Growth of 1", main = "Cost-aware multi-asset performance")
grid(col = "#E6EAF0")
legend("topleft", legend = colnames(wealth), col = c(colors[["blue"]], colors[["teal"]], colors[["gray"]]),
       lty = 1, lwd = c(3, 2, 2), bty = "n", horiz = TRUE)
dev.off()

signals <- read.csv("outputs/signal_comparison.csv")
strategy <- read.csv("outputs/strategy_metrics.csv")
benchmark_sharpe <- strategy$sharpe[strategy$track == "multi_asset" & strategy$series == "benchmark"]
png("tmp/pdfs/signals.png", 1600, 850, res = 160, bg = "white")
par(mar = c(5, 5, 2.2, 1), las = 1, family = "sans")
signal_sharpes <- rbind(Gross = signals$sharpe, Net = signals$net_sharpe)
bp <- barplot(signal_sharpes, beside = TRUE, names.arg = signals$signal,
              col = c(colors[["teal"]], colors[["blue"]]), border = NA,
              ylab = "Annualized Sharpe", main = "Signal comparison under identical costs")
abline(h = 0, col = colors[["navy"]], lwd = 1.5)
abline(h = benchmark_sharpe, col = colors[["gray"]], lwd = 2, lty = 2)
grid(nx = NA, ny = NULL, col = "#E6EAF0")
legend("topright", legend = c("Gross", "Net", "Benchmark"),
       fill = c(colors[["teal"]], colors[["blue"]], NA),
       border = c(NA, NA, NA), lty = c(NA, NA, 2), col = c(NA, NA, colors[["gray"]]), bty = "n")
dev.off()

validation <- read.csv("outputs/model_comparison.csv")
holdout <- read.csv("outputs/holdout_model_comparison.csv")
models <- validation$model
matrix_rmse <- rbind(Validation = validation$rmse[match(models, validation$model)],
                     Holdout = holdout$rmse[match(models, holdout$model)])
png("tmp/pdfs/models.png", 1600, 850, res = 160, bg = "white")
par(mar = c(5.5, 5, 2.2, 1), las = 1, family = "sans")
barplot(matrix_rmse, beside = TRUE, names.arg = gsub("_", " ", models),
        col = c(colors[["blue"]], colors[["orange"]]), border = NA,
        ylab = "RMSE (MWh)", main = "Next-day load forecast: validation versus holdout")
legend("topright", legend = rownames(matrix_rmse), fill = c(colors[["blue"]], colors[["orange"]]), bty = "n")
grid(nx = NA, ny = NULL, col = "#E6EAF0")
dev.off()

energy <- read.csv("outputs/energy_economic_signal.csv")
png("tmp/pdfs/energy_performance.png", 1600, 850, res = 160, bg = "white")
par(mar = c(4.5, 5, 2.2, 1), las = 1, family = "sans")
energy_wealth <- cbind(Net = cumprod(1 + energy$net_strategy_return),
                       Gross = cumprod(1 + energy$gross_strategy_return),
                       Benchmark = cumprod(1 + energy$energy_return))
matplot(as.Date(energy$date), energy_wealth, type = "l", lty = 1, lwd = c(3, 2, 2),
        col = c(colors[["blue"]], colors[["teal"]], colors[["gray"]]),
        xlab = "", ylab = "Growth of 1", main = "Energy peak-risk signal: gross, net, and benchmark")
grid(col = "#E6EAF0")
legend("topleft", legend = colnames(energy_wealth),
       col = c(colors[["blue"]], colors[["teal"]], colors[["gray"]]),
       lty = 1, lwd = c(3, 2, 2), bty = "n", horiz = TRUE)
dev.off()

shortfall <- read.csv("outputs/implementation_shortfall.csv")
png("tmp/pdfs/execution.png", 1600, 850, res = 160, bg = "white")
par(mar = c(5, 5, 2.2, 1), las = 1, family = "sans")
bp <- barplot(shortfall$shortfall_bps, names.arg = toupper(shortfall$order_type),
              col = colors[["teal"]], border = NA, ylab = "Implementation shortfall (bps)",
              main = "Bar-level executable-order comparison")
grid(nx = NA, ny = NULL, col = "#E6EAF0")
text(bp, shortfall$shortfall_bps, labels = sprintf("%.2f", shortfall$shortfall_bps), pos = 3)
dev.off()
