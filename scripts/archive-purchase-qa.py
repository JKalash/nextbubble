"""Build and inspect an internal-only hosted pilot or RevenueCat QA export using installed signing assets."""
import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit


ROOT = Path(__file__).resolve().parents[1]
PROJECT = "NextBubblePurchaseQA.xcodeproj"
BUNDLE = "com.jkalash.nextbubble"


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(cwd, *args, read=False):
    # Avoid XCODE_XCCONFIG_FILE, local telemetry, shell overrides and service credentials.
    env = {k: os.environ[k] for k in ("HOME", "USER", "LOGNAME", "TMPDIR") if k in os.environ}
    env.update(PATH="/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin", LANG="en_US.UTF-8")
    result = subprocess.run(args, cwd=cwd, env=env, check=True, text=True,
                            stdout=subprocess.PIPE if read else None)
    if read:
        return result.stdout.strip()


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__,
        epilog="Set NEXTBUBBLE_RC_PUBLIC_KEY to the Apple app's public SDK key. No upload.")
    parser.add_argument("--free-pilot", action="store_true", help="Build hosted NextBubble without a billing SDK")
    parser.add_argument("--sponsored-practice", action="store_true", help="Only after approving the pilot budget")
    parser.add_argument("--monthly-sku")
    parser.add_argument("--annual-sku")
    for name in ("team", "service-host", "privacy-url", "build", "revision"):
        parser.add_argument("--" + name, required=True)
    parser.add_argument("--output", required=True, type=Path, help="A new directory under an existing parent")
    a = parser.parse_args(argv)
    key = os.environ.get("NEXTBUBBLE_RC_PUBLIC_KEY", "")
    require(not a.sponsored_practice or a.free_pilot, "Sponsorship requires the free hosted pilot")
    if a.free_pilot:
        require(a.monthly_sku is None and a.annual_sku is None, "A free pilot cannot include products")
    else:
        require(a.monthly_sku and a.annual_sku, "Supply the Apple subscription SKUs")
        require(re.fullmatch(r"appl_[A-Za-z0-9_-]{16,128}", key), "Expected an Apple public SDK key")
    require(re.fullmatch(r"[A-Z0-9]{10}", a.team) and re.fullmatch(r"[1-9][0-9]{0,8}", a.build),
            "Expected Apple team and positive build number")
    require(a.free_pilot or a.monthly_sku != a.annual_sku and all(
        re.fullmatch(r"[a-zA-Z0-9_.-]{1,100}", s) for s in (a.monthly_sku, a.annual_sku)),
        "Expected two distinct Apple product IDs")
    require(re.fullmatch(r"[A-Za-z0-9.-]+\.[A-Za-z]{2,63}", a.service_host)
            and re.fullmatch(r"https://[A-Za-z0-9.-]+(?:/[A-Za-z0-9._~/-]*)?", a.privacy_url)
            and urlsplit(a.privacy_url).hostname, "Expected a service hostname and HTTPS privacy URL")
    require(re.fullmatch("[a-f0-9]{40}", a.revision)
            and run(ROOT, "git", "rev-parse", "HEAD", read=True) == a.revision,
            "Pass the reviewed full HEAD revision")
    out = a.output.resolve()
    require(not a.output.is_symlink() and not out.exists(), "Use a new output directory")
    out.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        src = Path(tmp)
        run(ROOT, "git", "archive", "--format=tar", "--output=" + str(src / "source.tar"), a.revision)
        run(src, "tar", "-xf", "source.tar")
        require(not (src / "Config/LocalSigning.xcconfig").exists(), "Unexpected local settings")
        allowance = run(src, sys.executable, "scripts/check-release.py", "--print-allowance", read=True)
        project = "NextBubbleHosted.xcodeproj" if a.free_pilot else PROJECT
        run(src, "xcodegen", "generate", "--spec", "hosted.yml" if a.free_pilot else "revenuecat-sandbox.yml")
        billing = []
        if not a.free_pilot:
            lock = src / project / "project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
            lock.parent.mkdir(parents=True, exist_ok=True)
            pin = src / "Config/PurchaseQA.resolved"
            shutil.copyfile(pin, lock)
            billing = ["-onlyUsePackageVersionsFromResolvedFile", "NEXTBUBBLE_RC_PUBLIC_KEY=" + key,
                       "NEXTBUBBLE_RC_MONTHLY_SKU=" + a.monthly_sku, "NEXTBUBBLE_RC_ANNUAL_SKU=" + a.annual_sku]
        archive = out / "NextBubble.xcarchive"
        run(src, "xcodebuild", "-quiet", "-project", project, "-scheme", "NextBubble",
            "-configuration", "Release", "-destination", "generic/platform=iOS",
            "-derivedDataPath", str(src / "DerivedData"),
            "-archivePath", str(archive), "DEVELOPMENT_TEAM=" + a.team, "TRANSLATE_BUNDLE_BASE=" + BUNDLE,
            "CURRENT_PROJECT_VERSION=" + a.build, "NEXTBUBBLE_SOURCE_REVISION=" + a.revision,
            "NEXTBUBBLE_SERVICE_HOST=" + a.service_host, "NEXTBUBBLE_PRIVACY_URL=" + a.privacy_url,
            "NEXTBUBBLE_SPONSORED_PRACTICE=" + ("YES" if a.sponsored_practice else "NO"),
            "NEXTBUBBLE_DAILY_ALLOWANCE=" + allowance, *billing, "archive")
        if not a.free_pilot:
            require(lock.read_bytes() == pin.read_bytes(), "Package resolution changed during archive")
        options = src / "InternalExport.plist"
        options.write_bytes(plistlib.dumps(dict(method="app-store-connect", destination="export",
            teamID=a.team, signingStyle="automatic", testFlightInternalTestingOnly=True,
            manageAppVersionAndBuildNumber=False, uploadSymbols=False)))
        export = out / "Export"
        run(src, "xcodebuild", "-exportArchive", "-archivePath", str(archive),
            "-exportOptionsPlist", str(options), "-exportPath", str(export))
        ipas = list(export.glob("*.ipa"))
        require(len(ipas) == 1, "Expected exactly one exported IPA")
        run(src, "ditto", "-x", "-k", str(ipas[0]), "Unpacked")
        apps = list((src / "Unpacked/Payload").glob("*.app"))
        require(len(apps) == 1, "Expected exactly one exported app")
        expected = ["--team", a.team, "--service-host", a.service_host, "--privacy-url", a.privacy_url,
                    "--build", a.build, "--revision", a.revision]
        if a.free_pilot:
            run(src, sys.executable, "scripts/check-release.py", str(apps[0]), "--bundle-id", BUNDLE,
                *expected, *(["--sponsored-practice"] if a.sponsored_practice else []))
        else:
            run(src, sys.executable, "scripts/check-purchase-qa.py", str(apps[0]), "--signed",
                *expected, "--monthly-sku", a.monthly_sku, "--annual-sku", a.annual_sku,
                "--sdk-key-sha256", hashlib.sha256(key.encode()).hexdigest())
        print("Verified local internal-only hosted export", ipas[0])


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError):
        sys.exit("Archive or verification failed. Treat all output as unverified.")
