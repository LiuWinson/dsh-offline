"""Follow the public npm latest channel. Only releases with complete Linux packages count."""
import json
import os
from pathlib import Path
import re
import subprocess
import time
import urllib.request

REPO = "LiuWinson/dsh-offline"
REGISTRY = "https://registry.npmjs.org/"
NAME = "@deepseek-ai/dsh"
VERSION = r"([0-9]+)\.([0-9]+)\.([0-9]+)(?:-rc\.([0-9]+))?"
PORTABLE = re.compile(r"v(?P<version>" + VERSION + r")-centos7-portable\.(?P<number>[1-9][0-9]*)")


def key(version):
    match = re.fullmatch(VERSION, version)
    if not match:
        raise ValueError("Expected a stable release or numbered RC")
    major, minor, patch, rc = match.groups()
    return int(major), int(minor), int(patch), rc is None, int(rc or 0)


def upstream():
    for attempt in range(3):
        try:
            request = urllib.request.Request(REGISTRY + NAME + "/latest",
                                             headers={"Cache-Control": "no-cache"})
            with urllib.request.urlopen(request, timeout=30) as response:
                data = json.load(response)
            break
        except OSError:
            if attempt == 2:
                raise
            time.sleep(3 * (attempt + 1))
    version = data["version"]
    key(version)
    integrity = data["dist"]["integrity"]
    if (data["name"] != NAME or data["dist"]["tarball"] != f"{REGISTRY}{NAME}/-/dsh-{version}.tgz"
            or not re.fullmatch(r"sha512-[A-Za-z0-9+/]{86}==", integrity)):
        raise ValueError("Unexpected upstream metadata")
    return {"version": version, "integrity": integrity}


def releases():
    raw = subprocess.check_output(["gh", "api", "--paginate", "--slurp",
                                   f"repos/{REPO}/releases?per_page=100"], timeout=90)
    return [r for page in json.loads(raw) for r in page]


def choose(source, history):
    shipped, numbers = [], []
    for release in history:
        if release["draft"]:
            continue
        match = PORTABLE.fullmatch(release["tag_name"])
        if match:
            numbers.append(int(match["number"]))
            if not release["prerelease"]:
                shipped.append(match["version"])
    if not shipped:
        raise ValueError("Cannot establish the installed release baseline")
    previous = max(shipped, key=key)
    print("npm latest", source["version"], "| last portable", previous)
    if key(source["version"]) <= key(previous):
        return None
    return dict(source, number=max(numbers) + 1)


def main():
    path = Path("build/plan.json")
    path.parent.mkdir(exist_ok=True)
    path.unlink(missing_ok=True)
    choice = choose(upstream(), releases())
    encoded = json.dumps(choice, separators=(",", ":")) if choice else ""
    if choice:
        path.write_text(encoded, encoding="utf-8")
        message = "Build V{number} from @deepseek-ai/dsh {version}".format(**choice)
    else:
        message = "Already up to date. No package or release created."
    print(message)
    if os.environ.get("GITHUB_OUTPUT"):
        with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as file:
            print("plan=" + encoded, file=file)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as file:
            print(message, file=file)


if __name__ == "__main__":
    main()
