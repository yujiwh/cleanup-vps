# Changelog

## 1.0.0

- Rilis awal cleanup-vps, ditulis ulang total dari cleanup.sh.
- Dry-run bawaan, `--apply` meminta konfirmasi, `--yes` untuk terjadwal.
- Hanya jalur daftar putih: cache apt, journal systemd, log rotasi,
  tmp lama, cache thumbnail dan fontconfig.
- Data pengguna tidak pernah disentuh.
- Opsi `--days`, `--docker`, `--log`, `--quiet`.
- Tes asap dengan root palsu di `tests/smoke.sh`.
