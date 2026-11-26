#!/usr/bin/env bash
# ukur_ukuran.sh - ukuran disk/image: tumpukan di VM vs container.
cd "$(dirname "$0")"
echo "=== VM: disk yang dipakai ==="
df -h /
echo; echo "--- aplikasi toko di VM ---"
du -sh /opt/toko-umkm /opt/toko-umkm/app /opt/toko-umkm/data 2>/dev/null
echo; echo "--- paket pendukung (Installed-Size KiB) ---"
dpkg-query -W -f='${Installed-Size}\t${Package}\n' nginx nginx-common python3-minimal sqlite3 libsqlite3-0 2>/dev/null | sort -rn
echo "(Ukuran berkas disk virtual VM dilihat dari Windows: properti berkas .vdi di folder VirtualBox.)"
echo; echo "=== Container ==="
docker images --format 'table {{.Repository}}\t{{.Tag}}\t{{.Size}}' | grep -E 'REPOSITORY|tk5|python|nginx'
echo; docker system df
echo; echo "--- ukuran lapisan tulis tiap container (SIZE) ---"
docker ps -s --format 'table {{.Names}}\t{{.Image}}\t{{.Size}}'
echo; echo "--- volume data ---"
docker system df -v | sed -n '/Local Volumes space usage/,/^$/p'
