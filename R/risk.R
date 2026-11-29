strategy_metrics <- function(returns, turnover = NULL, periods = 252) {
  x <- returns[is.finite(returns)]
  data.frame(
    annual_return = if (length(x)) mean(x) * periods else NA_real_,
    annual_volatility = if (length(x) > 1L) stats::sd(x) * sqrt(periods) else NA_real_,
    sharpe = annualized_sharpe(x, periods),
    max_drawdown = max_drawdown(x),
    expected_shortfall_975 = historical_es(x, 0.975),
    turnover = if (is.null(turnover)) NA_real_ else sum(turnover, na.rm = TRUE)
  )
}

subperiod_metrics <- function(dates, returns, frequency = "year") {
  dates <- as.Date(dates)
  key <- if (frequency == "year") format(dates, "%Y") else format(dates, "%Y-%m")
  rows <- lapply(split(seq_along(returns), key), function(idx) {
    cbind(subperiod = key[idx[[1L]]], strategy_metrics(returns[idx]))
  })
  out <- do.call(rbind, rows)
  rownames(out) <- NULL
  out
}

factor_attribution <- function(strategy_returns, factors) {
  factors <- as.data.frame(factors)
  fit <- stats::lm(strategy_returns ~ ., data = factors)
  beta <- stats::coef(fit)
  contributions <- vapply(names(factors), function(nm) beta[[nm]] * mean(factors[[nm]], na.rm = TRUE), numeric(1))
  data.frame(term = c("alpha", names(contributions)),
             contribution = c(beta[["(Intercept)"]], contributions), row.names = NULL)
}

scenario_analysis <- function(weights, shocks) {
  weights <- as.numeric(weights)
  shocks <- as.matrix(shocks)
  if (ncol(shocks) != length(weights)) stop("Scenario and weight dimensions differ")
  data.frame(scenario = rownames(shocks) %||% paste0("scenario_", seq_len(nrow(shocks))),
             portfolio_return = drop(shocks %*% weights), row.names = NULL)
}

`%||%` <- function(x, y) if (is.null(x)) y else x

adjust_research_tests <- function(results, p_col = "p_value") {
  if (!p_col %in% names(results)) stop("Missing p-value column")
  results$adjusted_p_value <- stats::p.adjust(results[[p_col]], method = "BH")
  results$discovery_5pct <- results$adjusted_p_value <= 0.05
  results
}

moving_block_p_value <- function(x, block_length = 20L, reps = 999L,
                                 alternative = c("greater", "less", "two.sided"), seed = 20260801) {
  alternative <- match.arg(alternative)
  x <- x[is.finite(x)]
  if (length(x) < 2L) return(NA_real_)
  observed <- mean(x)
  centred <- x - observed
  n <- length(centred)
  block_length <- min(as.integer(block_length), n)
  old_seed <- if (exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)) get(".Random.seed", .GlobalEnv) else NULL
  on.exit({
    if (is.null(old_seed)) {
      if (exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)) rm(".Random.seed", envir = .GlobalEnv)
    } else assign(".Random.seed", old_seed, envir = .GlobalEnv)
  }, add = TRUE)
  set.seed(seed)
  boot <- replicate(reps, {
    starts <- sample.int(n, ceiling(n / block_length), replace = TRUE)
    draw <- unlist(lapply(starts, function(s) centred[((s - 1L + seq_len(block_length) - 1L) %% n) + 1L]),
                   use.names = FALSE)
    mean(head(draw, n))
  })
  if (alternative == "greater") return((1 + sum(boot >= observed)) / (reps + 1))
  if (alternative == "less") return((1 + sum(boot <= observed)) / (reps + 1))
  (1 + sum(abs(boot) >= abs(observed))) / (reps + 1)
}

capacity_summary <- function(backtest, capital, max_participation = 0.10) {
  data.frame(
    assumed_capital = capital,
    max_allowed_participation = max_participation,
    realized_max_participation = max(backtest$participation, na.rm = TRUE),
    binding_days = sum(backtest$participation >= max_participation - 1e-12, na.rm = TRUE),
    total_turnover = sum(backtest$turnover, na.rm = TRUE)
  )
}
