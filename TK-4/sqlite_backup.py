#!/usr/bin/env python3
"""sqlite_backup.py - alat bantu backup SQLite memakai API backup resmi (konsisten walau ada penulisan).

  python3 sqlite_backup.py backup SUMBER TUJUAN   # salin konsisten + PRAGMA integrity_check
  python3 sqlite_backup.py cek DB                  # integrity_check + jumlah baris tabel
  python3 sqlite_backup.py banding DB1 DB2         # bandingkan jumlah baris tabel
"""
import sqlite3
import sys

TABEL = ("produk", "pelanggan", "pesanan")


def hitung(path):
    con = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    try:
        ok = con.execute("PRAGMA integrity_check").fetchone()[0]
        n = {t: con.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0] for t in TABEL}
        stok = con.execute("SELECT stok FROM produk WHERE id_produk='P999'").fetchone()
        n["stok_P999"] = stok[0] if stok else None
    finally:
        con.close()
    return ok, n


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    cmd = sys.argv[1]
    if cmd == "backup":
        src = sqlite3.connect(f"file:{sys.argv[2]}?mode=ro", uri=True)
        dst = sqlite3.connect(sys.argv[3])
        with dst:
            src.backup(dst)
        src.close(); dst.close()
        ok, n = hitung(sys.argv[3])
        print(f"backup -> {sys.argv[3]} | integrity_check: {ok} | {n}")
        sys.exit(0 if ok == "ok" else 1)
    if cmd == "cek":
        ok, n = hitung(sys.argv[2])
        print(f"{sys.argv[2]} | integrity_check: {ok} | {n}")
        sys.exit(0 if ok == "ok" else 1)
    if cmd == "banding":
        a, b = hitung(sys.argv[2]), hitung(sys.argv[3])
        sama = a == b
        print(f"A: {a}\nB: {b}\nHasil: {'SAMA' if sama else 'BERBEDA'}")
        sys.exit(0 if sama else 2)
    sys.exit(__doc__)


if __name__ == "__main__":
    main()
