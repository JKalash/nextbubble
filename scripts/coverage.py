"""Normalize LCOV paths before moving reports between CI runners."""
from pathlib import Path
import os
import sys

root = Path(__file__).resolve().parents[1]
report = Path(sys.argv[1])
lines = report.read_text().splitlines()
files = set()
total = hit = 0
for i, line in enumerate(lines):
    if line.startswith("SF:"):
        source = Path(line[3:])
        if not source.is_absolute() and source.parent == Path("."):
            source = Path("Service") / source
        source = (root / source).resolve(strict=True).relative_to(root)
        if source.parts[0] not in {"Shared", "App", "Hosted", "Service"} or source.name.endswith(".test.mjs"):
            raise SystemExit(f"Unexpected coverage source {source}")
        files.add(source)
        lines[i] = f"SF:{source}"
    elif line.startswith("DA:"):
        total += 1
        hit += int(line.split(",")[1]) > 0
if not total or not files:
    raise SystemExit("Empty coverage report")
report.write_text("\n".join(lines) + "\n")
summary = f"**{report.stem}** line coverage across {len(files)} files is {hit}/{total} ({hit/total:.2%})."
print(summary)
if "GITHUB_STEP_SUMMARY" in os.environ:
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as out:
        print(summary, file=out)
