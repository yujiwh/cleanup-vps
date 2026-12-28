#!/usr/bin/env bash
# Tes asap cleanup-vps dengan root palsu.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
SCRIPT="$PWD/cleanup-vps.sh"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

mkdir -p "$ROOT/var/log" "$ROOT/tmp" "$ROOT/var/tmp" \
  "$ROOT/var/cache/thumbnails" "$ROOT/var/cache/fontconfig" "$ROOT/home/user"

echo old >"$ROOT/var/log/app.log.1.gz"
echo old >"$ROOT/tmp/stale.tmp"
echo cache >"$ROOT/var/cache/thumbnails/thumb.png"
echo new >"$ROOT/var/log/app.log"
echo new >"$ROOT/tmp/fresh.tmp"
echo mine >"$ROOT/home/user/document.txt"
touch -d '10 days ago' "$ROOT/var/log/app.log.1.gz" "$ROOT/tmp/stale.tmp"

export CLEANUP_VPS_ROOT="$ROOT"

bash -n "$SCRIPT" || fail "sintaks bash gagal"
bash "$SCRIPT" --help | grep -q 'Menu interaktif' || fail "bantuan menu tidak ada"
bash "$SCRIPT" --version | grep -q 'cleanup-vps 2.1.0' || fail "versi salah"
bash "$SCRIPT" --days abc >/dev/null 2>&1 && fail "--days abc harus gagal"
bash "$SCRIPT" clean --only tidakada >/dev/null 2>&1 && fail "modul asing harus gagal"

bash "$SCRIPT" report >/dev/null || fail "report gagal"
[ -f "$ROOT/var/log/app.log.1.gz" ] || fail "report menghapus log"
[ -f "$ROOT/tmp/stale.tmp" ] || fail "report menghapus tmp"

bash "$SCRIPT" clean --json >"$ROOT/out.json" || fail "json gagal"
python3 -m json.tool "$ROOT/out.json" >/dev/null || fail "json tidak valid"

for cmd in report disk docker snap; do
  bash "$SCRIPT" "$cmd" --json >"$ROOT/$cmd.json" || fail "json $cmd gagal"
  python3 -m json.tool "$ROOT/$cmd.json" >/dev/null || fail "json $cmd tidak valid"
  grep -q '"disk_warning"' "$ROOT/$cmd.json" || fail "json $cmd tanpa disk_warning"
done

printf 'DAYS=7\nTOP=5\n' >"$ROOT/test.conf"
bash "$SCRIPT" clean --config "$ROOT/test.conf" --only logs >/dev/null ||
  fail "konfigurasi atau only gagal"
[ -f "$ROOT/var/log/app.log.1.gz" ] || fail "dry-run only menghapus log"

if command -v script >/dev/null 2>&1; then
  printf '11\n0\n' | script -qec "bash '$SCRIPT' --menu" /dev/null |
    grep -q 'Pengaturan aktif' || fail "menu interaktif gagal"
fi

bash "$SCRIPT" clean --apply --yes --noninteractive >/dev/null ||
  fail "apply gagal"
[ ! -e "$ROOT/var/log/app.log.1.gz" ] || fail "log rotasi lama tidak dihapus"
[ ! -e "$ROOT/tmp/stale.tmp" ] || fail "tmp lama tidak dihapus"
[ ! -e "$ROOT/var/cache/thumbnails/thumb.png" ] || fail "cache thumbnail tidak dihapus"
[ -f "$ROOT/var/log/app.log" ] || fail "log baru ikut terhapus"
[ -f "$ROOT/tmp/fresh.tmp" ] || fail "tmp baru ikut terhapus"
[ -f "$ROOT/home/user/document.txt" ] || fail "data pengguna disentuh"

bash "$SCRIPT" clean --apply --noninteractive >/dev/null 2>&1 &&
  fail "apply noninteraktif tanpa yes harus gagal"

echo "smoke test OK"
