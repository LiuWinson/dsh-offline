#!/usr/bin/env bash
# ============================================================
# 红区端：CentOS 7，普通用户（无需 root、无需 Docker、无需改系统库）
# 安装位置 = 本脚本所在目录（即解包出来的目录），不写 $HOME。
# 想换位置就设 BASE=/somewhere ./dsh-setup.sh init
#
# 用法：
#   ./dsh-setup.sh start   # 首次会自动 init；后台常驻，最后打印登录链接
#   ./dsh-setup.sh stop
#   ./dsh-setup.sh run     # 前台启动 Web（Ctrl-C 结束）
#   ./dsh-setup.sh init    # 只解包 rootfs + 自检（已解包则跳过）
#   ./dsh-setup.sh test    # 只跑 node / dsh --version 自检
#   ./dsh-setup.sh url     # 再打印一次本次启动的登录链接
# 需要同目录下：dsh-rootfs.tar.gz、proot
# ============================================================
set -euo pipefail

# CentOS 7 的 3.10 内核上，PRoot 5.5.0 的 seccomp 加速会在 execve 后 SIGSEGV；
# 官方逃生开关就是这个环境变量。实测 kernel 3.10.0-1160 必须设置（设为 1 即关闭加速）。
export PROOT_NO_SECCOMP=${PROOT_NO_SECCOMP:-1}

SELF=$(cd "$(dirname "$0")" && pwd)     # 脚本所在目录
BASE=${BASE:-$SELF}                     # 安装根目录，默认就是解包目录
R=$BASE/rootfs                          # rootfs 解包位置（AlmaLinux 8 用户态）
WORK=${WORK:-$BASE/work}                # 给 agent 的项目目录（对应 guest /work）
DSHHOME=${DSHHOME:-$BASE/home}          # 对应 guest /root/.dsh（会话、配置、密钥）
PORT=${PORT:-3080}
HOST_IP=${HOST_IP:-$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -E '^[0-9]+(\.[0-9]+){3}$' | head -1 || true)}
PROOT=$BASE/proot
PIDF=$BASE/.dsh.pid
LOGF=$BASE/logs/dsh.log

die() { echo "!! $*" >&2; exit 1; }

init_runtime() {
  [ -f "$SELF/dsh-rootfs.tar.gz" ] || die "$SELF 下没有 dsh-rootfs.tar.gz"
  [ -f "$SELF/proot" ] || die "$SELF 下没有 proot（必须是静态版）"
  mkdir -p "$BASE" "$WORK" "$DSHHOME" "$BASE/logs"
  # noexec 挂载是最常见的「proot: Permission denied」
  if command -v findmnt >/dev/null 2>&1 && findmnt -no OPTIONS -T "$BASE" 2>/dev/null | grep -q 'noexec'; then
    die "$BASE 所在分区是 noexec，proot 无法执行。换目录重来：BASE=/var/tmp/dsh $0 init"
  fi
  echo "== 安装目录: $BASE"
  if [ -x "$R/usr/local/bin/node" ] && [ -x "$PROOT" ]; then
    echo "== rootfs 已解包，跳过解包"
  else
    echo "== 解包 rootfs 到 $R （约 2GB，稍等 1-3 分钟）"
    mkdir -p "$R"
    tar xzf "$SELF/dsh-rootfs.tar.gz" -C "$R"
    # BASE 默认就是脚本目录，此时源和目标同一个文件，跳过拷贝只补执行位
    if [ "$(readlink -f "$SELF/proot")" != "$(readlink -f "$PROOT")" ]; then
      cp -f "$SELF/proot" "$PROOT"
    fi
    chmod +x "$PROOT" 2>/dev/null || die "chmod +x $PROOT 失败（分区只读？）"
  fi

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
  echo "== 初始化完成。下一步：./dsh-setup.sh start"
  echo "   项目目录 $WORK   ->  浏览器里选工作区时用 /work"
  echo "   模型 Key 可写进 $DSHHOME/.env ：DEEPSEEK_API_KEY=xxx"
}

ensure_runtime() {
  [ -x "$PROOT" ] && [ -x "$R/usr/local/bin/node" ] || init_runtime
}

latest_url() {
  [ -f "$LOGF" ] || return 0
  grep -E '^dsh web: https?://' "$LOGF" | tail -1 | sed 's/^dsh web: //' || true
}

case "${1:-}" in
init)
  init_runtime
  ;;

run)
  ensure_runtime
  [ -n "$HOST_IP" ] || die "取不到本机 IP，手动指定：HOST_IP=10.x.x.x ./dsh-setup.sh run"
  [ -d "$WORK" ] || mkdir -p "$WORK"
  [ -d "$DSHHOME" ] || mkdir -p "$DSHHOME"
  echo "== 启动 DeepSeek Harness Web（监听 http://$HOST_IP:$PORT，Ctrl-C 停止）"
  echo "   首次访问请用下面 dsh web: 那行打印的完整链接（带 ?token=）；只开 IP 会看到登录页"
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
  ensure_runtime
  mkdir -p "$BASE/logs"
  if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
    die "已经在跑（pid $(cat "$PIDF")）。打开链接可用：./dsh-setup.sh url"
  fi
  touch "$LOGF"
  before=$(wc -l < "$LOGF")
  nohup /bin/bash "$SELF/$(basename "$0")" run >>"$LOGF" 2>&1 &
  pid=$!
  echo $pid > "$PIDF"
  echo "== 后台启动 pid $pid，日志 $LOGF；等待它就绪…"
  url=""
  for i in $(seq 1 180); do
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "!! 启动失败，日志末尾：" >&2
      tail -n 30 "$LOGF" >&2 || true
      rm -f "$PIDF"
      exit 1
    fi
    url=$(tail -n +$((before+1)) "$LOGF" | grep -E '^dsh web: https?://' | tail -1 | sed 's/^dsh web: //' || true)
    [ -n "$url" ] && break
    sleep 1
  done
  if [ -n "$url" ]; then
    echo
    echo "== 启动成功。请用浏览器打开下面这个完整链接（含 ?token=，不要把链接发给别人）："
    echo
    echo "   $url"
    echo
    echo "   只开 http://$HOST_IP:$PORT/ 不带 token 会看到登录页。"
    echo "   以后要再拿链接：./dsh-setup.sh url       停止：./dsh-setup.sh stop"
  else
    echo "!! 180 秒内没等到登录链接，请查看日志：tail -f $LOGF（稍后再运行 ./dsh-setup.sh url）" >&2
  fi
  ;;

url)
  u=$(latest_url)
  if [ -n "$u" ]; then echo "$u"; else echo "还没有启动记录，先运行 ./dsh-setup.sh start" >&2; exit 1; fi
  ;;

stop)
  [ -f "$PIDF" ] || die "没有 pid 文件"
  pid=$(cat "$PIDF")
  # 先给 agent 子进程和 proot 发 TERM，等最多 10 秒；不走就强制结束。
  if command -v pkill >/dev/null 2>&1; then pkill -TERM -P "$pid" 2>/dev/null || true; fi
  for c in $(ps -eo pid=,ppid= 2>/dev/null | awk -v p="$pid" '$2==p {print $1}'); do kill "$c" 2>/dev/null || true; done
  kill "$pid" 2>/dev/null || true
  n=0
  while [ "$n" -lt 10 ] && kill -0 "$pid" 2>/dev/null; do sleep 1; n=$((n+1)); done
  if kill -0 "$pid" 2>/dev/null; then
    echo "== 10 秒内没有正常退出，强制结束"
    if command -v pkill >/dev/null 2>&1; then pkill -KILL -P "$pid" 2>/dev/null || true; fi
    for c in $(ps -eo pid=,ppid= 2>/dev/null | awk -v p="$pid" '$2==p {print $1}'); do kill -9 "$c" 2>/dev/null || true; done
    kill -9 "$pid" 2>/dev/null || true
  fi
  rm -f "$PIDF"
  echo "== 已停止（若仍有残留：pgrep -af proot 查看后 kill）"
  ;;

test)
  ensure_runtime
  exec "$PROOT" -R "$R" -0 --kill-on-exit -w /tmp \
    /usr/bin/env -i HOME=/root PATH=/usr/local/bin:/usr/bin:/bin \
    sh -c 'node -v; dsh --version'
  ;;

*)
  sed -n '2,16p' "$0"
  ;;
esac

# ------------------------------------------------------------
# 没有 root 时的注意点：
# 1) 端口 <1024 要 root，这里用 3080，没问题；但 3080 入站是否放行要问管理员。
#    不放行就本机 `HOST_IP=127.0.0.1 ./dsh-setup.sh run`，再从能到它的机器做隧道：
#    ssh -L 3080:127.0.0.1:3080 你@这台机
# 2) proot 是 ptrace 转发，系统调用密集的任务（编译、大文件扫描）会慢 1.5~3 倍，
#    日常对话/读写基本无感。
# 3) 不要试图给 CentOS 7 升级 glibc 或往 /usr 里塞新库 —— 那是破坏宿主。
# ------------------------------------------------------------
