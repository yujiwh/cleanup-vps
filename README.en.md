# cleanup-vps

A small cleanup and report tool for Ubuntu and Debian VPS.

I made this because I wanted to see what can be cleaned before anything
is deleted. Dry-run is the default. Nothing is removed until you run
with `--apply`, and apply still asks for confirmation unless you add
`--yes`.

It only touches a short list of system paths. It does not touch home
directories, documents, databases, web roots, or config files.

## What it can do

- Show disk and inode usage
- Find large files in system paths
- Clean apt cache
- Vacuum old systemd journal entries
- Remove old rotated logs and old tmp files
- Clear thumbnail and fontconfig caches
- Show failed systemd services
- Show pending security updates from local package lists
- Remove dangling Docker images, only when asked
- Remove disabled Snap revisions, only when asked
- Report old kernels, never remove them
- Interactive menu, config file, dated log, and JSON for clean and reports
- Docker and Snap size reports, disk warning above 90 percent

## Usage

```bash
git clone https://github.com/yujiwh/cleanup-vps.git
cd cleanup-vps
chmod +x cleanup-vps.sh

# Interactive menu
./cleanup-vps.sh --menu

# Full report, deletes nothing
./cleanup-vps.sh report

# Dry-run cleanup
./cleanup-vps.sh clean

# Real cleanup, needs root and confirmation
sudo ./cleanup-vps.sh clean --apply
```

A few more examples:

```bash
# Large files over 500 MB
./cleanup-vps.sh large --large-mb 500 --top 20

# Only logs and tmp, older than 14 days
sudo ./cleanup-vps.sh clean --apply --only logs,tmp --days 14

# JSON summary for scripts
./cleanup-vps.sh clean --json
./cleanup-vps.sh report --json
```

Run `./cleanup-vps.sh --help` for all commands and options.

## Notes

- Docker cleanup only removes dangling images. Volumes and containers
  are left alone.
- Old kernels are report only.
- The config file is read as plain KEY=VALUE data. It is never run
  as a script.
- When in doubt, run the report first and read it.

Indonesian version: [README.md](README.md)

MIT license.
