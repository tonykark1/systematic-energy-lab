read_manifest_hashes <- function(path) {
  lines <- readLines(path, warn = FALSE)
  paths <- sub("^\\s*- path:\\s*", "", grep("^\\s*- path:", lines, value = TRUE))
  hashes <- sub("^\\s*sha256:\\s*", "", grep("^\\s*sha256:", lines, value = TRUE))
  if (length(paths) != length(hashes)) stop("Manifest paths and hashes do not reconcile")
  setNames(hashes, paths)
}

sha256_file <- function(path) {
  # tools::sha256sum exists only in R >= 4.5; fall back to the system utility.
  if (exists("sha256sum", envir = asNamespace("tools"), inherits = FALSE)) {
    return(unname(get("sha256sum", envir = asNamespace("tools"))(path)))
  }
  out <- system2("sha256sum", shQuote(path), stdout = TRUE)
  sub("\\s.*$", "", out)
}

verify_data_manifest <- function(root = ".", manifest = NULL) {
  if (is.null(manifest)) manifest <- file.path(root, "data", "raw", "data_manifest.yml")
  expected <- read_manifest_hashes(manifest)
  actual <- vapply(names(expected), function(path) {
    full <- file.path(root, path)
    if (!file.exists(full)) return(NA_character_)
    sha256_file(full)
  }, character(1))
  ok <- !is.na(actual) & actual == unname(expected)
  result <- data.frame(path = names(expected), expected_sha256 = unname(expected),
                       actual_sha256 = unname(actual), verified = ok, row.names = NULL)
  if (!all(ok)) stop("Data manifest verification failed")
  result
}

