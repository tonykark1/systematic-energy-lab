#!/usr/bin/env Rscript
old <- setwd(normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value=TRUE)[1])), "..")))
on.exit(setwd(old), add=TRUE)
fig <- "reports/figures/real_research"; dir.create(fig, recursive=TRUE, showWarnings=FALSE)
navy <- "#16324F"; blue <- "#246BCE"; teal <- "#17A398"; orange <- "#F59E0B"; red <- "#D64550"; gray <- "#8993A4"

p <- read.csv("outputs/real/multi_asset_daily_returns.csv"); p$date <- as.Date(p$date)
png(file.path(fig,"01-composite-growth.png"),1600,900,res=160); par(mar=c(4,5,3,1))
plot(p$date, cumprod(1+p$net_return),type="l",lwd=2,col=blue,xlab="",ylab="Growth of 1",main="Real multi-asset composite after costs")
abline(v=as.Date("2025-03-11"),lty=2,col=gray); grid(); dev.off()

s <- read.csv("outputs/real/multi_asset_signal_metrics.csv"); h <- s[s$sample=="final_holdout",]
png(file.path(fig,"02-signal-holdout.png"),1500,900,res=160); par(mar=c(7,5,3,1))
cols <- ifelse(h$annual_return>=0,teal,red); barplot(h$annual_return*100,names.arg=h$signal,las=2,col=cols,border=NA,ylab="Annualized net return (%)",main="Final holdout signal comparison"); abline(h=0); grid(nx=NA); dev.off()

v <- read.csv("outputs/real/energy_validation_model_comparison.csv"); ho <- read.csv("outputs/real/energy_holdout_model_comparison.csv")
x <- merge(v[,c("model","rmse")],ho[,c("model","rmse")],by="model",suffixes=c("_validation","_holdout")); x <- x[order(x$rmse_validation),]
png(file.path(fig,"03-energy-models.png"),1600,900,res=160); par(mar=c(7,5,3,1))
bp <- barplot(t(as.matrix(x[,c("rmse_validation","rmse_holdout")])),beside=TRUE,names.arg=x$model,las=2,col=c(blue,orange),border=NA,ylab="RMSE (MW)",main="Walk-forward validation and untouched holdout"); legend("topright",c("Validation","Holdout"),fill=c(blue,orange),bty="n"); grid(nx=NA); dev.off()

e <- read.csv("outputs/real/energy_economic_value.csv"); e <- e[order(e$total_cost_gbp),]
png(file.path(fig,"04-reserve-cost.png"),1500,900,res=160); par(mar=c(7,6,3,1))
barplot(e$total_cost_gbp/1000,names.arg=e$model,las=2,col=ifelse(e$selected_on_validation,teal,gray),border=NA,ylab="Holdout decision cost (GBP thousands)",main="Economic peak-risk decision under disclosed assumptions"); grid(nx=NA); dev.off()

dd <- cumprod(1+p$net_return); dd <- dd/cummax(dd)-1
png(file.path(fig,"05-drawdown.png"),1600,850,res=160); par(mar=c(4,5,3,1))
plot(p$date,dd*100,type="l",lwd=2,col=red,xlab="",ylab="Drawdown (%)",main="Composite drawdown and regime dispersion"); polygon(c(p$date,rev(p$date)),c(dd*100,rep(0,nrow(p))),col=adjustcolor(red,.2),border=NA); lines(p$date,dd*100,col=red,lwd=2); grid(); dev.off()

ex <- read.csv("outputs/real/execution_shortfall.csv")
png(file.path(fig,"06-execution-shortfall.png"),1500,850,res=160); par(mar=c(6,5,3,1))
barplot(ex$shortfall_bps,names.arg=ex$order_type,las=2,col=ifelse(ex$shortfall_bps<=0,teal,orange),border=NA,ylab="Implementation shortfall (bps)",main="C++20 executable outcomes on real price bars"); abline(h=0); grid(nx=NA); dev.off()
cat("Real research charts complete.\n")
