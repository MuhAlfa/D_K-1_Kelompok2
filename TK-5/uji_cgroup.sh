#!/usr/bin/env bash
# uji_cgroup.sh - membuktikan batas sumber daya (cgroup v2) pada container tk5-api:
#   1) batas CPU 0.5   2) batas memori 128 MiB tanpa swap   3) batas jumlah proses 100
# Prasyarat:  docker compose up -d   (container tk5-api berjalan)
cd "$(dirname "$0")"
CID=$(docker inspect -f '{{.Id}}' tk5-api) || exit 1
CG=/sys/fs/cgroup/system.slice/docker-$CID.scope
[[ -d $CG ]] || { echo "Folder cgroup $CG tidak ditemukan (cgroup v1?). Lihat catatan LANGKAH.md."; exit 1; }

echo "=== Konfigurasi dari Docker ==="
docker inspect -f 'Memory={{.HostConfig.Memory}}  MemorySwap={{.HostConfig.MemorySwap}}  NanoCpus={{.HostConfig.NanoCpus}}  PidsLimit={{.HostConfig.PidsLimit}}' tk5-api
echo; echo "=== Berkas cgroup v2 milik container ($CG) ==="
for f in memory.max memory.swap.max cpu.max pids.max; do printf "%-16s %s\n" "$f" "$(cat "$CG/$f")"; done

echo; echo "=== 1) Batas CPU: proses sibuk 20 detik di dalam container ==="
docker exec -d tk5-api python3 -c $'import time\nt=time.time()\nwhile time.time()-t<20: pass'
sleep 6
docker stats --no-stream --format 'CPU container: {{.CPUPerc}} (batas 0.5 CPU = sekitar 50%)' tk5-api
grep -E 'nr_throttled|throttled_usec' "$CG/cpu.stat"
sleep 15

echo; echo "=== 2) Batas memori: container mencoba memakai 300 MiB (batas 128 MiB, tanpa swap) ==="
echo "memory.events sebelum:"; cat "$CG/memory.events"
docker exec -i tk5-api python3 - <<'PY'
b = bytearray(300 * 1024 * 1024)
for i in range(0, len(b), 4096):
    b[i] = 1                      # sentuh tiap page agar benar-benar dialokasikan
print("selesai (tidak diharapkan)")
PY
echo "kode keluar docker exec = $? (137 = dimatikan SIGKILL oleh OOM killer)"
echo "memory.events sesudah (perhatikan oom_kill):"; cat "$CG/memory.events"
docker inspect -f 'State.OOMKilled={{.State.OOMKilled}}  Status={{.State.Status}}' tk5-api
echo "(Yang dimatikan adalah proses hasil docker exec; container utama tetap hidup.)"
sudo dmesg 2>/dev/null | grep -iE 'out of memory|killed process' | tail -3

echo; echo "=== 3) Batas jumlah proses: mencoba membuat 300 proses anak (batas 100) ==="
docker exec -i tk5-api python3 - <<'PY'
import os, time
anak = []
try:
    for _ in range(300):
        p = os.fork()
        if p == 0:
            time.sleep(4); os._exit(0)
        anak.append(p)
    print("semua berhasil dibuat (tidak diharapkan)")
except OSError as e:
    print(f"fork ditolak setelah {len(anak)} anak: {e}")
for p in anak:
    os.waitpid(p, 0)
PY
echo; echo "Container masih sehat?"; curl -s http://localhost:8081/api/status | head -4
