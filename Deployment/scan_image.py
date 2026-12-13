"""Scan a local pilot image with Trivy. Never push to a registry."""
from collections import Counter
import json
from pathlib import Path
import subprocess
import sys
import tempfile


def review(report, layers, lock):
    metadata = report["Metadata"]
    if not layers or metadata["DiffIDs"] != layers:
        raise ValueError("The scanned layers do not match the selected Docker image")
    system = metadata["OS"]
    if system["Family"] != "alpine" or not system["Name"] or system.get("EOSL"):
        raise ValueError("Unexpected or unsupported runtime OS")
    os_packages = set()
    app_packages = {}
    counts = Counter()
    for result in report["Results"]:
        packages = result.get("Packages", [])
        if result["Type"] == "alpine":
            os_packages.update(package["Name"] for package in packages)
        if result["Type"] == "node-pkg":
            for package in packages:
                path = package["FilePath"].lstrip("/")
                app_packages[path] = package["Version"]
        for finding in result.get("Vulnerabilities", []):
            counts[finding["Severity"]] += 1
            if finding["Severity"] in ("HIGH", "CRITICAL"):
                print(finding["Severity"], finding.get("VulnerabilityID"), finding.get("PkgName"),
                      finding.get("InstalledVersion"), "fix", finding.get("FixedVersion", "unavailable"))
    if not {"musl", "libstdc++", "libcrypto3", "zlib"} <= os_packages:
        raise ValueError("Missing runtime OS package coverage")
    expected = {"app/" + path + "/package.json": item["version"]
                for path, item in lock["packages"].items() if path and not item.get("dev") and not item.get("optional")}
    if not expected or app_packages != expected:
        raise ValueError("Scanned Node packages must exactly match Service/package-lock.json")
    print(f"Alpine {system['Name']}, {len(os_packages)} OS packages, {len(app_packages)} Node packages")
    print("Package findings by severity", dict(sorted(counts.items())))
    if counts["CRITICAL"] or counts["HIGH"]:
        raise ValueError("Resolve high and critical package findings before staging")


def scan(image):
    if not image or image.startswith("-"):
        raise ValueError("Expected a local Docker image name or ID")
    info, = json.loads(subprocess.check_output(["docker", "image", "inspect", image]))
    if (info["Os"], info["Architecture"]) != ("linux", "amd64"):
        raise ValueError("Expected linux/amd64")
    print("Local image", info["Id"], flush=True)
    lock = Path(__file__).resolve().parent.parent / "Service" / "package-lock.json"
    with tempfile.TemporaryDirectory() as work:
        subprocess.run(["docker", "image", "save", "-o", "image.tar", info["Id"]], cwd=work, check=True)
        subprocess.run([
            "trivy", "image", "--input", "image.tar", "--offline-scan", "--scanners", "vuln",
            "--list-all-pkgs", "--disable-telemetry", "--skip-version-check", "--no-progress",
            "--format", "json", "--output", "report.json",
        ], cwd=work, check=True)
        report = json.loads((Path(work) / "report.json").read_text())
        review(report, info["RootFS"]["Layers"], json.loads(lock.read_text()))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: python3 Deployment/scan_image.py LOCAL_IMAGE")
    try:
        scan(sys.argv[1])
    except (ValueError, KeyError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"Image review failed: {error}")
