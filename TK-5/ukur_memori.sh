#!/usr/bin/env bash
# ukur_memori.sh - memori yang dipakai tumpukan toko.
# Pemakaian:  bash ukur_memori.sh vm      atau      bash ukur_memori.sh container
cd "$(dirname "$0")"
echo "=== memori seluruh VM (free -m) ==="; free -m
case ${1:-} in
vm)
  echo; echo "=== RSS proses toko di VM (KiB) ==="
  PIDS=$( { pgrep -x nginx; pgrep -f '/opt/toko-umkm/app/api.py'; } | tr '\n' ',' | sed 's/,$//')
  if [[ -n $PIDS ]]; then
    ps -o pid,rss,cmd -p "$PIDS"
    ps -o rss= -p "$PIDS" | awk '{s+=$1} END{printf "TOTAL RSS: %d KiB = %.1f MiB (RSS menghitung halaman bersama lebih dari sekali)\n", s, s/1024}'
  else echo "Proses toko tidak berjalan (sudo systemctl start toko-api nginx)"; fi
  echo; echo "=== memori menurut cgroup systemd ==="
  for u in toko-api nginx; do systemctl show "$u" -p MemoryCurrent | sed "s/^/$u: /"; done
  ;;
container)
  echo; echo "=== docker stats ==="
  docker stats --no-stream --format 'table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.CPUPerc}}\t{{.PIDs}}'
  ;;
*) echo "Pemakaian: bash ukur_memori.sh vm|container"; exit 1 ;;
esac
