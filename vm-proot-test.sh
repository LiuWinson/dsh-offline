#!/bin/bash
set -uo pipefail
V=0.3.0-rc.4
TD=/home/dsh-qa-030
D=$TD/dsh-offline-$V
LOG=/home/dsh-build/proot-qa.log
exec > >(tee "$LOG") 2>&1
echo "== prepare $D as non-root user winson =="
rm -rf "$TD"
mkdir -p "$D"
cp /home/dsh-build/dsh-rootfs.tar.gz "$D/dsh-rootfs.tar.gz"
cp /home/dsh-build/proot "$D/proot"
cp /home/dsh-build/dsh-setup.sh "$D/dsh-setup.sh"
chmod 755 "$D/dsh-setup.sh" "$D/proot"
chown -R winson:winson "$TD"
ls -la "$D"
echo "== run init as winson =="
runuser -u winson -- env HOME=/home/RD/winson USER=winson LOGNAME=winson bash -c "cd '$D' && ./dsh-setup.sh init"; echo "init rc=$?"
echo "== run test as winson =="
runuser -u winson -- env HOME=/home/RD/winson USER=winson LOGNAME=winson bash -c "cd '$D' && ./dsh-setup.sh test"; echo "test rc=$?"
echo "== dir after init =="
ls -la "$D" | head -20
du -sh "$D/rootfs" "$D/home" 2>/dev/null
echo "== run start as winson =="
runuser -u winson -- env HOME=/home/RD/winson USER=winson LOGNAME=winson bash -c "cd '$D' && ./dsh-setup.sh start"; echo "start rc=$?"
echo "== ps =="
ps -eo pid,ppid,user,args | grep -E 'proot|dsh web' | grep -v grep | head -20
echo "== url =="
URL=$(runuser -u winson -- env HOME=/home/RD/winson USER=winson LOGNAME=winson bash -c "cd '$D' && ./dsh-setup.sh url")
echo "$URL"
echo "== curl token url =="
curl -sS -m 15 -D "$TD/h1.txt" -o "$TD/b1.html" -c "$TD/cj.txt" "$URL" -w 'http_code=%{http_code}\n'
head -12 "$TD/h1.txt" | grep -Ei 'HTTP/|location|set-cookie' | cut -c1-160
echo "== curl / with cookie =="
curl -sS -m 15 -D "$TD/h2.txt" -o "$TD/b2.html" -b "$TD/cj.txt" "http://$(hostname -I | awk '{print $1}'):3080/" -w 'http_code=%{http_code}\n'
head -3 "$TD/h2.txt"; grep -o '<title>[^<]*' "$TD/b2.html" | head -1; wc -c "$TD/b2.html"
echo "== log tail =="
tail -30 "$D/logs/dsh.log"
echo "== proot pty test =="
cp /home/dsh-build/pty-test.js "$D/work/pty-test.js"; chown winson:winson "$D/work/pty-test.js"
runuser -u winson -- env HOME=/home/RD/winson USER=winson LOGNAME=winson bash -c "cd '$D'; '$D/proot' -R '$D/rootfs' -0 --kill-on-exit -b '$D/work:/work' -b '$D/home:/root/.dsh' -w /work /usr/bin/env -i HOME=/root TERM=xterm-256color LANG=C.UTF-8 PATH=/usr/local/bin:/usr/bin:/bin timeout 20 node /work/pty-test.js"; echo "pty rc=$?"
echo "== save snapshot of evidence =="
cp "$D/logs/dsh.log" /home/dsh-build/proot-qa-dsh.log
cp "$TD/h1.txt" "$TD/h2.txt" "$TD/b2.html" /home/dsh-build/ 2>/dev/null || true
echo "== stop =="
runuser -u winson -- env HOME=/home/RD/winson USER=winson LOGNAME=winson bash -c "cd '$D' && ./dsh-setup.sh stop"; echo "stop rc=$?"
sleep 1
ps -eo pid,ppid,user,args | grep -E 'proot|dsh web' | grep -v grep | head -10 || true
echo "== ALL DONE =="
