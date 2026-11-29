# Frozen research protocol

## Hypotheses

The multi-asset track asks whether simple trend survives common costs and portfolio
construction choices, and whether carry/value/defensive combinations add stable net
value. The energy track asks whether lagged physical drivers improve next-day load
forecasts over a weekly seasonal naive baseline and create a useful peak-risk signal.

## Clock

Signals are computed after the decision-date close from observations published by that
time. Positions become active after one trading-day delay. Energy predictions made on
day *t* target load on *t+1*; actual load enters features only after a two-day lag.

## Splits

The first 80% is development data. Expanding walk-forward folds inside it determine
model choice. The final 20% is a one-use holdout. Preprocessing is fold-local.

## Failure criteria

- Any feature whose source timestamp exceeds the decision timestamp invalidates a run.
- The energy challenger fails if it does not improve validation RMSE over the seasonal
  naive baseline; it is not promoted on holdout alone.
- A strategy fails economic usefulness if reasonable modeled costs reverse its median
  subperiod Sharpe or if results depend on one subperiod.
- Capacity claims are limited to simulated maximum participation and observed ADV.

