#!/usr/bin/env bash
# restore_uji.sh - menguji bahwa backup benar-benar dapat dipulihkan (backup yang belum diuji = belum backup).
# Pemakaian:
#   sudo bash restore_uji.sh                       # uji backup terbaru di staging (aman, tidak mengubah produksi)
#   sudo bash restore_uji.sh /path/toko-XXXX.db.gz
#   sudo bash restore_uji.sh --terapkan [berkas]   # PEMULIHAN NYATA: ganti basis data produksi (minta konfirmasi)
set -euo pipefail
cd "$(dirname "$0")"
DB=${DB:-/opt/toko-umkm/data/toko.db}
STAGE=${STAGE:-/var/backups/toko}
TERAPKAN=0
[[ ${1:-} == "--terapkan" ]] && { TERAPKAN=1; shift; }
[[ $EUID -eq 0 ]] || { echo "Jalankan dengan sudo."; exit 1; }
BERKAS=${1:-$(ls -1t "$STAGE"/toko-*.db.gz 2>/dev/null | head -1)}
[[ -f ${BERKAS:-} ]] || { echo "Tidak ada berkas backup. Jalankan backup_321.sh dulu."; exit 1; }
T0=$(date +%s.%N)

echo "== 1. Verifikasi checksum $BERKAS"
( cd "$(dirname "$BERKAS")" && sha256sum -c "$(basename "$BERKAS").sha256" )

echo "== 2. Ekstrak ke berkas sementara dan cek integritas"
TMP=$(mktemp /tmp/restore-uji-XXXXXX.db)
gunzip -c "$BERKAS" > "$TMP"
python3 sqlite_backup.py cek "$TMP"

echo "== 3. Bandingkan dengan basis data produksi (jumlah baris tabel)"
python3 sqlite_backup.py banding "$DB" "$TMP" || echo "   (Berbeda itu wajar bila ada transaksi baru setelah backup dibuat.)"

T1=$(date +%s.%N)
echo "== Waktu uji pemulihan (dasar RTO): $(awk -v a="$T0" -v b="$T1" 'BEGIN{printf "%.2f", b-a}') detik"

if [[ $TERAPKAN == 1 ]]; then
  read -r -p "Ganti $DB dengan backup ini? Layanan toko-api dihentikan sebentar. Ketik YA: " j
  [[ $j == "YA" ]] || { echo "Dibatalkan."; rm -f "$TMP"; exit 0; }
  systemctl stop toko-api
  cp -a "$DB" "$DB.pra-restore-$(date +%s)"
  cp "$TMP" "$DB"
  chown toko:toko "$DB"
  systemctl start toko-api
  sleep 1
  curl -s http://localhost/api/status | head -3
  echo "Pemulihan diterapkan. Salinan lama: $DB.pra-restore-*"
fi
rm -f "$TMP"
