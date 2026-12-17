"""Check source translations and, optionally, the installed resources of all three targets."""
from pathlib import Path
import json
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
APP = Path(sys.argv[1]) if len(sys.argv) > 1 else None
TARGETS = {
    "App": ("", ["Localizable", "Account", "Data", "Discovery", "Voice"]),
    "Keyboard": ("PlugIns/NextBubbleKeyboard.appex", ["Localizable"]),
    "CaptureShare": ("PlugIns/NextBubbleCaptureShare.appex", ["Localizable"]),
}


def strings(path):
    return json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(path)]))


def slots(text):
    return re.findall(r"%(?:\d+\$)?(?:ll|l)?[@duif]", text)


for target, (bundle, tables) in TARGETS.items():
    for table in [*tables, "Shared"]:
        source = ROOT / ("Shared" if table == "Shared" else target)
        filename = table + ".strings"
        reference = strings(source / "es.lproj" / filename)
        if not reference:
            raise SystemExit(f"Empty {source}/{filename}")
        for language in ["es", "de", "fr", "it", "pt"]:
            relative = Path(language + ".lproj") / filename
            entries = strings(source / relative)
            if entries.keys() != reference.keys():
                raise SystemExit(f"Key mismatch in {target}/{relative}: {entries.keys() ^ reference.keys()}")
            for key, value in entries.items():
                if not value.strip() or slots(key) != slots(value):
                    raise SystemExit(f"Invalid translation in {target}/{relative}: {key}")
            if APP and entries != strings(APP / bundle / relative):
                raise SystemExit(f"Wrong packaged localization in {bundle}/{relative}")
    if APP and not (APP / bundle / "en.lproj/Localizable.strings").is_file():
        raise SystemExit(f"Missing English fallback in {target}")
print("Localization checks passed for the app, keyboard and share extension.")
