# Invoke with source from an interactive tcsh/csh. Do not reparse aliases in Bash.
set _dsh7_pid = $$
set _dsh7_src = ( "`/usr/bin/readlink /proc/$_dsh7_pid/fd/* | /bin/grep '/start[.]csh'`" )
if ( $#_dsh7_src == 1 ) then
  set _dsh7_root = "$_dsh7_src:h"
  ( source "$_dsh7_root/runtime/session.csh" )
  unset _dsh7_root
else
  echo "无法定位启动脚本，请从安装目录运行 bash start.sh。"
endif
unset _dsh7_pid _dsh7_src
