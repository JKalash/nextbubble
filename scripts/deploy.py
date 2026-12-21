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
    "beta": ("srv-dci2hfivcj2c73dkmv4g", "nextbubble-api", "main", "", "/health"),
    "qa": ("srv-dci3h0ks728c73bg8bmg", "nextbubble-purchase-qa", "main", "Service", "/ready"),
}
TERMINAL = {"build_failed", "pre_deploy_failed", "update_failed", "canceled", "deactivated", "failed"}
LIVE_SITE = "main"


def target(name):
    sid, app, branch, root, health = TARGETS[name]
    rows = json.loads(read("render", "services", "--output", "json"))
    services = [r["service"] for r in rows if r.get("service", {}).get("id") == sid]
    require(len(services) == 1, "Check Render workspace and service ID")
    service = services[0]
    info = service["serviceDetails"]
    expected_plan = {"beta": "0.5c-512mb", "qa": "free"}[name]
    url = f"https://{app}.onrender.com"
    require(service["repo"] == "https://github.com/" + REPO and service["name"] == app
            and service["branch"] == branch and service["autoDeploy"] == ("yes" if name == "beta" else "no") and service["rootDir"] == root
            and service["suspended"] == "not_suspended" and info["url"] == url and info["region"] == "frankfurt"
            and info["plan"] == expected_plan and info.get("numInstances") == 1
            and info["healthCheckPath"] == health, "Render target drift. Review first.")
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


def record_live(sid, app, url, current):
    """Report a previously completed deploy without calling Render create."""
    sha = current["commit"]["id"]
    link = f"https://dashboard.render.com/web/{sid}/deploys/{current['id']}"
    endpoint = f"repos/{REPO}/deployments"
    ready(url)
    rows = json.loads(read("gh", "api", endpoint+"?environment="+app+"&per_page=1"))
    existing = rows and rows[0]["sha"] == sha
    if existing:
        record = rows[0]
        statuses = json.loads(read("gh", "api", f"{endpoint}/{record['id']}/statuses?per_page=1"))
        if statuses and statuses[0]["state"] == "success" and statuses[0]["log_url"] == link:
            print("Already recorded", record["id"])
            return
        require(record["description"] == "Observed existing Render deployment " + current["id"],
                "Review the existing deployment record first")
    require(next(r for r in deployments(sid) if r["status"] == "live")["id"] == current["id"],
            "Live deploy changed during verification")
    if not existing:
        # This reports an existing deployment. No rollout or required-check override
        # is performed on either Render service.
        record = json.loads(read("gh", "api", "--method", "POST", endpoint,
                                 "-f", "ref="+sha, "-f", "environment="+app,
                                 "-F", "auto_merge=false", "-F", "production_environment=false",
                                 "-F", "required_contexts[]",
                                 "-f", "description=Observed existing Render deployment "+current["id"]))
    require(record["sha"] == sha and record["environment"] == app, "Wrong GitHub deployment")
    report(str(record["id"]), "success", url, link)
    print("Recorded verified live deployment", record["id"], link)


def service(action, name, ref, expected):
    sid, app, branch, url = target(name)
    rows = deployments(sid)
    current = next(r for r in rows if r["status"] == "live")
    old = current["commit"]["id"]
    print(app, branch, "live", old, "latest", rows[0]["status"])
    if action == "record":
        require(rows[0]["status"] in TERMINAL | {"live"}, "Deployment pending")
        record_live(sid, app, url, current)
        return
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
    if action == "promote":
        require(sys.stdin.isatty() and input(f"Deploy {sha[:12]} to {app}? Type {app}: ") == app,
                "Deployment cancelled")
        return service("apply", name, sha, old)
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


DEFAULT_INVITE = "https://apps.apple.com/app/id6846670555"

def site(ref, link=DEFAULT_INVITE):
    # Package a committed snapshot only. The site uses Cloudflare direct upload.
    sha = revision(ref)
    require(sha == revision(LIVE_SITE), "Use the reviewed local main branch tip")
    if link:
        require(re.fullmatch(r"https://apps\.apple\.com/(?:[a-z]{2}/)?app/(?:apple-store/)?id\d+(?:\?[A-Za-z0-9_=&-]+)?", link), "Invalid Apple link")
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
                    "testflight.apple.com" not in home and
                    home.count("https://apps.apple.com/") == (4 if link else 1)
                    and (not link or home.count('href="'+link+'"') == 3), "Unexpected enrollment links")
        out.write_bytes(package.read_bytes())
    print("Website package:", out)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    for action in ("status", "plan", "apply", "record", "promote"):
        p = sub.add_parser(action)
        p.add_argument("name", choices=TARGETS)
        if action in ("plan", "apply"):
            p.add_argument("ref")
        if action == "apply":
            p.add_argument("--from", dest="expected", required=True)
    web = sub.add_parser("site", help="Package the Website Beta invitation unless --pending is specified.")
    web.add_argument("ref", nargs="?", default=LIVE_SITE)
    mode = web.add_mutually_exclusive_group()
    mode.add_argument("--approved-link", default=DEFAULT_INVITE)
    mode.add_argument("--pending", action="store_true")
    args = parser.parse_args()
    if args.action == "site":
        site(args.ref, None if args.pending else args.approved_link)
    else:
        ref = TARGETS[args.name][2] if args.action == "promote" else getattr(args, "ref", None)
        service(args.action, args.name, ref, getattr(args, "expected", None))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError, StopIteration) as error:
        sys.exit(f"Deployment stopped: {error}")
