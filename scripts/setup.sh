#!/bin/sh
# First-time (and repeatable) host setup for gdrive-bridge. Safe to run again.
# Uses sudo where needed. Never prints rclone.conf or the token.
set -eu
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"

SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO=sudo

# ---- tools -----------------------------------------------------------------
info "checking docker"
command -v docker >/dev/null 2>&1 || die "docker is not installed"
docker compose version >/dev/null 2>&1 || die "docker compose v2 is not installed (need 'docker compose', not 'docker-compose')"
docker info >/dev/null 2>&1 || die "cannot talk to docker; add your user to the docker group or run with sudo"
ok "$(docker compose version | head -n 1)"

# ---- .env ------------------------------------------------------------------
if [ ! -f "$ENV_FILE" ]; then
    cp "$REPO_DIR/.env.example" "$ENV_FILE"
    chmod 600 "$ENV_FILE"
    warn "created .env from .env.example - review it (PUID/PGID, PG_* values)"
fi

PUID=$(env_get PUID "$(id -u)")
PGID=$(env_get PGID "$(id -g)")
OUTBOX_DIR=$(env_get OUTBOX_DIR /srv/gdrive-outbox)
OUTBOX_PROJECTS=$(env_get OUTBOX_PROJECTS odoo,pg,misc)
STATE_DIR=$(env_get STATE_DIR /srv/gdrive-bridge/state)
LOG_DIR=$(env_get LOG_DIR /srv/gdrive-bridge/logs)
PG_BACKUP_DIR=$(env_get PG_BACKUP_DIR /var/backups/postgres)
MOUNT_DIR=$(env_get MOUNT_DIR /mnt/gdrive)
RCLONE_CACHE_DIR=$(env_get RCLONE_CACHE_DIR /var/cache/rclone)
RCLONE_CONFIG_DIR=$(env_get RCLONE_CONFIG_DIR /opt/rclone)
REMOTE=$(env_get HEALTH_REMOTE gdrive:)
REMOTE=${REMOTE%%:*}
[ -n "$REMOTE" ] || REMOTE=gdrive

# ---- directories -----------------------------------------------------------
info "creating directories"
# Outbox: owned by PUID:PGID, group-writable, setgid so new files keep the group.
$SUDO install -d -m 2775 -o "$PUID" -g "$PGID" "$OUTBOX_DIR"
old_ifs=$IFS
IFS=,
for p in $OUTBOX_PROJECTS; do
    p=$(printf '%s' "$p" | tr -d ' ')
    [ -n "$p" ] || continue
    $SUDO install -d -m 2775 -o "$PUID" -g "$PGID" "$OUTBOX_DIR/$p"
    ok "outbox $OUTBOX_DIR/$p"
done
IFS=$old_ifs

$SUDO install -d -m 0755 -o "$PUID" -g "$PGID" "$STATE_DIR" "$LOG_DIR"
ok "state $STATE_DIR, logs $LOG_DIR"
$SUDO install -d -m 0755 "$RCLONE_CACHE_DIR" "$MOUNT_DIR"
ok "cache $RCLONE_CACHE_DIR, mount point $MOUNT_DIR"
if [ ! -d "$PG_BACKUP_DIR" ]; then
    # postgres-backup-local runs as root and creates daily/ weekly/ ... itself.
    $SUDO install -d -m 0755 "$PG_BACKUP_DIR"
    ok "created $PG_BACKUP_DIR"
else
    ok "postgres backup dir $PG_BACKUP_DIR exists"
fi

# ---- rclone.conf -----------------------------------------------------------
info "checking rclone config"
CONF="$RCLONE_CONFIG_DIR/rclone.conf"
$SUDO test -f "$CONF" || die "$CONF not found. Create the remote first (make config) or fix RCLONE_CONFIG_DIR"
mode=$($SUDO stat -c %a "$CONF")
if [ "$mode" != 600 ]; then
    warn "$CONF had mode $mode; it holds an OAuth token, setting it to 600"
    $SUDO chmod 600 "$CONF"
fi
ok "$CONF exists, mode 600"

# listremotes prints only names, never secrets.
if dc run --rm -T --no-deps --entrypoint rclone uploader listremotes 2>/dev/null | grep -qx "$REMOTE:"; then
    ok "remote '$REMOTE:' is configured"
else
    die "remote '$REMOTE:' not found in $CONF (see README: re-login)"
fi

# ---- fuse ------------------------------------------------------------------
if [ -e /dev/fuse ]; then
    ok "/dev/fuse present (mount profile can be used)"
else
    warn "/dev/fuse not found: the optional 'mount' profile will not work (uploader is fine)"
fi

JOBS=$(env_get JOBS_FILE ./jobs.conf)
case "$JOBS" in /*) ;; *) JOBS="$REPO_DIR/$JOBS" ;; esac
if [ -f "$JOBS" ]; then ok "jobs file $JOBS"; else die "jobs file $JOBS not found"; fi

info "done. Next: make up && make status"
