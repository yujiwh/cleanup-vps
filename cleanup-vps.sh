#!/usr/bin/env bash
# cleanup-vps: safe cleanup for Ubuntu/Debian VPS.
# Dry-run is the default. Nothing is deleted without --apply.
# Only whitelisted cache, journal, rotated-log, and old-tmp paths are touched.
# User data is never touched: no home directories, documents, databases,
# web roots, or configuration files.
set -uo pipefail

VERSION="1.0.0"
APPLY=false
ASSUME_YES=false
INCLUDE_DOCKER=false
QUIET=false
DAYS=7
LOG_FILE=""
TOTAL_KB=0

# Optional root prefix, mainly for tests and chroots. Empty means "/".
ROOT="${CLEANUP_VPS_ROOT:-}"
if [ "$ROOT" = "/" ]; then
  ROOT=""
fi

usage() {
  cat <<'EOF'
Usage: cleanup-vps.sh [options]

Safe cleanup for Ubuntu/Debian VPS. Dry-run by default: nothing is
deleted until you pass --apply, and --apply asks for confirmation
unless you also pass --yes.

Options:
  --apply        Actually delete. Without this flag, only report.
  --yes          Skip the confirmation prompt (only with --apply).
  --days N       Age threshold in days for logs and tmp files (default: 7).
  --docker       Also prune unused Docker images and build cache.
  --log FILE     Append a plain log to FILE.
  --quiet        Only print the summary line.
  --help         Show this help.
  --version      Show version.

What it cleans:
  - apt package cache, plus orphaned packages (autoremove, apply only)
  - systemd journal older than --days, capped at 200M
  - rotated log files in /var/log (*.gz, *.1, *.old) older than --days
  - files in /tmp and /var/tmp older than --days
  - thumbnail and fontconfig caches under /var/cache

What it never touches:
  - /home and /root user data, Downloads, documents
  - databases, web roots, application data
  - configuration files, running services, kernels in use
EOF
}

die() {
  printf 'Error: %s\n' "$1" >&2
  exit 1
}

log() {
  if ! $QUIET; then
    printf '%s\n' "$1"
  fi
  if [ -n "$LOG_FILE" ]; then
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >>"$LOG_FILE"
  fi
}

summary() {
  printf '%s\n' "$1"
  if [ -n "$LOG_FILE" ]; then
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >>"$LOG_FILE"
  fi
}

human() {
  awk -v kb="$1" 'BEGIN {
    if (kb >= 1048576) printf "%.2f GB", kb / 1048576;
    else if (kb >= 1024) printf "%.1f MB", kb / 1024;
    else printf "%d KB", kb;
  }'
}

# Total size in KB of the given paths. Missing paths count as 0.
size_kb() {
  local total=0 path kb
  for path in "$@"; do
    if [ -e "$path" ]; then
      kb=$(du -sk "$path" 2>/dev/null | awk '{print $1}')
      total=$((total + ${kb:-0}))
    fi
  done
  printf '%s\n' "$total"
}

# Size in KB of files under $1 older than $DAYS days matching the
# remaining find name patterns. No patterns means all files.
old_files_kb() {
  local dir="$1"
  shift
  if [ ! -d "$dir" ]; then
    printf '0\n'
    return
  fi
  if [ $# -gt 0 ]; then
    find "$dir" -type f "$@" -mtime +"$DAYS" -printf '%s\n' 2>/dev/null
  else
    find "$dir" -type f -mtime +"$DAYS" -printf '%s\n' 2>/dev/null
  fi | awk '{s += $1} END {printf "%d\n", (s + 1023) / 1024}'
}

# Delete files under $1 older than $DAYS days matching the remaining
# find name patterns. No patterns means all files.
delete_old_files() {
  local dir="$1"
  shift
  [ -d "$dir" ] || return 0
  if [ $# -gt 0 ]; then
    find "$dir" -type f "$@" -mtime +"$DAYS" -delete 2>/dev/null
  else
    find "$dir" -type f -mtime +"$DAYS" -delete 2>/dev/null
  fi
  return 0
}

report_step() {
  # report_step NAME KB
  TOTAL_KB=$((TOTAL_KB + $2))
  if $APPLY; then
    log "  cleaned: $1 ($(human "$2"))"
  else
    log "  would clean: $1 ($(human "$2"))"
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --apply) APPLY=true; shift ;;
    --yes) ASSUME_YES=true; shift ;;
    --docker) INCLUDE_DOCKER=true; shift ;;
    --quiet) QUIET=true; shift ;;
    --days)
      [ $# -lt 2 ] && die "--days needs a number"
      DAYS="$2"
      shift 2
      ;;
    --log)
      [ $# -lt 2 ] && die "--log needs a file path"
      LOG_FILE="$2"
      shift 2
      ;;
    --help | -h) usage; exit 0 ;;
    --version) echo "cleanup-vps $VERSION"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

case "$DAYS" in
  '' | *[!0-9]*) die "--days must be a non-negative integer" ;;
esac

if [ -n "$ROOT" ]; then
  case "$ROOT" in
    /*) ;;
    *) die "CLEANUP_VPS_ROOT must be an absolute path" ;;
  esac
fi

if [ -n "$LOG_FILE" ]; then
  : >>"$LOG_FILE" 2>/dev/null || die "cannot write log file: $LOG_FILE"
fi

# Real deletions on a live system need root. A prefixed root (tests,
# chroots) only ever touches files under that prefix.
if $APPLY && [ -z "$ROOT" ] && [ "$EUID" -ne 0 ]; then
  die "--apply needs root. Dry-run works without root."
fi

if $APPLY && ! $ASSUME_YES; then
  printf 'This will delete apt cache, journal entries older than %s days,\n' "$DAYS"
  printf 'rotated logs, old tmp files, and thumbnail/font caches.\n'
  printf 'User data is not touched. Continue? [y/N] '
  read -r answer
  case "$answer" in
    y | Y | yes | YES) ;;
    *) echo "Cancelled. Nothing deleted."; exit 0 ;;
  esac
fi

if $APPLY; then
  log "cleanup-vps $VERSION: APPLY mode (days=$DAYS)"
else
  log "cleanup-vps $VERSION: dry-run, nothing will be deleted. Use --apply to clean."
fi

# 1. apt cache. Skipped under a root prefix: apt belongs to the host.
if [ -z "$ROOT" ] && command -v apt-get >/dev/null 2>&1; then
  kb=$(size_kb /var/cache/apt/archives)
  if $APPLY; then
    apt-get clean >/dev/null 2>&1 || true
    apt-get autoremove -y >/dev/null 2>&1 || true
    log "  note: orphaned packages removed with autoremove (not counted above)"
  fi
  report_step "apt cache" "$kb"
fi

# 2. systemd journal. Skipped under a root prefix for the same reason.
if [ -z "$ROOT" ] && command -v journalctl >/dev/null 2>&1; then
  kb=$(size_kb /var/log/journal)
  if $APPLY; then
    journalctl --vacuum-time="${DAYS}d" --vacuum-size=200M >/dev/null 2>&1 || true
  fi
  report_step "systemd journal (vacuum to ${DAYS}d / 200M)" "$kb"
fi

# 3. Rotated logs older than the threshold.
log_dir="$ROOT/var/log"
kb=$(old_files_kb "$log_dir" \( -name '*.gz' -o -name '*.1' -o -name '*.old' \))
if $APPLY; then
  delete_old_files "$log_dir" \( -name '*.gz' -o -name '*.1' -o -name '*.old' \)
fi
report_step "rotated logs older than ${DAYS}d" "$kb"

# 4. Old tmp files. Files only, then directories left empty.
kb=0
for tmp_dir in "$ROOT/tmp" "$ROOT/var/tmp"; do
  part=$(old_files_kb "$tmp_dir")
  kb=$((kb + part))
done
if $APPLY; then
  for tmp_dir in "$ROOT/tmp" "$ROOT/var/tmp"; do
    delete_old_files "$tmp_dir"
    if [ -d "$tmp_dir" ]; then
      find "$tmp_dir" -mindepth 1 -type d -empty -mtime +"$DAYS" -delete 2>/dev/null || true
    fi
  done
fi
report_step "tmp files older than ${DAYS}d" "$kb"

# 5. Thumbnail and fontconfig caches. Contents only; the directories
# themselves stay, and both caches rebuild themselves.
kb=$(size_kb "$ROOT/var/cache/thumbnails" "$ROOT/var/cache/fontconfig")
if $APPLY; then
  for cache_dir in "$ROOT/var/cache/thumbnails" "$ROOT/var/cache/fontconfig"; do
    if [ -d "$cache_dir" ]; then
      find "$cache_dir" -type f -delete 2>/dev/null || true
      find "$cache_dir" -mindepth 1 -type d -empty -delete 2>/dev/null || true
    fi
  done
fi
report_step "thumbnail and fontconfig caches" "$kb"

# 6. Docker, only when explicitly requested.
if $INCLUDE_DOCKER && [ -z "$ROOT" ]; then
  if command -v docker >/dev/null 2>&1; then
    if $APPLY; then
      docker image prune -af >/dev/null 2>&1 || true
      docker builder prune -af >/dev/null 2>&1 || true
      log "  cleaned: unused Docker images and build cache (size not counted)"
    else
      log "  would clean: unused Docker images and build cache (size not counted)"
    fi
  else
    log "  skipped: docker not found"
  fi
fi

if $APPLY; then
  summary "Done. Freed about $(human "$TOTAL_KB") (estimate, before autoremove and Docker)."
else
  summary "Dry-run done. About $(human "$TOTAL_KB") could be freed. Run with --apply to clean."
fi
