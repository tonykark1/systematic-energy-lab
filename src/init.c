#include <R.h>
#include <Rinternals.h>
#include <R_ext/Rdynload.h>
#include <R_ext/Visibility.h>

extern SEXP sel_simulate_execution(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);

static const R_CallMethodDef call_methods[] = {
    {"_systematicenergylab_simulate_execution", (DL_FUNC) &sel_simulate_execution, 7},
    {NULL, NULL, 0}
};

void attribute_visible R_init_systematicenergylab(DllInfo *dll) {
  R_registerRoutines(dll, NULL, call_methods, NULL, NULL);
  R_useDynamicSymbols(dll, FALSE);
}
