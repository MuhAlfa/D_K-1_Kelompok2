#!/usr/bin/env bash
# snapshot_btrfs.sh - praktik Btrfs: subvolume, snapshot, kecelakaan + rollback, scrub, (opsional) kompresi dan send.
# Prasyarat: sudo bash siapkan_fs.sh pasang   (mount /mnt/tk4-btrfs harus aktif)
# Pemakaian:  sudo bash snapshot_btrfs.sh [--kompresi]
set -uo pipefail
cd "$(dirname "$0")"
M=/mnt/tk4-btrfs
[[ $EUID -eq 0 ]] || { echo "Jalankan dengan sudo."; exit 1; }
mountpoint -q "$M" || { echo "$M belum ter-mount. Jalankan: sudo bash siapkan_fs.sh pasang"; exit 1; }

jalan() { echo; echo "\$ $*"; "$@"; }
judul() { echo; echo "================ $1 ================"; }

judul "1. Subvolume 'produk' berisi gambar produk"
btrfs subvolume show "$M/produk" >/dev/null 2>&1 && { echo "(subvolume produk sudah ada, dipakai ulang)"; } \
  || jalan btrfs subvolume create "$M/produk"
jalan python3 buat_gambar_dummy.py "$M/produk"
( cd "$M/produk" && echo "\$ sha256sum -c SHA256SUMS | tail -1" && sha256sum -c SHA256SUMS | tail -1 )

judul "2. Snapshot read-only 'snap-awal' (instan, berbagi blok data dengan sumber)"
btrfs subvolume show "$M/snap-awal" >/dev/null 2>&1 && jalan btrfs subvolume delete "$M/snap-awal"
jalan btrfs subvolume snapshot -r "$M/produk" "$M/snap-awal"
jalan btrfs subvolume list "$M"
jalan btrfs filesystem du -s "$M/produk" "$M/snap-awal"
echo "(Perhatikan kolom 'Set shared': data kedua subvolume sebagian besar dipakai bersama = copy-on-write)"

judul "3. Simulasi kecelakaan: berkas terhapus dan berkas rusak"
jalan rm -f "$M/produk/P001.png"
echo "\$ printf 'rusak' > $M/produk/P002.png"; printf 'rusak' > "$M/produk/P002.png"
( cd "$M/produk" && echo "\$ sha256sum -c SHA256SUMS 2>&1 | grep -v ': OK'" && sha256sum -c SHA256SUMS 2>&1 | grep -v ': OK' )

judul "4. Rollback dari snapshot"
jalan btrfs subvolume delete "$M/produk"
jalan btrfs subvolume snapshot "$M/snap-awal" "$M/produk"
( cd "$M/produk" && echo "\$ sha256sum -c SHA256SUMS | tail -1" && sha256sum -c SHA256SUMS | tail -1 )

judul "5. Scrub (membaca ulang semua blok dan memeriksa checksum)"
jalan btrfs scrub start -B "$M"
jalan btrfs scrub status "$M"

judul "6. Snapshot dikirim ke berkas (bahan backup ke media lain)"
mkdir -p hasil
echo "\$ btrfs send $M/snap-awal | gzip > hasil/snap-awal.btrfs.gz"
btrfs send "$M/snap-awal" 2>/dev/null | gzip > hasil/snap-awal.btrfs.gz
ls -l hasil/snap-awal.btrfs.gz

if [[ ${1:-} == "--kompresi" ]]; then
  judul "7. (Opsional) Kompresi zstd per direktori"
  pakai() { btrfs filesystem sync "$M" >/dev/null; btrfs filesystem df -b "$M" | awk '/^Data/ {sub("used=","",$4); sub(",","",$4); print $4}'; }
  mkdir -p "$M/teks-biasa" "$M/teks-zstd"
  btrfs property set "$M/teks-zstd" compression zstd
  gen() { python3 - "$1" <<'PY'
import sys
baris = ("2026-11-18 INFO toko-api GET /api/produk 200 12ms pelanggan=C0001 kota=Bandung\n" * 1000)
with open(sys.argv[1], "w") as f:
    for _ in range(100):      # sekitar 8 MiB teks yang sangat mudah dikompres
        f.write(baris)
PY
  }
  a=$(pakai); gen "$M/teks-biasa/log.txt"; b=$(pakai); gen "$M/teks-zstd/log.txt"; c=$(pakai)
  echo "Data terpakai (byte): awal=$a, setelah tanpa kompresi=$b (+$((b-a))), setelah zstd=$c (+$((c-b)))"
fi
echo; echo "Selesai. Ambil tangkapan layar tiap bagian (judul bernomor 1-6)."
