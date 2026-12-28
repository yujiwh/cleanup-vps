# Changelog

## 2.1.0

- Detailed Docker size report: `docker system df`, total dangling
  image size, and `/var/lib/docker` size when present.
- Detailed Snap size report: size per disabled revision, their total,
  and `/var/lib/snapd/snaps` size when present.
- `--json` now works for every report command, not only `clean`.
  JSON includes disk use percent and a disk warning flag.
- Disk warning when `/` is over 90 percent used.
- Dry-run stays the default and user data is still untouched.

## 2.0.0

- Menu interaktif 11 pilihan dan perintah laporan terpisah.
- Laporan disk, inode, folder sistem terbesar, dan berkas besar.
- Laporan layanan gagal, update keamanan, Docker dangling, Snap
  nonaktif, dan kernel lama.
- Modul clean dapat dipilih dengan `--only` dan `--skip`.
- Docker hanya image dangling dan hanya dengan `--docker`.
- Snap hanya revisi nonaktif dan hanya dengan `--snap`.
- Apt autoremove menjadi pilihan eksplisit `--autoremove`.
- Mode noninteraktif, konfigurasi aman, log bertanggal, dan JSON.
- Kernel lama dan berkas besar selalu laporan saja.
- Tes asap diperluas untuk menu, konfigurasi, modul, dan JSON.

## 1.0.0

- Rilis awal cleanup-vps, ditulis ulang total dari cleanup.sh.
- Dry-run bawaan, `--apply` meminta konfirmasi, `--yes` untuk terjadwal.
- Hanya jalur daftar putih: cache apt, journal systemd, log rotasi,
  tmp lama, cache thumbnail dan fontconfig.
- Data pengguna tidak pernah disentuh.
- Opsi `--days`, `--docker`, `--log`, `--quiet`.
- Tes asap dengan root palsu di `tests/smoke.sh`.
