# C++20 execution engine

This target compiles the same pure C++ core used by the R package. It supports market,
limit, TWAP, and VWAP-style parent orders; spread, fees, participation caps, latency,
square-root impact, partial fills, fill logs, and arrival-price implementation shortfall.

```bash
cmake -S execution_engine -B build/execution
cmake --build build/execution
ctest --test-dir build/execution
```

The simulator is intentionally compact. It models bar-level executable outcomes, not
exchange queue priority or a limit-order book.

## Python interface

`python/systematic_energy_execution.py` invokes the compiled executable in JSON mode
and returns native fill logs and implementation-shortfall statistics without a Python
extension dependency. After building, verify all order types with:

```bash
python python/test_execution_interface.py build/execution/execution_demo
```
