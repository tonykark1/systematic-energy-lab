#!/usr/bin/env Rscript
old <- setwd(normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value=TRUE)[1])), "..")))
on.exit(setwd(old), add=TRUE)
fig <- "reports/figures/real_research"; dir.create(fig, recursive=TRUE, showWarnings=FALSE)
navy <- "#16324F"; blue <- "#246BCE"; teal <- "#17A398"; orange <- "#F59E0B"; red <- "#D64550"; gray <- "#8993A4"

p <- read.csv("outputs/real/multi_asset_daily_returns.csv"); p$date <- as.Date(p$date)
png(file.path(fig,"01-composite-growth.png"),1600,900,res=160); par(mar=c(4,5,3,1), las=1)
plot(p$date, cumprod(1+p$net_return),type="l",lwd=2,col=blue,xlab="",ylab="Growth of 1",main="Real multi-asset composite after costs")
abline(v=as.Date("2025-03-11"),lty=2,col=gray); text(as.Date("2025-03-11"), par("usr")[4], "final holdout ", adj=c(1.05,1.5), col=gray, cex=.85); grid(); dev.off()

s <- read.csv("outputs/real/multi_asset_signal_metrics.csv"); h <- s[s$sample=="final_holdout",]
sig_label <- function(x) { m <- c(trend="Trend", carry_proxy="Carry proxy", value_proxy="Value proxy", defensive="Defensive", composite="Composite"); ifelse(x %in% names(m), m[x], x) }
png(file.path(fig,"02-signal-holdout.png"),1500,900,res=160); par(mar=c(4,5,3,1))
cols <- ifelse(h$annual_return>=0,teal,red); barplot(h$annual_return*100,names.arg=sig_label(h$signal),las=1,ylim=range(pretty(c(0,1.05*h$annual_return*100),n=8)),axes=FALSE,col=cols,border=NA,ylab="Annualized net return (%)",main="Final holdout signal comparison"); axis(2,at=pretty(c(0,1.05*h$annual_return*100),n=8),las=1); abline(h=0); grid(nx=NA); dev.off()

v <- read.csv("outputs/real/energy_validation_model_comparison.csv"); ho <- read.csv("outputs/real/energy_holdout_model_comparison.csv")
x <- merge(v[,c("model","rmse")],ho[,c("model","rmse")],by="model",suffixes=c("_validation","_holdout")); x <- x[order(x$rmse_validation),]
model_label <- function(x) { m <- c(linear="Linear", neso_official="NESO official", boosted_stumps="Boosted stumps", technical="Technical", naive="Naive"); ifelse(x %in% names(m), m[x], x) }
png(file.path(fig,"03-energy-models.png"),1600,900,res=160); par(mar=c(4,6,3,1), mgp=c(4,1,0))
bp <- barplot(t(as.matrix(x[,c("rmse_validation","rmse_holdout")])),beside=TRUE,names.arg=model_label(x$model),las=1,col=c(blue,orange),border=NA,ylim=c(0,1.08*max(x$rmse_validation,x$rmse_holdout)),ylab="RMSE (MW)",main="Walk-forward validation and untouched holdout"); legend("topleft",c("Validation","Holdout"),fill=c(blue,orange),bty="n"); grid(nx=NA); dev.off()

e <- read.csv("outputs/real/energy_economic_value.csv"); e <- e[order(e$total_cost_gbp),]
png(file.path(fig,"04-reserve-cost.png"),1500,900,res=160); par(mar=c(4,6,3,1))
barplot(e$total_cost_gbp/1000,names.arg=model_label(e$model),las=1,col=ifelse(e$selected_on_validation,teal,gray),border=NA,ylim=range(0, pretty(c(0, 1.05*max(e$total_cost_gbp/1000)))),ylab="Holdout decision cost (GBP thousands)",main="Economic peak-risk decision under disclosed assumptions"); grid(nx=NA); dev.off()

dd <- cumprod(1+p$net_return); dd <- dd/cummax(dd)-1
png(file.path(fig,"05-drawdown.png"),1600,850,res=160); par(mar=c(4,5,3,1), las=1)
plot(p$date,dd*100,type="l",lwd=2,col=red,xlab="",ylab="Drawdown (%)",main="Composite drawdown and regime dispersion"); polygon(c(p$date,rev(p$date)),c(dd*100,rep(0,nrow(p))),col=adjustcolor(red,.2),border=NA); lines(p$date,dd*100,col=red,lwd=2); abline(v=as.Date("2025-03-11"),lty=2,col=gray); text(as.Date("2025-03-11"), par("usr")[3], "final holdout ", adj=c(1.05,-0.6), col=gray, cex=.85); grid(); dev.off()

ex <- read.csv("outputs/real/execution_shortfall.csv")
png(file.path(fig,"06-execution-shortfall.png"),1500,850,res=160); par(mar=c(4,5,3,1))
barplot(ex$shortfall_bps,names.arg=toupper(ex$order_type),las=1,ylim=range(pretty(c(0,1.05*ex$shortfall_bps),n=8)),axes=FALSE,col=ifelse(ex$shortfall_bps<=0,teal,orange),border=NA,ylab="Implementation shortfall (bps)",main="C++20 executable outcomes on real price bars"); axis(2,at=pretty(c(0,1.05*ex$shortfall_bps),n=8),las=1); abline(h=0); grid(nx=NA); dev.off()
# Robustness addendum charts (inputs from scripts/energy_robustness.R)
if (file.exists("outputs/real/energy_regime_errors.csv")) {
  rg <- read.csv("outputs/real/energy_regime_errors.csv")
  ord <- c("all_days","winter_nov_mar","summer_apr_oct","weekdays","weekends","top_decile_peak_days")
  nice <- c(all_days="All days", winter_nov_mar="Winter (Nov-Mar)", summer_apr_oct="Summer (Apr-Oct)",
            weekdays="Weekdays", weekends="Weekends", top_decile_peak_days="Top-decile peaks")
  m <- sapply(ord, function(r) c(rg$rmse_mw[rg$regime==r & rg$model=="linear"], rg$rmse_mw[rg$regime==r & rg$model=="neso_official"]))
  n <- sapply(ord, function(r) rg$n_days[rg$regime==r & rg$model=="linear"])
  png(file.path(fig,"07-energy-regimes.png"),1600,900,res=160); par(mar=c(5,6,3,1), las=1, mgp=c(4,1,0))
  yl <- range(0, pretty(c(0, 1.15*max(m))))
  bp <- barplot(m, beside=TRUE, names.arg=paste0(nice[ord], "\n(n=", n, ")"), col=c(teal,gray), border=NA, ylim=yl, axes=FALSE,
                ylab="Holdout RMSE (MW)", main="Where the linear correction beats NESO (final holdout)", cex.names=.85)
  axis(2, at=pretty(yl)); grid(nx=NA)
  gain <- 100*(m[1,]/m[2,]-1)
  text(colMeans(bp), apply(m,2,max), sprintf("%+.0f%%", gain), pos=3, cex=.9, col=ifelse(gain<0,teal,red), font=2)
  legend("topleft", c("Linear (selected)","NESO official"), fill=c(teal,gray), border=NA, bty="n")
  dev.off()

  sv <- read.csv("outputs/real/energy_reserve_sensitivity.csv"); sv <- sv[sv$reserve_gbp_per_mw_day==50,]
  png(file.path(fig,"08-reserve-sensitivity.png"),1600,850,res=160); par(mar=c(5,6,3,1), las=1, mgp=c(3.5,1,0))
  pens <- sort(unique(sv$penalty_gbp)); thr <- sort(unique(sv$threshold_pct)); cols <- c(blue,teal,orange,red)
  yl <- range(pretty(c(0, sv$linear_saving_gbp/1000)))
  plot(NA, xlim=range(log10(pens)), ylim=yl, xaxt="n", xlab="Shortage penalty per missed peak day (GBP, log scale)",
       ylab="Linear saving vs NESO (GBP k)", main="Reserve-cost saving across assumptions (reserve at GBP 50/MW-day)")
  axis(1, at=log10(pens), labels=paste0(pens/1000,"k")); abline(h=0); grid()
  for (i in seq_along(thr)) { z <- sv[sv$threshold_pct==thr[i],]; z <- z[order(z$penalty_gbp),]
    lines(log10(z$penalty_gbp), z$linear_saving_gbp/1000, col=cols[i], lwd=2.5, type="b", pch=19) }
  legend("bottomleft", sprintf("Peak threshold P%.0f (%d holdout peak days)", 100*thr,
         sapply(thr, function(t) sv$peak_days[sv$threshold_pct==t][1])), col=cols, lwd=2.5, pch=19, bty="n", cex=.85)
  dev.off()
}
# Fresh 2026 one-shot evaluation (inputs from scripts/energy_fresh_2026.R)
if (file.exists("outputs/real/fresh_2026_daily.csv")) {
  fd <- read.csv("outputs/real/fresh_2026_daily.csv"); fd$date <- as.Date(fd$date)
  roll <- function(lo, hi) as.numeric(stats::filter(as.numeric(fd$actual >= lo & fd$actual <= hi), rep(1/90, 90), sides = 1))
  fg <- read.csv("outputs/real/fresh_2026_reserve_grid.csv")
  png(file.path(fig,"09-fresh-2026.png"),1800,820,res=160); par(mfrow=c(1,2), mar=c(5,5.5,3,1), las=1, mgp=c(3.8,1,0))
  plot(fd$date, 100*roll(fd$split_lower, fd$split_upper), type="l", lwd=2.5, col=gray, ylim=c(70,100), xlab="",
       ylab="Rolling 90-day coverage (%)", main="2026: 90% interval coverage")
  lines(fd$date, 100*roll(fd$aci_lower, fd$aci_upper), lwd=2.5, col=teal); abline(h=90, lty=2); grid()
  legend("bottomleft", c("Split conformal (baseline)", "Adaptive conformal (gamma 0.01)"), col=c(gray,teal), lwd=2.5, bty="n", cex=.85)
  cf <- 500*fg$reserve_gbp_per_mw_day/fg$penalty_gbp; sv <- (fg$point_linear - fg$newsvendor_conformal_linear)/1000
  plot(log10(pmin(cf, 1)), sv, pch=19, col=adjustcolor(ifelse(sv>0,teal,ifelse(sv<0,red,gray)),.8), xaxt="n",
       xlab="Cost ratio reserve / penalty (log scale)", ylab="Saving vs point rule (GBP k)",
       main="2026: newsvendor rule across 60 cost scenarios")
  ax <- c(.0625,.125,.25,.5,1); axis(1, at=log10(ax), labels=ax); abline(h=0); abline(v=log10(.5), lty=2, col=gray); grid()
  text(log10(.5), max(sv), "  fractile 0.5", adj=c(0,1), col=gray, cex=.8)
  dev.off()
}
cat("Real research charts complete.\n")
