"""Prepare, upload and record signed NextBubble builds from a Mac."""
import argparse
import http.client
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REPO = "JKalash/nextbubble"
TEAM = "43S54AHEMG"
APP = "com.jkalash.nextbubble"
CHANNELS = {
    "beta": ("TestFlight", "verified.json", "external-beta", "nextbubble-api.onrender.com"),
    "qa": ("PurchaseQA", "purchase-qa.json", "internal-purchase-qa", "nextbubble-purchase-qa.onrender.com"),
    "release": ("Release", "release.json", "app-store-release", "nextbubble-api.onrender.com"),
}


def require(condition, reason):
    if not condition:
        raise SystemExit(reason)


def read(*cmd):
    return subprocess.check_output(cmd, cwd=ROOT, text=True).strip()


def run(*cmd, env=None):
    subprocess.run(cmd, check=True, cwd=ROOT, env=env)


def revision(ref="HEAD"):
    return read("git", "rev-parse", "--verify", "--end-of-options", ref + "^{commit}")


def green(sha, branch="main"):
    def checks(event):
        return json.loads(read("gh", "run", "list", "-R", REPO, "--workflow", "checks.yml",
                               "--branch", branch, "--event", event, "--commit", sha,
                               "--limit", "1", "--json", "databaseId,headSha,conclusion,status"))
    runs = checks("push")
    # The status workflow's README commit gets an explicit CI dispatch.
    # A failed or pending push run always takes precedence.
    if not runs and branch == "main" and read("git", "show", "-s", "--format=%s", sha) == "Refresh NextBubble build status":
        if read("git", "diff", "--name-only", sha+"^", sha) == "README.md":
            runs = checks("workflow_dispatch")
    require(runs and runs[0]["headSha"] == sha, f"No eligible CI for {sha} on {branch}. Push and check Actions first.")
    check = runs[0]
    rid = str(check["databaseId"])
    url = f"https://github.com/{REPO}/actions/runs/{rid}"
    require(check["status"] == "completed" and check["conclusion"] == "success", "CI not green: " + url)
    jobs = json.loads(read("gh", "run", "view", rid, "-R", REPO, "--json", "jobs"))["jobs"]
    passed = {j["name"] for j in jobs if j["conclusion"] == "success"}
    require({"verify", "service"} <= passed, "Missing successful iOS or service check: " + url)
    print("CI passed", url)


def versions():
    spec = ROOT / "project.yml"
    project = ROOT / "NextBubble.xcodeproj/project.pbxproj"
    values = re.findall(r"^ +MARKETING_VERSION: ([0-9.]+)$", spec.read_text(), re.M)
    actual = re.findall(r"MARKETING_VERSION = ([0-9.]+);", project.read_text())
    require(len(values) == 1 and actual and set(actual) == set(values), "Synchronize marketing versions first")
    return spec, project, values[0]


def bump(new):
    spec, project, old = versions()
    require(re.fullmatch(r"[1-9]\d*(?:\.(?:0|[1-9]\d*)){1,2}", new), "Use a version like 1.1 or 1.0.1")
    def parts(v):
        return tuple(map(int, (v + ".0").split(".")[:3]))
    require(parts(new) > parts(old), "Version must increase")
    require(not read("git", "status", "--porcelain", "--", spec, project), "Version files have local edits")
    spec.write_text(spec.read_text().replace("MARKETING_VERSION: " + old, "MARKETING_VERSION: " + new))
    project.write_text(project.read_text().replace(f"MARKETING_VERSION = {old};", f"MARKETING_VERSION = {new};"))
    print("Updated", versions()[2], "locally. Review and commit before building.")


def folder(channel, number):
    require(re.fullmatch("[1-9][0-9]{0,3}", number), "Build must be 1–9999")
    return ROOT / "build" / CHANNELS[channel][0] / number


def inventory():
    used = {int(p.name) for base, *_ in CHANNELS.values() for p in (ROOT / "build" / base).glob("*")
            if re.fullmatch("[1-9][0-9]{0,3}", p.name)}
    for t in read("git", "tag", "--list", "ios/v*", "iphone-build-*").splitlines():
        m = re.search(r"(?:-build-|\.)([1-9][0-9]{0,3})$", t)
        if m:
            used.add(int(m[1]))
    return used


def build(channel, number, *, sponsored_practice=False):
    require(not sponsored_practice or channel in ("beta", "release"), "Practice opt-in is only available for external beta or release")
    folder(channel, number)
    require(int(number) > max(inventory(), default=0), "Choose a new higher build across all channels")
    require(not read("git", "status", "--porcelain"), "Commit changes first. Archives use the exact committed tree.")
    sha = revision()
    print("Signing", channel, versions()[2], number, sha, flush=True)
    env = dict(os.environ, DEVELOPMENT_TEAM=TEAM, NEXTBUBBLE_SOURCE_REVISION=sha)
    for k in ("NEXTBUBBLE_SERVICE_HOST", "NEXTBUBBLE_PRIVACY_URL", "NEXTBUBBLE_PRACTICE_HOST",
              "NEXTBUBBLE_SPONSORED_PRACTICE"):
        env.pop(k, None)
    if channel != "release":
        env.pop("NEXTBUBBLE_RC_PUBLIC_KEY", None)
    if channel == "qa":
        env.update(NEXTBUBBLE_SERVICE_HOST=CHANNELS[channel][3], NEXTBUBBLE_PRIVACY_URL="https://nextbubble.app/privacy")
        run("bash", "scripts/purchase-qa.sh", number, env=env)
    elif channel == "release":
        require(env.get("NEXTBUBBLE_RC_PUBLIC_KEY", "").startswith("appl_"),
                "Set NEXTBUBBLE_RC_PUBLIC_KEY=appl_... before building an App Store release")
        out = folder(channel, number)
        out.parent.mkdir(parents=True, exist_ok=True)
        flags = ["--sponsored-practice"] if sponsored_practice else []
        run(sys.executable, "-I", "scripts/archive-purchase-qa.py", "--production",
            "--team", TEAM, "--service-host", CHANNELS[channel][3],
            "--privacy-url", "https://nextbubble.app/privacy",
            "--build", number, "--revision", sha, "--output", str(out), *flags, env=env)
    else:
        flags = ["--sponsored-practice"] if sponsored_practice else []
        run("bash", "scripts/testflight.sh", "external-beta", number, *flags, env=env)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify(channel, number, *, expected_sponsorship=None):
    base = folder(channel, number)
    _, name, kind, host = CHANNELS[channel]
    ipa = base / "Export/NextBubble.ipa"
    report = base / name
    options = ipa.parent / "ExportOptions.plist"
    for path in (ipa, report, options):
        require(path.resolve() == path and path.is_file(), f"Missing or redirected file: {path}")
    meta = json.loads(report.read_bytes())
    # A legacy receipt can only describe an unsponsored build. The signed
    # Info.plist must independently match this value in check-release.py.
    sponsored = meta.get("sponsored_practice", False)
    require(type(sponsored) is bool and (channel in ("beta", "release") or not sponsored),
            "Invalid sponsorship mode in receipt")
    require(expected_sponsorship is None or sponsored is expected_sponsorship,
            "Export sponsorship differs from this request. Check the build number. "
            "An offline export needs a fresh build with --sponsored-practice before public beta upload.")
    export = plistlib.loads(options.read_bytes())
    sha = meta["revision"]
    require(re.fullmatch("[a-f0-9]{40}", sha) and revision(sha) == sha, "Unknown source revision")
    require(meta["channel"] == kind and meta["build"] == number and meta["team"] == TEAM
            and meta["bundle_id"] == APP and meta["service_host"] == host
            and meta["privacy_url"] == "https://nextbubble.app/privacy"
            and meta["ipa"] == "Export/NextBubble.ipa" and digest(ipa) == meta["sha256"],
            "Mismatched receipt or changed IPA")
    require(export.get("teamID") == TEAM and export.get("testFlightInternalTestingOnly") is (channel == "qa")
            and export.get("method") == "app-store-connect", "Wrong distribution settings")
    with tempfile.TemporaryDirectory() as tmp:
        run("ditto", "-x", "-k", ipa, tmp)
        apps = list(Path(tmp, "Payload").glob("*.app"))
        require(len(apps) == 1, "Expected one app")
        app = apps[0]
        flags = ["--team", TEAM, "--build", number, "--service-host", host,
                 "--privacy-url", meta["privacy_url"], "--revision", sha]
        if channel == "beta":
            if sponsored:
                flags.append("--sponsored-practice")
            run(sys.executable, "-EBs", "scripts/check-release.py", app, "--external-beta", "--bundle-id", APP, *flags)
        elif channel == "release":
            sku_flags = []
            if meta.get("weekly_sku"):
                sku_flags += ["--weekly-sku", meta["weekly_sku"]]
            if meta.get("monthly_sku"):
                sku_flags += ["--monthly-sku", meta["monthly_sku"]]
            if meta.get("annual_sku"):
                sku_flags += ["--annual-sku", meta["annual_sku"]]
            run(sys.executable, "-EBs", "scripts/check-purchase-qa.py", app, "--signed", "--production",
                *(["--sponsored-practice"] if sponsored else []),
                *(["--trial-first"] if meta.get("trial_first") else []),
                *sku_flags, "--sdk-key-sha256", meta["sdk_key_sha256"], *flags)
        else:
            require(meta["trial_first"] is True and meta["practice_host"] is None, "Unexpected QA mode")
            run(sys.executable, "-EBs", "scripts/check-purchase-qa.py", app, "--signed", "--trial-first",
                "--monthly-sku", APP+".pro.monthly", "--annual-sku", APP+".pro.yearly",
                "--sdk-key-sha256", meta["sdk_key_sha256"], *flags)
        values = {plistlib.loads((bundle/"Info.plist").read_bytes())["CFBundleShortVersionString"]
                  for bundle in [app, *app.glob("PlugIns/*.appex")]}
        require(len(values) == 1, "Mixed app and extension versions")
        version = values.pop()
        spec = read("git", "show", sha+":project.yml")
        require(re.fullmatch(r"\d+(?:\.\d+){1,2}", version) and
                re.findall(r"^ +MARKETING_VERSION: ([0-9.]+)$", spec, re.M) == [version], "Wrong marketing version")
    require(digest(ipa) == meta["sha256"], "IPA changed during verification")
    tag = f"ios/v{version}-{channel}.{number}"
    print(tag, sha, host, meta["sha256"], sep="  ")
    return ipa, sha, tag, meta["sha256"]


def submit(channel, number, *, sponsored_practice=False):
    """Reuse a verified export on retry. Never sign a new build on red CI."""
    require(not sponsored_practice or channel in ("beta", "release"), "Practice opt-in is only available for external beta or release")
    require(channel != "beta" or sponsored_practice,
            "Public beta needs live Maya. Review the practice budget and build allowlist first, "
            "then submit with --sponsored-practice.")
    sha = revision()
    require(not read("git", "status", "--porcelain"), "Commit changes first")
    base = folder(channel, number)
    if base.exists():
        require(verify(channel, number, expected_sponsorship=sponsored_practice)[1] == sha,
                "Existing build belongs to another commit")
    else:
        green(sha)
        if channel == "beta":
            sync_server(sha)
            probe_maya(number)
        require(revision() == sha, "Checkout moved during preflight")
        build(channel, number, sponsored_practice=sponsored_practice)
        require(verify(channel, number, expected_sponsorship=sponsored_practice)[1] == sha,
                "Source revision changed during build")
    deliver("upload", channel, number)


def finish(channel, number):
    """Resume after a tag push even if creating the draft previously failed."""
    _, sha, tag, checksum = verify(channel, number)
    green(sha)
    remote = "https://github.com/" + REPO + ".git"
    ref = "refs/tags/" + tag
    if not read("git", "ls-remote", remote, ref):
        deliver("tag", channel, number)
    else:
        require(read("git", "ls-remote", remote, ref+"^{}").split()[:1] == [sha],
                "Remote tag points to another revision or is not annotated")
        # Verify the actual remote annotation even on a different Mac.
        obj = json.loads(read("gh", "api", f"repos/{REPO}/git/ref/tags/{tag}"))["object"]
        require(obj["type"] == "tag", "Expected an annotated tag")
        annotation = json.loads(read("gh", "api", f"repos/{REPO}/git/tags/{obj['sha']}"))
        require(annotation["object"]["sha"] == sha and annotation["message"].strip() ==
                f"NextBubble {tag}\n\nIPA SHA-256 {checksum}", "Published tag has a different receipt")
    if channel == "beta":
        releases = json.loads(read("gh", "release", "list", "-R", REPO, "--limit", "100",
                                   "--json", "tagName,isDraft"))
        if any(r["tagName"] == tag for r in releases):
            print("Release already exists:", tag)
            return
        deliver("draft", channel, number)


def is_ancestor(older, newer):
    return subprocess.run(["git", "merge-base", "--is-ancestor", older, newer],
                          cwd=ROOT, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0


def sync_server(sha, host=CHANNELS["beta"][3]):
    """Confirm the live server already runs this build's service code before
    signing or installing an app build. Reads public /health over HTTPS so it
    works on any Mac without Render credentials and never triggers a deploy."""
    client = http.client.HTTPSConnection(host, timeout=15)
    try:
        client.request("GET", "/health")
        response = client.getresponse()
        require(response.status == 200,
                f"FAIL  {host}/health returned {response.status}. Check that the server is live before installing.")
        payload = response.read(4097)
        require(len(payload) <= 4096, f"FAIL  Oversized health response from {host}/health")
        data = json.loads(payload)
        require(isinstance(data, dict) and data.get("ok") is True,
                f"FAIL  Invalid health response from {host}/health")
        live = data.get("commit")
    except (OSError, http.client.HTTPException, ValueError) as error:
        raise SystemExit(f"FAIL  Cannot reach {host}/health to verify the live server. Retry when connected.") from error
    finally:
        client.close()
    require(isinstance(live, str) and re.fullmatch(r"[a-f0-9]{40}", live),
            f"FAIL  {host} does not report a deployed commit on /health (older than this build's service code). "
            "Deploy the latest commit on Render and turn on Auto-Deploy before installing.")
    behind_count = None
    if live != sha:
        try:
            known = revision(live) == live
        except subprocess.CalledProcessError:
            known = False
        require(known, f"FAIL  {host} runs unknown commit {live[:12]}. Fetch origin/main or deploy this commit on Render.")
        if not is_ancestor(sha, live):
            require(is_ancestor(live, sha),
                    f"FAIL  {host} runs {live[:12]}, which is not in this build's history ({sha[:12]}). "
                    "Check the deployed branch on Render.")
            behind = read("git", "diff", "--name-only", live, sha, "--", "Service", "render.yaml")
            if behind:
                try:
                    raw_count = read("git", "rev-list", "--count", f"{live}..{sha}")
                    if raw_count.isdigit():
                        behind_count = int(raw_count)
                except subprocess.CalledProcessError:
                    behind_count = None
                lag = (f" ({behind_count} commit{'s' if behind_count != 1 else ''} behind {sha[:12]})"
                       if behind_count is not None else "")
                raise SystemExit(
                    f"FAIL  {host} still runs {live[:12]}{lag}, older than this build's service code. "
                    "Render deploys it automatically once CI passes on main — deploy first and retry after it is live."
                )
    print(host, "serves this build's service code from", live[:12], flush=True)
    return live


def check_server(sha, host=CHANNELS["beta"][3], build=None, require_maya=False):
    """Plain pass/fail live-server check used by phone installs and preflight."""
    require(re.fullmatch(r"[A-Za-z0-9.-]+\.[A-Za-z]{2,63}", host), "FAIL  Specify a valid server hostname")
    build_num = "1" if build is None else str(build)
    require(re.fullmatch(r"[1-9][0-9]{0,3}", build_num), "FAIL  Build number must be 1 to 9999")
    live = sync_server(sha, host=host)
    cap_path = f"/v1/capabilities?build={build_num}"
    cap_data = None
    for path, label in ((cap_path, "capabilities"), ("/ready", "database readiness")):
        client = http.client.HTTPSConnection(host, timeout=15)
        try:
            client.request("GET", path)
            response = client.getresponse()
            require(response.status == 200,
                    f"FAIL  {host}{path} returned {response.status}. Check the deployed revision at {host}.")
            payload = response.read(4097)
            require(len(payload) <= 4096, f"FAIL  Oversized response from {host}{path}")
            data = json.loads(payload)
            require(isinstance(data, dict), f"FAIL  Invalid JSON from {host}{path}")
        except (OSError, http.client.HTTPException, ValueError) as error:
            raise SystemExit(f"FAIL  Cannot verify {label} at {host}{path}.") from error
        finally:
            client.close()
        if path == cap_path:
            cap_data = data
            require(type(data.get("voiceStudy")) is int and data["voiceStudy"] == 1,
                    f"FAIL  {host} does not support Bubbleprint voiceStudy v1. Deploy the latest commit on Render first.")
        else:
            require(data.get("ok") is True,
                    f"FAIL  {host} failed database readiness check (/ready). Check Render service health.")
    maya = cap_data.get("sponsoredPractice") is True
    match_note = "matches target" if live == sha else f"compatible with {sha[:12]}"
    print(f"PASS  Commit: {live[:12]} ({match_note})", flush=True)
    print("PASS  Ready: database connected", flush=True)
    print("PASS  Bubbleprint: voiceStudy v1 enabled", flush=True)
    maya_scope = f"build {build_num}" if build is not None else "pre-sign-in"
    if maya:
        print(f"PASS  Live Maya ({maya_scope}): enabled before sign-in", flush=True)
    elif require_maya:
        raise SystemExit(
            f"FAIL  Live Maya ({maya_scope}): off on {host}. "
            "Set NB_BETA_PRACTICE, MAX_DAILY_PRACTICE and PRACTICE_BUILDS in Render."
        )
    else:
        print(f"INFO  Live Maya ({maya_scope}): off before sign-in (works after sign-in)", flush=True)
    print(host, "verified ready with Bubbleprint v1 for", sha[:12], flush=True)


def probe_maya(number):
    """Check configuration for the exact build without claiming a real App Attest test."""
    folder("beta", number)  # Reject malformed build numbers before forming the URL.
    host = CHANNELS["beta"][3]
    path = "/v1/capabilities?build=" + number
    client = http.client.HTTPSConnection(host, timeout=15)
    try:
        client.request("GET", path)
        response = client.getresponse()
        require(response.status == 200,
                f"{host}{path} returned {response.status}. Check the deployed beta revision for Bubbleprint support.")
        payload = response.read(4097)
        require(len(payload) <= 4096, f"Oversized capabilities response from {host}{path}")
        data = json.loads(payload)
        require(isinstance(data, dict) and type(data.get("voiceStudy")) is int and data["voiceStudy"] == 1,
                f"Beta API does not confirm Bubbleprint voiceStudy v1. Check the deployed revision at {host}.")
        require(data.get("sponsoredPractice") is True,
                f"Live Maya is unavailable to build {number}. Check the approved practice budget, "
                "App Attest configuration and PRACTICE_BUILDS on the beta service.")
    except (OSError, http.client.HTTPException, ValueError) as error:
        raise SystemExit(f"Cannot verify live Maya at {host}{path}. Check the service response and retry.") from error
    finally:
        client.close()
    print(host, "Bubbleprint v1 and sponsored Maya configured for build", number)


def probe_beta(number=None):
    """Exercise the shipped public host without a customer session or a model call."""
    if number is not None:
        probe_maya(number)
    host = CHANNELS["beta"][3]
    for method, path, expected in (("GET", "/ready", 200), ("POST", "/v1/challenge", 200),
                                   ("POST", "/v1/assist", 401)):
        client = http.client.HTTPSConnection(host, timeout=15)
        try:
            client.request(method, path, body=b"{}" if method == "POST" else None,
                           headers={"Content-Type": "application/json"})
            response = client.getresponse()
            require(response.status == expected, f"{host}{path} returned {response.status}, expected {expected}")
            data = json.loads(response.read(4096))
            require(isinstance(data, dict), f"Invalid response at {path}")
            if path == "/ready":
                require(data.get("ok") is True, "Database unavailable")
            elif path == "/v1/challenge":
                require(re.fullmatch(r"[a-zA-Z0-9_-]{43}", str(data.get("nonce"))) is not None,
                        "Sign-in challenge unavailable")
            else:
                require(data.get("error") == "sign_in", "Unexpected assistant authentication response")
            print(host, path, expected, "OK")
        finally:
            client.close()


def deliver(action, channel, number):
    public = channel == "beta" and action in ("check", "upload")
    ipa, sha, tag, checksum = verify(channel, number, expected_sponsorship=True if public else None)
    if action in ("build", "verify"):
        return
    green(sha)
    if public:
        sync_server(sha)
        probe_beta(number)
    if action == "check":
        return
    if action == "upload":
        require(not (ipa.parent.parent / "uploaded.json").exists(), "Already uploaded from this export")
        env = dict(os.environ, BUNDLE_FROZEN="true", FASTLANE_SKIP_UPDATE_CHECK="1",
                   FASTLANE_OPT_OUT_USAGE="1")
        brew_ruby = Path("/opt/homebrew/opt/ruby/bin")
        if (brew_ruby / "bundle").is_file():
            env["PATH"] = str(brew_ruby) + os.pathsep + env["PATH"]
        cmd = ["bundle", "exec", "fastlane", "pilot", "upload", "--ipa", str(ipa), "--app_identifier", APP,
               "--skip_submission", "--skip_waiting_for_build_processing", "--distribute_external", "false"]
        if env.get("ASC_API_KEY_PATH"):
            cmd.extend(["--api_key_path", env["ASC_API_KEY_PATH"]])
        require(digest(ipa) == checksum, "IPA changed before upload")
        run(sys.executable, "-I", "scripts/check-encryption.py", ipa)
        run(*cmd, env=env)
        with (ipa.parent.parent / "uploaded.json").open("x") as file:
            json.dump(dict(tag=tag, revision=sha, sha256=checksum), file)
        print("Upload returned successfully. Confirm processing in App Store Connect before tagging.")
        return
    # Tagging is a separate operator confirmation, including for Xcode uploads.
    ref = "refs/tags/" + tag
    remote = "https://github.com/" + REPO + ".git"
    if action == "tag":
        require(not read("git", "ls-remote", remote, ref), "Tag already published")
        message = f"NextBubble {tag}\n\nIPA SHA-256 {checksum}"
        if read("git", "tag", "--list", tag):
            require(revision(ref) == sha and read("git", "tag", "-l", tag, "--format=%(contents)") == message,
                    "Existing local tag differs")
        else:
            run("git", "tag", "-a", tag, sha, "-m", message)
        run("git", "push", remote, ref+":"+ref)
        return
    require(channel == "beta", "QA builds stay internal")
    require(read("git", "ls-remote", remote, ref+"^{}").split()[:1] == [sha], "Publish the matching annotated tag first")
    run("gh", "release", "create", tag, "-R", REPO, "--verify-tag", "--draft", "--prerelease",
        "--title", f"NextBubble {tag.split('-')[0][5:]} · TestFlight {number}",
        "--notes", f"Try the [iPhone beta](https://testflight.apple.com/join/SfjNaedV) when enrollment is open. "
        f"This is the free preview. Purchases are disabled.\n\n"
        f"Build {number} · [Source](https://github.com/{REPO}/commit/{sha})\n\n"
        f"IPA SHA-256 `{checksum}`")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("probe-beta").add_argument(
        "number", nargs="?", help="Also verify live Maya and Bubbleprint for this beta build before signing.")
    cs = sub.add_parser("check-server", help="Verify the live server matches this commit's service code.")
    cs.add_argument("ref", nargs="?", default="HEAD")
    cs.add_argument("--host", default=CHANNELS["beta"][3])
    cs.add_argument("--build", help="Check whether this build number is allowed live Maya before sign-in.")
    cs.add_argument("--require-maya", action="store_true",
                    help="Fail if live Maya before sign-in is off for the given build.")
    sub.add_parser("plan")
    sub.add_parser("version").add_argument("new")
    for action in ("build", "verify", "check", "upload", "tag", "draft", "submit", "finish"):
        p = sub.add_parser(action, allow_abbrev=False)
        p.add_argument("channel", choices=["beta"] if action == "draft" else CHANNELS)
        p.add_argument("number")
        if action in ("build", "submit"):
            p.add_argument("--sponsored-practice", action="store_true",
                           help="External beta only. Enable budget-approved pre-login practice for this build.")
        if action in ("tag", "finish"):
            p.add_argument("--processed", action="store_true", required=True, help="Confirm Apple processed this build")
    args = parser.parse_args()
    if args.action == "probe-beta":
        probe_beta(args.number)
    elif args.action == "check-server":
        check_server(revision(args.ref), host=args.host, build=args.build, require_maya=args.require_maya)
    elif args.action == "plan":
        print("Version", versions()[2], "at", revision())
        if not os.environ.get("GITHUB_ACTIONS"):
            print("Next local build suggestion", max(inventory(), default=0)+1)
        print("Confirm in App Store Connect before signing. beta = external free, qa = internal purchases.")
        print("For public beta, run probe-beta NUMBER and confirm the practice budget before --sponsored-practice.")
    elif args.action == "submit":
        submit(args.channel, args.number, sponsored_practice=args.sponsored_practice)
    elif args.action == "finish":
        finish(args.channel, args.number)
    elif args.action == "version":
        bump(args.new)
    elif args.action == "build":
        build(args.channel, args.number, sponsored_practice=args.sponsored_practice)
        verify(args.channel, args.number, expected_sponsorship=args.sponsored_practice)
    else:
        deliver(args.action, args.channel, args.number)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError, plistlib.InvalidFileException) as error:
        sys.exit(f"Release stopped: {error}")
