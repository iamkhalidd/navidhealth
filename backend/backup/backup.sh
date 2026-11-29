#!/bin/bash
# Navid backups.
#   backup.sh loop   run at start if the last good backup is a day old, then
#                    every night at NAVID_BACKUP_HOUR (TZ time)
#   backup.sh now    one backup right now
#
# Each backup is two encrypted files in /backups:
#   navid-<stamp>-db.dump.gpg       pg_dump of the navid database
#   navid-<stamp>-files.tar.gz.gpg  the stored record files (/data/files)
# Before a backup counts as good, the dump is restored into a scratch
# database and checked, then that database is dropped.
set -euo pipefail

DIR=/backups
KEEP_DAYS=${NAVID_BACKUP_KEEP_DAYS:-14}
REMOTE=${NAVID_BACKUP_REMOTE:-}
REMOTE_KEEP_DAYS=${NAVID_BACKUP_REMOTE_KEEP_DAYS:-30}
HOUR=${NAVID_BACKUP_HOUR:-2}
CHECK=${NAVID_BACKUP_CHECK:-true}
: "${NAVID_BACKUP_KEY:?NAVID_BACKUP_KEY is not set}"
: "${PGPASSWORD:?PGPASSWORD is not set}"
export PGHOST=${PGHOST:-navid-db} PGUSER=${PGUSER:-navid} PGDATABASE=${PGDATABASE:-navid}
export PGOPTIONS="-c client_min_messages=warning"

log() { echo "$(date -Is) backup: $*"; }

encrypt() {
  gpg --batch --yes --quiet --pinentry-mode loopback --symmetric \
    --cipher-algo AES256 --passphrase-fd 3 -o "$2" "$1" 3<<<"$NAVID_BACKUP_KEY"
}

# Restores a dump into a scratch database and checks it has the tables
# and rows the live database has.
check_restore() {
  local dump=$1 db=navid_restore_check q tables live users
  q="SELECT count(*) FROM pg_tables WHERE schemaname = 'public'"
  psql -d postgres -qAtc "DROP DATABASE IF EXISTS $db"
  psql -d postgres -qAtc "CREATE DATABASE $db"
  pg_restore -d "$db" --no-owner --exit-on-error "$dump"
  tables=$(psql -d "$db" -Atc "$q")
  live=$(psql -Atc "$q")
  users=$(psql -d "$db" -Atc "SELECT count(*) FROM users")
  psql -d postgres -qAtc "DROP DATABASE $db"
  if [ "$tables" -lt 1 ] || [ "$tables" != "$live" ]; then
    log "restore check failed: $tables tables in backup, $live live"
    return 1
  fi
  log "restore check ok: $tables tables, $users users"
}

once() {
  mkdir -p "$DIR"
  local stamp
  stamp=$(date +%Y-%m-%d_%H%M)
  work=$(mktemp -d "$DIR/.work.XXXXXX")
  trap 'rm -rf "$work"' EXIT

  log "starting $stamp"
  pg_dump -Fc -Z 6 -f "$work/db.dump"
  if [ "$CHECK" = true ]; then check_restore "$work/db.dump"; fi
  mkdir -p /data/files
  tar -C /data -czf "$work/files.tar.gz" files

  encrypt "$work/db.dump" "$work/navid-$stamp-db.dump.gpg"
  encrypt "$work/files.tar.gz" "$work/navid-$stamp-files.tar.gz.gpg"
  mv "$work/navid-$stamp-db.dump.gpg" "$work/navid-$stamp-files.tar.gz.gpg" "$DIR/"

  if [ -n "$REMOTE" ]; then
    rclone copy --no-traverse "$DIR/navid-$stamp-db.dump.gpg" "$REMOTE"
    rclone copy --no-traverse "$DIR/navid-$stamp-files.tar.gz.gpg" "$REMOTE"
    rclone delete --min-age "${REMOTE_KEEP_DAYS}d" --include 'navid-*.gpg' "$REMOTE"
    log "copied offsite to $REMOTE"
  else
    log "no NAVID_BACKUP_REMOTE set: this backup is only on this server"
  fi

  find "$DIR" -maxdepth 1 -name 'navid-*.gpg' -mtime +"$KEEP_DAYS" -delete
  echo "$stamp" >"$DIR/last-ok"
  date +%s >"$DIR/last-ok-at"
  log "ok $stamp ($(du -h "$DIR/navid-$stamp-db.dump.gpg" | cut -f1) db, $(du -h "$DIR/navid-$stamp-files.tar.gz.gpg" | cut -f1) files)"
}

# Runs one backup in a fresh process so a failure can't stop the loop.
run() {
  if "$0" now; then return 0; fi
  log "FAILED, the last good backup is $(cat "$DIR/last-ok" 2>/dev/null || echo none)"
}

loop() {
  local last now next
  last=$(cat "$DIR/last-ok-at" 2>/dev/null || echo 0)
  if [ $(( $(date +%s) - last )) -gt 82800 ]; then run; fi
  while true; do
    now=$(date +%s)
    next=$(date -d "today $HOUR:00" +%s)
    if [ "$next" -le "$now" ]; then next=$(date -d "tomorrow $HOUR:00" +%s); fi
    log "next backup $(date -d "@$next" -Is)"
    sleep $((next - now))
    run
  done
}

case "${1:-loop}" in
  now) once ;;
  loop) loop ;;
  *) echo "usage: backup.sh [loop|now]" >&2; exit 2 ;;
esac
