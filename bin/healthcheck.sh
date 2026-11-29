#!/bin/sh
# Docker healthcheck for the uploader. Cheap on purpose: it only reads state
# files. The remote check (rclone lsd) happens once per run inside uploader.sh.
#
# Unhealthy when the last successful run is older than HEALTH_MAX_AGE seconds
# (default: 2 x UPLOAD_INTERVAL + 10 minutes). Before the first success, the
# container start time is used instead, so a fresh container gets a grace period.

STATE_DIR=${STATE_DIR:-/state}
interval=${UPLOAD_INTERVAL:-300}
max=${HEALTH_MAX_AGE:-$((interval * 2 + 600))}
now=$(date +%s)

if [ -s "$STATE_DIR/last_success" ]; then
    ref=$(cat "$STATE_DIR/last_success")
    what="last successful run"
elif [ -s "$STATE_DIR/daemon_started" ]; then
    ref=$(cat "$STATE_DIR/daemon_started")
    what="no successful run yet; container start"
else
    echo "unhealthy: no state in $STATE_DIR yet"
    exit 1
fi

age=$((now - ref))
if [ "$age" -gt "$max" ]; then
    echo "unhealthy: $what was ${age}s ago (max ${max}s), see /state/last_run.json"
    exit 1
fi
echo "ok: $what ${age}s ago"
exit 0
