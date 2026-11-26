#!/usr/bin/env bash
# uji_namespace.sh - menunjukkan isolasi namespace container tk5-api dan demo tanpa Docker (unshare).
# Prasyarat: docker compose up -d
cd "$(dirname "$0")"
PID=$(docker inspect -f '{{.State.Pid}}' tk5-api) || exit 1
echo "PID proses utama tk5-api di mata HOST: $PID"

echo; echo "=== 1) Namespace host vs container (inode berbeda = terisolasi) ==="
printf "%-8s %-22s %-22s %s\n" NS "HOST (PID 1)" "CONTAINER" HASIL
for ns in pid net mnt uts ipc cgroup user; do
  a=$(sudo readlink /proc/1/ns/$ns); b=$(sudo readlink /proc/$PID/ns/$ns)
  [[ $a == "$b" ]] && s=SAMA || s=BEDA
  printf "%-8s %-22s %-22s %s\n" "$ns" "$a" "$b" "$s"
done
echo "(user biasanya SAMA: Docker tidak memakai user namespace secara bawaan)"

echo; echo "=== 2) UTS: hostname ==="
echo "host     : $(hostname)"; echo "container: $(docker exec tk5-api hostname)"

echo; echo "=== 3) PID namespace: proses yang terlihat dari DALAM container ==="
docker exec tk5-api sh -c 'for p in /proc/[0-9]*; do echo "PID $(basename $p): $(tr "\0" " " < $p/cmdline)"; done'
echo "--- proses yang sama dilihat dari HOST (PID dan pemilik berbeda) ---"
ps -o pid,ppid,uid,user,cmd -p "$PID"

echo; echo "=== 4) Network namespace: antarmuka ==="
echo "host:"; ip -br addr
echo "container (nsenter -n):"; sudo nsenter -t "$PID" -n ip -br addr

echo; echo "=== 5) Mount namespace: sistem berkas yang berbeda ==="
echo "container /etc/os-release:"; docker exec tk5-api head -2 /etc/os-release
echo "host /etc/os-release:";      head -2 /etc/os-release
echo "container tidak melihat /opt/toko-umkm milik VM:"; docker exec tk5-api ls /opt 2>&1 | head -2

echo; echo "=== 6) Tanpa Docker: namespace langsung dengan unshare ==="
echo "--- PID namespace baru ---"
sudo unshare --pid --fork --mount-proc sh -c 'echo "PID shell ini = $$"; ps -e -o pid,cmd | head -5'
echo "--- UTS namespace: mengubah hostname tidak mempengaruhi host ---"
sudo unshare --uts sh -c 'hostname ns-demo; echo "di dalam: $(hostname)"'; echo "di host  : $(hostname)"
echo "--- Network namespace baru: hanya ada loopback ---"
sudo unshare --net ip -br addr
