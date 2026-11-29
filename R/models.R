fit_linear_model <- function(x, y, ridge = 1e-8) {
  x <- cbind(intercept = 1, as.matrix(x))
  ok <- is.finite(y) & apply(x, 1L, function(z) all(is.finite(z)))
  x <- x[ok, , drop = FALSE]
  y <- y[ok]
  penalty <- diag(ridge, ncol(x))
  penalty[1L, 1L] <- 0
  beta <- solve(crossprod(x) + penalty, crossprod(x, y))
  structure(list(beta = beta), class = "sel_linear")
}

predict.sel_linear <- function(object, newdata, ...) {
  drop(cbind(intercept = 1, as.matrix(newdata)) %*% object$beta)
}

fit_boosted_stumps <- function(x, y, rounds = 40L, learning_rate = 0.05,
                               candidate_quantiles = seq(0.1, 0.9, by = 0.1)) {
  x <- as.matrix(x)
  ok <- is.finite(y) & apply(x, 1L, function(z) all(is.finite(z)))
  x <- x[ok, , drop = FALSE]
  y <- y[ok]
  initial <- mean(y)
  fitted <- rep(initial, length(y))
  stumps <- vector("list", rounds)
  for (m in seq_len(rounds)) {
    residual <- y - fitted
    best <- list(loss = Inf)
    for (j in seq_len(ncol(x))) {
      cuts <- unique(as.numeric(stats::quantile(x[, j], candidate_quantiles,
                                                na.rm = TRUE, names = FALSE)))
      for (cut in cuts) {
        left <- x[, j] <= cut
        if (!any(left) || all(left)) next
        lv <- mean(residual[left])
        rv <- mean(residual[!left])
        update <- ifelse(left, lv, rv)
        loss <- sum((residual - update)^2)
        if (loss < best$loss) best <- list(loss = loss, feature = j, cut = cut,
                                           left = lv, right = rv)
      }
    }
    if (!is.finite(best$loss)) {
      stumps <- stumps[seq_len(m - 1L)]
      break
    }
    step <- ifelse(x[, best$feature] <= best$cut, best$left, best$right)
    fitted <- fitted + learning_rate * step
    stumps[[m]] <- best
  }
  structure(list(initial = initial, learning_rate = learning_rate, stumps = stumps,
                 feature_names = colnames(x)), class = "sel_boosted_stumps")
}

predict.sel_boosted_stumps <- function(object, newdata, ...) {
  x <- as.matrix(newdata)
  out <- rep(object$initial, nrow(x))
  for (s in object$stumps) {
    if (is.null(s)) next
    out <- out + object$learning_rate * ifelse(x[, s$feature] <= s$cut, s$left, s$right)
  }
  out
}

boosting_importance <- function(object) {
  if (!length(object$stumps)) return(data.frame(feature = character(), splits = integer()))
  ids <- vapply(object$stumps, function(s) s$feature, integer(1))
  tab <- table(object$feature_names[ids])
  data.frame(feature = names(tab), splits = as.integer(tab), row.names = NULL)
}

fit_research_model <- function(type, x, y, technical_feature = 1L,
                               boosting_rounds = 40L, learning_rate = 0.05) {
  type <- match.arg(type, c("naive", "technical", "linear", "boosted_stumps"))
  if (type == "naive") return(structure(list(value = mean(y, na.rm = TRUE)), class = "sel_naive"))
  if (type == "technical") {
    direction <- sign(stats::cov(x[, technical_feature], y, use = "complete.obs"))
    if (!is.finite(direction) || direction == 0) direction <- 1
    return(structure(list(feature = technical_feature, direction = direction,
                          centre = mean(y, na.rm = TRUE), scale = safe_sd(y)), class = "sel_technical"))
  }
  if (type == "linear") return(fit_linear_model(x, y))
  fit_boosted_stumps(x, y, rounds = boosting_rounds, learning_rate = learning_rate)
}

predict.sel_naive <- function(object, newdata, ...) rep(object$value, nrow(newdata))

predict.sel_technical <- function(object, newdata, ...) {
  object$centre + object$direction * object$scale * sign(newdata[, object$feature]) * 0.25
}

