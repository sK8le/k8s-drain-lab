"""One new connection per sample. Keep the raw observations for review."""

import json
import time
from pathlib import Path
from urllib.request import urlopen

start = time.monotonic()
while not Path("/tmp/stop").exists() and time.monotonic() - start < 600:
    phase = Path("/tmp/phase")
    stage = phase.read_text().strip() if phase.exists() else "warmup"
    before = time.monotonic()
    try:
        with urlopen("http://catalog/", timeout=2) as response:
            backend = response.read().decode().strip()
            result = {"ok": backend.startswith("catalog-"), "backend": backend}
    except OSError as error:
        result = {"ok": False, "error": str(error)}
    print(json.dumps({
        "phase": stage, "elapsed_s": round(before - start, 3),
        "latency_ms": round((time.monotonic() - before) * 1000, 2), **result
    }))
    time.sleep(0.2)
