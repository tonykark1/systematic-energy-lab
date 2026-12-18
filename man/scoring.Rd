\name{weighted_interval_score}
\alias{weighted_interval_score}
\alias{brier_score}
\alias{quantile_coverage}
\alias{file_sha256}
\title{Quantile-forecast scores, Brier score, interval coverage and file hashing}
\description{
\code{weighted_interval_score} returns per-observation weighted interval scores (Bracher et al. 2021)
for a matrix of predictive quantiles. \code{brier_score} returns squared probability errors.
\code{quantile_coverage} returns 0/1 coverage of the central interval at \code{level}.
\code{file_sha256} hashes a file with \code{tools::sha256sum} when available (R >= 4.5) or the system
\code{sha256sum}/\code{shasum} binary otherwise.
}
\usage{
weighted_interval_score(y, quantiles, taus)
brier_score(p, event)
quantile_coverage(y, quantiles, taus, level)
file_sha256(path)
}
\arguments{
\item{y}{Observations.}
\item{quantiles}{Matrix of predictive quantiles, one row per observation.}
\item{taus}{Quantile levels; must contain 0.5 and symmetric pairs.}
\item{p}{Forecast probabilities.}
\item{event}{Observed 0/1 outcomes.}
\item{level}{Central interval level, e.g. 0.9.}
\item{path}{File path.}
}
\value{Numeric vectors (or a character hash for \code{file_sha256}).}
\examples{
weighted_interval_score(3, matrix(c(-2, -1, 0, 1, 2), 1), c(0.05, 0.25, 0.5, 0.75, 0.95))
}
