#!/usr/bin/env python3
"""kasir_pos.py - simulasi aplikasi kasir (POS) UMKM di Linux, dengan antrean OFFLINE.

Tujuan demonstrasi: perangkat kasir harus tetap bisa menjual saat internet putus, lalu menyinkronkan
transaksi setelah tersambung lagi. Hanya memakai pustaka standar Python (urllib, sqlite3).

Perintah:
  produk [--kategori K]              daftar produk (disimpan ke cache lokal; dipakai saat offline)
  jual ID_PRODUK JUMLAH [--pelanggan C0001]   catat penjualan (online -> langsung; offline -> antre)
  antrean                            daftar transaksi yang belum terkirim
  sinkron                            kirim ulang transaksi antrean
  laporan                            ringkasan transaksi lokal

Lingkungan:
  KASIR_API   alamat API  (default http://localhost/api ; mis. http://127.0.0.1:5000/api)
  KASIR_DIR   folder data lokal (default ~/.kasir)
Catatan: API toko mensyaratkan id_pelanggan yang ada; kasir memakai pelanggan umum C0001 secara bawaan.
Batasan: bila koneksi putus tepat setelah server memproses permintaan, pengiriman ulang dapat menggandakan
transaksi (API tidak punya kunci idempotensi); hal ini perlu dibahas sebagai risiko pada laporan.
"""
import argparse
import json
import os
import sqlite3
import sys
import urllib.error
import urllib.request
from datetime import datetime

API = os.environ.get("KASIR_API", "http://localhost/api").rstrip("/")
DIR = os.path.expanduser(os.environ.get("KASIR_DIR", "~/.kasir"))
TIMEOUT = 3


def db():
    os.makedirs(DIR, mode=0o700, exist_ok=True)
    con = sqlite3.connect(os.path.join(DIR, "kasir.db"))
    con.row_factory = sqlite3.Row
    con.executescript("""
    CREATE TABLE IF NOT EXISTS katalog (id_produk TEXT PRIMARY KEY, nama TEXT, harga INTEGER, stok INTEGER, diperbarui TEXT);
    CREATE TABLE IF NOT EXISTS transaksi (id INTEGER PRIMARY KEY AUTOINCREMENT, waktu TEXT, id_produk TEXT, jumlah INTEGER,
        id_pelanggan TEXT, status TEXT, id_pesanan INTEGER, catatan TEXT);
    """)
    return con


def panggil(metode, path, data=None):
    """kembalikan (kode_http, json) ; lempar ConnectionError bila jaringan/server tak terjangkau"""
    req = urllib.request.Request(API + path, method=metode,
                                 data=json.dumps(data).encode() if data is not None else None,
                                 headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:           # server menjawab dengan kode galat (404, 409, ...)
        try:
            return e.code, json.loads(e.read() or b"{}")
        except ValueError:
            return e.code, {}
    except (urllib.error.URLError, OSError, TimeoutError) as e:
        raise ConnectionError(str(e))


def rp(n):
    return "Rp" + f"{n:,}".replace(",", ".")


def cmd_produk(a):
    con = db()
    path = "/produk" + (f"?kategori={a.kategori}" if a.kategori else "")
    try:
        kode, data = panggil("GET", path)
        sumber = "ONLINE"
        if kode == 200:
            with con:
                for p in data:
                    con.execute("INSERT OR REPLACE INTO katalog VALUES (?,?,?,?,?)",
                                (p["id_produk"], p["nama"], p["harga"], p["stok"], datetime.now().isoformat(timespec="seconds")))
    except ConnectionError:
        sumber = "OFFLINE (dari cache lokal)"
        q = "SELECT * FROM katalog" + (" WHERE 0" if a.kategori else "")
        data = [dict(r) for r in con.execute(q)]
        if a.kategori:
            print("Filter kategori tidak tersedia saat offline.")
    print(f"Sumber data: {sumber} | {len(data)} produk")
    print(f"{'ID':6} {'Nama':40} {'Harga':>12} {'Stok':>5}")
    for p in data[:15]:
        print(f"{p['id_produk']:6} {p['nama'][:40]:40} {rp(p['harga']):>12} {p['stok']:>5}")
    if len(data) > 15:
        print(f"... {len(data) - 15} produk lain")


def kirim_transaksi(con, row):
    """kembalikan status akhir: terkirim | ditolak | antre"""
    try:
        kode, data = panggil("POST", "/checkout", {"id_pelanggan": row["id_pelanggan"], "id_produk": row["id_produk"],
                                                    "jumlah": row["jumlah"]})
    except ConnectionError as e:
        with con:
            con.execute("UPDATE transaksi SET status='antre', catatan=? WHERE id=?", (f"jaringan: {e}"[:120], row["id"]))
        return "antre"
    if kode == 201:
        with con:
            con.execute("UPDATE transaksi SET status='terkirim', id_pesanan=?, catatan='' WHERE id=?", (data.get("id_pesanan"), row["id"]))
        return "terkirim"
    with con:
        con.execute("UPDATE transaksi SET status='ditolak', catatan=? WHERE id=?", (f"HTTP {kode}: {data.get('galat', '')}", row["id"]))
    return "ditolak"


def cmd_jual(a):
    con = db()
    prod = con.execute("SELECT * FROM katalog WHERE id_produk=?", (a.id_produk,)).fetchone()
    if prod is None:
        try:
            kode, p = panggil("GET", f"/produk?id={a.id_produk}")
            if kode != 200:
                sys.exit(f"Produk {a.id_produk} tidak ditemukan.")
            prod = {"nama": p["nama"], "harga": p["harga"]}
        except ConnectionError:
            sys.exit("Produk belum ada di cache dan server tidak terjangkau. Jalankan 'produk' saat online dulu.")
    with con:
        cur = con.execute("INSERT INTO transaksi (waktu,id_produk,jumlah,id_pelanggan,status) VALUES (?,?,?,?,'baru')",
                          (datetime.now().isoformat(timespec="seconds"), a.id_produk, a.jumlah, a.pelanggan))
    row = con.execute("SELECT * FROM transaksi WHERE id=?", (cur.lastrowid,)).fetchone()
    status = kirim_transaksi(con, row)
    row = con.execute("SELECT * FROM transaksi WHERE id=?", (cur.lastrowid,)).fetchone()
    print("=" * 38 + "\n        STRUK PENJUALAN\n" + "=" * 38)
    print(f"No lokal : {row['id']}\nWaktu    : {row['waktu']}\nBarang   : {prod['nama']}")
    print(f"Jumlah   : {a.jumlah} x {rp(prod['harga'])}\nTotal    : {rp(prod['harga'] * a.jumlah)}")
    ket = {"terkirim": f"TERKIRIM (pesanan server #{row['id_pesanan']})",
           "antre": "TERSIMPAN OFFLINE, menunggu sinkron",
           "ditolak": f"DITOLAK SERVER ({row['catatan']})"}[status]
    print(f"Status   : {ket}\n" + "=" * 38)
    sys.exit(0 if status != "ditolak" else 2)


def cmd_antrean(a):
    con = db()
    rows = con.execute("SELECT * FROM transaksi WHERE status='antre' ORDER BY id").fetchall()
    print(f"Antrean offline: {len(rows)} transaksi")
    for r in rows:
        print(f"  #{r['id']} {r['waktu']} {r['id_produk']} x{r['jumlah']} pelanggan={r['id_pelanggan']}")


def cmd_sinkron(a):
    con = db()
    rows = con.execute("SELECT * FROM transaksi WHERE status='antre' ORDER BY id").fetchall()
    if not rows:
        print("Tidak ada transaksi di antrean.")
        return
    hasil = {"terkirim": 0, "ditolak": 0, "antre": 0}
    for r in rows:
        s = kirim_transaksi(con, r)
        hasil[s] += 1
        print(f"  #{r['id']} {r['id_produk']} x{r['jumlah']} -> {s}")
        if s == "antre":          # jaringan masih putus: berhenti, sisanya tetap antre
            break
    print(f"Sinkron selesai: {hasil['terkirim']} terkirim, {hasil['ditolak']} ditolak, "
          f"{len(rows) - hasil['terkirim'] - hasil['ditolak']} masih antre")


def cmd_laporan(a):
    con = db()
    print(f"{'Status':10} {'Jumlah transaksi':>17}")
    for r in con.execute("SELECT status, COUNT(*) n FROM transaksi GROUP BY status"):
        print(f"{r['status']:10} {r['n']:>17}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sp = ap.add_subparsers(dest="cmd", required=True)
    p = sp.add_parser("produk"); p.add_argument("--kategori"); p.set_defaults(f=cmd_produk)
    p = sp.add_parser("jual"); p.add_argument("id_produk"); p.add_argument("jumlah", type=int)
    p.add_argument("--pelanggan", default="C0001"); p.set_defaults(f=cmd_jual)
    sp.add_parser("antrean").set_defaults(f=cmd_antrean)
    sp.add_parser("sinkron").set_defaults(f=cmd_sinkron)
    sp.add_parser("laporan").set_defaults(f=cmd_laporan)
    a = ap.parse_args()
    if getattr(a, "jumlah", 1) < 1:
        sys.exit("Jumlah harus >= 1")
    a.f(a)


if __name__ == "__main__":
    main()
