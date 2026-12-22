"""Export and verify a hosted build locally. Only an explicit free beta can leave internal testing."""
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


def signing_flags(env):
    """Let Apple manage signing on a machine with no Xcode login. All or nothing."""
    names = ("KEY_PATH", "KEY_ID", "ISSUER_ID")
    path, key, issuer = (env.get("NEXTBUBBLE_SIGNING_" + name, "") for name in names)
    if not (path or key or issuer):
        return []
    require(os.path.isabs(path) and os.path.isfile(path) and re.fullmatch(r"[A-Z0-9]{10}", key)
            and re.fullmatch(r"[0-9a-f-]{36}", issuer), "Expected an App Store Connect key file, key ID and issuer ID")
    return ["-allowProvisioningUpdates", "-authenticationKeyPath", path,
            "-authenticationKeyID", key, "-authenticationKeyIssuerID", issuer]


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False,
        epilog="Set NEXTBUBBLE_RC_PUBLIC_KEY to the Apple app's public SDK key. No upload.")
    parser.add_argument("--free-pilot", action="store_true", help="Build hosted NextBubble without a billing SDK")
    parser.add_argument("--external-beta", action="store_true",
                        help="Export an external-eligible free pilot and verification receipt. No upload.")
    parser.add_argument("--production", action="store_true",
                        help="Export an App Store 1.0 production build with dynamic RevenueCat offerings.")
    parser.add_argument("--sponsored-practice", action="store_true", help="Only after approving the pilot budget")
    parser.add_argument("--trial-first", action="store_true", help="Trial-first onboarding with server proRequired")
    parser.add_argument("--practice-host", help="Separately reviewed EU host for internal sponsored purchase QA only")
    parser.add_argument("--weekly-sku")
    parser.add_argument("--monthly-sku")
    parser.add_argument("--annual-sku")
    for name in ("team", "service-host", "privacy-url", "build", "revision"):
        parser.add_argument("--" + name, required=True)
    parser.add_argument("--output", required=True, type=Path, help="A new directory under an existing parent")
    a = parser.parse_args(argv)
    key = os.environ.get("NEXTBUBBLE_RC_PUBLIC_KEY", "")
    signing = signing_flags(os.environ)
    require(not a.external_beta or a.free_pilot, "External beta requires --free-pilot")
    require(not (a.production and a.free_pilot), "Production release includes RevenueCat billing")
    if not a.production:
        require((a.sponsored_practice and not a.free_pilot) == (a.practice_host is not None),
                "Only sponsored purchase QA requires --practice-host together with --sponsored-practice")
    require(not (a.free_pilot and a.trial_first), "Trial first requires billing")
    if a.free_pilot:
        require(a.weekly_sku is None and a.monthly_sku is None and a.annual_sku is None, "A free pilot cannot include products")
    else:
        if not a.production:
            require(a.monthly_sku and a.annual_sku, "Supply the Apple subscription SKUs")
        require(re.fullmatch(r"appl_[A-Za-z0-9_-]{16,128}", key), "Expected an Apple public SDK key")
    require(re.fullmatch(r"[A-Z0-9]{10}", a.team) and re.fullmatch(r"[1-9][0-9]{0,8}", a.build),
            "Expected Apple team and positive build number")
    if not a.free_pilot and not a.production:
        require(a.monthly_sku != a.annual_sku and all(
            re.fullmatch(r"[a-zA-Z0-9_.-]{1,100}", s) for s in (a.monthly_sku, a.annual_sku)),
            "Expected two distinct Apple product IDs")
    require(re.fullmatch(r"[A-Za-z0-9.-]+\.[A-Za-z]{2,63}", a.service_host)
            and re.fullmatch(r"https://[A-Za-z0-9.-]+(?:/[A-Za-z0-9._~/-]*)?", a.privacy_url)
            and urlsplit(a.privacy_url).hostname, "Expected a service hostname and HTTPS privacy URL")
    # Isolated Python (-I) does not add the script directory to sys.path.
    sys.path.insert(0, str(ROOT / "scripts"))
    try:
        from archive_review import valid_host, valid_practice_host, valid_service_host
    finally:
        sys.path.pop(0)
    require(valid_service_host(a.service_host, purchase=not a.free_pilot, sponsored=a.sponsored_practice,
                               external_beta=a.external_beta, production_release=a.production),
            "Service host conflicts with the selected billing or practice mode")
    require(valid_host(urlsplit(a.privacy_url).hostname, False), "Expected a public privacy URL")
    if a.practice_host is not None:
        require(valid_practice_host(a.practice_host, a.service_host), "Expected a distinct reviewed EU practice host")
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
        project = "NextBubbleHosted.xcodeproj" if a.free_pilot else ("NextBubbleProduction.xcodeproj" if a.production else PROJECT)
        spec = "hosted.yml" if a.free_pilot else ("revenuecat-production.yml" if a.production else "revenuecat-sandbox.yml")
        run(src, "xcodegen", "generate", "--spec", spec)
        build_options = []
        if a.external_beta:
            build_options.append("SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) NEXTBUBBLE_BETA_PREVIEW")
        if a.external_beta or a.production:
            # This iCloud shortcut targets the public NextBubble app's capture intent.
            build_options.append("NEXTBUBBLE_CAPTURE_SHORTCUT_URL=https://www.icloud.com/shortcuts/ce1693b7fce3489e8f1c84a9f109c556")
        if not a.free_pilot or a.external_beta:
            lock_path = Path("project.xcworkspace/xcshareddata/swiftpm/Package.resolved")
            pin = src / "NextBubble.xcodeproj" / lock_path if a.free_pilot else src / "Config/PurchaseQA.resolved"
            reviewed_pin = pin.read_bytes()
            lock = src / project / lock_path
            lock.parent.mkdir(parents=True, exist_ok=True)
            lock.write_bytes(reviewed_pin)
            build_options.append("-onlyUsePackageVersionsFromResolvedFile")
        if not a.free_pilot:
            build_options.append("NEXTBUBBLE_RC_PUBLIC_KEY=" + key)
            if a.weekly_sku:
                build_options.append("NEXTBUBBLE_RC_WEEKLY_SKU=" + a.weekly_sku)
            if a.monthly_sku:
                build_options.append("NEXTBUBBLE_RC_MONTHLY_SKU=" + a.monthly_sku)
            if a.annual_sku:
                build_options.append("NEXTBUBBLE_RC_ANNUAL_SKU=" + a.annual_sku)
        archive = out / "NextBubble.xcarchive"
        run(src, "xcodebuild", "-quiet", "-project", project, "-scheme", "NextBubble",
            "-configuration", "Release", "-destination", "generic/platform=iOS",
            "-derivedDataPath", str(src / "DerivedData"), *signing,
            "-archivePath", str(archive), "DEVELOPMENT_TEAM=" + a.team, "TRANSLATE_BUNDLE_BASE=" + BUNDLE,
            "CURRENT_PROJECT_VERSION=" + a.build, "NEXTBUBBLE_SOURCE_REVISION=" + a.revision,
            "NEXTBUBBLE_SERVICE_HOST=" + a.service_host, "NEXTBUBBLE_PRIVACY_URL=" + a.privacy_url,
            "NEXTBUBBLE_TRIAL_FIRST=" + ("YES" if a.trial_first else "NO"),
            "NEXTBUBBLE_PRACTICE_HOST=" + (a.practice_host or ""),
            "NEXTBUBBLE_SPONSORED_PRACTICE=" + ("YES" if a.sponsored_practice else "NO"),
            "NEXTBUBBLE_DAILY_ALLOWANCE=" + allowance, *build_options, "archive")
        if not a.free_pilot or a.external_beta:
            require(lock.read_bytes() == reviewed_pin, "Package resolution changed during archive")
        options = src / "ExportOptions.plist"
        options.write_bytes(plistlib.dumps(dict(method="app-store-connect", destination="export",
            teamID=a.team, signingStyle="automatic",
            testFlightInternalTestingOnly=not (a.external_beta or a.production),
            manageAppVersionAndBuildNumber=False, uploadSymbols=False)))
        export = out / "Export"
        run(src, "xcodebuild", "-exportArchive", "-archivePath", str(archive),
            "-exportOptionsPlist", str(options), "-exportPath", str(export), *signing)
        ipas = list(export.glob("*.ipa"))
        require(len(ipas) == 1, "Expected exactly one exported IPA")
        ipa = ipas[0]
        if a.external_beta or not a.free_pilot:
            require(ipa.is_file() and not ipa.is_symlink() and ipa.resolve().parent == export,
                    "Expected a regular IPA in the export directory")
            digest = hashlib.sha256(ipa.read_bytes()).hexdigest()
        run(src, "ditto", "-x", "-k", str(ipas[0]), "Unpacked")
        apps = list((src / "Unpacked/Payload").glob("*.app"))
        require(len(apps) == 1, "Expected exactly one exported app")
        expected = ["--team", a.team, "--service-host", a.service_host, "--privacy-url", a.privacy_url,
                    "--build", a.build, "--revision", a.revision]
        if a.free_pilot:
            run(src, sys.executable, "scripts/check-release.py", str(apps[0]), "--bundle-id", BUNDLE,
                *expected, *(["--external-beta"] if a.external_beta else []),
                *(["--sponsored-practice"] if a.sponsored_practice else []))
        else:
            sku_flags = []
            if a.weekly_sku:
                sku_flags += ["--weekly-sku", a.weekly_sku]
            if a.monthly_sku:
                sku_flags += ["--monthly-sku", a.monthly_sku]
            if a.annual_sku:
                sku_flags += ["--annual-sku", a.annual_sku]
            run(src, sys.executable, "scripts/check-purchase-qa.py", str(apps[0]), "--signed",
                *expected, *(["--production"] if a.production else []),
                *(["--trial-first"] if a.trial_first else []),
                *(["--sponsored-practice"] if (a.sponsored_practice and a.production) else []),
                *(["--sponsored-practice", "--practice-host", a.practice_host] if a.practice_host else []),
                *sku_flags, "--sdk-key-sha256", hashlib.sha256(key.encode()).hexdigest())
        if a.external_beta or not a.free_pilot:
            require(ipa.is_file() and not ipa.is_symlink() and ipa.resolve().parent == export
                    and hashlib.sha256(ipa.read_bytes()).hexdigest() == digest, "IPA changed during verification")
            channel = "external-beta" if a.external_beta else ("app-store-release" if a.production else "internal-purchase-qa")
            receipt = dict(channel=channel,
                           team=a.team, bundle_id=BUNDLE, build=a.build, revision=a.revision,
                           service_host=a.service_host, privacy_url=a.privacy_url,
                           ipa=str(ipa.relative_to(out)), sha256=digest)
            if a.external_beta:
                receipt["sponsored_practice"] = a.sponsored_practice
            else:
                receipt.update(weekly_sku=a.weekly_sku, monthly_sku=a.monthly_sku, annual_sku=a.annual_sku,
                               sponsored_practice=a.sponsored_practice,
                               trial_first=a.trial_first, practice_host=a.practice_host,
                               sdk_key_sha256=hashlib.sha256(key.encode()).hexdigest())
            # Keep internal purchase exports outside the free beta upload path.
            name = "verified.json" if a.external_beta else ("release.json" if a.production else "purchase-qa.json")
            with (out / name).open("x", encoding="utf-8") as file:
                json.dump(receipt, file, indent=2)
                file.write("\n")
        if a.external_beta:
            print("Verified local external beta export", ipa)
        elif a.production:
            print("Verified local App Store production export", ipa)
        else:
            print("Verified local internal-only hosted export", ipa)


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError):
        sys.exit("Archive or verification failed. Treat all output as unverified.")
