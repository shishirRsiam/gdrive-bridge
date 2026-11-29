#!/bin/sh
# FUSE-mounts an rclone remote at /data (bound to MOUNT_DIR on the host with
# :rshared) and unmounts cleanly when the container stops.
set -u

MNT=/data
REMOTE=${MOUNT_REMOTE:-gdrive:}
PUID=${PUID:-1000}
PGID=${PGID:-1000}
RCLONE_LOG_LEVEL=${RCLONE_LOG_LEVEL:-INFO}
MOUNT_EXTRA_FLAGS=${MOUNT_EXTRA_FLAGS:-}
pid=""

unmount() {
    if mountpoint -q "$MNT" 2>/dev/null || grep -q " $MNT fuse" /proc/mounts 2>/dev/null; then
        fusermount3 -uz "$MNT" 2>/dev/null || fusermount -uz "$MNT" 2>/dev/null || umount -l "$MNT" 2>/dev/null || true
    fi
}

# shellcheck disable=SC2317  # called through trap
on_stop() {
    echo "mount: stop signal received, unmounting $MNT"
    if [ -n "$pid" ]; then
        kill -TERM "$pid" 2>/dev/null
        wait "$pid" 2>/dev/null
    fi
    unmount
    exit 0
}
trap on_stop TERM INT

# A crash can leave a dead mount behind ("Transport endpoint is not connected").
unmount

echo "mount: $REMOTE -> $MNT (uid=$PUID gid=$PGID)"
# shellcheck disable=SC2086
rclone mount "$REMOTE" "$MNT" \
    --allow-other \
    --vfs-cache-mode writes \
    --dir-cache-time 5m \
    --uid "$PUID" --gid "$PGID" --umask 002 \
    --cache-dir /cache \
    --log-level "$RCLONE_LOG_LEVEL" \
    $MOUNT_EXTRA_FLAGS &
pid=$!
wait "$pid"
rc=$?
unmount
exit "$rc"
