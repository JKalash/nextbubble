"""Preview or deploy a pinned service revision. No implicit push, migration or rollback."""
import argparse
import json
import re
import subprocess
import sys
import time
from pathlib import Path
from tempfile import TemporaryDirectory
import zipfile

from ship import REPO, ROOT, green, read, require, revision, run

TARGETS = {
    "beta": ("srv-dci2hfivcj2c73dkmv4g", "nextbubble-api", "codex/website-beta-invites", "", "/health"),
    "qa": ("srv-dci3h0ks728c73bg8bmg", "nextbubble-purchase-qa", "main", "Service", "/ready"),
}
TERMINAL = {"build_failed", "pre_deploy_failed", "update_failed", "canceled", "deactivated", "failed"}
LIVE_SITE = "codex/website-beta-invites"


def target(name):
    sid, app, branch, root, health = TARGETS[name]
    rows = json.loads(read("render", "services", "--output", "json"))
    services = [r["service"] for r in rows if r.get("service", {}).get("id") == sid]
    require(len(services) == 1, "Check Render workspace and service ID")
    service = services[0]
    info = service["serviceDetails"]
    url = f"https://{app}.onrender.com"
    require(service["repo"] == "https://github.com/" + REPO and service["name"] == app
            and service["branch"] == branch and service["autoDeploy"] == "no" and service["rootDir"] == root
            and service["suspended"] == "not_suspended" and info["url"] == url and info["region"] == "frankfurt"
            and info["plan"] == "free" and info["healthCheckPath"] == health, "Render target drift. Review first.")
    return sid, app, branch, url


def deployments(sid):
    return json.loads(read("render", "deploys", "list", sid, "-o", "json"))


def ready(url):
    status = read("curl", "--max-time", "50", "-sS", "-o", "/dev/null", "-w", "%{http_code}", url + "/ready")
    require(status == "200", "Readiness check returned " + status)


def report(deployment, state, url, render_url):
    run("gh", "api", "--method", "POST", f"repos/{REPO}/deployments/{deployment}/statuses",
        "-f", "state="+state, "-f", "environment_url="+url, "-f", "log_url="+render_url,
        "-F", "auto_inactive=false", "--silent")


def wait_live(sid, deploy, sha, url):
    for _ in range(120):
        rows = deployments(sid)
        found = next((r for r in rows if r["id"] == deploy), None)
        require(found and found["commit"]["id"] == sha, "Cannot verify the exact Render deploy")
        if found["status"] == "live":
            ready(url)
            return
        require(found["status"] not in TERMINAL, "Render: " + found["status"])
        time.sleep(10)
    raise SystemExit("Deployment still unverified. Check the existing Render job before retrying.")


def service(action, name, ref, expected):
    sid, app, branch, url = target(name)
    rows = deployments(sid)
    current = next(r for r in rows if r["status"] == "live")
    old = current["commit"]["id"]
    print(app, branch, "live", old, "latest", rows[0]["status"])
    if action == "status":
        ready(url)
        print(url + "/ready returned 200")
        return
    sha = revision(ref)
    require(sha != old, "Already deployed")
    require(rows[0]["status"] in TERMINAL | {"live"}, "A newer deployment is still pending")
    require(read("git", "ls-remote", "https://github.com/"+REPO+".git", "refs/heads/"+branch).split()[:1] == [sha],
            "Candidate must be the exact pushed head of " + branch)
    run("git", "merge-base", "--is-ancestor", old, sha)
    if name == "beta":
        run("git", "cat-file", "-e", sha+":Service/render.mjs")
    print(read("git", "diff", "--stat", old, sha, "--", "Service", "Dockerfile"))
    green(sha, branch)
    print("Candidate", sha)
    if action == "plan":
        return
    require(ref == sha and expected == old, "Pass full candidate and --from live SHAs from plan")
    require(deployments(sid)[0]["id"] == rows[0]["id"], "Deployment changed since preflight")
    record = json.loads(read("gh", "api", "--method", "POST", f"repos/{REPO}/deployments",
                             "-f", "ref="+sha, "-f", "environment="+app, "-F", "auto_merge=false",
                             "-F", "production_environment=false", "-f", "description=Replaces "+old))
    require(record["sha"] == sha and record["environment"] == app, "Unexpected GitHub deployment record")
    deployment = str(record["id"])
    link = "https://dashboard.render.com/web/"+sid
    print("GitHub deployment", deployment, link, flush=True)
    try:
        job = json.loads(read("render", "deploys", "create", sid, "--commit", sha, "--confirm", "-o", "json"))
        require(job["commit"]["id"] == sha, "Render revision mismatch")
        link += "/deploys/" + job["id"]
        print("Monitoring", link, flush=True)
        report(deployment, "in_progress", url, link)
        wait_live(sid, job["id"], sha, url)
    except (Exception, SystemExit, KeyboardInterrupt):
        print("Check the existing job before retrying:", link, file=sys.stderr)
        report(deployment, "error", url, link)
        raise
    report(deployment, "success", url, link)
    print("Verified live", sha, url)


def site(ref, link):
    # Package a committed snapshot only. The site uses Cloudflare direct upload.
    sha = revision(ref)
    require(sha == revision(LIVE_SITE), "Use the reviewed local website branch tip")
    if link:
        require(re.fullmatch(r"https://testflight\.apple\.com/join/[A-Za-z0-9]+", link), "Invalid Apple link")
    mode = "beta" if link else "pending"
    out = ROOT / "build" / f"website-{mode}-{sha[:12]}.zip"
    out.parent.mkdir(exist_ok=True)
    with TemporaryDirectory() as tmp:
        src = Path(tmp)
        run("git", "archive", "--format=zip", "-o", src/"site.zip", sha, "showcase", "scripts/website-beta.py")
        with zipfile.ZipFile(src/"site.zip") as archive:
            archive.extractall(src)
        run(sys.executable, "-I", src/"scripts/website-beta.py", link or "--pending")
        package = src/"build"/f"website-{mode}.zip"
        with zipfile.ZipFile(package) as archive:
            home = archive.read("index.html").decode()
            require(b"RevenueCat" in archive.read("privacy.html"), "Missing purchase disclosure")
            require("Request an invite" not in home and "subject=NextBubble" not in home and
                    home.count("https://testflight.apple.com/join/") == (3 if link else 0)
                    and (not link or home.count('href="'+link+'"') == 3), "Unexpected enrollment links")
        out.write_bytes(package.read_bytes())
    print("Local only. Verify Apple availability before Cloudflare upload:", out)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    for action in ("status", "plan", "apply"):
        p = sub.add_parser(action)
        p.add_argument("name", choices=TARGETS)
        if action != "status":
            p.add_argument("ref")
        if action == "apply":
            p.add_argument("--from", dest="expected", required=True)
    web = sub.add_parser("site", help="Package only. Defaults to closed enrollment.")
    web.add_argument("ref")
    web.add_argument("--approved-link")
    args = parser.parse_args()
    if args.action == "site":
        site(args.ref, args.approved_link)
    else:
        service(args.action, args.name, getattr(args, "ref", None), getattr(args, "expected", None))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError, StopIteration) as error:
        sys.exit(f"Deployment stopped: {error}")
