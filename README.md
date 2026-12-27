# cleanup-vps

Pembersih VPS Ubuntu/Debian yang aman. Dry-run adalah bawaan: tidak ada
yang dihapus sampai kamu menjalankan `--apply`, dan `--apply` meminta
konfirmasi dulu kecuali kamu menambahkan `--yes`.

Hanya jalur cache, journal, log rotasi, dan tmp lama yang masuk daftar
putih yang disentuh. Data pengguna tidak pernah disentuh: tidak ada home
directory, dokumen, database, web root, atau berkas konfigurasi.

## Pakai

```bash
git clone https://github.com/yujiwh/cleanup-vps.git
cd cleanup-vps
chmod +x cleanup-vps.sh

# Lihat dulu apa yang akan dibersihkan (tidak menghapus apa pun)
./cleanup-vps.sh

# Bersihkan sungguhan (butuh root, minta konfirmasi)
sudo ./cleanup-vps.sh --apply
```

## Opsi

| Opsi | Arti |
|---|---|
| `--apply` | Hapus sungguhan. Tanpa ini hanya laporan. |
| `--yes` | Lewati konfirmasi (hanya bersama `--apply`). |
| `--days N` | Ambang umur hari untuk log dan tmp (bawaan: 7). |
| `--docker` | Ikut prune image dan build cache Docker yang tidak terpakai. |
| `--log FILE` | Tambahkan log polos ke FILE. |
| `--quiet` | Hanya tampilkan baris ringkasan. |
| `--help` | Bantuan. |
| `--version` | Versi. |

Contoh terjadwal mingguan dengan log:

```bash
sudo ./cleanup-vps.sh --apply --yes --days 14 --log /var/log/cleanup-vps.log
```

## Yang dibersihkan

- Cache paket apt, plus paket yatim (`autoremove`, hanya saat `--apply`)
- Journal systemd lebih tua dari `--days`, dibatasi 200M
- Log rotasi di `/var/log` (`*.gz`, `*.1`, `*.old`) lebih tua dari `--days`
- Berkas di `/tmp` dan `/var/tmp` lebih tua dari `--days`
- Cache thumbnail dan fontconfig di `/var/cache`
- Image dan build cache Docker yang tidak terpakai, hanya bila `--docker`

## Yang tidak pernah disentuh

- `/home` dan data pengguna di `/root`, Downloads, dokumen
- Database, web root, data aplikasi
- Berkas konfigurasi, layanan yang berjalan, kernel yang sedang dipakai

## Tes

```bash
bash tests/smoke.sh
```

Tes membangun root palsu di folder sementara, memastikan dry-run tidak
menghapus apa pun, lalu memastikan `--apply` hanya menghapus berkas lama
yang masuk daftar putih dan data pengguna tetap utuh.

## Lisensi

MIT. Lihat [LICENSE](LICENSE).
