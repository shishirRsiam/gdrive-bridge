#!/bin/sh
# Daily tar.gz of one Odoo filestore into the gdrive-bridge outbox.
#
# The archive is written as <name>.part first and renamed when complete, so
# the uploader (which skips *.part) never takes a half-written file.
#
# Env:
#   ODOO_DB         database name = folder under /var/lib/odoo/filestore (required)
#   BACKUP_TIME     daily time HH:MM in the container TZ (default 02:30)
#   RUN_ON_START    "true" = also back up right after start (default false)
#   FILESTORE_ROOT  default /var/lib/odoo/filestore (mounted read-only)
#   OUT_DIR         default /outbox (= /srv/gdrive-outbox/odoo on the host)
# Runs inside the gdrive-bridge image: `command: ["filestore"]`.
#   STATE_FILE      remembers the day of the last backup (default /state/last-day)
set -u

ODOO_DB=${ODOO_DB:?ODOO_DB is required}
BACKUP_TIME=${BACKUP_TIME:-02:30}
RUN_ON_START=${RUN_ON_START:-false}
FILESTORE_ROOT=${FILESTORE_ROOT:-/var/lib/odoo/filestore}
OUT_DIR=${OUT_DIR:-/outbox}
STATE_FILE=${STATE_FILE:-/state/last-day}

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') [filestore] $*"; }

# "08" -> 8 (shell arithmetic would read 08 as a bad octal number)
num() { echo "$1" | sed 's/^0*\([0-9]\)/\1/'; }

to_minutes() { echo $(($(num "${1%:*}") * 60 + $(num "${1#*:}"))); }

backup() {
    src="$FILESTORE_ROOT/$ODOO_DB"
    if [ ! -d "$src" ]; then
        log "ERROR: $src not found (check ODOO_DB and the volume)"
        return 1
    fi
    name="odoo-filestore-$ODOO_DB-$(date +%Y%m%d-%H%M).tar.gz"
    part="$OUT_DIR/$name.part"
    log "creating $name"
    if tar -czf "$part" -C "$FILESTORE_ROOT" "$ODOO_DB"; then
        mv -f "$part" "$OUT_DIR/$name"
        log "done: $name ($(du -h "$OUT_DIR/$name" | cut -f1))"
    else
        rm -f "$part"
        log "ERROR: tar failed"
        return 1
    fi
}

trap 'log "stopping"; exit 0' TERM INT

target=$(to_minutes "$BACKUP_TIME")
mkdir -p "$(dirname "$STATE_FILE")"
log "started: db=$ODOO_DB daily at $BACKUP_TIME (TZ=${TZ:-UTC})"

if [ "$RUN_ON_START" = true ]; then backup || true; fi

while :; do
    today=$(date +%Y-%m-%d)
    now=$(to_minutes "$(date +%H:%M)")
    last=$(cat "$STATE_FILE" 2>/dev/null || true)
    if [ "$last" != "$today" ] && [ "$now" -ge "$target" ]; then
        # Mark the day first: a failing backup is retried tomorrow, not every minute.
        echo "$today" >"$STATE_FILE"
        backup || true
    fi
    sleep 60 &
    wait $!
done
