"""Dependency-free Python interface to the C++20 execution simulator."""

from __future__ import annotations

import json
import math
import subprocess
from pathlib import Path
from typing import Iterable


def simulate_execution(
    executable: str | Path,
    prices: Iterable[float],
    volumes: Iterable[float],
    order_type: str,
    side: int,
    quantity: float,
    limit_price: float | None = None,
    *,
    latency_bars: int = 1,
    max_participation: float = 0.10,
    half_spread_bps: float = 1.0,
    fee_bps: float = 0.15,
    impact_bps: float = 12.0,
) -> dict:
    """Run the native engine and return fill logs plus shortfall statistics."""
    prices = list(prices)
    volumes = list(volumes)
    if not prices or len(prices) != len(volumes):
        raise ValueError("prices and volumes must be non-empty and equal length")
    if order_type not in {"market", "limit", "twap", "vwap"}:
        raise ValueError("unsupported order_type")
    limit = 0.0 if limit_price is None or math.isnan(limit_price) else limit_price
    command = [
        str(executable), order_type, str(side), str(quantity), str(limit),
        ",".join(map(str, prices)), ",".join(map(str, volumes)),
        str(latency_bars), str(max_participation), str(half_spread_bps),
        str(fee_bps), str(impact_bps),
    ]
    completed = subprocess.run(command, check=True, capture_output=True, text=True)
    return json.loads(completed.stdout)
