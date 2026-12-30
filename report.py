"""Fail closed on an unobserved phase or an unsuccessful HTTP sample."""

import json
import math
from pathlib import Path


def summarize(samples):
    summary = {}
    for name in ("blocked", "scale", "drain", "restore"):
        rows = [row for row in samples if row["phase"] == name]
        if not rows:
            raise ValueError(f"Missing samples during {name}")
        latencies = sorted(row["latency_ms"] for row in rows)
        summary[name] = {
            "requests": len(rows),
            "errors": sum(not row["ok"] for row in rows),
            "p95_ms": latencies[math.ceil(0.95 * len(rows)) - 1],
            "backends": sorted({row["backend"] for row in rows if row["ok"]}),
        }
    return summary


if __name__ == "__main__":
    output = Path("artifacts")
    rows = [json.loads(line) for line in (output / "requests.jsonl").read_text().splitlines()]
    phases = summarize(rows)
    report = json.dumps(phases, indent=2)
    (output / "summary.json").write_text(report + "\n")
    print(report)
    if any(phase["errors"] for phase in phases.values()):
        raise SystemExit("HTTP probe failed during maintenance")
