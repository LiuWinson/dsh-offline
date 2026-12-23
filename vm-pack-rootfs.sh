#!/bin/bash
set -euo pipefail
ROOT=/home/dsh-build/rootfs
PKG=/usr/local/lib/node_modules/@deepseek-ai/dsh/node_modules/node-pty
T() { echo "[$(date +%H:%M:%S)] $*"; }

T "== compile node-pty Linux spawn-helper (missing from upstream tarball) =="
gcc -O2 -Wall -o "$ROOT$PKG/prebuilds/linux-x64/spawn-helper" "$ROOT$PKG/src/unix/spawn-helper.cc"
chmod 755 "$ROOT$PKG/prebuilds/linux-x64/spawn-helper"
ls -la "$ROOT$PKG/prebuilds/linux-x64/"

T "== re-test node-pty inside chroot with helper =="
chroot "$ROOT" /usr/bin/env -i HOME=/root PATH=/usr/local/bin:/usr/bin:/bin timeout 10 node -e '
const p=require("/usr/local/lib/node_modules/@deepseek-ai/dsh/node_modules/node-pty");
const t=p.spawn("/bin/sh",["-c","echo PTY_OK_AFTER_REINSTALL"],{cols:80,rows:24});
let o=""; t.onData(d=>o+=d); t.onExit(e=>{console.log("exit",JSON.stringify(e),JSON.stringify(o)); process.exit(e.exitCode||0)});
' 2>&1 | head -10

T "== cleanup test state =="
rm -rf "$ROOT/root/.dsh-test" "$ROOT/root/.dsh-test2" "$ROOT/root/.npm" "$ROOT/root/.cache" 2>/dev/null || true
find "$ROOT/tmp" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true
ls -la "$ROOT/root" | grep -Ei 'dsh|npm|cache' || true
umount "$ROOT/dev" 2>/dev/null || umount -l "$ROOT/dev" 2>/dev/null || true
umount "$ROOT/proc" 2>/dev/null || umount -l "$ROOT/proc" 2>/dev/null || true
T "== mount check after umount =="
mount | grep "$ROOT" || true

T "== tar =="
OUT=/home/dsh-build/dsh-rootfs.tar.gz
rm -f "$OUT"
tar czf "$OUT" -C "$ROOT" .
ls -lh "$OUT"
sha256sum "$OUT" | tee /home/dsh-build/dsh-rootfs.tar.gz.sha256
du -sh "$ROOT"
T "== DONE =="
