#!/bin/bash
set -uo pipefail
C=/home/centos7
O="-i $C/qa_key -p 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8 -o LogLevel=ERROR"
ssh $O qa@127.0.0.1 'bash -s' <<'REMOTE'
set -u
D=/home/qa/dsh-offline-0.3.0-rc.4
cd "$D" || exit 1
echo "== start on CentOS 7 =="
./dsh-setup.sh start; echo "start rc=$?"
echo "== url =="
URL=$(./dsh-setup.sh url 2>/dev/null || true)
n=0
while [ -z "$URL" ] && [ "$n" -lt 60 ]; do sleep 5; n=$((n+1)); URL=$(./dsh-setup.sh url 2>/dev/null || true); echo "still waiting $((n*5))s ..."; done
if [ -z "$URL" ]; then echo "NO URL after extra wait"; tail -20 "$D/logs/dsh.log"; ps -eo pid,ppid,stat,etime,pcpu,args | grep -E 'proot|dsh web' | grep -v grep; exit 2; fi
echo "${URL:0:60}...(len ${#URL})"
echo "== curl token url =="
curl -sS -m 30 -D /tmp/cy-h1.txt -o /tmp/cy-b1.html -c /tmp/cy-cj.txt "$URL" -w 'http_code=%{http_code}\n'
grep -Ei '^HTTP/|^location:' /tmp/cy-h1.txt | head -5
echo "== curl with cookie =="
IP=$(hostname -I | awk '{print $1}')
echo "IP=$IP"
curl -sS -m 30 -D /tmp/cy-h2.txt -o /tmp/cy-b2.html -b /tmp/cy-cj.txt "http://$IP:3080/" -w 'http_code=%{http_code}\n'
head -2 /tmp/cy-h2.txt; grep -o '<title>[^<]*' /tmp/cy-b2.html | head -1; wc -c /tmp/cy-b2.html
echo "== log tail =="
tail -20 "$D/logs/dsh.log"
echo "== listening =="
ss -ltnp 2>/dev/null | grep 3080 || netstat -ltnp 2>/dev/null | grep 3080 || true
echo "== pty under proot on kernel 3.10 =="
cp "$D/pty-test.js" "$D/work/pty-test.js"
PROOT_NO_SECCOMP=1 "$D/proot" -R "$D/rootfs" -0 --kill-on-exit -b "$D/work:/work" -b "$D/home:/root/.dsh" -w /work /usr/bin/env -i HOME=/root TERM=xterm-256color LANG=C.UTF-8 PATH=/usr/local/bin:/usr/bin:/bin timeout 20 node /work/pty-test.js 2>&1 | head -10
echo "pty rc=${PIPESTATUS[0]}"
echo "== stop =="
./dsh-setup.sh stop; echo "stop rc=$?"
sleep 1
ps -eo pid,ppid,user,args | grep -E 'proot|dsh web' | grep -v grep | head -10 || true
echo "== done =="
REMOTE
