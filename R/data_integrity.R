read_manifest_hashes <- function(path) {
  lines <- readLines(path, warn = FALSE)
  paths <- sub("^\\s*- path:\\s*", "", grep("^\\s*- path:", lines, value = TRUE))
  hashes <- sub("^\\s*sha256:\\s*", "", grep("^\\s*sha256:", lines, value = TRUE))
  if (length(paths) != length(hashes)) stop("Manifest paths and hashes do not reconcile")
  setNames(hashes, paths)
}

# SHA-256 of a file. tools::sha256sum exists only from R 4.5; older R falls back to the
# system `sha256sum`/`shasum` utility so manifests verify on the same bytes everywhere.
sha256_file <- function(path) {
  vapply(path, function(p) {
    if (!file.exists(p)) return(NA_character_)
    if (exists("sha256sum", envir = asNamespace("tools"), inherits = FALSE)) {
      return(unname(get("sha256sum", envir = asNamespace("tools"))(p)))
    }
    cmd <- if (nzchar(Sys.which("sha256sum"))) c("sha256sum", "") else c("shasum", "-a 256")
    out <- system2(cmd[1], c(cmd[2], shQuote(p)), stdout = TRUE)
    sub("\\s.*$", "", out[[1L]])
  }, character(1), USE.NAMES = FALSE)
}

# `manifest` defaults to the energy/multi-asset manifest; domain tracks pass their own.
verify_data_manifest <- function(root = ".", manifest = file.path(root, "data", "raw", "data_manifest.yml")) {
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

