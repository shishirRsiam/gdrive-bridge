# shellcheck shell=sh
# Shared helpers for the deploy scripts. Source it, do not run it.
# DEPLOY_DIR = the directory with docker-compose.yml and .env (/opt/gdrive-bridge).

DEPLOY_DIR=${DEPLOY_DIR:-$(cd "$(dirname "$0")/.." && pwd)}
ENV_FILE=${ENV_FILE:-$DEPLOY_DIR/.env}

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok() { printf '\033[1;32m ok\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mwarn\033[0m %s\n' "$*" >&2; }
die() {
    printf '\033[1;31merror\033[0m %s\n' "$*" >&2
    exit 1
}

# env_get KEY [DEFAULT]: value from the environment, else from .env, else DEFAULT.
# .env is parsed, never sourced (compose syntax is not shell syntax).
env_get() {
    _v=$(printenv "$1" 2>/dev/null || true)
    if [ -z "$_v" ] && [ -f "$ENV_FILE" ]; then
        _v=$(sed -n "s/^[[:space:]]*$1=//p" "$ENV_FILE" | tail -n 1 |
            sed -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'\$/\1/")
    fi
    if [ -z "$_v" ]; then _v=${2:-}; fi
    printf '%s' "$_v"
}

# docker compose for this deploy dir, whatever the current directory is.
# With -f, compose no longer picks up docker-compose.override.yml by itself,
# so it is added here when present (extra mounts for copy jobs live there).
dc() {
    if [ -f "$DEPLOY_DIR/docker-compose.override.yml" ]; then
        docker compose --project-directory "$DEPLOY_DIR" -f "$DEPLOY_DIR/docker-compose.yml" \
            -f "$DEPLOY_DIR/docker-compose.override.yml" "$@"
    else
        docker compose --project-directory "$DEPLOY_DIR" -f "$DEPLOY_DIR/docker-compose.yml" "$@"
    fi
}

# HOST_LABEL becomes a Drive folder name: one plain path segment.
valid_label() {
    case "$1" in '' | CHANGE_ME | . | .. | *[!A-Za-z0-9._-]*) return 1 ;; *) return 0 ;; esac
}

uploader_running() {
    [ -n "$(dc ps --status running -q uploader 2>/dev/null)" ]
}

# Runs rclone with the bridge's config: inside the running uploader if it is
# up, otherwise in a throw-away uploader container.
bridge_rclone() {
    if uploader_running; then
        dc exec -T uploader rclone "$@"
    else
        dc run --rm -T --no-deps --entrypoint rclone uploader "$@"
    fi
}
