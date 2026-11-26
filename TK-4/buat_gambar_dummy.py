#!/usr/bin/env python3
"""buat_gambar_dummy.py - membuat gambar produk FIKTIF (PNG 200x200) untuk id produk toko-umkm.

Id produk sama dengan basis data toko: P001..P032 dan P999 (flash sale).
PNG valid dibuat dengan pustaka standar (zlib), isinya derau acak sehingga ukuran file
mirip foto produk yang sudah terkompresi (sekitar 120 KB per berkas).

Pemakaian:  python3 buat_gambar_dummy.py <folder_tujuan>
Juga menulis SHA256SUMS di folder tujuan (untuk uji integritas: sha256sum -c SHA256SUMS).
"""
import hashlib
import os
import struct
import sys
import zlib

W = H = 200


def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def png_acak(seed):
    rnd = hashlib.sha256(str(seed).encode()).digest()
    warna = rnd[0:3]
    baris = []
    for y in range(H):
        derau = os.urandom(W * 3)
        # campur warna dasar produk dengan derau agar terlihat berbeda per produk
        row = bytes((warna[i % 3] + derau[i]) % 256 for i in range(W * 3))
        baris.append(b"\x00" + row)
    raw = b"".join(baris)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    tujuan = sys.argv[1]
    os.makedirs(tujuan, exist_ok=True)
    ids = [f"P{n:03d}" for n in range(1, 33)] + ["P999"]
    sums = []
    total = 0
    for pid in ids:
        data = png_acak(pid)
        path = os.path.join(tujuan, f"{pid}.png")
        with open(path, "wb") as f:
            f.write(data)
        sums.append(f"{hashlib.sha256(data).hexdigest()}  {pid}.png")
        total += len(data)
    with open(os.path.join(tujuan, "SHA256SUMS"), "w") as f:
        f.write("\n".join(sums) + "\n")
    print(f"{len(ids)} gambar dibuat di {tujuan} (total {total/1024:.0f} KiB) + SHA256SUMS")


if __name__ == "__main__":
    main()
