#!/usr/bin/env Rscript
# Deterministic domain tests for the flu track (run from repo root after 02 and 03).
source("domains/flu/scripts/flu_methods.R")
`%||%` <- function(x, y) if (is.null(x)) y else x
n <- 0L; fails <- character()
check <- function(label, expr) {
  n <<- n + 1L
  e <- tryCatch({ if (!isTRUE(expr)) stop("assertion false"); NULL }, error = function(e) conditionMessage(e))
  if (is.null(e)) cat("PASS", label, "\n") else { fails <<- c(fails, paste(label, e)); cat("FAIL", label, "\n") }
}

check("snapshot matches its SHA-256 manifest",
      all(verify_data_manifest(".", manifest = "domains/flu/data/data_manifest.yml")$verified))
P <- load_panel()
check("every round uses a vintage released by its Wednesday decision time and ending >= 7 days before the reference date",
      all(P$rounds$as_of + ifelse(as.POSIXlt(P$rounds$as_of)$wday == 6, 4, 0) <= P$rounds$decision) &&
      all(P$rounds$data_gap_days >= 7))
check("the first report of a target arrives after its target week and after the forecast round",
      all(P$ens[is.finite(prov_step), prov_step > step]))
check("settled step never precedes provisional step", all(P$ens[is.finite(settled_step), settled_step >= prov_step]))

r <- P$rounds$reference_date[40]
tr <- training_rows(P, r, 1L)
check("training labels come only from target weeks at least 7 days before the round",
      nrow(tr) > 0 && all(tr$target_end_date <= r - 7L))

# Perturbation test: corrupting every vintage published after the decision time and all
# final values must leave the round-r forecast unchanged (no look-ahead).
P2 <- P; P2$vintages <- copy(P$vintages)
late <- P2$vintages$as_of > P$rounds[reference_date == r, as_of]
P2$vintages[late, observation := observation * 10 + 999]
P2$ens <- copy(P$ens)[, y := y * 10 + 999]
for (fun in c("method_qlc", "method_cqr")) {
  a <- get(fun)(P, r, 1L, list(window = Inf, shift = TRUE))$Q
  b <- get(fun)(P2, r, 1L, list(window = Inf, shift = TRUE))$Q
  check(paste(fun, "is invariant to information published after the decision"), isTRUE(all.equal(a, b)))
}
qa <- run_acqr(P, 1L, 0.05, "corrected")[reference_date <= r]
P3 <- P2; P3$ens[prov_step > P$rounds[reference_date == r, step], `:=`(y_first = y_first * 10 + 999)]
qb <- run_acqr(P3, 1L, 0.05, "corrected")[reference_date <= r]
check("adaptive CQR is invariant to outcomes first reported after the decision",
      isTRUE(all.equal(as.matrix(qa[, P$qcols, with = FALSE]), as.matrix(qb[, P$qcols, with = FALSE]))))

f <- "domains/flu/outputs/fc/ENS.rds"
if (file.exists(f)) {
  E <- readRDS(f)
  check("raw ensemble passthrough reproduces the hub quantiles",
        isTRUE(all.equal(as.matrix(E[order(reference_date, location, horizon), P$qcols, with = FALSE]),
                         as.matrix(P$ens[order(reference_date, location, horizon), P$qcols, with = FALSE]),
                         check.attributes = FALSE)))
}
check("holdout guard exists once the holdout has been opened (or no holdout results yet)",
      file.exists("domains/flu/outputs/holdout_guard.txt") == file.exists("domains/flu/outputs/holdout_results.rds"))

if (length(fails)) { cat("\nFailures:\n", paste("-", fails, collapse = "\n"), "\n"); quit(status = 1) }
cat(sprintf("\nAll %d flu-domain tests passed.\n", n))
