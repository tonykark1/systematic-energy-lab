\name{binary_events}
\alias{brier_score}
\alias{log_score_binary}
\alias{roc_auc}
\alias{average_precision}
\alias{reliability_table}
\alias{fit_logistic_ridge}
\alias{predict.sel_logistic}
\alias{gpd_fit}
\alias{gpd_survival}
\alias{prob_exceed_gpd}
\alias{cost_loss_expense}
\alias{relative_economic_value}
\alias{sha256_file}
\title{Binary-event forecasting: scores, ridge logistic, GPD tail and cost-loss value}
\usage{
brier_score(p, y)
log_score_binary(p, y, eps = 1e-4)
roc_auc(p, y)
average_precision(p, y)
reliability_table(p, y, bins = c(0, 0.02, 0.05, 0.1, 0.2, 0.3, 0.5, 0.7, 1))
fit_logistic_ridge(x, y, ridge = 1e-2, max_iter = 100L, tol = 1e-10)
\method{predict}{sel_logistic}(object, newdata, ...)
gpd_fit(excess)
gpd_survival(x, sigma, xi)
prob_exceed_gpd(quantiles, taus, threshold, gpd)
cost_loss_expense(action, event, cost, loss = 1)
relative_economic_value(expense, event, cost, loss = 1)
sha256_file(path)
}
\arguments{
\item{p}{Forecast probabilities.} \item{y}{Binary outcomes.} \item{eps}{Probability clip.}
\item{bins}{Reliability bin edges.} \item{x}{Design matrix, or GPD excess values.}
\item{ridge}{Ridge penalty on standardised slopes.} \item{max_iter, tol}{Damped-Newton controls.}
\item{object}{A \code{sel_logistic} fit.} \item{newdata}{New design matrix.} \item{...}{Unused.}
\item{excess}{Exceedances over a threshold.} \item{sigma, xi}{GPD scale and shape.}
\item{quantiles, taus}{Predictive quantile matrix and its levels.} \item{threshold}{Event threshold.}
\item{gpd}{List with \code{sigma} and \code{xi}.} \item{action, event}{0/1 vectors.}
\item{cost, loss}{Alert cost and loss of an unprotected event.} \item{expense}{Output of \code{cost_loss_expense}.}
\item{path}{File path.}
}
\value{Per-case losses, scalar scores, a fitted model, a data frame, or a probability vector.}
\description{Tools added for the air-quality exceedance track; domain-agnostic.}
