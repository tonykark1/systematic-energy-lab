"""Cross-check two headline energy numbers with standard external libraries.

1. Split-conformal holdout coverage, recomputed with MAPIE (SplitConformalRegressor,
   prefit, absolute-residual score) from the same walk-forward calibration residuals, and
   with numpy using the project's own equal-tailed quantile rule.
2. The holdout Diebold-Mariano test of linear vs NESO, recomputed with statsmodels
   (OLS of the loss differential on a constant, Newey-West HAC variance).

Uses only committed tables in outputs/real/. Run from the repository root:
    python scripts/external_crosscheck.py
Writes outputs/real/external_crosscheck.csv.
"""
import numpy as np
import pandas as pd
import mapie
import statsmodels
import statsmodels.api as sm
from scipy import stats
from sklearn.base import BaseEstimator, RegressorMixin
from mapie.regression import SplitConformalRegressor

OUT = "outputs/real/"


class Precomputed(BaseEstimator, RegressorMixin):
    """Prefit 'model' whose prediction is the stored forecast in column 0."""

    def fit(self, X, y=None):
        self.fitted_ = True
        return self

    def predict(self, X):
        return np.asarray(X)[:, 0]


def pairs(path):
    d = pd.read_csv(path)
    keys = ["fold", "row_id"] if "fold" in d else ["row_id"]
    w = d.pivot_table(index=keys, columns="model", values="prediction").sort_index()
    act = d.drop_duplicates(keys).set_index(keys).sort_index()["actual"]
    return w, act


wf, y_wf = pairs(OUT + "energy_walk_forward_predictions.csv")
ho, y_ho = pairs(OUT + "energy_holdout_predictions.csv")
ref_cov = pd.read_csv(OUT + "energy_interval_coverage.csv")
ref_dm = pd.read_csv(OUT + "energy_holdout_dm_test.csv")
rows = []

# 1. MAPIE split conformal
for model in ["linear", "neso_official"]:
    for level in [0.80, 0.90, 0.95]:
        scr = SplitConformalRegressor(Precomputed().fit(None), confidence_level=level, prefit=True)
        scr.conformalize(wf[[model]].to_numpy(), y_wf.to_numpy())
        _, iv = scr.predict_interval(ho[[model]].to_numpy())
        lo, hi = iv[:, 0, 0], iv[:, 1, 0]
        cov = float(np.mean((y_ho.to_numpy() >= lo) & (y_ho.to_numpy() <= hi)))
        ref = ref_cov[(ref_cov.model == model) & (ref_cov.nominal.round(2) == level)].iloc[0]
        rows.append(dict(check="split_conformal_coverage", model=model, setting=level,
                         project=ref.holdout_coverage, external=cov,
                         project_width_mw=ref.width_mw, external_width_mw=float(np.mean(hi - lo)),
                         library=f"mapie {mapie.__version__}"))

# 1b. Same equal-tailed method as the project (numpy linear quantile = R type 7), to show the
#     MAPIE difference comes from its symmetric absolute-residual score, not from the data.
for model in ["linear", "neso_official"]:
    r_wf = (y_wf - wf[model]).to_numpy()
    r_ho = (y_ho - ho[model]).to_numpy()
    for level in [0.80, 0.90, 0.95]:
        lo, hi = np.quantile(r_wf, [(1 - level) / 2, 1 - (1 - level) / 2])
        ref = ref_cov[(ref_cov.model == model) & (ref_cov.nominal.round(2) == level)].iloc[0]
        rows.append(dict(check="equal_tailed_coverage", model=model, setting=level,
                         project=ref.holdout_coverage, external=float(np.mean((r_ho >= lo) & (r_ho <= hi))),
                         project_width_mw=ref.width_mw, external_width_mw=float(hi - lo),
                         library=f"numpy {np.__version__}"))

# 2. statsmodels Diebold-Mariano (same lag and HLN small-sample factor as the project)
d = ((y_ho - ho["linear"]) ** 2 - (y_ho - ho["neso_official"]) ** 2).to_numpy()
n = len(d)
lag = int(np.floor(4 * (n / 100) ** (2 / 9)))
fit = sm.OLS(d, np.ones(n)).fit(cov_type="HAC", cov_kwds={"maxlags": lag, "use_correction": False})
stat = float(fit.tvalues[0]) * np.sqrt((n - 1) / n)
p = float(2 * stats.t.sf(abs(stat), n - 1))
ref = ref_dm[ref_dm.benchmark == "neso_official"].iloc[0]
rows.append(dict(check="dm_statistic_linear_vs_neso", model="linear", setting=lag,
                 project=ref.dm_hln_statistic, external=stat,
                 library=f"statsmodels {statsmodels.__version__}"))
rows.append(dict(check="dm_p_two_sided_linear_vs_neso", model="linear", setting=lag,
                 project=ref.p_two_sided, external=p,
                 library=f"statsmodels {statsmodels.__version__}"))

res = pd.DataFrame(rows)
res["difference"] = res.external - res.project
res.to_csv(OUT + "external_crosscheck.csv", index=False)
with pd.option_context("display.width", 200, "display.max_columns", 20):
    print(res.round(4).to_string(index=False))
