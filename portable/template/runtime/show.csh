# Only consume the profile path and the private file URI. Never eval either.
set _dsh7_data = ( "`/usr/bin/awk 'NR<=2 {print} NR==2 {exit}'`" )
if ( $#_dsh7_data != 2 ) exit 1
if ( "$_dsh7_data[1]" !~ /*/data/firefox-128.0-* ) exit 2
if ( "$_dsh7_data[2]" !~ file:///* ) exit 2
firefox --profile "$_dsh7_data[1]" "$_dsh7_data[2]" < /dev/null >& /dev/null &
