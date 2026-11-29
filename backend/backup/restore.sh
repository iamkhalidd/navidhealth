#!/bin/bash
# Navid restore. Run inside the backup container:
#   restore.sh list                  backups on this server (and offsite)
#   restore.sh fetch <stamp>         download a backup from offsite
#   restore.sh check [stamp]         restore into a scratch database, check, drop
#   restore.sh db <stamp> --yes      REPLACE the live navid database
#   restore.sh files <stamp> --yes   REPLACE /data/files (mount /data writable)
# <stamp> looks like 2026-11-29_0200; "latest" picks the newest here.
set -euo pipefail

DIR=/backups
REMOTE=${NAVID_BACKUP_REMOTE:-}
: "${NAVID_BACKUP_KEY:?NAVID_BACKUP_KEY is not set}"
export PGHOST=${PGHOST:-navid-db} PGUSER=${PGUSER:-navid} PGDATABASE=${PGDATABASE:-navid}
export PGOPTIONS="-c client_min_messages=warning"

die() { echo "restore: $*" >&2; exit 1; }

decrypt() {
  gpg --batch --yes --quiet --pinentry-mode loopback --decrypt \
    --passphrase-fd 3 -o "$2" "$1" 3<<<"$NAVID_BACKUP_KEY"
}

stamp_of() {
  local s=${1:-latest}
  if [ "$s" = latest ]; then
    s=$(ls "$DIR"/navid-*-db.dump.gpg 2>/dev/null | sort | tail -1 | sed 's/.*navid-\(.*\)-db.dump.gpg/\1/')
    [ -n "$s" ] || die "no backups in $DIR"
  fi
  echo "$s"
}

need() { [ -f "$1" ] || die "missing $1 (try: restore.sh fetch <stamp>)"; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

case "${1:-}" in
  list)
    ls -lh "$DIR"/navid-*.gpg 2>/dev/null || echo "none here"
    if [ -n "$REMOTE" ]; then echo "offsite ($REMOTE):"; rclone lsl "$REMOTE" --include 'navid-*.gpg'; fi
    ;;
  fetch)
    [ -n "$REMOTE" ] || die "NAVID_BACKUP_REMOTE is not set"
    s=${2:?stamp}
    rclone copy "$REMOTE" "$DIR" --include "navid-$s-*.gpg"
    ls -lh "$DIR"/navid-"$s"-*.gpg
    ;;
  check)
    s=$(stamp_of "${2:-}")
    f="$DIR/navid-$s-db.dump.gpg"; need "$f"
    decrypt "$f" "$work/db.dump"
    db=navid_restore_check
    psql -d postgres -qAtc "DROP DATABASE IF EXISTS $db"
    psql -d postgres -qAtc "CREATE DATABASE $db"
    pg_restore -d "$db" --no-owner --exit-on-error "$work/db.dump"
    echo "backup $s restores fine:"
    psql -d "$db" -Atc "SELECT count(*) || ' tables' FROM pg_tables WHERE schemaname = 'public'"
    for t in users doctors consults payments access_log; do
      psql -d "$db" -Atc "SELECT '$t: ' || count(*) FROM $t" 2>/dev/null || true
    done
    psql -d postgres -qAtc "DROP DATABASE $db"
    f="$DIR/navid-$s-files.tar.gz.gpg"; need "$f"
    decrypt "$f" "$work/files.tar.gz"
    echo "files: $(tar -tzf "$work/files.tar.gz" | grep -vc '/$') stored files"
    ;;
  db)
    s=$(stamp_of "${2:-}"); [ "${3:-}" = --yes ] || die "this replaces the live database; add --yes"
    f="$DIR/navid-$s-db.dump.gpg"; need "$f"
    decrypt "$f" "$work/db.dump"
    pg_restore -d "$PGDATABASE" --clean --if-exists --no-owner --single-transaction --exit-on-error "$work/db.dump"
    echo "database restored from $s. Start the api again."
    ;;
  files)
    s=$(stamp_of "${2:-}"); [ "${3:-}" = --yes ] || die "this replaces the stored files; add --yes"
    [ -w /data ] || die "/data is read-only here; see backend/backup/README.md"
    f="$DIR/navid-$s-files.tar.gz.gpg"; need "$f"
    decrypt "$f" "$work/files.tar.gz"
    rm -rf /data/files
    tar -C /data -xzf "$work/files.tar.gz"
    echo "files restored from $s."
    ;;
  *)
    sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac
