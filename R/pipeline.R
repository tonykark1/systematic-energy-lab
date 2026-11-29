enforce_gross_limit <- function(data, weight_col = "signal", date_col = "date", gross_limit = 2) {
  groups <- split(seq_len(nrow(data)), data[[date_col]])
  for (idx in groups) {
    gross <- sum(abs(data[[weight_col]][idx]), na.rm = TRUE)
    if (gross > gross_limit) data[[weight_col]][idx] <- data[[weight_col]][idx] * gross_limit / gross
  }
  data
}

aggregate_portfolio_returns <- function(backtest, date_col = "date") {
  rows <- lapply(split(backtest, backtest[[date_col]]), function(z) {
    data.frame(date = as.Date(z[[date_col]][[1L]]), gross_return = sum(z$gross_return, na.rm = TRUE),
               net_return = sum(z$net_return, na.rm = TRUE),
               benchmark_return = mean(z$realized_return, na.rm = TRUE),
               turnover = sum(z$turnover, na.rm = TRUE),
               gross_exposure = sum(abs(z$position), na.rm = TRUE),
               net_exposure = sum(z$position, na.rm = TRUE))
  })
  out <- do.call(rbind, rows)
  rownames(out) <- NULL
  out[order(out$date), ]
}

fit_and_predict_models <- function(train, test, feature_cols, target_col, models,
                                   boosting_rounds = 40L, learning_rate = 0.05) {
  prep <- fit_preprocessor(train[, feature_cols, drop = FALSE])
  x_train <- apply_preprocessor(prep, train[, feature_cols, drop = FALSE])
  x_test <- apply_preprocessor(prep, test[, feature_cols, drop = FALSE])
  rows <- lapply(models, function(model_name) {
    model <- fit_research_model(model_name, x_train, train[[target_col]],
                                boosting_rounds = boosting_rounds, learning_rate = learning_rate)
    data.frame(model = model_name, row_id = seq_len(nrow(test)), actual = test[[target_col]],
               prediction = predict(model, x_test), stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}

