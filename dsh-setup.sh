#!/usr/bin/env bash
# ============================================================
# 红区端：CentOS 7，普通用户（无需 root、无需 Docker、无需改系统库）
# 安装位置 = 本脚本所在目录（即解包出来的目录），不再写 $HOME。
# 想换位置就设 BASE=/somewhere ./dsh-setup.sh init
# 用法：
#   ./dsh-setup.sh init     # 解包、补 passwd 条目、自检
#   ./dsh-setup.sh run      # 前台启动 Web（Ctrl-C 结束）
#   ./dsh-setup.sh start    # 后台常驻（nohup，日志 logs/dsh.log）
#   ./dsh-setup.sh stop
#   ./dsh-setup.sh test     # 只跑 dsh --version，验证运行时能起来
# 需要同目录下：dsh-rootfs.tar.gz、proot
# ============================================================
set -euo pipefail

SELF=$(cd "$(dirname "$0")" && pwd)     # 脚本所在目录
BASE=${BASE:-$SELF}                     # 安装根目录，默认就是解包目录
R=$BASE/rootfs                          # rootfs 解包位置（AlmaLinux 8 用户态）
WORK=${WORK:-$BASE/work}                # 给 agent 的项目目录（对应 guest /work）
DSHHOME=${DSHHOME:-$BASE/home}          # 对应 guest /root/.dsh（会话、配置、密钥）
PORT=${PORT:-3080}
HOST_IP=${HOST_IP:-$(hostname -I 2>/dev/null | awk '{print $1}')}
PROOT=$BASE/proot
PIDF=$BASE/.dsh.pid

die() { echo "!! $*" >&2; exit 1; }

case "${1:-}" in
init)
  [ -f "$SELF/dsh-rootfs.tar.gz" ] || die "$SELF 下没有 dsh-rootfs.tar.gz"
  [ -f "$SELF/proot" ] || die "$SELF 下没有 proot（必须是静态版）"
  mkdir -p "$BASE" "$WORK" "$DSHHOME" "$BASE/logs"
  # noexec 挂载是最常见的「proot: Permission denied」
  if command -v findmnt >/dev/null 2>&1 && findmnt -no OPTIONS -T "$BASE" 2>/dev/null | grep -q 'noexec'; then
    die "$BASE 所在分区是 noexec，proot 无法执行。换目录重来：BASE=/var/tmp/dsh $0 init"
  fi
  echo "== 安装目录: $BASE"
  echo "== 解包 rootfs 到 $R （约 2GB，稍等 1-3 分钟）"
  mkdir -p "$R"
  tar xzf "$SELF/dsh-rootfs.tar.gz" -C "$R"
  # BASE 默认就是脚本目录，此时源和目标同一个文件，跳过拷贝只补执行位
  if [ "$(readlink -f "$SELF/proot")" != "$(readlink -f "$PROOT")" ]; then
    cp -f "$SELF/proot" "$PROOT"
  fi
  chmod +x "$PROOT" 2>/dev/null || die "chmod +x $PROOT 失败（分区只读？）"

  # 当前用户在 guest 的 /etc/passwd 里没有条目时，node 的 os.userInfo() 可能抛错
  uid=$(id -u); gid=$(id -g)
  grep -q "^[^:]*:[^:]*:$uid:" "$R/etc/passwd" || \
    echo "dshuser:x:$uid:$gid::/root:/bin/bash" >> "$R/etc/passwd"
  grep -q "^[^:]*:[^:]*:$gid:" "$R/etc/group" || \
    echo "dshuser:x:$gid:" >> "$R/etc/group"

  echo "== 自检：guest 里的 node / dsh"
  if ! _out=$("$PROOT" -R "$R" -0 --kill-on-exit -w /tmp \
      /usr/bin/env -i HOME=/root PATH=/usr/local/bin:/usr/bin:/bin \
      sh -c 'node -v; dsh --version' 2>&1); then
    echo "$_out" >&2
    die "proot 自检失败。排查顺序：
   1) 分区 noexec：findmnt -no OPTIONS -T \"$BASE\"    ← 有 noexec 就换 BASE=/var/tmp/dsh
   2) SELinux：ls -Z \"$PROOT\"；必要时 chcon -t bin_t \"$PROOT\"
   3) proot 不完整：ls -l \"$PROOT\"，正常是 1841504 字节"
  fi
  echo "$_out"
  echo
  echo "== 初始化完成。下一步：./dsh-setup.sh run"
  echo "   项目目录 $WORK   ->  浏览器里选工作区时用 /work"
  echo "   模型 Key 可写进 $DSHHOME/.env ：DEEPSEEK_API_KEY=xxx"
  ;;

run)
  [ -x "$PROOT" ] || die "先跑 ./dsh-setup.sh init"
  [ -d "$R" ] || die "rootfs 没解包，先 init"
  [ -n "$HOST_IP" ] || die "取不到本机 IP，手动指定：HOST_IP=10.x.x.x ./dsh-setup.sh run"
  [ -d "$WORK" ] || mkdir -p "$WORK"
  [ -d "$DSHHOME" ] || mkdir -p "$DSHHOME"
  echo "== 启动 dsh web: http://$HOST_IP:$PORT  (Ctrl-C 停止)"
  exec "$PROOT" -R "$R" -0 --kill-on-exit \
    -b "$WORK:/work" \
    -b "$DSHHOME:/root/.dsh" \
    -b /etc/resolv.conf -b /etc/hosts \
    -w /work \
    /usr/bin/env -i HOME=/root TERM=xterm-256color LANG=C.UTF-8 \
      PATH=/usr/local/bin:/usr/bin:/bin \
    dsh web --no-open --port "$PORT" --host "$HOST_IP"
  ;;

start)
  mkdir -p "$BASE/logs"
  if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
    die "已经在跑（pid $(cat "$PIDF")）"
  fi
  nohup "$SELF/$(basename "$0")" run >>"$BASE/logs/dsh.log" 2>&1 &
  echo $! > "$PIDF"
  echo "== 后台启动 pid $(cat "$PIDF")，日志 $BASE/logs/dsh.log"
  echo "   等 10 秒后 tail -f 看 'dsh web:' 那行 URL"
  ;;

stop)
  [ -f "$PIDF" ] || die "没有 pid 文件"
  pkill -P "$(cat "$PIDF")" 2>/dev/null || true
  kill "$(cat "$PIDF")" 2>/dev/null || true
  rm -f "$PIDF"
  echo "== 已停止（proot 残留进程可用 pgrep -af proot 检查后 kill）"
  ;;

test)
  exec "$PROOT" -R "$R" -0 --kill-on-exit -w /tmp \
    /usr/bin/env -i HOME=/root PATH=/usr/local/bin:/usr/bin:/bin \
    sh -c 'node -v; dsh --version'
  ;;

*)
  sed -n '2,14p' "$0"
  ;;
esac

# ------------------------------------------------------------
# 没有 root 时的注意点：
# 1) 端口 <1024 要 root，这里用 3080，没问题；但 3080 入站是否放行要问管理员。
#    不放行就本机 `HOST_IP=127.0.0.1 ./dsh-setup.sh run`，再从能到它的机器做隧道：
#    ssh -L 3080:127.0.0.1:3080 你@这台机
# 2) proot 是 ptrace 转发，系统调用密集的任务（编译、大文件扫描）会慢 1.5~3 倍，
#    日常对话/读写基本无感。真嫌慢，见 README 的「loader 直跑」备选方案。
# 3) 不要试图给 CentOS 7 升级 glibc 或往 /usr 里塞新库 —— 那是破坏宿主。
# ------------------------------------------------------------
