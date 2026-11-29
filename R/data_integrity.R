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
    unname(tools::sha256sum(full))
  }, character(1))
  ok <- !is.na(actual) & actual == unname(expected)
  result <- data.frame(path = names(expected), expected_sha256 = unname(expected),
                       actual_sha256 = unname(actual), verified = ok, row.names = NULL)
  if (!all(ok)) stop("Data manifest verification failed")
  result
}

