#!/usr/bin/env bash
# ukur_start.sh - mengukur waktu start layanan sampai API menjawab 200 (rata-rata dari N kali).
#   vm        : systemctl stop lalu start nginx + toko-api (tumpukan yang dipasang setup.sh)
#   container : docker compose down lalu up -d (image sudah ter-build; volume data tetap)
# Pemakaian:  bash ukur_start.sh vm [N]      atau      bash ukur_start.sh container [N]
# Catatan: hentikan tumpukan lain selama pengukuran agar adil (lihat LANGKAH.md).
set -uo pipefail
cd "$(dirname "$0")"
MODE=${1:-}; N=${2:-5}
case $MODE in
  vm)        URL=http://localhost/api/status ;;
  container) URL=http://localhost:8081/api/status ;;
  *) echo "Pemakaian: bash ukur_start.sh vm|container [N]"; exit 1 ;;
esac

hasil=()
for i in $(seq 1 "$N"); do
  if [[ $MODE == vm ]]; then
    sudo systemctl stop nginx toko-api; sleep 1
    t0=$(date +%s.%N); sudo systemctl start toko-api nginx
  else
    docker compose down >/dev/null 2>&1; sleep 1
    t0=$(date +%s.%N); docker compose up -d >/dev/null 2>&1
  fi
  until curl -sf -o /dev/null "$URL"; do sleep 0.05; done
  t=$(awk -v a="$t0" -v b="$(date +%s.%N)" 'BEGIN{printf "%.3f", b-a}')
  hasil+=("$t"); echo "  percobaan $i: $t detik"
done
printf '%s\n' "${hasil[@]}" | awk -v m="$MODE" '{s+=$1; if(NR==1||$1<mn)mn=$1; if(NR==1||$1>mx)mx=$1}
  END{printf "== %s: rata-rata %.3f s | min %.3f s | maks %.3f s (n=%d)\n", m, s/NR, mn, mx, NR}'
