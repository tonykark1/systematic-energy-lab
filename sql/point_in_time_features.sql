-- Reference contract for a database implementation of the as-of join.
-- `published_at <= decision_at` is the non-negotiable leakage boundary.
SELECT d.decision_at, d.asset, x.value, x.published_at
FROM decision_grid d
LEFT JOIN observations x
  ON x.asset = d.asset
 AND x.observed_at <= d.decision_at
 AND x.published_at <= d.decision_at
QUALIFY ROW_NUMBER() OVER (
  PARTITION BY d.decision_at, d.asset
  ORDER BY x.observed_at DESC, x.published_at DESC
) = 1;

