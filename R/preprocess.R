#' Fit imputation, scaling, and variance screening on training data only
fit_preprocessor <- function(x, variance_floor = 1e-12) {
  x <- as.data.frame(x)
  numeric_cols <- names(x)[vapply(x, is.numeric, logical(1))]
  if (!length(numeric_cols)) stop("No numeric model features")
  medians <- vapply(x[numeric_cols], function(z) {
    v <- stats::median(z[is.finite(z)], na.rm = TRUE)
    if (is.finite(v)) v else 0
  }, numeric(1))
  clean <- x[numeric_cols]
  for (nm in numeric_cols) clean[[nm]][!is.finite(clean[[nm]])] <- medians[[nm]]
  means <- vapply(clean, mean, numeric(1))
  sds <- vapply(clean, stats::sd, numeric(1))
  keep <- is.finite(sds) & sds > variance_floor
  if (!any(keep)) stop("All model features have zero variance")
  structure(list(columns = numeric_cols[keep], medians = medians[numeric_cols[keep]],
                 means = means[numeric_cols[keep]], sds = sds[numeric_cols[keep]]),
            class = "sel_preprocessor")
}

apply_preprocessor <- function(object, x) {
  x <- as.data.frame(x)
  missing <- setdiff(object$columns, names(x))
  if (length(missing)) stop("Prediction data is missing fitted feature columns")
  out <- x[object$columns]
  for (nm in object$columns) {
    out[[nm]][!is.finite(out[[nm]])] <- object$medians[[nm]]
    out[[nm]] <- (out[[nm]] - object$means[[nm]]) / object$sds[[nm]]
  }
  as.matrix(out)
}

