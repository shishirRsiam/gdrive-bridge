#!/bin/sh
# gdrive-bridge image entrypoint.
#
#   uploader [--once]   the upload loop (default)
#   --once              same as "uploader --once"
#   mount               FUSE mount of MOUNT_REMOTE at /data
#   healthcheck         uploader healthcheck
#   notify-test         send a test message to Discord / the webhook
#   token               create rclone.conf on your own computer (browser login),
#                       see docs/guide/02-token-on-your-computer.md
#   export [DIR]        copy the deploy files (compose, .env.example, jobs.conf.example,
#                       install.sh, scripts, examples) to DIR (default /out).
#                       Never touches an existing .env or jobs.conf.
#   version             print the image version
#   anything else       passed to rclone, e.g. "config", "listremotes", "lsd gdrive:"
set -eu

APP=/app
VERSION=${GDRIVE_BRIDGE_VERSION:-dev}

export_files() {
    out=${1:-/out}
    [ -d "$out" ] || { echo "export: $out is not a directory (mount one with -v /opt/gdrive-bridge:/out)" >&2; exit 2; }
    cp -R /deploy/. "$out/"
    # Pin the image this export came from, so a new .env starts on this version.
    if [ -n "${GDRIVE_BRIDGE_IMAGE_REF:-}" ]; then
        sed -i "s#^GDRIVE_BRIDGE_IMAGE=.*#GDRIVE_BRIDGE_IMAGE=$GDRIVE_BRIDGE_IMAGE_REF:$VERSION#" "$out/.env.example"
    fi
    echo "$VERSION" >"$out/VERSION"
    echo "exported gdrive-bridge $VERSION deploy files to $out"
    [ -f "$out/.env" ] && echo "  .env kept (compare with .env.example for new settings)"
    [ -f "$out/jobs.conf" ] && echo "  jobs.conf kept"
    echo "next: run install.sh from the host directory you mounted, e.g. sh /opt/gdrive-bridge/install.sh"
}

cmd=${1:-uploader}
case "$cmd" in
    uploader) shift || true; exec /bin/sh "$APP/uploader.sh" "$@" ;;
    --once | --daemon) exec /bin/sh "$APP/uploader.sh" "$@" ;;
    mount) exec /bin/sh "$APP/mount.sh" ;;
    healthcheck) exec /bin/sh "$APP/healthcheck.sh" ;;
    notify-test) exec /bin/sh "$APP/uploader.sh" --notify-test ;;
    token) exec /bin/sh "$APP/get-token.sh" ;;
    export) shift; export_files "${1:-/out}" ;;
    version) echo "$VERSION" ;;
    *) exec rclone "$@" ;;
esac
