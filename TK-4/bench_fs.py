#!/usr/bin/env python3
"""bench_fs.py - benchmark sederhana sistem berkas pada satu mount point.

Meniru dua beban toko online:
  (a) banyak berkas kecil  -> gambar produk (default 1000 berkas x 128 KiB)
  (b) satu berkas besar    -> berkas backup basis data (default 256 MiB)

Metrik: waktu tulis (diakhiri sync), waktu baca (cache dibuang bila root), waktu stat seluruh
berkas, waktu hapus, laju MB/s, dan jumlah inode. Tiap uji diulang --ulang kali dan diambil median.

Pemakaian (disarankan root agar cache dapat dibuang):
  sudo python3 bench_fs.py /mnt/tk4-ext4 --csv hasil/bench.csv
Catatan: semua "disk" adalah berkas pada disk fisik yang sama, jadi bandingkan SECARA RELATIF
antar sistem berkas, bukan sebagai kecepatan disk sebenarnya.
"""
import argparse
import os
import shutil
import statistics
import sys
import time


def buang_cache():
    try:
        os.sync()
        with open("/proc/sys/vm/drop_caches", "w") as f:
            f.write("3")
        return True
    except OSError:
        return False


def uji_kecil(dirp, n, kb):
    os.makedirs(dirp)
    blok = os.urandom(kb * 1024)
    t0 = time.perf_counter()
    for i in range(n):
        with open(os.path.join(dirp, f"img{i:05d}.bin"), "wb") as f:
            f.write(blok)
    os.sync()
    tulis = time.perf_counter() - t0

    # fsync per berkas pada 100 berkas pertama (beban yang menuntut durabilitas)
    sub = os.path.join(dirp, "_fsync")
    os.makedirs(sub)
    t0 = time.perf_counter()
    for i in range(100):
        with open(os.path.join(sub, f"f{i}.bin"), "wb") as f:
            f.write(blok)
            f.flush()
            os.fsync(f.fileno())
    fsync100 = time.perf_counter() - t0

    buang_cache()
    t0 = time.perf_counter()
    total = 0
    for i in range(n):
        with open(os.path.join(dirp, f"img{i:05d}.bin"), "rb") as f:
            total += len(f.read())
    baca = time.perf_counter() - t0

    t0 = time.perf_counter()
    for e in os.scandir(dirp):
        e.stat()
    stat = time.perf_counter() - t0

    t0 = time.perf_counter()
    shutil.rmtree(dirp)
    os.sync()
    hapus = time.perf_counter() - t0
    mb = n * kb / 1024
    return {"kecil_tulis_s": tulis, "kecil_tulis_MBps": mb / tulis, "kecil_fsync100_s": fsync100,
            "kecil_baca_s": baca, "kecil_baca_MBps": mb / baca, "kecil_stat_s": stat, "kecil_hapus_s": hapus}


def uji_besar(path, mb):
    blok = os.urandom(1024 * 1024)
    t0 = time.perf_counter()
    with open(path, "wb") as f:
        for _ in range(mb):
            f.write(blok)
        f.flush()
        os.fsync(f.fileno())
    tulis = time.perf_counter() - t0
    buang_cache()
    t0 = time.perf_counter()
    with open(path, "rb") as f:
        while f.read(1024 * 1024):
            pass
    baca = time.perf_counter() - t0
    os.remove(path)
    os.sync()
    return {"besar_tulis_MBps": mb / tulis, "besar_baca_MBps": mb / baca}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("mount")
    ap.add_argument("--kecil", type=int, default=1000, help="jumlah berkas kecil")
    ap.add_argument("--kb", type=int, default=128, help="ukuran tiap berkas kecil (KiB)")
    ap.add_argument("--besar", type=int, default=256, help="ukuran berkas besar (MiB)")
    ap.add_argument("--ulang", type=int, default=3)
    ap.add_argument("--csv")
    a = ap.parse_args()

    if not os.path.ismount(a.mount):
        sys.exit(f"{a.mount} bukan mount point. Jalankan siapkan_fs.sh pasang dulu.")
    sv = os.statvfs(a.mount)
    butuh_mb = a.kecil * a.kb / 1024 + a.besar + 50
    bebas_mb = sv.f_bavail * sv.f_frsize / 1024 / 1024
    if bebas_mb < butuh_mb:
        sys.exit(f"Ruang kosong {bebas_mb:.0f} MiB < kebutuhan {butuh_mb:.0f} MiB. Kurangi --besar/--kecil.")
    dibuang = buang_cache()
    fs = next((l.split()[2] for l in open("/proc/mounts") if l.split()[1] == a.mount), "?")
    print(f"== {a.mount} (fs={fs}) | {a.kecil} berkas x {a.kb} KiB, berkas besar {a.besar} MiB, "
          f"ulang {a.ulang}x | cache dibuang: {'ya' if dibuang else 'TIDAK (jalankan dengan sudo)'}")
    runs = []
    for i in range(a.ulang):
        r = uji_kecil(os.path.join(a.mount, "bench_kecil"), a.kecil, a.kb)
        r.update(uji_besar(os.path.join(a.mount, "bench_besar.bin"), a.besar))
        runs.append(r)
        print(f"   ulangan {i+1}/{a.ulang} selesai")
    med = {k: statistics.median(r[k] for r in runs) for k in runs[0]}
    med["inode_total"] = sv.f_files
    med["inode_bebas"] = sv.f_ffree
    for k, v in med.items():
        print(f"   {k:20s} {v:12.3f}" if isinstance(v, float) else f"   {k:20s} {v:12d}")
    if a.csv:
        baru = not os.path.exists(a.csv)
        os.makedirs(os.path.dirname(os.path.abspath(a.csv)), exist_ok=True)
        with open(a.csv, "a") as f:
            if baru:
                f.write("fs,mount," + ",".join(med) + "\n")
            f.write(f"{fs},{a.mount}," + ",".join(f"{v:.4f}" if isinstance(v, float) else str(v) for v in med.values()) + "\n")
        print(f"   -> ditambahkan ke {a.csv}")


if __name__ == "__main__":
    main()
