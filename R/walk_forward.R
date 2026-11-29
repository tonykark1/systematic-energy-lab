walk_forward_splits <- function(n, initial_train, validation_size, step_size = validation_size) {
  n <- as.integer(n)
  ends <- seq.int(initial_train, n - validation_size, by = step_size)
  lapply(ends, function(train_end) list(
    train = seq_len(train_end),
    validation = seq.int(train_end + 1L, min(n, train_end + validation_size))
  ))
}

#' Leakage-controlled expanding-window model comparison
walk_forward_predict <- function(data, feature_cols, target_col,
                                 initial_train, validation_size, step_size = validation_size,
                                 models = c("naive", "technical", "linear", "boosted_stumps"),
                                 boosting_rounds = 40L, learning_rate = 0.05) {
  x <- data[, feature_cols, drop = FALSE]
  y <- data[[target_col]]
  splits <- walk_forward_splits(nrow(data), initial_train, validation_size, step_size)
  predictions <- list()
  diagnostics <- list()
  id <- 1L
  for (fold in seq_along(splits)) {
    s <- splits[[fold]]
    prep <- fit_preprocessor(x[s$train, , drop = FALSE])
    x_train <- apply_preprocessor(prep, x[s$train, , drop = FALSE])
    x_valid <- apply_preprocessor(prep, x[s$validation, , drop = FALSE])
    for (model_name in models) {
      model <- fit_research_model(model_name, x_train, y[s$train],
                                  boosting_rounds = boosting_rounds,
                                  learning_rate = learning_rate)
      pred <- predict(model, x_valid)
      predictions[[id]] <- data.frame(fold = fold, row_id = s$validation,
                                       model = model_name, actual = y[s$validation],
                                       prediction = pred, stringsAsFactors = FALSE)
      diagnostics[[id]] <- data.frame(fold = fold, model = model_name,
                                       train_end = max(s$train), valid_end = max(s$validation),
                                       fitted_features = paste(prep$columns, collapse = ";"),
                                       stringsAsFactors = FALSE)
      id <- id + 1L
    }
  }
  pred <- do.call(rbind, predictions)
  diag <- do.call(rbind, diagnostics)
  comparison <- do.call(rbind, lapply(split(pred, pred$model), function(z) {
    data.frame(model = z$model[[1L]], rmse = rmse(z$actual, z$prediction),
               mae = mae(z$actual, z$prediction), rows = sum(is.finite(z$prediction)))
  }))
  rownames(comparison) <- NULL
  list(predictions = pred, diagnostics = diag, comparison = comparison, splits = splits)
}

protocol_fingerprint <- function(protocol) {
  f <- tempfile(fileext = ".rds")
  on.exit(unlink(f), add = TRUE)
  saveRDS(protocol, f, version = 3)
  unname(tools::md5sum(f))
}

#' Evaluate a final holdout only once for a frozen protocol
evaluate_holdout_once <- function(protocol, evaluator, guard_path, reset = FALSE) {
  if (!isTRUE(protocol$frozen)) stop("Protocol must be frozen before final holdout evaluation")
  fingerprint <- protocol_fingerprint(protocol)
  if (file.exists(guard_path) && !reset) {
    previous <- readLines(guard_path, warn = FALSE)
    stop(sprintf("Final holdout already evaluated (protocol %s)", previous[[1L]]))
  }
  dir.create(dirname(guard_path), recursive = TRUE, showWarnings = FALSE)
  result <- evaluator()
  frozen_at <- if (!is.null(protocol$frozen_at)) as.character(protocol$frozen_at) else "protocol_frozen"
  writeLines(c(fingerprint, frozen_at), guard_path)
  result
}
