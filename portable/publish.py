"""Publish only verified artifacts from a fresh build plan. Run from the repository root."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import time
from urllib.parse import urlencode

import track

REPO = "LiuWinson/dsh-offline"
OWNERS = {"github-actions[bot]", "LiuWinson"}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def api(path, method="GET", *, upload=None, **fields):
    endpoint = f"repos/{REPO}/{path}"
    args = ["gh", "api", "--hostname", "github.com", "--method", method]
    data = None
    if upload:
        endpoint = "https://uploads.github.com/" + endpoint
        args += ["--input", str(upload), "-H", "Content-Type: application/octet-stream"]
    elif fields:
        args += ["--input", "-", "-H", "Content-Type: application/json"]
        data = json.dumps(fields).encode()
    raw = subprocess.check_output([*args, endpoint], input=data, timeout=900 if upload else 90)
    return json.loads(raw) if raw.strip() else None


def artifacts(number):
    out = Path("out")
    run = out / f"dsh-centos7-x86_64-v{number}.run"
    checksum = run.with_suffix(".run.sha256")
    manual = out / f"DeepSeek-Harness-V{number}-使用说明.txt"
    paths = (run, checksum, manual)
    require(not out.is_symlink() and set(out.iterdir()) == set(paths), "Unexpected output files")
    result = {}
    for path in paths:
        require(path.is_file() and not path.is_symlink() and path.stat().st_size, "Invalid output file")
        with path.open("rb") as f:
            digest = hashlib.file_digest(f, "sha256").hexdigest()
        # GitHub normalizes non-ASCII asset names. Keep Chinese in the display label.
        result[path.name.replace("使用说明", "README")] = (path, path.stat().st_size, "sha256:" + digest)
    expected = result[run.name][2][7:] + "  " + run.name
    require(checksum.read_text(encoding="ascii").rstrip("\n") == expected, "Invalid SHA-256 sidecar")
    return run.name, result


def notes(tag, run, version, number):
    return f"""<!-- dsh-offline:portable-auto-v1 {tag} -->
### [下载完整离线安装包 V{number}](https://github.com/{REPO}/releases/download/{tag}/{run})

基于 [DeepSeek Harness {version}](https://www.npmjs.com/package/@deepseek-ai/dsh/v/{version}) 的非官方 CentOS 7 x86_64 便携包。仅需下载 `{run}`。可另下载同名 `.sha256` 文件核对完整性。

在图形桌面打开终端，进入允许写入和执行的个人目录，首次安装并启动请执行

```bash
bash {run}
```

下次从同一目录启动请执行

```bash
bash dsh-centos7-v{number}/start.sh
```

旧版本目录保留。浏览器由本机提供，启动器检查 Firefox 128.0，必要时尝试 `ma firefox/128.0`。
请在设置中配置获准的内网 OpenAI 兼容接口，选择标准模式，使用 DeepSeek V4.1-Flash。请勿分享登录链接或密钥。"""


def main():
    os.environ["GH_HOST"] = "github.com"
    sha = os.environ["GITHUB_SHA"]
    require(re.fullmatch("[0-9a-f]{40}", sha) and track.REPO == REPO, "Invalid release target")
    plan = json.loads(Path("build/plan.json").read_text(encoding="utf-8"))
    version, number = plan["version"], plan["number"]
    tag = f"v{version}-centos7-portable.{number}"
    require(type(number) is int and track.PORTABLE.fullmatch(tag), "Invalid plan")
    run, assets = artifacts(number)
    title = f"DeepSeek Harness {version} · CentOS 7 x86_64 便携版 V{number}"
    body = notes(tag, run, version, number)

    def refresh():
        upstream, history = track.upstream(), track.releases()
        chosen = track.choose(upstream, history)
        matches = [r for r in history if r["tag_name"] == tag]
        require(len(matches) <= 1, "Ambiguous release tag")
        if chosen is None and matches and not matches[0]["draft"] and not matches[0]["prerelease"]:
            print("Already published, leaving existing release unchanged:", tag)
            return False
        require(chosen == plan, "Upstream or release history changed. Rebuild first.")
        refs = api("git/matching-refs/tags/" + tag)
        require(not any(r["ref"] == "refs/tags/" + tag for r in refs), "Existing tag, refusing to reuse")
        return matches[0] if matches else None

    def check_draft(release):
        require(release["draft"] and not release["prerelease"] and release["tag_name"] == tag
                and release["author"]["login"] in OWNERS and release["name"] == title
                and release["body"].replace("\r\n", "\n") == body, "Not an automation draft")
        existing = {a["name"]: a for a in release["assets"]}
        require(len(existing) == len(release["assets"]) and existing.keys() <= assets.keys()
                and all(a["uploader"]["login"] in OWNERS for a in existing.values()), "Foreign asset")
        return existing

    def verified(a, name):
        _, size, digest = assets[name]
        return (a["name"] == name and a["state"] == "uploaded" and a["size"] == size
                and a.get("digest") == digest)

    draft = refresh()
    if draft is False:
        return
    if draft is None:
        draft = api("releases", "POST", tag_name=tag, target_commitish=sha,
                    name=title, body=body, draft=True, prerelease=False)
    check_draft(draft)
    endpoint = f"releases/{draft['id']}"
    for name, (path, _, _) in assets.items():
        previous = check_draft(api(endpoint)).get(name)
        if previous:
            if verified(previous, name):
                continue
            # Only replace our own stale/partial upload on a still-private matching draft.
            api(f"releases/assets/{previous['id']}", "DELETE")
        query = urlencode({"name": name, "label": path.name})
        result = api(endpoint + "/assets?" + query, "POST", upload=path)
        require(verified(result, name), "GitHub upload digest/size mismatch: " + name)

    latest = refresh()
    if latest is False:
        return
    require(latest and latest["id"] == draft["id"], "Draft changed during upload")
    uploaded = check_draft(api(endpoint))
    require(uploaded.keys() == assets.keys() and all(verified(a, n) for n, a in uploaded.items()),
            "Incomplete or inconsistent draft")
    release = api(endpoint, "PATCH", target_commitish=sha, draft=False, prerelease=False, make_latest="true")
    require(not release["draft"] and not release["prerelease"] and release["tag_name"] == tag
            and release["target_commitish"] == sha, "Unexpected published release")
    for delay in (0, 2, 5, 10):
        time.sleep(delay)
        if api("releases/latest")["id"] == draft["id"]:
            print("Published:", release["html_url"])
            return
    raise RuntimeError("Published, but GitHub has not confirmed Latest")


if __name__ == "__main__":
    main()
