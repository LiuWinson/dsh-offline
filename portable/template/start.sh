#!/bin/bash
set -eu
umask 077
fail() { printf '%s\n' "$*" >&2; exit 1; }
ROOT=$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
case "$ROOT" in *:*|*$'\n'*) fail "请将目录移动到路径中不含冒号和换行符的位置。" ;; esac
case "${1:-}" in
  -h|--help) printf '%s\n' 'bash start.sh              检查 Firefox 128.0 并打开本机网页' 'source start.csh           当前 tcsh/csh 终端的备用入口' 'bash start.sh --no-open    只启动本机服务' 'bash start.sh --status     查看服务' 'bash start.sh --stop       停止服务' 'bash start.sh --check-firefox  检测 Firefox，必要时加载 128.0 模块并复查' 'bash start.sh --check      运行时及本机 HTTP 自检' 'env DSH_PORT=13080 bash start.sh   使用固定端口'; exit 0 ;;
  ''|--via-tcsh|--no-open|--check-firefox|--check|--status|--stop) ;;
  *) fail '不支持这个选项，请运行 bash start.sh --help' ;;
esac
[[ $# -le 1 ]] || fail '请运行 bash start.sh --help 查看参数。'
[[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] || fail '本包只适用于 Linux x86_64。'
if [[ $# -eq 0 && -n ${DISPLAY:-} && ! -t 1 && ${DSH_IN_TERMINAL:-0} != 1 ]]; then
  if command -v gnome-terminal >/dev/null 2>&1; then
    exec gnome-terminal -x env DSH_IN_TERMINAL=1 /bin/bash "$ROOT/start.sh"
  elif command -v xterm >/dev/null 2>&1; then
    exec xterm -e env DSH_IN_TERMINAL=1 /bin/bash "$ROOT/start.sh"
  fi
fi
[[ -d /proc/self ]] || fail '缺少 /proc，请联系本机管理员。'
node="$ROOT/bin/node"
cli="$ROOT/app/node_modules/@deepseek-ai/dsh/lib/bin.js"
for file in "$node" "$ROOT/runtime/node" "$ROOT/runtime/lib/ld-linux-x86-64.so.2"; do
  [[ -x "$file" ]] || fail "无法执行 $file 。请在 Linux 可执行的个人目录内直接用 tar -xzf 解压原包；若目录禁止执行，请联系管理员。"
done
[[ -r "$cli" && -r "$ROOT/runtime/offline.yml" ]] || fail '文件不全，请校验并重新解压。'
port=${DSH_PORT:-0}
if [[ "$port" != 0 ]]; then
  [[ "$port" =~ ^[1-9][0-9]{3,4}$ ]] && (( port >= 1024 && port <= 65535 )) || fail 'DSH_PORT 须为 0（自动）或 1024 至 65535 之间的端口号。'
fi
unset NODE_OPTIONS NODE_PATH NODE_TLS_REJECT_UNAUTHORIZED
unset DEEPSEEK_API_KEY DEEPSEEK_BASE_URL OPENAI_API_KEY OPENAI_BASE_URL DSH_SESSION_LOG_ALLOW_CUSTOM_ENDPOINTS
unset HTTP_PROXY HTTPS_PROXY ALL_PROXY http_proxy https_proxy all_proxy NODE_USE_ENV_PROXY
export DSH_HOME="$ROOT/data"
export DSH_AGENTS_HOME="$DSH_HOME/agents"
export DSH_TELEMETRY_DISABLED=1 DSH_TELEMETRY_MODE=DISABLED
export DSH_PERMISSION_MODE=workspace-write
export DSH_ORIG_PATH="$PATH" DSH_ORIG_TMPDIR="${TMPDIR:-}"
export PATH="$ROOT/bin:$PATH"
export TMPDIR="$DSH_HOME/tmp"
export npm_config_offline=true
if [[ -s "$ROOT/ca.pem" ]]; then export NODE_EXTRA_CA_CERTS="$ROOT/ca.pem"; fi
if [[ ${1:-} == --via-tcsh && -z ${DISPLAY:-} && -z ${WAYLAND_DISPLAY:-} ]]; then
  fail '此入口需要图形桌面。只启动服务请执行 bash start.sh --no-open。'
fi
if [[ ${1:-} == --check-firefox ]]; then
  exec "$node" "$ROOT/runtime/manage.cjs" --check-firefox
fi
profile="$DSH_HOME/profiles/web"
mkdir -p "$profile" "$TMPDIR" "$DSH_AGENTS_HOME" "$ROOT/workspace" || fail '请先解压到自己的可写目录。'
if [[ ! -e "$profile/cordis.patch.yml" ]]; then
  partial=$(mktemp "$profile/.init.XXXXXXXX") || fail '无法初始化用户配置，请检查目标配额。'
  trap 'rm -f -- "$partial"' EXIT
  cat "$ROOT/runtime/offline.yml" > "$partial" || fail '写入未完成，原配置未变。'
  mv -T -n -- "$partial" "$profile/cordis.patch.yml" || fail '无法初始化新配置。'
  [[ -s "$profile/cordis.patch.yml" ]] || fail '新配置不完整，请检查目标目录的配额。'
  rm -f -- "$partial"
  trap - EXIT
fi
cd "$ROOT/workspace"
if [[ ${1:-} == --check ]]; then
  printf 'Linux %s / %s\n' "$(uname -r)" "$(uname -m)"
  status=0
  report=$("$node" "$ROOT/runtime/check.cjs" "$port" 2>&1) || status=$?
  printf '%s\n' "$report"
  if [[ "$report" == *'cannot be preloaded'* || "$report" == *'/etc/ld.so.preload'* ]]; then
    fail '系统预加载检查未通过。请对照 /bin/true 的输出，由管理员核对系统库路径、权限或兼容性。'
  fi
  [[ "$status" == 0 ]] || fail '自检未通过，请检查上方错误。'
  printf 'DeepSeek Harness '
  "$node" "$cli" --version
  printf '%s\n' '本机基础自检通过。此检查没有连接模型服务。'
  exit 0
fi
exec "$node" "$ROOT/runtime/manage.cjs" "${1:-open}" "$port"
