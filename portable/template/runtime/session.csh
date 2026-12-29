# Sourced inside a subshell of the original user session.
firefox --version |& /bin/bash "$_dsh7_root/runtime/open-browser.sh" --match
if ( $status != 0 ) then
  echo "正在使用本终端的 ma firefox/128.0"
  ma firefox/128.0
  if ( $status != 0 ) then
    echo "当前终端的 ma 执行失败。"
    exit 81
  endif
  rehash
  firefox --version |& /bin/bash "$_dsh7_root/runtime/open-browser.sh" --match
  if ( $status != 0 ) then
    echo "切换后仍未确认 Firefox 128.0，已停止启动。"
    exit 82
  endif
endif
/bin/bash "$_dsh7_root/start.sh" --via-tcsh | ( source "$_dsh7_root/runtime/show.csh" )
