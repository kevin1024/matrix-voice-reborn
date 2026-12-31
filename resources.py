import json
from collections import Counter
from pathlib import Path
import sys

dual = sys.argv[1:] in (["adaptive"], ["dual"])
name, top = (sys.argv[1], "wb_beam") if dual else ("net", "beamformer")
cells = json.loads(Path(f"build/{name}.json").read_text())["modules"][top]["cells"]
counts = Counter(c["type"] for c in cells.values())
counts.pop("$scopeinfo", None)
assert counts and not any(k.startswith("$") for k in counts)
report = "\n".join(f"{k}: {v}" for k,v in sorted(counts.items())) + "\n"
Path(f"build/{name}-resources.txt" if dual else "build/resources.txt").write_text(report)
print(report)
