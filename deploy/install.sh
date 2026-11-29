#!/bin/sh
# gdrive-bridge server install / check. Safe to run again at any time.
#
# Run it from the deploy directory the image exported (/opt/gdrive-bridge):
#   sh /opt/gdrive-bridge/install.sh [--host-label NAME] [--start] [--no-pull]
# Without --host-label it asks for the server name (first run only).
#
# It creates .env and jobs.conf from the examples if they are missing, creates
# the host folders, checks rclone.conf and the gdrive remote, pulls the pinned
# image and, with --start, starts the uploader.
# Uses sudo where needed (SUDO= to run without it, e.g. as root or when the
# folders are already writable). Never prints rclone.conf or the token.
set -eu
DEPLOY_DIR=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=deploy/scripts/lib.sh
. "$DEPLOY_DIR/scripts/lib.sh"

LABEL_ARG=""
START=0
PULL=1
while [ $# -gt 0 ]; do
    case "$1" in
        --host-label) LABEL_ARG=${2:?--host-label needs a name}; shift ;;
        --start) START=1 ;;
        --no-pull) PULL=0 ;;
        -h | --help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option $1" ;;
    esac
    shift
done

if [ -z "${SUDO+set}" ]; then
    SUDO=""
    [ "$(id -u)" -eq 0 ] || SUDO=sudo
fi

# ---- tools -----------------------------------------------------------------
info "checking docker"
command -v docker >/dev/null 2>&1 || die "docker is not installed"
docker compose version >/dev/null 2>&1 || die "docker compose v2 is not installed (need 'docker compose', not 'docker-compose')"
docker info >/dev/null 2>&1 || die "cannot talk to docker; add your user to the docker group (then log in again)"
ok "$(docker compose version | head -n 1)"

# ---- .env ------------------------------------------------------------------
if [ ! -f "$ENV_FILE" ]; then
    label=$LABEL_ARG
    if [ -z "$label" ]; then
        # The server name is chosen by a person, never guessed: it becomes the
        # Drive folder and must stay the same for the life of the server.
        [ -t 0 ] || die "pass the server name: sh install.sh --host-label NAME"
        printf 'Server name (HOST_LABEL, e.g. server1; letters, digits, . _ -): '
        read -r label
    fi
    valid_label "$label" || die "'$label' is not a valid HOST_LABEL; use letters, digits, . _ - (e.g. server1)"
    sed "s/^HOST_LABEL=.*/HOST_LABEL=$label/; s/^PUID=.*/PUID=$(id -u)/; s/^PGID=.*/PGID=$(id -g)/" \
        "$DEPLOY_DIR/.env.example" >"$ENV_FILE"
    chmod 600 "$ENV_FILE"
    ok "created .env (HOST_LABEL=$label, PUID=$(id -u), PGID=$(id -g)) - review it"
elif [ -n "$LABEL_ARG" ]; then
    warn ".env exists, --host-label ignored (edit HOST_LABEL in .env yourself)"
fi

HOST_LABEL=$(env_get HOST_LABEL "")
valid_label "$HOST_LABEL" || die "HOST_LABEL in $ENV_FILE is empty, CHANGE_ME or invalid. It must be unique per server."
IMAGE=$(env_get GDRIVE_BRIDGE_IMAGE "")
case "$IMAGE" in
    "") die "GDRIVE_BRIDGE_IMAGE is not set in .env" ;;
    *:latest) warn "GDRIVE_BRIDGE_IMAGE uses :latest; pin a version like :v1.0" ;;
    *:*) ;;
    *) warn "GDRIVE_BRIDGE_IMAGE has no tag; pin a version like :v1.0" ;;
esac
ok "HOST_LABEL=$HOST_LABEL -> Drive folder gdrive:servers/$HOST_LABEL/"
ok "image $IMAGE"

# ---- jobs.conf ---------------------------------------------------------------
JOBS=$(env_get JOBS_FILE ./jobs.conf)
case "$JOBS" in /*) ;; *) JOBS="$DEPLOY_DIR/${JOBS#./}" ;; esac
if [ ! -f "$JOBS" ]; then
    cp "$DEPLOY_DIR/jobs.conf.example" "$JOBS"
    ok "created $JOBS from jobs.conf.example"
else
    ok "jobs file $JOBS"
fi
# shellcheck disable=SC2016  # literal ${HOST_LABEL}
if grep -v '^[[:space:]]*#' "$JOBS" | grep 'gdrive:' | grep -qv '${HOST_LABEL}'; then
    warn "some jobs in $JOBS do not use \${HOST_LABEL} in the remote path; with several servers they can overwrite each other"
fi

# ---- directories -----------------------------------------------------------
PUID=$(env_get PUID "$(id -u)")
PGID=$(env_get PGID "$(id -g)")
OUTBOX_DIR=$(env_get OUTBOX_DIR /srv/gdrive-outbox)
OUTBOX_PROJECTS=$(env_get OUTBOX_PROJECTS misc)
STATE_DIR=$(env_get STATE_DIR /srv/gdrive-bridge/state)
LOG_DIR=$(env_get LOG_DIR /srv/gdrive-bridge/logs)
MOUNT_DIR=$(env_get MOUNT_DIR /mnt/gdrive)
RCLONE_CACHE_DIR=$(env_get RCLONE_CACHE_DIR /var/cache/rclone)
RCLONE_CONFIG_DIR=$(env_get RCLONE_CONFIG_DIR /opt/gdrive-bridge/rclone)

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

# ---- rclone.conf -----------------------------------------------------------
info "checking rclone config"
CONF="$RCLONE_CONFIG_DIR/rclone.conf"
OLD_CONF=/opt/rclone/rclone.conf
$SUDO install -d -m 700 "$RCLONE_CONFIG_DIR"
# v1.0 kept the token in /opt/rclone; move it into the deploy folder once.
if ! $SUDO test -f "$CONF" && [ "$CONF" != "$OLD_CONF" ] && $SUDO test -f "$OLD_CONF"; then
    $SUDO install -m 600 "$OLD_CONF" "$CONF"
    ok "copied $OLD_CONF to $CONF"
    warn "the old copy is still in /opt/rclone; when everything works, remove it: sudo rm -r /opt/rclone"
fi
if ! $SUDO test -f "$CONF"; then
    cat >&2 <<EOF
$CONF not found. Copy it from a server that already works
(docs/guide/06-new-server.md), e.g. from your PC:
  ssh -p <ssh-port> <user>@<server1> "sudo cat $CONF" > rclone.conf
  scp -P <port> rclone.conf <user>@<this-server>:/tmp/rclone.conf && rm rclone.conf
then on this server:
  sudo install -m 600 /tmp/rclone.conf $CONF && rm /tmp/rclone.conf
or make a new one on your PC with Docker and a browser
(docs/guide/09-token-on-your-computer.md):
  docker run --rm -it -p 127.0.0.1:53682:53683 -v "\${PWD}:/config/rclone" $IMAGE token
or log in on this server: docker compose --profile setup run --rm config
Then run this script again.
EOF
    exit 1
fi
mode=$($SUDO stat -c %a "$CONF")
if [ "$mode" != 600 ]; then
    warn "$CONF had mode $mode; it holds an OAuth token, setting it to 600"
    $SUDO chmod 600 "$CONF"
fi
ok "$CONF exists, mode 600"

# ---- image -------------------------------------------------------------------
if [ "$PULL" -eq 1 ]; then
    info "pulling $IMAGE"
    if ! dc pull -q uploader; then
        die "pull failed. If the image is private: docker login ghcr.io (user = GitHub name, password = a token with read:packages)"
    fi
fi
ok "image ready ($(dc run --rm -T --no-deps uploader version 2>/dev/null || echo '?'))"

# listremotes prints only names, never secrets.
if dc run --rm -T --no-deps uploader listremotes 2>/dev/null | grep -qx "gdrive:"; then
    ok "remote 'gdrive:' is configured"
else
    die "remote 'gdrive:' not found in $CONF"
fi

if [ -e /dev/fuse ]; then
    ok "/dev/fuse present (mount profile can be used)"
else
    warn "/dev/fuse not found: the optional 'mount' profile will not work (uploader is fine)"
fi

if [ "$START" -eq 1 ]; then
    info "starting uploader"
    dc up -d uploader
    ok "started. Logs: cd $DEPLOY_DIR && docker compose logs -f uploader"
else
    info "done. Start with: cd $DEPLOY_DIR && docker compose up -d && docker compose logs -f uploader"
fi
