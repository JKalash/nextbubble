"""Update only the release table from GitHub records. Never infer Apple approval."""
import json
from pathlib import Path
import re
import subprocess

REPO = "JKalash/nextbubble"
URL = "https://github.com/" + REPO
START = "<!-- nextbubble-builds:start -->"
END = "<!-- nextbubble-builds:end -->"
VERSION = r"(\d+(?:\.\d+){1,2})"
SERVICES = {"Beta API": "nextbubble-api", "Purchase QA API": "nextbubble-purchase-qa"}


def api(path):
    raw = subprocess.check_output(["gh", "api", f"repos/{REPO}/{path}"], text=True)
    return json.loads(raw)


def pages(path):
    for n in range(1, 101):
        batch = api(path + ("&" if "?" in path else "?") + f"per_page=100&page={n}")
        if not isinstance(batch, list):
            raise ValueError("Invalid GitHub response")
        yield from batch
        if len(batch) < 100:
            return
    raise ValueError("Too many results")


def source(sha):
    if not re.fullmatch("[a-f0-9]{40}", sha):
        raise ValueError("Invalid commit")
    return f"[`{sha[:7]}`]({URL}/tree/{sha})"


def deployed(env):
    for row in pages("deployments?environment=" + env):
        if row["environment"] != env:
            raise ValueError("Unexpected environment")
        status = api(f"deployments/{int(row['id'])}/statuses?per_page=1")
        if status and status[0]["state"] == "success" and status[0]["environment_url"].rstrip("/") == f"https://{env}.onrender.com":
            return row["sha"]
    raise ValueError("No verified deployment for " + env)


def table(tags, releases, live):
    published = {r["tag_name"]: r for r in releases if not r["draft"]}
    builds = {}
    stable = []
    for row in tags:
        name = row["name"]
        sha = row["commit"]["sha"]
        match = re.fullmatch("ios/v" + VERSION + r"-(beta|qa)\.(\d+)", name)
        if match:
            version, channel, number = match.groups()
            if channel not in builds or int(number) > builds[channel][0]:
                builds[channel] = (int(number), version, name, sha)
        match = re.fullmatch("ios/v" + VERSION, name)
        if match and name in published and not published[name]["prerelease"]:
            stable.append((tuple(map(int, match[1].split("."))), name, sha))
    lines = ["| Channel | Latest record | Source |", "| --- | --- | --- |"]
    for key, title in [("beta", "TestFlight beta"), ("qa", "Internal purchase QA")]:
        number, version, tag, sha = builds[key]
        path = "releases/tag" if key == "beta" and tag in published else "tree"
        lines.append(f"| {title} | [{version} ({number})]({URL}/{path}/{tag}) | {source(sha)} |")
    if stable:
        _, tag, sha = max(stable)
        lines.append(f"| Production release | [{tag[5:]}]({URL}/releases/tag/{tag}) | {source(sha)} |")
    else:
        lines.append("| Production release | No stable release yet | — |")
    for title, env in SERVICES.items():
        lines.append(f"| {title} | [Last verified deployment]({URL}/deployments/{env}) | {source(live[env])} |")
    return "\n".join(lines)


def update(text, content):
    if text.count(START) != 1 or text.count(END) != 1 or text.index(START) > text.index(END):
        raise ValueError("Missing or ambiguous README markers")
    return text.split(START)[0] + START + "\n\n" + content + "\n\n" + END + text.split(END)[1]


if __name__ == "__main__":
    path = Path(__file__).resolve().parents[1] / "README.md"
    content = table(pages("tags"), pages("releases"), {env: deployed(env) for env in SERVICES.values()})
    path.write_text(update(path.read_text(), content))
    print(content)
