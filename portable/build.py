"""Assemble an offline installer from the verified V7 runtime and fresh Linux npm tarballs."""
import argparse
import base64
import gzip
import hashlib
import io
import json
import math
from pathlib import Path
import re
import shutil
import subprocess
import tarfile
import urllib.request

import track

HERE = Path(__file__).resolve().parent
BUILD = Path("build")
APP = BUILD / "app"
OUT = Path("out")
BASE_URL = (f"https://github.com/{track.REPO}/releases/download/"
            "v0.3.0-rc.4-centos7-portable.7/dsh-centos7-x86_64-v7.run")
BASE_HASH = "29143e88dcc3b8a1617dbf63eda7ccbdec9a3d4522d90bf89935464e9b6c6b49"
NPM_DSH = "node_modules/" + track.NAME
OFFICE = "node_modules/@deepseek-ai/libreoffice-kit-linux-x64-glibc"


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def safe(name):
    if (any(s in ("", ".", "..") for s in name.split("/"))
            or any(ch in name for ch in "\\:\r\n\t\0")):
        raise ValueError("Unexpected archive path")
    return name


class Archive:
    def __init__(self, tar, number):
        self.tar = tar
        self.root = f"dsh-centos7-v{number}"
        self.seen = set()
        self.size = 0
        self.kib = 0

    def add(self, relative, data, mode=0o600):
        self._add(self.root + "/" + safe(relative), data, mode)

    def _add(self, name, data, mode):
        if name in self.seen:
            raise ValueError("Duplicate archive path: " + name)
        parent = name.rpartition("/")[0]
        if parent and parent not in self.seen:
            self._add(parent, None, 0o700)
        self.seen.add(name)
        info = tarfile.TarInfo(name)
        info.mtime = 1704067200
        info.mode = mode
        if data is None:
            info.type = tarfile.DIRTYPE
        else:
            info.size = len(data)
        self.size += info.size
        self.kib += 4 * max(1, math.ceil(info.size / 4096))
        self.tar.addfile(info, io.BytesIO(data) if data is not None else None)


def runtime(dest, base, version):
    if not base.exists():
        subprocess.run(["curl", "-fsSL", "--retry", "4", "--max-time", "600",
                        "--proto", "=https", "-o", str(base), BASE_URL], check=True)
    if sha(base) != BASE_HASH:
        raise ValueError("V7 reference installer checksum mismatch")
    with base.open("rb") as stream:
        offset = int(re.search(rb"\noffset=(\d+)\n", stream.read(16384))[1])
        stream.seek(offset - 1)
        with tarfile.open(fileobj=stream, mode="r|gz") as seed:
            for item in seed:
                if not item.isfile():
                    continue
                path = item.name.removeprefix("dsh-centos7-v7/")
                if path in {"licenses/DSH-LICENSE.txt", "licenses/npm-components.tsv"}:
                    continue
                if path.startswith(("runtime/lib/", "licenses/")) or path == "runtime/node":
                    data = seed.extractfile(item).read()
                    if path == "licenses/SOURCES.txt":
                        data = data.replace(b"0.3.0-rc.4", version.encode())
                    dest.add(path, data, item.mode)


def prepare(version, cache):
    APP.mkdir(exist_ok=False)
    manifest = {"private": True, "name": "dsh-offline", "version": "1.0.0",
                "dependencies": {track.NAME: version}}
    (APP / "package.json").write_text(json.dumps(manifest) + "\n", encoding="utf-8")
    subprocess.run(["npm", "install", "--ignore-scripts", "--no-audit", "--no-fund",
                    "--os=linux", "--cpu=x64", "--libc=glibc", "--omit=dev", "--engine-strict",
                    "--registry=" + track.REGISTRY, "--cache=" + str(cache.resolve())],
                   check=True, cwd=APP, timeout=1200)


def tarball(pkg, cache):
    source = pkg["resolved"]
    algorithm, digest = pkg["integrity"].split("-", 1)
    if not source.startswith(track.REGISTRY) or algorithm not in ("sha512", "sha256"):
        raise ValueError("Unsupported registry or integrity")
    expected = base64.b64decode(digest, validate=True).hex()
    file = cache / "_cacache/content-v2" / algorithm / expected[:2] / expected[2:4] / expected[4:]
    if file.exists():
        data = file.read_bytes()
    else:
        with urllib.request.urlopen(source, timeout=90) as resp:
            data = resp.read()
    if hashlib.new(algorithm, data).hexdigest() != expected:
        raise ValueError("npm integrity mismatch")
    return data


def skip(path):
    return (re.search(r"prebuilds/(win32-|darwin-|linux-arm64)", path)
            or "/musl/" in path or path.startswith("musl_x64/")
            or path.endswith((".map", ".d.ts", ".d.mts", ".d.cts", ".exe", ".pdb", ".dll", ".dylib")))


def application(dest, cache, plan):
    index = json.loads((APP / "node_modules/.package-lock.json").read_bytes())["packages"]
    lock = json.loads((APP / "package-lock.json").read_bytes())["packages"]
    root = index[NPM_DSH]
    if (root["version"] != plan["version"] or root["integrity"] != plan["integrity"]
            or root["resolved"] != track.REGISTRY + track.NAME + "/-/dsh-" + plan["version"] + ".tgz"):
        raise ValueError("Resolved dsh does not match npm latest metadata")
    for name in ["package.json", "package-lock.json"]:
        dest.add("app/" + name, (APP / name).read_bytes())
    rows = ["path\tversion\tlicense\tsource\tintegrity\n"]
    for directory, pkg in sorted(index.items()):
        if directory == OFFICE:
            continue
        if (not safe(directory).startswith("node_modules/")
                or any(pkg[k] != lock[directory][k] for k in ["integrity", "resolved", "version"])):
            raise ValueError("Installed npm record does not match lock")
        rows.append("\t".join([directory, pkg["version"], str(pkg.get("license", "")),
                               pkg["resolved"], pkg["integrity"]]) + "\n")
        data = tarball(pkg, cache)
        members = {}
        with tarfile.open(fileobj=io.BytesIO(data), mode="r|gz") as archive:
            for item in archive:
                if item.isdir():
                    continue
                if not item.isfile():
                    raise ValueError("Unsupported npm archive member in " + directory)
                # Some npm archives spell a package-relative file as package/./dist/...
                path = safe(item.name.replace("/./", "/")).partition("/")[2]
                if not path or skip(path):
                    continue
                content = archive.extractfile(item).read()
                identity = (item.mode & 0o111, hashlib.sha256(content).digest())
                if path in members:
                    if members[path] != identity:
                        raise ValueError("Conflicting npm archive entries in " + directory)
                    continue
                members[path] = identity
                if directory == NPM_DSH and path == "LICENSE":
                    dest.add("licenses/DSH-LICENSE.txt", content)
                if content.startswith(b"\x7fELF") and content[18:20] != b"\x3e\x00":
                    raise ValueError("Unexpected ELF architecture in " + directory + "/" + path)
                executable = (path.split("/")[-1] in ("rg", "spawn-helper", "landlock-run")
                              or (item.mode & 0o111 and content.startswith((b"#!", b"\x7fELF"))))
                dest.add("app/" + directory + "/" + path, content, 0o700 if executable else 0o600)
    print("Verified npm components:", len(rows) - 1, flush=True)
    dest.add("licenses/npm-components.tsv", "".join(rows).encode())


def render(path, plan):
    text = path.read_text(encoding="utf-8")
    return text.replace("@VERSION@", plan["version"]).replace("@N@", str(plan["number"]))


def launcher(dest, plan):
    folder = HERE / "template"
    for file in sorted(folder.rglob("*")):
        if not file.is_file() or file.name == "README-zh.txt":
            continue
        name = file.relative_to(folder).as_posix()
        mode = 0o700 if name.endswith(".sh") or name == "bin/node" else 0o600
        dest.add(name, render(file, plan).encode(), mode)
    doc = render(folder / "README-zh.txt", plan)
    doc = doc.replace("@INODES@", str(math.ceil((len(dest.seen)+1000)/5000)*5000))
    doc = doc.replace("@SPACE@", str(math.ceil(dest.kib * 1.5 / 1024**2)))
    dest.add("README-zh.txt", doc.encode())
    for name in ["app/" + NPM_DSH + "/lib/bin.js", "app/node_modules/node-pty/prebuilds/linux-x64/pty.node",
                 "bin/node", "runtime/node", "runtime/lib/ld-linux-x86-64.so.2",
                 "runtime/offline.yml", "licenses/DSH-LICENSE.txt", "start.csh", "start.sh"]:
        if dest.root + "/" + name not in dest.seen:
            raise ValueError("Missing expected component " + name)
    return doc


def header(dest, plan, payload):
    text = render(HERE / "install.sh.in", plan) + "\n# --- embedded gzip archive ---\n"
    text = text.replace("@DIGEST@", sha(payload)).replace("@MIN_KIB@", str(dest.kib))
    text = text.replace("@MIN_INODES@", str(len(dest.seen) + 10))
    offset = 0
    while True:
        data = text.replace("@OFFSET@", str(offset)).encode()
        if offset == len(data) + 1:
            return data
        offset = len(data) + 1


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--base", type=Path, default=BUILD / "v7.run")
    parser.add_argument("--cache", type=Path, default=BUILD / "cache")
    parser.add_argument("--prepared", action="store_true", help="reuse a previously resolved build/app")
    args = parser.parse_args()
    plan = json.loads((BUILD / "plan.json").read_bytes())
    track.key(plan["version"])
    number = plan["number"]
    if not isinstance(number, int) or number < 8:
        raise ValueError("Invalid portable revision")
    if not args.prepared:
        prepare(plan["version"], args.cache)
    payload = BUILD / "payload.tar.gz"
    with payload.open("wb") as stream, gzip.GzipFile(filename="", mode="wb", fileobj=stream,
                                                     compresslevel=6, mtime=0) as gz:
        with tarfile.open(fileobj=gz, mode="w|", format=tarfile.GNU_FORMAT, bufsize=262144) as tar:
            dest = Archive(tar, number)
            runtime(dest, args.base, plan["version"])
            application(dest, args.cache, plan)
            doc = launcher(dest, plan)
    head = header(dest, plan, payload)
    OUT.mkdir(exist_ok=True)
    name = f"dsh-centos7-x86_64-v{number}.run"
    path = OUT / name
    with path.open("wb") as stream, payload.open("rb") as body:
        stream.write(head)
        shutil.copyfileobj(body, stream)
    check = sha(path) + "  " + name + "\n"
    (OUT / (name + ".sha256")).write_bytes(check.encode())
    (OUT / f"DeepSeek-Harness-V{number}-使用说明.txt").write_bytes(doc.encode())
    print(len(dest.seen), "entries;", path.stat().st_size, "bytes")
    print(check, end="")


if __name__ == "__main__":
    main()
