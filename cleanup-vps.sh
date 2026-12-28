#!/usr/bin/env bash
# cleanup-vps: laporan dan pembersihan aman untuk VPS Ubuntu/Debian.
# Dry-run adalah bawaan. Tidak ada yang dihapus tanpa --apply.
# Hanya jalur daftar putih yang disentuh. Data pengguna tidak disentuh:
# tidak ada home directory, dokumen, database, web root, atau konfigurasi.
set -uo pipefail

VERSION="2.1.0"
APPLY=false
ASSUME_YES=false
NONINTERACTIVE=false
INCLUDE_DOCKER=false
INCLUDE_SNAP=false
AUTOREMOVE=false
QUIET=false
JSON=false
DAYS=7
JOURNAL_MAX="200M"
LARGE_MB=100
TOP=10
LOG_FILE=""
CONFIG_FILE=""
ONLY=""
SKIP=""
TOTAL_KB=0
ACTION="clean"
JSON_LINES=()

# Awalan root opsional untuk tes dan chroot. Kosong berarti sistem asli.
ROOT="${CLEANUP_VPS_ROOT:-}"
if [ "$ROOT" = "/" ]; then
  ROOT=""
fi

usage() {
  cat <<'EOF'
cleanup-vps: laporan dan pembersihan aman VPS Ubuntu/Debian

Penggunaan:
  cleanup-vps.sh [perintah] [opsi]
  cleanup-vps.sh --menu

Perintah:
  clean              Bersihkan modul terpilih. Bawaan dry-run.
  report             Laporan lengkap tanpa menghapus apa pun.
  disk               Laporan disk dan inode.
  large              Cari berkas besar di jalur sistem.
  services           Laporan layanan systemd yang gagal.
  security           Laporan update keamanan yang tersedia.
  docker             Laporan image Docker dangling.
  snap               Laporan revisi Snap nonaktif.
  kernels            Laporan kernel lama. Hanya laporan.
  menu               Menu interaktif.

Opsi:
  --apply            Hapus sungguhan. Tanpa ini hanya dry-run.
  --yes              Lewati konfirmasi. Wajib untuk apply noninteraktif.
  --noninteractive   Larang prompt dan menu.
  --days N           Umur minimum log dan tmp dalam hari. Bawaan 7.
  --journal-max SIZE Batas journal sesudah vacuum. Bawaan 200M.
  --large-mb N       Ambang berkas besar dalam MB. Bawaan 100.
  --top N            Jumlah baris laporan teratas. Bawaan 10.
  --only LIST        Modul clean: apt,journal,logs,tmp,cache,docker,snap.
  --skip LIST        Lewati modul clean tertentu.
  --docker           Sertakan image Docker dangling.
  --snap             Sertakan revisi Snap nonaktif.
  --autoremove       Sertakan apt autoremove saat apply.
  --config FILE      Baca konfigurasi aman format KEY=VALUE.
  --log FILE         Tambahkan log bertanggal ke FILE.
  --json             Keluaran JSON untuk clean dan semua laporan.
  --quiet            Hanya tampilkan ringkasan.
  --help, -h         Bantuan ini.
  --version          Versi.

Contoh:
  ./cleanup-vps.sh report
  ./cleanup-vps.sh --menu
  sudo ./cleanup-vps.sh clean --apply
  sudo ./cleanup-vps.sh clean --apply --yes --noninteractive --days 14
  ./cleanup-vps.sh large --large-mb 500 --top 20

Keamanan:
  Dry-run bawaan. Apply meminta konfirmasi kecuali --yes.
  Docker hanya image dangling, bukan volume atau container.
  Snap hanya revisi nonaktif. Kernel lama hanya dilaporkan.
  Data pengguna, database, web root, dan konfigurasi tidak disentuh.
EOF
}

die() {
  printf 'Error: %s\n' "$1" >&2
  exit 1
}

log() {
  if $JSON; then
    JSON_LINES+=("$1")
  elif ! $QUIET; then
    printf '%s\n' "$1"
  fi
  if [ -n "$LOG_FILE" ]; then
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >>"$LOG_FILE"
  fi
}

summary() {
  if $JSON; then
    JSON_LINES+=("$1")
  else
    printf '%s\n' "$1"
  fi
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

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n\r\t' '   '
}

disk_use_percent() {
  [ -n "$ROOT" ] && return 0
  df -P / 2>/dev/null | awk 'NR == 2 {gsub(/%/, "", $5); print $5}'
}

print_json_report() {
  local pct warn=false first=true line
  pct=$(disk_use_percent)
  [ -n "$pct" ] && [ "$pct" -gt 90 ] 2>/dev/null && warn=true
  printf '{"version":"%s","action":"%s","disk_use_percent":%s,"disk_warning":%s,"lines":[' \
    "$VERSION" "$ACTION" "${pct:-null}" "$warn"
  for line in "${JSON_LINES[@]}"; do
    $first || printf ','
    first=false
    printf '"%s"' "$(json_escape "$line")"
  done
  printf ']}\n'
}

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
  TOTAL_KB=$((TOTAL_KB + $2))
  if $APPLY; then
    log "  dibersihkan: $1 ($(human "$2"))"
  else
    log "  akan dibersihkan: $1 ($(human "$2"))"
  fi
}

module_enabled() {
  local module="$1"
  if [ -n "$ONLY" ]; then
    case ",$ONLY," in
      *",$module,"*) ;;
      *) return 1 ;;
    esac
  fi
  if [ -n "$SKIP" ]; then
    case ",$SKIP," in
      *",$module,"*) return 1 ;;
    esac
  fi
  return 0
}

validate_modules() {
  local list="$1" item old_ifs
  [ -z "$list" ] && return 0
  old_ifs="$IFS"
  IFS=','
  for item in $list; do
    case "$item" in
      apt|journal|logs|tmp|cache|docker|snap) ;;
      *) IFS="$old_ifs"; die "modul tidak dikenal: $item" ;;
    esac
  done
  IFS="$old_ifs"
}

load_config() {
  local file="$1" line key value
  [ -f "$file" ] || die "berkas konfigurasi tidak ditemukan: $file"
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      ''|'#'*) continue ;;
    esac
    case "$line" in
      *=*) ;;
      *) die "baris konfigurasi tidak valid: $line" ;;
    esac
    key="${line%%=*}"
    value="${line#*=}"
    value="${value%\"}"
    value="${value#\"}"
    value="${value%\'}"
    value="${value#\'}"
    case "$key" in
      DAYS) DAYS="$value" ;;
      JOURNAL_MAX) JOURNAL_MAX="$value" ;;
      LARGE_MB) LARGE_MB="$value" ;;
      TOP) TOP="$value" ;;
      LOG_FILE) LOG_FILE="$value" ;;
      INCLUDE_DOCKER) INCLUDE_DOCKER="$value" ;;
      INCLUDE_SNAP) INCLUDE_SNAP="$value" ;;
      AUTOREMOVE) AUTOREMOVE="$value" ;;
      QUIET) QUIET="$value" ;;
      *) die "kunci konfigurasi tidak dikenal: $key" ;;
    esac
  done <"$file"
}

normalize_bool() {
  case "$1" in
    true|yes|1) printf 'true\n' ;;
    false|no|0) printf 'false\n' ;;
    *) die "nilai boolean tidak valid: $1" ;;
  esac
}

section() {
  log ""
  log "== $1 =="
}

disk_report() {
  section "Disk"
  if [ -n "$ROOT" ]; then
    log "Root tes: $ROOT ($(human "$(size_kb "$ROOT")"))"
    return 0
  fi
  df -hP / 2>/dev/null | while IFS= read -r line; do log "$line"; done
  local pct
  pct=$(disk_use_percent)
  if [ -n "$pct" ] && [ "$pct" -gt 90 ] 2>/dev/null; then
    log "  PERINGATAN: disk / terpakai ${pct}% (di atas 90%). Segera bebaskan ruang."
  fi
  section "Inode"
  df -iP / 2>/dev/null | while IFS= read -r line; do log "$line"; done
  section "Folder sistem terbesar"
  du -x -d 1 -k /var /opt /usr/local 2>/dev/null | sort -nr | head -n "$TOP" |
    while read -r kb path; do
      [ -n "${path:-}" ] && log "  $(human "$kb")  $path"
    done
}

large_report() {
  local found=0 path kb
  section "Berkas besar di atas ${LARGE_MB} MB"
  for path in "$ROOT/var/log" "$ROOT/var/cache" "$ROOT/opt" "$ROOT/tmp" "$ROOT/var/tmp"; do
    [ -d "$path" ] || continue
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      found=1
      kb=$(printf '%s\n' "$line" | awk '{print int($1 / 1024)}')
      log "  $(human "$kb")  ${line#* }"
    done <<EOF
$(find "$path" -xdev -type f -size +"${LARGE_MB}M" -printf '%s %p\n' 2>/dev/null | sort -nr | head -n "$TOP")
EOF
  done
  [ "$found" -eq 1 ] || log "  Tidak ada berkas di atas ambang pada jalur sistem yang diperiksa."
  log "  Laporan saja. Berkas besar tidak dihapus otomatis."
}

services_report() {
  section "Layanan gagal"
  if [ -n "$ROOT" ] || ! command -v systemctl >/dev/null 2>&1; then
    log "  systemctl tidak tersedia pada lingkungan ini."
    return 0
  fi
  local output
  output=$(systemctl --failed --no-legend --no-pager 2>/dev/null | head -n "$TOP")
  if [ -n "$output" ]; then
    printf '%s\n' "$output" | while IFS= read -r line; do log "  $line"; done
  else
    log "  Tidak ada layanan gagal."
  fi
}

security_report() {
  section "Update keamanan"
  if [ -n "$ROOT" ] || ! command -v apt >/dev/null 2>&1; then
    log "  apt tidak tersedia pada lingkungan ini."
    return 0
  fi
  local output count
  output=$(apt list --upgradable 2>/dev/null | grep -i security | head -n "$TOP" || true)
  count=$(apt list --upgradable 2>/dev/null | grep -ci security || true)
  log "  Update keamanan terdeteksi dari daftar paket lokal: ${count:-0}"
  if [ -n "$output" ]; then
    printf '%s\n' "$output" | while IFS= read -r line; do log "  $line"; done
  fi
  log "  Laporan saja. Daftar paket tidak diperbarui dan paket tidak dipasang."
}

docker_ids() {
  if [ -n "$ROOT" ] || ! command -v docker >/dev/null 2>&1; then
    return 1
  fi
  timeout 5 docker info >/dev/null 2>&1 || return 1
  timeout 10 docker images -f dangling=true -q 2>/dev/null | sort -u
}

docker_report() {
  section "Docker"
  local ids count total_bytes=0 bytes id
  if ! ids=$(docker_ids); then
    log "  Docker tidak tersedia atau daemon tidak menjawab."
    return 0
  fi
  log "  Pemakaian Docker (docker system df):"
  timeout 10 docker system df 2>/dev/null |
    while IFS= read -r line; do log "    $line"; done
  if [ -d /var/lib/docker ]; then
    log "  Ukuran /var/lib/docker: $(human "$(size_kb /var/lib/docker)")"
  fi
  if [ -z "$ids" ]; then
    log "  Tidak ada image dangling."
    return 0
  fi
  count=$(printf '%s\n' "$ids" | grep -c .)
  log "  Image dangling: $count"
  for id in $ids; do
    bytes=$(timeout 10 docker image inspect --format '{{.Size}}' "$id" 2>/dev/null)
    case "$bytes" in ''|*[!0-9]*) bytes=0 ;; esac
    total_bytes=$((total_bytes + bytes))
  done
  log "  Total ukuran image dangling: $(human $((total_bytes / 1024)))"
  timeout 10 docker images -f dangling=true --format '  {{.ID}}  {{.Size}}  {{.CreatedSince}}' 2>/dev/null |
    head -n "$TOP" | while IFS= read -r line; do log "$line"; done
  log "  Volume, container, dan image bernama tidak disentuh."
}

snap_disabled() {
  if [ -n "$ROOT" ] || ! command -v snap >/dev/null 2>&1; then
    return 1
  fi
  timeout 10 snap list --all 2>/dev/null | awk 'NR > 1 && $6 ~ /disabled/ {print $1, $3}'
}

snap_report() {
  section "Snap nonaktif"
  local rows count total_kb=0 kb snap_file
  if ! rows=$(snap_disabled); then
    log "  Snap tidak tersedia pada lingkungan ini."
    return 0
  fi
  if [ -z "$rows" ]; then
    log "  Tidak ada revisi Snap nonaktif."
    return 0
  fi
  count=$(printf '%s\n' "$rows" | grep -c .)
  log "  Revisi nonaktif: $count"
  while read -r name revision; do
    snap_file="/var/lib/snapd/snaps/${name}_${revision}.snap"
    kb=$(size_kb "$snap_file")
    total_kb=$((total_kb + kb))
    log "  $name revisi $revision ($(human "$kb"))"
  done <<EOF
$(printf '%s\n' "$rows" | head -n "$TOP")
EOF
  log "  Total ukuran revisi nonaktif yang ditampilkan: $(human "$total_kb")"
  if [ -d /var/lib/snapd/snaps ]; then
    log "  Ukuran /var/lib/snapd/snaps: $(human "$(size_kb /var/lib/snapd/snaps)")"
  fi
}

kernels_report() {
  section "Kernel"
  if [ -n "$ROOT" ]; then
    log "  Laporan kernel dilewati pada root tes."
    return 0
  fi
  local current rows count
  current=$(uname -r)
  log "  Kernel berjalan: $current"
  if ! command -v dpkg-query >/dev/null 2>&1; then
    log "  dpkg-query tidak tersedia."
    return 0
  fi
  rows=$(dpkg-query -W -f='${Package} ${Status}\n' 'linux-image-*' 2>/dev/null |
    awk '$2 == "install" && $3 == "ok" && $4 == "installed" {print $1}' |
    grep -Ev "^linux-image-(${current}|generic|amd64|arm64)$" || true)
  if [ -z "$rows" ]; then
    log "  Tidak ada kernel lama terdeteksi."
  else
    count=$(printf '%s\n' "$rows" | grep -c .)
    log "  Kernel lama terdeteksi: $count"
    printf '%s\n' "$rows" | head -n "$TOP" | while IFS= read -r line; do log "  $line"; done
  fi
  log "  Hanya laporan. Kernel tidak dihapus oleh alat ini."
}

full_report() {
  log "cleanup-vps $VERSION: laporan, tidak ada yang dihapus."
  disk_report
  large_report
  services_report
  security_report
  docker_report
  snap_report
  kernels_report
  section "Perkiraan ruang bersih"
  APPLY=false
  TOTAL_KB=0
  clean_modules
  summary "Laporan selesai. Perkiraan dapat dibebaskan: $(human "$TOTAL_KB")."
}

clean_modules() {
  local kb part tmp_dir cache_dir ids rows name revision

  if module_enabled apt && [ -z "$ROOT" ] && command -v apt-get >/dev/null 2>&1; then
    kb=$(size_kb /var/cache/apt/archives)
    if $APPLY; then
      apt-get clean >/dev/null 2>&1 || true
      if $AUTOREMOVE; then
        apt-get autoremove -y >/dev/null 2>&1 || true
        log "  catatan: apt autoremove dijalankan atas pilihan eksplisit."
      fi
    fi
    report_step "cache apt" "$kb"
  fi

  if module_enabled journal && [ -z "$ROOT" ] && command -v journalctl >/dev/null 2>&1; then
    kb=$(size_kb /var/log/journal)
    if $APPLY; then
      journalctl --vacuum-time="${DAYS}d" --vacuum-size="$JOURNAL_MAX" >/dev/null 2>&1 || true
    fi
    report_step "journal systemd, vacuum ${DAYS} hari dan $JOURNAL_MAX" "$kb"
  fi

  if module_enabled logs; then
    kb=$(old_files_kb "$ROOT/var/log" \( -name '*.gz' -o -name '*.xz' -o -name '*.bz2' -o -name '*.zst' -o -name '*.1' -o -name '*.2' -o -name '*.old' \))
    if $APPLY; then
      delete_old_files "$ROOT/var/log" \( -name '*.gz' -o -name '*.xz' -o -name '*.bz2' -o -name '*.zst' -o -name '*.1' -o -name '*.2' -o -name '*.old' \)
    fi
    report_step "log rotasi lebih tua dari ${DAYS} hari" "$kb"
  fi

  if module_enabled tmp; then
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
    report_step "berkas tmp lebih tua dari ${DAYS} hari" "$kb"
  fi

  if module_enabled cache; then
    kb=$(size_kb "$ROOT/var/cache/thumbnails" "$ROOT/var/cache/fontconfig")
    if $APPLY; then
      for cache_dir in "$ROOT/var/cache/thumbnails" "$ROOT/var/cache/fontconfig"; do
        if [ -d "$cache_dir" ]; then
          find "$cache_dir" -type f -delete 2>/dev/null || true
          find "$cache_dir" -mindepth 1 -type d -empty -delete 2>/dev/null || true
        fi
      done
    fi
    report_step "cache thumbnail dan fontconfig" "$kb"
  fi

  if module_enabled docker && $INCLUDE_DOCKER; then
    if ids=$(docker_ids); then
      if [ -z "$ids" ]; then
        log "  Docker: tidak ada image dangling."
      elif $APPLY; then
        timeout 60 docker image prune -f >/dev/null 2>&1 || true
        log "  dibersihkan: image Docker dangling saja."
      else
        log "  akan dibersihkan: image Docker dangling saja."
      fi
    else
      log "  Docker dilewati: tidak tersedia atau daemon tidak menjawab."
    fi
  fi

  if module_enabled snap && $INCLUDE_SNAP; then
    if rows=$(snap_disabled); then
      if [ -z "$rows" ]; then
        log "  Snap: tidak ada revisi nonaktif."
      elif $APPLY; then
        printf '%s\n' "$rows" | while read -r name revision; do
          timeout 60 snap remove "$name" --revision="$revision" >/dev/null 2>&1 || true
        done
        log "  dibersihkan: revisi Snap nonaktif saja."
      else
        log "  akan dibersihkan: revisi Snap nonaktif saja."
      fi
    else
      log "  Snap dilewati: tidak tersedia."
    fi
  fi
}

confirm_apply() {
  if $ASSUME_YES; then
    return 0
  fi
  if $NONINTERACTIVE || [ ! -t 0 ]; then
    die "--apply noninteraktif membutuhkan --yes."
  fi
  printf 'Hapus cache apt, journal dan log lama, tmp lama, cache sistem'
  if $INCLUDE_DOCKER; then printf ', image Docker dangling'; fi
  if $INCLUDE_SNAP; then printf ', revisi Snap nonaktif'; fi
  if $AUTOREMOVE; then printf ', paket yatim apt'; fi
  printf '?\nData pengguna tidak disentuh. Lanjut? [y/N] '
  read -r answer
  case "$answer" in
    y|Y|yes|YES|ya|YA) return 0 ;;
    *) echo "Dibatalkan. Tidak ada yang dihapus."; exit 0 ;;
  esac
}

run_clean() {
  if $APPLY; then
    if [ -z "$ROOT" ] && [ "$EUID" -ne 0 ]; then
      die "--apply membutuhkan root. Dry-run bisa tanpa root."
    fi
    confirm_apply
    log "cleanup-vps $VERSION: mode APPLY, ambang ${DAYS} hari."
  else
    log "cleanup-vps $VERSION: dry-run, tidak ada yang dihapus."
  fi
  TOTAL_KB=0
  clean_modules
  if $JSON; then
    printf '{"version":"%s","mode":"%s","days":%s,"estimated_kb":%s,"estimated_human":"%s"}\n' \
      "$VERSION" "$($APPLY && echo apply || echo dry-run)" "$DAYS" "$TOTAL_KB" "$(human "$TOTAL_KB")"
  elif $APPLY; then
    summary "Selesai. Perkiraan ruang dibebaskan: $(human "$TOTAL_KB")."
  else
    summary "Dry-run selesai. Perkiraan dapat dibebaskan: $(human "$TOTAL_KB")."
  fi
}

show_settings() {
  section "Pengaturan aktif"
  log "  Versi: $VERSION"
  log "  Ambang hari: $DAYS"
  log "  Batas journal: $JOURNAL_MAX"
  log "  Ambang berkas besar: ${LARGE_MB} MB"
  log "  Baris teratas: $TOP"
  log "  Docker dangling: $INCLUDE_DOCKER"
  log "  Snap nonaktif: $INCLUDE_SNAP"
  log "  Apt autoremove: $AUTOREMOVE"
  log "  Konfigurasi: ${CONFIG_FILE:-tidak ada}"
  log "  Log: ${LOG_FILE:-tidak ada}"
}

menu() {
  if $NONINTERACTIVE || [ ! -t 0 ]; then
    die "menu membutuhkan terminal interaktif."
  fi
  local choice
  while true; do
    cat <<'EOF'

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
EOF
    printf 'Pilih menu: '
    read -r choice || return 0
    case "$choice" in
      1) full_report ;;
      2) disk_report ;;
      3) large_report ;;
      4) services_report ;;
      5) security_report ;;
      6) docker_report ;;
      7) snap_report ;;
      8) kernels_report ;;
      9) APPLY=false; run_clean ;;
      10) APPLY=true; run_clean; APPLY=false ;;
      11) show_settings ;;
      0|q|Q) log "Selesai."; return 0 ;;
      *) log "Pilihan tidak dikenal: $choice" ;;
    esac
  done
}

# Baca konfigurasi lebih dulu agar opsi baris perintah mengalahkannya.
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
  if [ "${args[$i]}" = "--config" ]; then
    [ $((i + 1)) -lt ${#args[@]} ] || die "--config membutuhkan berkas"
    CONFIG_FILE="${args[$((i + 1))]}"
    load_config "$CONFIG_FILE"
  fi
done

while [ $# -gt 0 ]; do
  case "$1" in
    clean|report|disk|large|services|security|docker|snap|kernels|menu)
      ACTION="$1"; shift ;;
    --menu) ACTION="menu"; shift ;;
    --apply) APPLY=true; shift ;;
    --yes) ASSUME_YES=true; shift ;;
    --noninteractive) NONINTERACTIVE=true; shift ;;
    --docker) INCLUDE_DOCKER=true; shift ;;
    --snap) INCLUDE_SNAP=true; shift ;;
    --autoremove) AUTOREMOVE=true; shift ;;
    --quiet) QUIET=true; shift ;;
    --json) JSON=true; shift ;;
    --days)
      [ $# -lt 2 ] && die "--days membutuhkan angka"
      DAYS="$2"; shift 2 ;;
    --journal-max)
      [ $# -lt 2 ] && die "--journal-max membutuhkan ukuran"
      JOURNAL_MAX="$2"; shift 2 ;;
    --large-mb)
      [ $# -lt 2 ] && die "--large-mb membutuhkan angka"
      LARGE_MB="$2"; shift 2 ;;
    --top)
      [ $# -lt 2 ] && die "--top membutuhkan angka"
      TOP="$2"; shift 2 ;;
    --only)
      [ $# -lt 2 ] && die "--only membutuhkan daftar modul"
      ONLY="$2"; shift 2 ;;
    --skip)
      [ $# -lt 2 ] && die "--skip membutuhkan daftar modul"
      SKIP="$2"; shift 2 ;;
    --config)
      [ $# -lt 2 ] && die "--config membutuhkan berkas"
      shift 2 ;;
    --log)
      [ $# -lt 2 ] && die "--log membutuhkan berkas"
      LOG_FILE="$2"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    --version) echo "cleanup-vps $VERSION"; exit 0 ;;
    *) echo "Opsi tidak dikenal: $1" >&2; usage >&2; exit 1 ;;
  esac
done

INCLUDE_DOCKER=$(normalize_bool "$INCLUDE_DOCKER")
INCLUDE_SNAP=$(normalize_bool "$INCLUDE_SNAP")
AUTOREMOVE=$(normalize_bool "$AUTOREMOVE")
QUIET=$(normalize_bool "$QUIET")

for number in "$DAYS" "$LARGE_MB" "$TOP"; do
  case "$number" in
    ''|*[!0-9]*) die "nilai angka tidak valid: $number" ;;
  esac
done
[ "$TOP" -gt 0 ] || die "--top harus lebih dari nol"
case "$JOURNAL_MAX" in
  *[!0-9KMGkmg]*|'') die "--journal-max tidak valid: $JOURNAL_MAX" ;;
esac
validate_modules "$ONLY"
validate_modules "$SKIP"

if [ -n "$ROOT" ]; then
  case "$ROOT" in
    /*) ;;
    *) die "CLEANUP_VPS_ROOT harus jalur absolut" ;;
  esac
fi

if [ -n "$LOG_FILE" ]; then
  : >>"$LOG_FILE" 2>/dev/null || die "tidak bisa menulis log: $LOG_FILE"
fi

# Tanpa perintah pada terminal manusia, tampilkan menu. Pada pipa,
# cron, dan tes, perilaku lama tetap dry-run pembersihan.
if [ "$ACTION" = "clean" ] && [ ${#args[@]} -eq 0 ] && [ -t 0 ] && [ -t 1 ]; then
  ACTION="menu"
fi

case "$ACTION" in
  clean) run_clean ;;
  report) full_report ;;
  disk) disk_report ;;
  large) large_report ;;
  services) services_report ;;
  security) security_report ;;
  docker) docker_report ;;
  snap) snap_report ;;
  kernels) kernels_report ;;
  menu) menu ;;
esac

if $JSON && [ "$ACTION" != "clean" ] && [ "$ACTION" != "menu" ]; then
  print_json_report
fi
