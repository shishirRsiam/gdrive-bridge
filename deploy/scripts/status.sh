#!/bin/sh
# Shows the last run, the containers and the last log lines.
set -eu
# shellcheck source=deploy/scripts/lib.sh
. "$(dirname "$0")/lib.sh"

STATE_DIR=$(env_get STATE_DIR /srv/gdrive-bridge/state)
LOG_DIR=$(env_get LOG_DIR /srv/gdrive-bridge/logs)
LAST="$STATE_DIR/last_run.json"

info "last run ($LAST)"
if [ ! -r "$LAST" ]; then
    warn "no last_run.json yet (uploader not started, or no run finished)"
elif command -v jq >/dev/null 2>&1; then
    jq -r '
      "status:   \(.status)   (trigger: \(.trigger), \(.duration_seconds)s)",
      "started:  \(.started_at)",
      "finished: \(.finished_at)",
      "remote:   \(.remote_check.target) \(.remote_check.status) \(.remote_check.error)",
      "",
      (.jobs[] | "  [\(.status | ascii_upcase)] \(.mode) \(.src) -> \(.dst)  files=\(.files) bytes=\(.bytes) deleted=\(.deleted_remote)\(if .error != "" then "\n         error: " + .error else "" end)")
    ' "$LAST"
else
    # No jq: the JSON is written one job per line, so it reads fine as is.
    cat "$LAST"
fi
if [ -r "$STATE_DIR/last_success" ]; then
    now=$(date +%s)
    last=$(cat "$STATE_DIR/last_success")
    echo "last success: $((now - last))s ago"
fi

echo
info "containers"
dc ps

echo
info "last 20 log lines"
if [ -r "$LOG_DIR/uploader.log" ]; then
    tail -n 20 "$LOG_DIR/uploader.log"
else
    dc logs --tail 20 uploader
fi
