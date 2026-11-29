import sys
from pathlib import Path

from systematic_energy_execution import simulate_execution


def main(executable: str) -> None:
    for kind in ("market", "limit", "twap", "vwap"):
        result = simulate_execution(
            executable, [100, 100.03, 99.98, 100.05], [10000, 14000, 12000, 16000],
            kind, 1, 3000, 100.04 if kind == "limit" else None,
        )
        assert result["summary"]["filled_quantity"] > 0
        assert all(fill["participation"] <= 0.1000001 for fill in result["fills"])
    print("Python/C++ interface passed all four order styles")


if __name__ == "__main__":
    main(sys.argv[1])
