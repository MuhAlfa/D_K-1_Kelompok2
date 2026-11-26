#!/usr/bin/env bash
# backup_321.sh - backup basis data toko (SQLite) dengan pola 3-2-1.
#   Salinan 1 : produksi            /opt/toko-umkm/data/toko.db        (media A: disk utama VM)
#   Salinan 2 : backup di Btrfs     /mnt/tk4-btrfs/backup-toko         (media B: disk virtual terpisah, SIMULASI)
#   Salinan 3 : off-site            ditarik ke laptop/server lain      (SIMULASI; lihat opsi --offsite)
#   Tambahan  : staging lokal       /var/backups/toko                  (tempat berkas dibuat dan diverifikasi)
# Pemakaian:
#   sudo bash backup_321.sh                       # tanpa off-site otomatis
#   sudo bash backup_321.sh --offsite user@host:/lokasi/   # kirim juga lewat scp
# Variabel opsional: DB, STAGE, MEDIA2, KEEP (jumlah backup yang disimpan, default 7), REQUIRE_MOUNT=0 untuk uji.
set -euo pipefail
cd "$(dirname "$0")"
DB=${DB:-/opt/toko-umkm/data/toko.db}
STAGE=${STAGE:-/var/backups/toko}
MEDIA2=${MEDIA2:-/mnt/tk4-btrfs/backup-toko}
KEEP=${KEEP:-7}
OFFSITE=""
[[ ${1:-} == "--offsite" ]] && OFFSITE=${2:-}
[[ $EUID -eq 0 ]] || { echo "Jalankan dengan sudo."; exit 1; }
[[ -f $DB ]] || { echo "Basis data $DB tidak ada."; exit 1; }
TS=$(date +%Y%m%d-%H%M%S)
BERKAS="toko-$TS.db"
mkdir -p "$STAGE"

echo "== 1. Backup konsisten dengan API backup SQLite"
python3 sqlite_backup.py backup "$DB" "$STAGE/$BERKAS"
gzip -9 -f "$STAGE/$BERKAS"
( cd "$STAGE" && sha256sum "$BERKAS.gz" > "$BERKAS.gz.sha256" )
echo "   berkas: $STAGE/$BERKAS.gz ($(du -h "$STAGE/$BERKAS.gz" | cut -f1)), sha256 tersimpan"

echo "== 2. Salin ke media kedua (Btrfs)"
if [[ ${REQUIRE_MOUNT:-1} == 1 ]] && ! mountpoint -q "$(dirname "$MEDIA2")"; then
  echo "   PERINGATAN: $(dirname "$MEDIA2") bukan mount point. Jalankan siapkan_fs.sh pasang. Langkah ini dilewati."
  M2OK=no
else
  mkdir -p "$MEDIA2"
  cp "$STAGE/$BERKAS.gz" "$STAGE/$BERKAS.gz.sha256" "$MEDIA2/"
  ( cd "$MEDIA2" && sha256sum -c "$BERKAS.gz.sha256" )
  M2OK=ya
fi

echo "== 3. Salinan off-site"
if [[ -n $OFFSITE ]]; then
  scp "$STAGE/$BERKAS.gz" "$STAGE/$BERKAS.gz.sha256" "$OFFSITE" && echo "   terkirim ke $OFFSITE"
else
  echo "   (tidak otomatis) Dari PowerShell di laptop, tarik salinan dengan:"
  echo "   scp mhs@IP_VM:$STAGE/$BERKAS.gz* ."
fi

echo "== 4. Rotasi: simpan $KEEP backup terbaru"
for d in "$STAGE" "$MEDIA2"; do
  [[ -d $d ]] || continue
  ls -1t "$d"/toko-*.db.gz 2>/dev/null | tail -n +$((KEEP+1)) | while read -r f; do rm -f "$f" "$f.sha256"; echo "   hapus $f"; done
done

echo; echo "== Ringkasan salinan (aturan 3-2-1)"
printf "%-8s %-34s %-22s %s\n" "Salinan" "Lokasi" "Media" "Keterangan"
printf "%-8s %-34s %-22s %s\n" "1" "$DB" "A (disk utama)" "produksi"
printf "%-8s %-34s %-22s %s\n" "2" "$MEDIA2/$BERKAS.gz" "B (loop Btrfs)" "tersalin: $M2OK"
if [[ -n $OFFSITE ]]; then OFF_LOK=$OFFSITE; OFF_KET="terkirim"; else OFF_LOK="laptop (manual)"; OFF_KET="tarik manual"; fi
printf "%-8s %-34s %-22s %s\n" "3" "$OFF_LOK" "off-site (simulasi)" "$OFF_KET"
echo "Catatan: media B dan off-site hanyalah simulasi di satu laptop. Pada produksi gunakan disk/NAS lain dan object storage di lokasi berbeda."
