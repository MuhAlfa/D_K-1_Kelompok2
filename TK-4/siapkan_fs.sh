#!/usr/bin/env bash
# siapkan_fs.sh - membuat 3 "disk virtual" (loop device) lalu memformat dan me-mount-nya:
#   ext4 -> /mnt/tk4-ext4 ; xfs -> /mnt/tk4-xfs ; btrfs -> /mnt/tk4-btrfs
# Pemakaian (harus root):
#   sudo bash siapkan_fs.sh pasang [ukuran_MB]   # default 1024 MB per disk (sparse, tidak langsung memakan ruang)
#   sudo bash siapkan_fs.sh status
#   sudo bash siapkan_fs.sh hapus                # umount, lepas loop, hapus berkas image
# Aman dijalankan ulang (mis. setelah VM reboot, loop device dan mount hilang).
set -euo pipefail
BASE=/var/lib/tk4-disk
AKSI=${1:-status}
UKURAN=${2:-1024}
FS_LIST=(ext4 xfs btrfs)

[[ $EUID -eq 0 ]] || { echo "Jalankan dengan sudo."; exit 1; }

perlu() { command -v "$1" >/dev/null || { echo "Perintah '$1' belum ada. Pasang: sudo apt install -y btrfs-progs xfsprogs"; exit 1; }; }

pasang() {
  perlu mkfs.ext4; perlu mkfs.xfs; perlu mkfs.btrfs; perlu losetup
  mkdir -p "$BASE"
  for fs in "${FS_LIST[@]}"; do
    img="$BASE/$fs.img"; mnt="/mnt/tk4-$fs"
    [[ -f $img ]] || { truncate -s "${UKURAN}M" "$img"; echo "[+] image $img (${UKURAN} MB, sparse)"; }
    dev=$(losetup -j "$img" -O NAME -n | head -1 || true)
    [[ -n $dev ]] || { dev=$(losetup --find --show "$img"); echo "[+] $img -> $dev"; }
    if ! blkid "$dev" >/dev/null 2>&1; then
      case $fs in
        ext4)  mkfs.ext4 -q -L tk4-ext4 "$dev" ;;
        xfs)   mkfs.xfs  -q -f -L tk4-xfs "$dev" ;;
        btrfs) mkfs.btrfs -q -f -L tk4-btrfs "$dev" ;;
      esac
      echo "[+] mkfs.$fs pada $dev"
    fi
    mkdir -p "$mnt"
    mountpoint -q "$mnt" || { mount "$dev" "$mnt"; echo "[+] mount $dev -> $mnt"; }
  done
  status
}

status() {
  echo "--- lsblk -f (loop) ---";  lsblk -f | grep -E 'NAME|loop' || true
  echo "--- df -hT ---";           df -hT /mnt/tk4-* 2>/dev/null || echo "(belum ada mount tk4)"
  echo "--- df -i (inode) ---";    df -i /mnt/tk4-* 2>/dev/null || true
  echo "--- ruang kosong disk utama ---"; df -h /
}

hapus() {
  for fs in "${FS_LIST[@]}"; do
    mnt="/mnt/tk4-$fs"; img="$BASE/$fs.img"
    mountpoint -q "$mnt" && umount "$mnt" && echo "[-] umount $mnt"
    dev=$(losetup -j "$img" -O NAME -n 2>/dev/null | head -1 || true)
    [[ -n $dev ]] && losetup -d "$dev" && echo "[-] lepas $dev"
    rm -f "$img"; rmdir "$mnt" 2>/dev/null || true
  done
  echo "Selesai. Semua data praktik TK-4 pada disk virtual dihapus."
}

case $AKSI in pasang) pasang ;; status) status ;; hapus) hapus ;; *) echo "Aksi: pasang | status | hapus"; exit 1 ;; esac
