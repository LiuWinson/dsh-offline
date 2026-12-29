"""Offline Linux smoke test. Usage: python3 portable/smoke.py installer.run 0.4.0-rc.1"""

import http.client
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
from contextlib import contextmanager


LOGIN = re.compile(rb"dsh web: http://127\.0\.0\.1:([1-9][0-9]{0,4})(/\?token=[\w-]{43})")


def require(ok):
    if not ok:
        raise RuntimeError


def timeout(*_):
    raise TimeoutError


@contextmanager
def launch(script, option, env):
    # Never inherit CI credentials. Neither the login URL nor child diagnostics
    # should enter the Actions log, even on a timeout or a failed install.
    proc = subprocess.Popen(
        ["/bin/bash", str(script), option], cwd=env["HOME"], env=env,
        stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    try:
        yield proc
    finally:
        if proc.poll() is None or proc.returncode != 0:
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        proc.stdout.close()
        proc.wait(timeout=5)


def run(script, option, env, limit=60):
    print("Checking", option, flush=True)
    with launch(script, option, env) as proc:
        output, _ = proc.communicate(timeout=limit)
        require(proc.returncode == 0)
        return output


def login(port, path):
    # Use only the newly created local app. Do not follow arbitrary redirects,
    # execute browser scripts, read saved cookies or submit any model requests.
    require(1024 <= port <= 65535)
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    try:
        conn.request("GET", path, headers={"Connection": "close"})
        with conn.getresponse() as response:
            require(response.status == 303 and response.getheader("Location") in ("/", "./"))
            cookie = response.headers.get("Set-Cookie", "").split(";", 1)[0]
            require("=" in cookie)
    finally:
        conn.close()
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    try:
        conn.request("GET", "/", headers={"Cookie": cookie, "Connection": "close"})
        with conn.getresponse() as response:
            require(response.status == 200 and response.headers.get_content_type() == "text/html")
            html = response.read(2 * 1024 * 1024).lower()
            require(b"<html" in html and b"<script" in html)
    finally:
        conn.close()


def smoke(installer, version, temp):
    home, dest = temp / "home", temp / "portable test"
    home.mkdir(mode=0o700)
    env = {
        "HOME": str(home), "PATH": "/usr/bin:/bin", "LANG": "C.UTF-8",
        "TMPDIR": str(temp), "DSH_LOCAL_ONLY": "1", "DSH_INSTALL_DIR": str(dest),
        "DSH_PORT": "0", "npm_config_offline": "true",
    }
    run(installer, "--verify", env)
    run(installer, "--install-only", env, 120)
    start = dest / "start.sh"
    check = run(start, "--check", env)
    require(b"DeepSeek Harness " + version.encode("ascii") in check.splitlines())

    print("Checking --no-open", flush=True)
    with launch(start, "--no-open", env) as service:
        # The global alarm also bounds a blocked pipe or an incomplete line.
        for line in service.stdout:
            match = LOGIN.fullmatch(line.strip())
            if match:
                break
        else:
            raise RuntimeError
        print("Checking local login and Web HTML", flush=True)
        login(int(match[1]), match[2].decode("ascii"))
        status = run(start, "--status", env, 15)
        require(b"running  http://127.0.0.1:" + match[1] in status.splitlines())
        run(start, "--stop", env, 15)
        service.communicate(timeout=30)
        require(service.returncode == 0)
    require(run(start, "--status", env, 15).startswith(b"stopped"))

    print("Checking repeat install with existing settings and files", flush=True)
    patch = dest / "data/profiles/web/cordis.patch.yml"
    modified = patch.read_bytes() + b"\n# smoke test setting\n"
    patch.write_bytes(modified)
    marker = dest / "workspace/smoke.txt"
    marker.write_bytes(b"keep")
    run(installer, "--install-only", env, 60)
    require(patch.read_bytes() == modified and marker.read_bytes() == b"keep")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("Usage: python3 portable/smoke.py installer.run upstream-version")
    os.umask(0o077)
    signal.signal(signal.SIGALRM, timeout)
    signal.signal(signal.SIGTERM, timeout)
    signal.alarm(360)
    try:
        with tempfile.TemporaryDirectory(prefix="dsh-smoke-") as directory:
            smoke(Path(sys.argv[1]).resolve(strict=True), sys.argv[2], Path(directory).resolve())
    except TimeoutError:
        raise SystemExit("Smoke test timed out at the last check.") from None
    except Exception:
        raise SystemExit("Smoke test failed at the last check. Child output suppressed.") from None
    finally:
        signal.alarm(0)
    print("PASS offline installer and Web service")
