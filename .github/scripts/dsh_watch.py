"""Monitor the main workflow and periodically publish a real, low-frequency activity report."""
import base64
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import subprocess
import sys
from urllib.parse import urlencode

REPO = "LiuWinson/dsh-offline"
WORKFLOW = "actions/workflows/dsh-linux.yml"
REPORT = ".github/dsh-status.md"
MARKER = "<!-- dsh-status-v1 -->"
CST = timezone(timedelta(hours=8))
MONTH = timedelta(days=30)


def api(path, method="GET", **payload):
    args = ["gh", "api", "--hostname", "github.com", "--method", method,
            f"repos/{REPO}/{path}"]
    raw = subprocess.check_output(args + (["--input", "-"] if payload else []),
                                  input=json.dumps(payload).encode() if payload else None, timeout=45)
    return json.loads(raw) if raw.strip() else None


def history(now):
    since = (now - MONTH).astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    runs = {}
    for page in range(1, 11):
        query = urlencode(dict(branch="main", created=">=" + since, per_page=100, page=page))
        rows = api(f"{WORKFLOW}/runs?{query}")["workflow_runs"]
        for row in rows:
            runs[row["id"]] = row
        if len(rows) < 100:
            break
    return sorted(runs.values(), key=lambda run: run["created_at"], reverse=True)


def decision(now, runs, manual=False):
    if any(r["status"] != "completed" for r in runs):
        return "busy"
    midnight = now.astimezone(CST).replace(hour=0, minute=0, second=0, microsecond=0)
    if manual:
        return "manual"
    if any(r["conclusion"] == "success" and datetime.fromisoformat(r["created_at"]) >= midnight
           for r in runs):
        return "healthy"
    return "missing"


def check(now):
    state = api(WORKFLOW)["state"]
    if state == "disabled_inactivity":
        api(WORKFLOW + "/enable", "PUT")
        if api(WORKFLOW)["state"] != "active":
            raise RuntimeError("The main schedule was not re-enabled")
        print("Re-enabled a schedule disabled for inactivity.")
    elif state != "active":
        print("Leaving the disabled workflow unchanged:", state)
        return "disabled"
    manual = (os.getenv("GITHUB_EVENT_NAME") == "workflow_dispatch"
              and os.getenv("CHECK_NOW") == "true")
    result = decision(now, history(now), manual)
    if result in {"manual", "missing"}:
        api(WORKFLOW + "/dispatches", "POST", ref="main")
        print("Requested a version check on main.")
    print("Daily check:", result)
    return result


def render(now, runs):
    successful = [r for r in runs if r["conclusion"] == "success"]
    failed = sum(r["conclusion"] in {"failure", "timed_out"} for r in runs)
    recent = "暂无成功记录"
    if successful:
        latest = successful[0]
        stamp = datetime.fromisoformat(latest["created_at"]).astimezone(CST)
        recent = f"[{stamp:%Y-%m-%d %H:%M}](https://github.com/{REPO}/actions/runs/{int(latest['id'])})"
    return f"""{MARKER}
# CentOS 7 便携包检查记录

统计截至北京时间 {now.astimezone(CST):%Y-%m-%d %H:%M}，约每 30 天更新一次。

| 最近 30 天 | 结果 |
| --- | --- |
| 主流程运行次数 | {len(runs)} |
| 运行成功 | {len(successful)} |
| 失败或超时 | {failed} |
| 最近一次成功的任务启动时间 | {recent} |

没有新版本时正常结束也计为成功。统计包含定时、手动和代码更新触发的任务。

[实时运行记录](https://github.com/{REPO}/actions/workflows/dsh-linux.yml) · [最新安装包](https://github.com/{REPO}/releases/latest)
"""


def report(now):
    endpoint = "contents/" + REPORT
    old = next((f for f in api("contents/.github?ref=main") if f["path"] == REPORT), None)
    args = {}
    if old:
        if old["type"] != "file":
            raise RuntimeError("Unexpected report path")
        previous = api("commits?" + urlencode(dict(sha="main", path=REPORT, per_page=1)))[0]
        last = datetime.fromisoformat(previous["commit"]["committer"]["date"])
        if now - last < MONTH:
            print("Report is current. No commit needed.")
            return
        entry = api(endpoint + "?ref=main")
        data = base64.b64decode(entry["content"])
        if entry["sha"] != old["sha"] or not data.startswith((MARKER + "\n").encode()):
            raise RuntimeError("Will not overwrite a foreign or changed file")
        args["sha"] = old["sha"]
    text = render(now, history(now))
    result = api(endpoint, "PUT", branch="main", message="Record the last 30 days of Linux release checks",
                 content=base64.b64encode(text.encode()).decode(), **args)
    print("Published report:", result["commit"]["html_url"])


if __name__ == "__main__":
    if os.environ["GITHUB_REPOSITORY"] != REPO or os.environ["GITHUB_REF"] != "refs/heads/main":
        raise SystemExit("Only the main branch of the release repository is supported.")
    now = datetime.now(timezone.utc)
    if sys.argv[1:] == ["check"]:
        result = check(now)
        with Path(os.environ["GITHUB_OUTPUT"]).open("a") as out:
            print("result=" + result, file=out)
    elif sys.argv[1:] == ["report"]:
        report(now)
    else:
        raise SystemExit("Expected check or report")
