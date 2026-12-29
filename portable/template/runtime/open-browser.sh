#!/bin/bash
# Probe only the Firefox that is on PATH. Keep the module environment in this
# browser process only. Never pass credentials or a URL to csh for evaluation.
set +x
set -u
umask 077
case "${1:-}" in --match|--check|--prepare) mode=$1 ;; *) exit 2 ;; esac
phase=${2:-initial}
# Prefer an actual reported version. Some workstation wrappers print nothing,
# even when selected by the correct environment module.
probe_firefox() {
  local output='' resolved='' ini='' rc=0
  local re='[Ff]irefox[[:space:]]+(([0-9]+)([.][0-9]+)*([eE][sS][rR])?)([[:space:]]|$)'
  evidence=unknown
  browser=$(type -P firefox) || browser=''
  if [[ $mode == --match ]]; then
    output=$(cat)
  elif [[ -z $browser || ! -f $browser || ! -x $browser ]]; then
    evidence=missing
    return 1
  elif [[ -x /usr/bin/timeout ]]; then
    output=$(LC_ALL=C /usr/bin/timeout -k 1 6 "$browser" --version </dev/null 2>&1) || rc=$?
  else
    output=$(LC_ALL=C "$browser" --version </dev/null 2>&1) || rc=$?
  fi
  if [[ $output =~ $re ]]; then
    version=${BASH_REMATCH[1]}
    evidence=command
  elif [[ $output =~ ^[[:space:]]*([0-9]+([.][0-9]+)+([eE][sS][rR])?)[[:space:]]*$ ]]; then
    version=${BASH_REMATCH[1]}
    evidence=command
  else
    if [[ -z $browser || ! -f $browser || ! -x $browser ]]; then evidence=missing; return 1; fi
    resolved=$(readlink -f -- "$browser") || resolved=''
    # Do not use an unrelated system installation's metadata.
    if [[ -n $resolved ]]; then ini="${resolved%/*}/application.ini"; fi
    if [[ -n $ini && -f $ini && -r $ini ]]; then
      local from_ini
      from_ini=$(LC_ALL=C awk '
        { sub(/\r$/, "") }
        /^\[/ { app=($0=="[App]") }
        app && /^Name=/ { name=substr($0,6) }
        app && /^Version=/ { ver=substr($0,9) }
        END { if (name=="" || name=="Firefox") print ver }
      ' "$ini" 2>/dev/null) || from_ini=''
      if [[ $from_ini =~ ^[0-9]+([.][0-9]+)+([eE][sS][rR])?$ ]]; then
        version=$from_ini
        evidence=ini
      fi
    fi
    if [[ $evidence == unknown ]]; then
      # Accept only a full colon-delimited module name and an executable.
      # Never let a module entry override a different explicit version.
      if [[ :${LOADEDMODULES:-}: == *:firefox/128.0:* && $output =~ ^[[:space:]]*$ && $rc -lt 124 ]]; then
        evidence=module
        return 0
      fi
      return 1
    fi
  fi
  [[ $version =~ ^128\.0(\.[0-9]+)*([eE][sS][rR])?$ ]]
}
report_match() {
  if [[ $evidence == module ]]; then
    printf '%s版本命令无输出，已确认 LOADEDMODULES 含 firefox/128.0 且 firefox 命令可执行。\n' "$1" >&2
  elif [[ $evidence == ini ]]; then
    printf '%s application.ini 显示 Firefox %s，已确认符合 128.0。\n' "$1" "$version" >&2
  else
    printf '%s Firefox 版本为 %s，已确认符合 128.0。\n' "$1" "$version" >&2
  fi
}

select_csh() {
  local login=${SHELL:-} name
  case "${login##*/}" in
    tcsh|csh) if [[ $login == /* && -x $login ]]; then shell=$login; return; fi ;;
  esac
  for name in tcsh csh; do
    shell=$(type -P "$name") && return 0
  done
  return 1
}
filter_stderr() {
  local msg
  while IFS= read -r msg; do
    case "$msg" in
      'Warning: no access to tty '*|'Thus no job control in this shell.') ;;
      *) printf '%s\n' "$msg" >&2 ;;
    esac
  done
}
version='未找到或无法识别'
if [[ $phase == after-ma ]]; then label='切换后'; else label='当前'; fi
if [[ $mode == --match ]]; then
  if probe_firefox; then
    report_match 本终端
    exit 0
  fi
  printf '本终端 Firefox 版本为 %s。\n' "$version" >&2
  exit 1
fi
if probe_firefox; then
  if [[ $phase == after-ma && -t 0 ]]; then
    if [[ $evidence == module ]]; then printf '\nDSH_FF_AFTER=module\n' >&2
    else printf '\nDSH_FF_AFTER=%s\n' "$version" >&2; fi
  fi
  report_match "$label"
elif [[ $phase == after-ma ]]; then
  if [[ -t 0 ]]; then
    if [[ $evidence == missing || $evidence == unknown ]]; then printf '\nDSH_FF_AFTER=%s\n' "$evidence" >&2
    else printf '\nDSH_FF_AFTER=%s\n' "$version" >&2; fi
  fi
  printf '切换后 Firefox 版本为 %s，仍未确认 128.0，已停止自动启动。\n' "$version" >&2
  exit 82
else
  printf '当前 Firefox 版本为 %s，正在加载 ma firefox/128.0 …\n' "$version" >&2
  select_csh || { echo '未找到 tcsh 或 csh，无法加载 ma 别名。' >&2; exit 80; }
  export DSH_FF_SCRIPT="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)/open-browser.sh"
  export DSH_FF_MODE="$mode"
  if [[ $phase != pipe ]]; then
    appdir=$(cd -P -- "$(dirname -- "$DSH_FF_SCRIPT")/.." && pwd -P)
    exec "$appdir/bin/node" "$appdir/runtime/switch-firefox.cjs" "$shell"
  fi
  # Fallback only if the host cannot allocate a pseudo-terminal. Only
  # literal commands are submitted. The parent sends a file URI only after
  # the new bash process has reported successful revalidation.
  exec 3<&0
  exec "$shell" -l < <(
    printf '%s\n' 'ma firefox/128.0 && exec /bin/bash "$DSH_FF_SCRIPT" "$DSH_FF_MODE" after-ma' 'exit 81'
    if [[ $mode == --prepare ]]; then exec /bin/cat <&3; fi
  ) 3<&- 2> >(filter_stderr)
fi
unset DSH_FF_SCRIPT DSH_FF_MODE
if [[ $mode == --prepare ]]; then
  [[ -n ${DISPLAY:-} || -n ${WAYLAND_DISPLAY:-} ]] || exit 3
  profile=${DSH_FF_PROFILE:-}
  [[ $profile == /* && -d $profile && ! -L $profile && -O $profile ]] || {
    echo '无法使用本机 Firefox 专用配置目录。请检查安装目录的权限及配额。' >&2
    exit 4
  }
  unset DSH_FF_PROFILE
  if [[ -t 0 ]]; then /bin/stty -echo 2>/dev/null || :; fi
fi
printf '\nDSH_FIREFOX_128_0_READY\n'
[[ $mode == --prepare ]] || exit 0
url=''
while IFS= read -r line; do
  [[ $line != 'exit 81' ]] || continue
  url=$line
  break
done
[[ $url =~ ^file:///[^/[:space:][:cntrl:]][^[:space:][:cntrl:]]*$ ]] || exit 2

# Respect an already working input method, including xim.  Infer missing
# variables only from this session or an unambiguous foreground user daemon.
configure_ime() {
  local im='' ibus=0 fcitx=0
  case "${GTK_IM_MODULE:-}" in
    ibus|fcitx) im=$GTK_IM_MODULE ;;
    '') ;;
    *) return ;;
  esac
  if [[ -z $im ]]; then
    case "${XMODIFIERS:-}" in
      @im=ibus) im=ibus ;;
      @im=fcitx|@im=fcitx5) im=fcitx ;;
      '') ;;
      *) return ;;
    esac
  fi
  if [[ -z $im ]]; then
    case "${QT_IM_MODULE:-}" in
      ibus) im=ibus ;;
      fcitx|fcitx5) im=fcitx ;;
    esac
  fi
  if [[ -z $im ]] && type -P pgrep >/dev/null; then
    pgrep -u "$UID" -x ibus-daemon >/dev/null && ibus=1
    pgrep -u "$UID" -x 'fcitx(5)?' >/dev/null && fcitx=1
    if (( ibus != fcitx )); then
      if (( ibus )); then im=ibus; else im=fcitx; fi
    fi
  fi
  if [[ -n $im ]]; then
    if [[ -z ${GTK_IM_MODULE+x} ]]; then export GTK_IM_MODULE="$im"; fi
    if [[ -z ${XMODIFIERS+x} && -n ${DISPLAY:-} ]]; then export XMODIFIERS="@im=$im"; fi
  fi
}
configure_ime



if [[ $phase == after-ma && -t 0 ]]; then
  appdir=$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
  exec "$appdir/bin/node" "$appdir/runtime/switch-firefox.cjs" --launch "$browser" "$profile" "$url"
fi
(trap '' HUP; exec "$browser" --profile "$profile" "$url") </dev/null >/dev/null 2>&1 &
pid=$!
sleep 0.6
if kill -0 "$pid" 2>/dev/null; then exit 0; fi
wait "$pid"
