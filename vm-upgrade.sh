#!/bin/bash
# 将旧的 AlmaLinux 8 rootfs 更新为 Node v24.22.3 + @deepseek-ai/dsh 0.3.0-rc.4
set -euo pipefail

DSH_VER=${DSH_VER:-0.3.0-rc.4}
NODE_VER=${NODE_VER:-v24.22.3}
BUILD=/home/dsh-build
ROOT=$BUILD/rootfs
T() { echo "[$(date +%H:%M:%S)] $*"; }

T "== 0 准备目录 / 解包旧 rootfs"
mkdir -p "$BUILD"
if [ ! -x "$ROOT/usr/local/bin/node" ]; then
  rm -rf "$ROOT"; mkdir -p "$ROOT"
  tar xzf /opt/dsh-rootfs.tar.gz -C "$ROOT"
fi
du -sh "$ROOT"

T "== 1 旧版本快照"
chroot "$ROOT" /usr/bin/env -i HOME=/root PATH=/usr/local/bin:/usr/bin:/bin \
  sh -c 'node -v; dsh --version' || true

T "== 2 下载 Node $NODE_VER（nodejs.org）"
cd "$BUILD"
NODE_TGZ=node-$NODE_VER-linux-x64.tar.xz
if [ ! -f "$NODE_TGZ" ]; then
  curl -fL --retry 3 --connect-timeout 20 -o "$NODE_TGZ.part" \
    "https://nodejs.org/dist/$NODE_VER/$NODE_TGZ"
  mv "$NODE_TGZ.part" "$NODE_TGZ"
fi
curl -fsSL --retry 3 -o SHASUMS256-node.txt "https://nodejs.org/dist/$NODE_VER/SHASUMS256.txt"
expected=$(awk -v f="$NODE_TGZ" '$2==f {print $1}' SHASUMS256-node.txt)
actual=$(sha256sum "$NODE_TGZ" | awk '{print $1}')
T "   expected=$expected"
T "   actual  =$actual"
[ -n "$expected" ] && [ "$expected" = "$actual" ] || { echo "!! Node tarball checksum mismatch"; exit 1; }
ls -lh "$NODE_TGZ"

T "== 3 替换 rootfs/usr/local 为 Node $NODE_VER"
rm -rf "$ROOT/usr/local"
mkdir -p "$ROOT/usr/local"
tar -xJf "$BUILD/$NODE_TGZ" -C "$ROOT/usr/local" --strip-components=1 \
  --exclude=CHANGELOG.md --exclude=README.md --exclude=LICENSE
ls "$ROOT/usr/local/bin"

T "== 4 chroot 内安装 @deepseek-ai/dsh@$DSH_VER"
mkdir -p "$ROOT"/{proc,dev,tmp,work,root/.dsh}
chmod 1777 "$ROOT/tmp"
cp -f /etc/resolv.conf "$ROOT/etc/resolv.conf"
mountpoint -q "$ROOT/proc" || mount -t proc proc "$ROOT/proc"
mountpoint -q "$ROOT/dev"  || mount --bind /dev "$ROOT/dev"
chroot "$ROOT" /usr/bin/env -i HOME=/root PATH=/usr/local/bin:/usr/bin:/bin \
  sh -c "node -v && npm -v && npm config set registry https://registry.npmmirror.com --global && \
         npm i -g @deepseek-ai/dsh@$DSH_VER --no-fund --no-audit && \
         echo '--- after install ---' && node -v && which node && which dsh && dsh --version"

T "== 5 清理 / 状态"
umount "$ROOT/dev"  2>/dev/null || true
umount "$ROOT/proc" 2>/dev/null || true
rm -rf "$ROOT/tmp/"* "$ROOT/root/.npm" "$ROOT/root/.cache" 2>/dev/null || true
du -sh "$ROOT"
T "== DONE"
