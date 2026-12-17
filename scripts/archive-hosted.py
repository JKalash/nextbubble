"""Archive an exact committed hosted build and verify its distribution IPA. No upload."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = "com.jkalash.nextbubble"
PROJECT = "NextBubbleHosted.xcodeproj"


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def run(cwd, *args, read=False):
    # Build from committed inputs; never inherit local signing files, SDK flags or keys.
    env = {k: os.environ[k] for k in ("HOME", "USER", "LOGNAME", "TMPDIR") if k in os.environ}
    env.update(PATH="/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin", LANG="en_US.UTF-8")
    result = subprocess.run(args, cwd=cwd, env=env, check=True, text=True,
                            stdout=subprocess.PIPE if read else None)
    return result.stdout.strip() if read else None


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("team", "service-host", "privacy-url", "build", "revision"):
        parser.add_argument("--" + name, required=True)
    parser.add_argument("--output", type=Path, required=True)
    a = parser.parse_args(argv)
    require(re.fullmatch(r"[A-Z0-9]{10}", a.team), "Expected a ten-character Apple team ID")
    require(re.fullmatch(r"[1-9][0-9]{0,3}", a.build), "Expected build number 1–9999")
    require(re.fullmatch(r"[a-f0-9]{40}", a.revision), "Pass the full committed source revision")
    require(run(ROOT, "git", "rev-parse", a.revision + "^{commit}", read=True) == a.revision,
            "Source revision must identify a commit")
    # Import the existing release gate rather than maintaining a second hostname policy.
    sys.path.insert(0, str(ROOT / "scripts"))
    from archive_review import valid_host
    require(valid_host(a.service_host, False), "Specify the actual hosted API hostname")
    privacy = urlsplit(a.privacy_url)
    require(privacy.scheme == "https" and valid_host(privacy.hostname, False)
            and not privacy.username and not privacy.password and not privacy.port
            and not privacy.query and not privacy.fragment
            and re.fullmatch(r"https://[a-zA-Z0-9./_~-]+", a.privacy_url),
            "Specify the public HTTPS privacy notice URL")
    out = a.output.resolve()
    require(not a.output.is_symlink() and not out.exists(), "Use a new archive output directory")
    out.mkdir(mode=0o700, parents=True)
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        src = Path(tmp)
        run(ROOT, "git", "archive", "--format=tar", "--output=" + str(src / "source.tar"), a.revision)
        run(src, "tar", "-xf", "source.tar")
        require(not (src / "Config/LocalSigning.xcconfig").exists(), "Unexpected local signing configuration")
        allowance = run(src, sys.executable, "scripts/check-release.py", "--print-allowance", read=True)
        pin = src / "NextBubble.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
        original_pin = pin.read_bytes()
        run(src, "xcodegen", "generate", "--spec", "hosted.yml")
        lock = src / PROJECT / "project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
        lock.parent.mkdir(parents=True, exist_ok=True)
        lock.write_bytes(original_pin)
        archive = out / "NextBubble.xcarchive"
        run(src, "xcodebuild", "-quiet", "-project", PROJECT, "-scheme", "NextBubble",
            "-configuration", "Release", "-destination", "generic/platform=iOS",
            "-onlyUsePackageVersionsFromResolvedFile", "-allowProvisioningUpdates",
            "-derivedDataPath", str(src / "DerivedData"), "-archivePath", str(archive),
            "DEVELOPMENT_TEAM=" + a.team, "TRANSLATE_BUNDLE_BASE=" + BUNDLE,
            "CURRENT_PROJECT_VERSION=" + a.build, "NEXTBUBBLE_SOURCE_REVISION=" + a.revision,
            "NEXTBUBBLE_SERVICE_HOST=" + a.service_host, "NEXTBUBBLE_PRIVACY_URL=" + a.privacy_url,
            "NEXTBUBBLE_SPONSORED_PRACTICE=NO", "NEXTBUBBLE_DAILY_ALLOWANCE=" + allowance, "archive")
        require(lock.read_bytes() == original_pin, "Package resolution changed during archive")
        options = out / "ExportOptions.plist"
        options.write_bytes(plistlib.dumps(dict(method="app-store-connect", destination="export",
            teamID=a.team, signingStyle="automatic", manageAppVersionAndBuildNumber=False,
            uploadSymbols=True)))
        export = out / "Export"
        run(src, "xcodebuild", "-exportArchive", "-archivePath", str(archive),
            "-exportOptionsPlist", str(options), "-exportPath", str(export), "-allowProvisioningUpdates")
        ipas = list(export.glob("*.ipa"))
        require(len(ipas) == 1, "Expected one exported IPA")
        run(src, "ditto", "-x", "-k", str(ipas[0]), "Unpacked")
        apps = list((src / "Unpacked/Payload").glob("*.app"))
        require(len(apps) == 1, "Expected one exported app")
        run(src, sys.executable, "scripts/check-release.py", str(apps[0]),
            "--team", a.team, "--bundle-id", BUNDLE, "--service-host", a.service_host,
            "--privacy-url", a.privacy_url, "--revision", a.revision, "--build", a.build)
        receipt = dict(build=a.build, revision=a.revision, team=a.team, bundle_id=BUNDLE,
            service_host=a.service_host, privacy_url=a.privacy_url,
            ipa=str(ipas[0].relative_to(out)), sha256=hashlib.sha256(ipas[0].read_bytes()).hexdigest())
        (out / "verified.json").write_text(json.dumps(receipt, indent=2) + "\n")
        print("Verified hosted IPA:", ipas[0])


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError):
        sys.exit("Hosted archive or verification failed. Do not distribute this output.")
