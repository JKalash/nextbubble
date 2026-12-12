"""Check the actual hosted app bundle before beta upload. Does not publish."""
import argparse
from pathlib import Path
import plistlib
import re
from urllib.parse import urlparse


def validate(app, fixture=False):
    issues = []
    def require(ok, what):
        if not ok:
            issues.append(what)

    def plist(bundle, name="Info.plist"):
        try:
            return plistlib.loads((bundle / name).read_bytes())
        except (OSError, plistlib.InvalidFileException, ValueError):
            issues.append(f"{bundle.name} missing or invalid {name}")
            return {}

    main = plist(app)
    identity = main.get("CFBundleIdentifier", "")
    require(identity, "Missing app identifier")
    if not fixture:
        require(identity != "org.example.nextbubble.staging", "Placeholder app identifier")
    plugins = list((app / "PlugIns").glob("*.appex"))
    require(len(plugins) == 2, "Expected the keyboard and Share extensions")
    components = [(app, main)] + [(item, plist(item)) for item in plugins]
    ids = {fields.get("CFBundleIdentifier") for _, fields in components}
    require(ids == {identity,identity+".keyboard",identity+".capture"}, "Extension identifiers do not match")
    group = main.get("TranslateAccessGroup", "")
    require(group and group.endswith(identity+".shared"), "Incorrect shared Keychain group")
    for item, fields in components:
        require(fields.get("CFBundleVersion") == main.get("CFBundleVersion"), "Inconsistent build versions")
        require(fields.get("TranslateAccessGroup") == group, "Inconsistent Keychain group")
        if fields.get("CFBundleIdentifier") == identity+".capture":
            continue
        if item != app:
            keyboard = fields.get("NSExtension", {}).get("NSExtensionAttributes", {})
            require(keyboard.get("RequestsOpenAccess") is True, "Missing keyboard network entitlement request")
        host = fields.get("NBSERVICE_HOST","")
        privacy = urlparse(fields.get("NBPRIVACY_URL",""))
        require(host == main.get("NBSERVICE_HOST") and re.fullmatch(r"[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}",host), "Invalid service hostname")
        require(privacy.scheme == "https" and privacy.hostname and not privacy.username, "Missing HTTPS privacy policy")
        if not fixture:
            for domain in [host, privacy.hostname or ""]:
                require(not domain.endswith((".invalid",".test",".local",".example","example.com","example.org")), "Placeholder endpoint")
        manifest = plist(item,"PrivacyInfo.xcprivacy")
        require(any(row.get("NSPrivacyAccessedAPIType") == "NSPrivacyAccessedAPICategoryUserDefaults"
                    and "CA92.1" in row.get("NSPrivacyAccessedAPITypeReasons",[])
                    for row in manifest.get("NSPrivacyAccessedAPITypes",[])), "Missing UserDefaults declaration")
        exe = item / fields.get("CFBundleExecutable","")
        if exe.is_file():
            binary = exe.read_bytes()
            require(b"synthetic.invalid" not in binary and b"OpenAI API key" not in binary,
                    "Unexpected fixture or key entry instructions in public executable")
        else:
            issues.append("Missing executable")
    for path in app.rglob("*"):
        require(path.name not in {"VoiceBank.json","PrivateData",".env"} and
                path.suffix not in {".p8",".key",".pem",".jsonl",".p12"}, "Unexpected private resource")
    return sorted(set(issues))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("app", type=Path)
    parser.add_argument("--fixture",action="store_true",help="Allow synthetic endpoint names in CI")
    args = parser.parse_args()
    errors = validate(args.app,args.fixture)
    if errors:
        raise SystemExit("Bundle checks failed\n" + "\n".join(errors))
    print("Hosted fixture structure passed" if args.fixture else "Hosted bundle structure passed")
