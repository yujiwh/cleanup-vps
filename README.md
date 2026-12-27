# cleanup-vps

English version: [README.en.md](README.en.md)

Laporan dan pembersihan aman untuk VPS Ubuntu dan Debian.

Dry-run adalah bawaan. Tidak ada yang dihapus sampai kamu menjalankan
`--apply`, dan apply meminta konfirmasi kecuali kamu menambahkan `--yes`.
Hanya jalur daftar putih yang disentuh. Data pengguna tidak pernah
disentuh: tidak ada home directory, dokumen, database, web root, atau
berkas konfigurasi.

## Fitur

| Fitur | Laporan | Bersihkan | Catatan keamanan |
|---|:---:|:---:|---|
| Disk dan inode | Ya | Tidak | Folder sistem terbesar ikut ditampilkan |
| Cache apt | Ya | Ya | `autoremove` hanya dengan `--autoremove` |
| Journal systemd | Ya | Ya | Vacuum umur dan batas ukuran |
| Log rotasi lama | Ya | Ya | Hanya berkas rotasi melewati ambang hari |
| Tmp lama | Ya | Ya | Berkas dan folder kosong lama |
| Cache thumbnail dan fontconfig | Ya | Ya | Cache membangun dirinya lagi |
| Berkas besar | Ya | Tidak | Hanya jalur sistem, tidak dihapus otomatis |
| Layanan gagal | Ya | Tidak | Dari `systemctl --failed` |
| Update keamanan | Ya | Tidak | Daftar paket lokal, tidak memasang paket |
| Docker dangling | Ya | Ya | Hanya image dangling, bukan volume atau container |
| Snap nonaktif | Ya | Ya | Hanya revisi berstatus disabled |
| Kernel lama | Ya | Tidak | Selalu laporan saja |
| Menu interaktif | Ya | Ya | Apply tetap meminta konfirmasi |
| Mode noninteraktif | Ya | Ya | Apply wajib `--yes` |
| Konfigurasi | Ya | Ya | Parser aman, berkas tidak dieksekusi |
| Log bertanggal | Ya | Ya | Ditambahkan, tidak menimpa |
| Ringkasan JSON | Tidak | Ya | Untuk skrip dan pemantauan |

## Pasang dan pakai

```bash
git clone https://github.com/yujiwh/cleanup-vps.git
cd cleanup-vps
chmod +x cleanup-vps.sh

# Menu interaktif
./cleanup-vps.sh --menu

# Laporan lengkap, tidak menghapus apa pun
./cleanup-vps.sh report

# Dry-run pembersihan
./cleanup-vps.sh clean

# Bersihkan sungguhan, butuh root dan konfirmasi
sudo ./cleanup-vps.sh clean --apply
```

Tanpa argumen pada terminal manusia, menu dibuka. Pada cron, pipa, dan
skrip lain, perilaku bawaan tetap dry-run pembersihan.

## Menu

```text
cleanup-vps
  1  Laporan lengkap
  2  Laporan disk
  3  Berkas besar
  4  Layanan gagal
  5  Update keamanan
  6  Docker dangling
  7  Snap nonaktif
  8  Kernel lama, laporan saja
  9  Dry-run pembersihan
 10  Bersihkan sungguhan, minta konfirmasi
 11  Pengaturan aktif
  0  Keluar
```

## Perintah

| Perintah | Arti |
|---|---|
| `clean` | Bersihkan modul terpilih, bawaan dry-run |
| `report` | Laporan lengkap tanpa menghapus |
| `disk` | Disk, inode, folder sistem terbesar |
| `large` | Berkas besar pada jalur sistem |
| `services` | Layanan systemd yang gagal |
| `security` | Update keamanan dari daftar paket lokal |
| `docker` | Image Docker dangling |
| `snap` | Revisi Snap nonaktif |
| `kernels` | Kernel lama, laporan saja |
| `menu` | Menu interaktif |

## Opsi

| Opsi | Arti |
|---|---|
| `--apply` | Hapus sungguhan |
| `--yes` | Lewati konfirmasi |
| `--noninteractive` | Larang prompt dan menu |
| `--days N` | Ambang umur log dan tmp, bawaan 7 |
| `--journal-max SIZE` | Batas journal, bawaan `200M` |
| `--large-mb N` | Ambang berkas besar, bawaan 100 MB |
| `--top N` | Baris laporan teratas, bawaan 10 |
| `--only LIST` | Hanya modul tertentu |
| `--skip LIST` | Lewati modul tertentu |
| `--docker` | Sertakan image Docker dangling |
| `--snap` | Sertakan revisi Snap nonaktif |
| `--autoremove` | Sertakan apt autoremove saat apply |
| `--config FILE` | Baca konfigurasi |
| `--log FILE` | Tambahkan log bertanggal |
| `--json` | Ringkasan clean dalam JSON |
| `--quiet` | Hanya ringkasan |
| `--help` | Bantuan |
| `--version` | Versi |

Modul clean: `apt`, `journal`, `logs`, `tmp`, `cache`, `docker`, `snap`.

## Contoh

Laporan berkas besar di atas 500 MB:

```bash
./cleanup-vps.sh large --large-mb 500 --top 20
```

Hanya log dan tmp, ambang 14 hari:

```bash
sudo ./cleanup-vps.sh clean --apply --only logs,tmp --days 14
```

Terjadwal mingguan, noninteraktif, dengan log:

```bash
sudo ./cleanup-vps.sh clean --apply --yes --noninteractive \
  --days 14 --log /var/log/cleanup-vps.log
```

Docker dan Snap ikut dibersihkan sesudah konfirmasi:

```bash
sudo ./cleanup-vps.sh clean --apply --docker --snap
```

Ringkasan JSON untuk pemantauan:

```bash
./cleanup-vps.sh clean --json
```

## Konfigurasi

Salin contoh lalu sesuaikan:

```bash
cp cleanup-vps.conf.example cleanup-vps.conf
./cleanup-vps.sh report --config cleanup-vps.conf
```

Berkas konfigurasi dibaca sebagai data `KEY=VALUE`, tidak dieksekusi
sebagai skrip. Kunci yang tidak dikenal ditolak. Opsi baris perintah
mengalahkan nilai konfigurasi.

## Yang tidak pernah disentuh

- `/home`, data pengguna di `/root`, Downloads, dan dokumen.
- Database, web root, dan data aplikasi.
- Berkas konfigurasi dan layanan yang berjalan.
- Volume dan container Docker.
- Revisi Snap aktif.
- Kernel yang berjalan dan kernel lama. Kernel hanya dilaporkan.
- Berkas besar. Berkas besar hanya dilaporkan.

## Tes

```bash
bash tests/smoke.sh
```

Tes memakai root palsu dan memastikan dry-run tidak menghapus, apply
hanya menghapus daftar putih lama, data pengguna utuh, menu bantuan
jalan, konfigurasi terbaca, modul pilihan bekerja, dan JSON valid.

## Roadmap

- Laporan JSON lengkap untuk semua perintah laporan.
- Paket `.deb` dan halaman manual.
- Terjemahan bantuan bahasa Inggris.
- Laporan tren pemakaian disk dari log.
- Dukungan distribusi berbasis apt lain sesudah pengujian nyata.

## Lisensi

MIT. Lihat [LICENSE](LICENSE).
