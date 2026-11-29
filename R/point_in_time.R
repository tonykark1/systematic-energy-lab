#' Fail when any feature was unavailable at its decision time
#'
#' @param feature_frame data.frame containing decision and publication timestamps.
#' @param decision_col Decision timestamp column.
#' @param publication_cols Publication timestamp columns to validate.
#' @return The input invisibly.
assert_point_in_time <- function(feature_frame, decision_col = "decision_at",
                                 publication_cols = grep("published_at$", names(feature_frame), value = TRUE)) {
  if (!decision_col %in% names(feature_frame)) stop("Missing decision timestamp column")
  decision <- as.POSIXct(feature_frame[[decision_col]], tz = "UTC")
  for (nm in publication_cols) {
    published <- as.POSIXct(feature_frame[[nm]], tz = "UTC")
    bad <- which(!is.na(published) & !is.na(decision) & published > decision)
    if (length(bad)) {
      stop(sprintf("Point-in-time violation in %s at row %d: published after decision", nm, bad[[1L]]))
    }
  }
  invisible(feature_frame)
}

#' Point-in-time as-of join
pit_asof_join <- function(decisions, observations, by = "asset",
                          decision_col = "decision_at", observed_col = "observed_at",
                          published_col = "published_at", value_col = "value") {
  required_d <- c(by, decision_col)
  required_o <- c(by, observed_col, published_col, value_col)
  if (!all(required_d %in% names(decisions)) || !all(required_o %in% names(observations))) {
    stop("Missing columns for point-in-time as-of join")
  }
  rows <- lapply(seq_len(nrow(decisions)), function(i) {
    d <- decisions[i, , drop = FALSE]
    ok <- observations[[by]] == d[[by]][[1L]] &
      observations[[observed_col]] <= d[[decision_col]][[1L]] &
      observations[[published_col]] <= d[[decision_col]][[1L]]
    candidates <- observations[ok, , drop = FALSE]
    if (!nrow(candidates)) {
      d[[value_col]] <- NA_real_
      d[[published_col]] <- as.POSIXct(NA, tz = "UTC")
    } else {
      ord <- order(candidates[[observed_col]], candidates[[published_col]], decreasing = TRUE)
      best <- candidates[ord[[1L]], , drop = FALSE]
      d[[value_col]] <- best[[value_col]][[1L]]
      d[[published_col]] <- best[[published_col]][[1L]]
    }
    d
  })
  out <- do.call(rbind, rows)
  rownames(out) <- NULL
  assert_point_in_time(out, decision_col, published_col)
  out
}

