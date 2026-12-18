read_manifest_hashes <- function(path) {
  lines <- readLines(path, warn = FALSE)
  paths <- sub("^\\s*- path:\\s*", "", grep("^\\s*- path:", lines, value = TRUE))
  hashes <- sub("^\\s*sha256:\\s*", "", grep("^\\s*sha256:", lines, value = TRUE))
  if (length(paths) != length(hashes)) stop("Manifest paths and hashes do not reconcile")
  setNames(hashes, paths)
}

verify_data_manifest <- function(root = ".") {
  manifest <- file.path(root, "data", "raw", "data_manifest.yml")
  expected <- read_manifest_hashes(manifest)
  actual <- vapply(names(expected), function(path) {
    full <- file.path(root, path)
    if (!file.exists(full)) return(NA_character_)
    file_sha256(full)
  }, character(1))
  ok <- !is.na(actual) & actual == unname(expected)
  result <- data.frame(path = names(expected), expected_sha256 = unname(expected),
                       actual_sha256 = unname(actual), verified = ok, row.names = NULL)
  if (!all(ok)) stop("Data manifest verification failed")
  result
}


# SHA-256 of one file. tools::sha256sum() exists only from R 4.5; older R falls back to the
# system `sha256sum` (or `shasum -a 256`) binary so manifests verify on R >= 4.3 as documented.
file_sha256 <- function(path) {
  if (exists("sha256sum", envir = asNamespace("tools"), inherits = FALSE)) {
    return(unname(get("sha256sum", envir = asNamespace("tools"))(path)))
  }
  tool <- Sys.which(c("sha256sum", "shasum"))
  if (nzchar(tool[[1L]])) out <- system2(tool[[1L]], shQuote(path), stdout = TRUE)
  else if (nzchar(tool[[2L]])) out <- system2(tool[[2L]], c("-a", "256", shQuote(path)), stdout = TRUE)
  else stop("No SHA-256 implementation available (need R >= 4.5 or sha256sum)")
  sub("\\s.*$", "", out[[1L]])
}
