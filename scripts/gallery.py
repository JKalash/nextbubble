"""Validate the static gallery or refresh its named screens from simulator tests."""
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SITE = ROOT / "showcase"
SCREENS = SITE / "screens"
SUITES = {
    "companion": "CompanionUI/*.swift",
    "keyboard": "KeyboardUI/*.swift",
    "installed": "InstalledKeyboard/Checks/Smoke.swift",
    "share": "InstalledKeyboard/Checks/Share.swift",
}


def expected(suite):
    sources = (ROOT / "Tests").glob(SUITES[suite])
    names = {name for path in sources for name in
             re.findall(r'(?:shot|capture)\("([A-Za-z][A-Za-z0-9]*)"\)', path.read_text())}
    # These are retained only to diagnose a failed test. Demanding them in
    # a green run would make the gallery impossible to refresh.
    return names - {"SwitchFailure", "ShareFailure", "MissingPracticeChoices"}


def validate():
    names = re.findall(r'^    (\w+): "', (SITE / "screens.js").read_text(), re.M)
    files = {path.stem for path in SCREENS.glob("*.webp")}
    if len(names) != len(set(names)) or set(names) != files:
        raise SystemExit(f"Duplicate or unmatched catalog entries: {set(names) ^ files}")
    for name in files:
        if (SCREENS / f"{name}.webp").read_bytes()[8:12] != b"WEBP":
            raise SystemExit(f"Invalid WebP: {name}")
    wanted = set().union(*(expected(suite) for suite in SUITES))
    missing = wanted - files
    if missing:
        print(f"::warning::Simulator screens absent from the snapshot: {sorted(missing)}")
    print(f"Verified {len(files)} screens, covering {len(files & wanted)} of {len(wanted)} named captures")


def add_new_screens(output):
    # Only successfully extracted, named fixtures can extend the catalog.
    new = sorted(p.stem for p in output.glob("*.webp") if not (SCREENS / p.name).exists())
    if not new:
        return
    with (SITE / "screens.js").open("a") as catalog:
        catalog.write('\nchapters["New screens"] ??= {};\nObject.assign(chapters["New screens"], {\n')
        for name in new:
            caption = re.sub(r"(?<=[a-z0-9])(?=[A-Z])", " ", name)
            catalog.write(f'    {name}: "{caption}",\n')
        catalog.write("});\n")


def extract(folder, suite, output):
    wanted = expected(suite)
    passed_file = folder / "passed.txt"
    passed = set(passed_file.read_text().splitlines()) if passed_file.exists() else None
    found = {}
    for test in json.loads((folder / "manifest.json").read_text()):
        if passed is not None and test["testIdentifier"] not in passed:
            continue
        for item in test["attachments"]:
            name = item["suggestedHumanReadableName"].split("_")[0]
            filename = item["exportedFileName"]
            if name not in wanted or item["isAssociatedWithFailure"]:
                continue
            if not re.fullmatch(r"[a-fA-F0-9-]+\.png", filename) or (folder / filename).is_symlink():
                raise SystemExit(f"Unexpected attachment for {name}")
            found.setdefault(name, folder / filename)
    missing = wanted - found.keys()
    if not wanted or len(found) * 2 < len(wanted) or (missing and passed is None):
        raise SystemExit(f"Incomplete {suite} run, missing {wanted - found.keys()}")
    if missing:
        print(f"::warning::Keeping reviewed {suite} images for {sorted(missing)}")
    for name, source in found.items():
        subprocess.run(["cwebp", "-quiet", "-q", "88", "-resize", "820", "0",
                        source, "-o", output / f"{name}.webp"], check=True)
    print(f"Extracted {len(found)} {suite} screens")


if __name__ == "__main__":
    validate()
    if len(sys.argv) > 1:
        exports = Path(sys.argv[1])
        with tempfile.TemporaryDirectory(dir=ROOT) as temp:
            for suite in SUITES:
                if suite in ("installed", "share") and not (exports / "installed").exists():
                    print(f"Using reviewed {suite} screens from the repository")
                    continue
                extract(exports / suite, suite, Path(temp))
            add_new_screens(Path(temp))
            for path in Path(temp).glob("*.webp"):
                path.replace(SCREENS / path.name)
        validate()
