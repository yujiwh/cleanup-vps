#!/usr/bin/env bash
# Smoke test: builds a fake root, checks dry-run deletes nothing,
# then checks --apply deletes only the whitelisted old files.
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

# Old whitelisted files: should be reported, then deleted on --apply.
echo old >"$ROOT/var/log/app.log.1.gz"
echo old >"$ROOT/tmp/stale.tmp"
echo cache >"$ROOT/var/cache/thumbnails/thumb.png"
# Recent and user files: must survive everything.
echo new >"$ROOT/var/log/app.log"
echo new >"$ROOT/tmp/fresh.tmp"
echo mine >"$ROOT/home/user/document.txt"

touch -d '10 days ago' "$ROOT/var/log/app.log.1.gz" "$ROOT/tmp/stale.tmp"

export CLEANUP_VPS_ROOT="$ROOT"

bash "$SCRIPT" >/dev/null || fail "dry-run exited nonzero"
[ -f "$ROOT/var/log/app.log.1.gz" ] || fail "dry-run deleted a rotated log"
[ -f "$ROOT/tmp/stale.tmp" ] || fail "dry-run deleted a tmp file"

bash "$SCRIPT" --apply --yes >/dev/null || fail "apply exited nonzero"
[ ! -e "$ROOT/var/log/app.log.1.gz" ] || fail "old rotated log not deleted"
[ ! -e "$ROOT/tmp/stale.tmp" ] || fail "old tmp file not deleted"
[ ! -e "$ROOT/var/cache/thumbnails/thumb.png" ] || fail "thumbnail cache not deleted"
[ -f "$ROOT/var/log/app.log" ] || fail "recent log was deleted"
[ -f "$ROOT/tmp/fresh.tmp" ] || fail "recent tmp file was deleted"
[ -f "$ROOT/home/user/document.txt" ] || fail "user data was touched"

bash "$SCRIPT" --help >/dev/null || fail "--help exited nonzero"
bash "$SCRIPT" --version >/dev/null || fail "--version exited nonzero"
bash "$SCRIPT" --days abc >/dev/null 2>&1 && fail "--days abc should fail"

echo "smoke test OK"
