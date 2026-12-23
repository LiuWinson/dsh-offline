#!/bin/bash
set -euo pipefail
C=/home/centos7
cd "$C"
echo "== verify qcow2 sha256 =="
curl -fsSL -o sha256sum.txt https://cloud.centos.org/centos/7/images/sha256sum.txt
expected=$(awk '$2=="CentOS-7-x86_64-GenericCloud-2009.qcow2" {print $1}' sha256sum.txt)
actual=$(sha256sum CentOS7.qcow2 | awk '{print $1}')
echo "expected=$expected"; echo "actual  =$actual"
[ "$expected" = "$actual" ] || { echo "CHECKSUM MISMATCH"; exit 1; }
qemu-img info CentOS7.qcow2 | head -12

echo "== ssh key + cloud-init seed =="
if [ ! -f qa_key ]; then ssh-keygen -q -t ed25519 -N "" -f qa_key; fi
PUB=$(cat qa_key.pub)
sed "s|__SSH_PUB_KEY__|$PUB|" user-data.template > user-data
genisoimage -quiet -output seed.iso -volid cidata -joliet -rock user-data meta-data
ls -l seed.iso

echo "== overlay + start qemu (TCG) =="
rm -f overlay.qcow2 console.log qemu.out qemu.err qemu.pid
qemu-img create -f qcow2 -F qcow2 -b "$C/CentOS7.qcow2" "$C/overlay.qcow2" | tail -2
/usr/libexec/qemu-kvm \
  -name centos7-qa \
  -m 3072 -smp 2 \
  -accel tcg,thread=multi \
  -cpu qemu64 \
  -drive file="$C/overlay.qcow2",if=virtio,format=qcow2 \
  -drive file="$C/seed.iso",media=cdrom,readonly=on \
  -netdev user,id=net0,hostfwd=tcp:127.0.0.1:2222-:22,hostfwd=tcp:127.0.0.1:3080-:3080 \
  -device virtio-net-pci,netdev=net0 \
  -display none -serial file:"$C/console.log" \
  -monitor none \
  -daemonize -pidfile "$C/qemu.pid" 2> "$C/qemu.err" || { echo "qemu failed rc=$?"; cat "$C/qemu.err"; exit 1; }
echo "qemu pid=$(cat qemu.pid)"
sleep 5
ps -p "$(cat qemu.pid)" -o pid,etime,args | head -3
ls -l console.log qemu.err 2>/dev/null | head
echo "== console tail =="
tail -c 1500 console.log 2>/dev/null | tr -d '\000' | tail -20 || true
