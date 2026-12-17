"""Check the reviewed iOS declaration before distribution. Reassess after crypto changes."""
from pathlib import Path
import plistlib
import re
import sys
import zipfile


def check(path):
    if path.suffix == ".ipa":
        with zipfile.ZipFile(path) as ipa:
            matches = [f for f in ipa.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", f)]
            if len(matches) != 1:
                raise SystemExit("Expected one main application Info.plist")
            data = ipa.read(matches[0])
    else:
        data = path.read_bytes()
    if plistlib.loads(data).get("ITSAppUsesNonExemptEncryption") is not False:
        raise SystemExit("Review export compliance. Expected ITSAppUsesNonExemptEncryption as Boolean false.")


if __name__ == "__main__":
    check(Path(sys.argv[1]))
