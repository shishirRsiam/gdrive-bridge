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
else
    # last_run.json is written one value / one job per line, so awk can read it
    # without jq (which most servers do not have).
    awk '
        function str(k,    p, r) {
            p = index($0, "\"" k "\": \""); if (!p) return ""
            r = substr($0, p + length(k) + 5)
            while (match(r, /\\"/)) r = substr(r, 1, RSTART - 1) "\001" substr(r, RSTART + 2)
            sub(/".*/, "", r); gsub(/\001/, "\"", r); return r
        }
        function num(k,    p, r) {
            p = index($0, "\"" k "\": "); if (!p) return ""
            r = substr($0, p + length(k) + 4); sub(/[^0-9a-z].*/, "", r); return r
        }
        /^  "status":/       { st = str("status") }
        /^  "trigger":/      { tr = str("trigger") }
        /^  "started_at":/   { sa = str("started_at") }
        /^  "finished_at":/  { fa = str("finished_at") }
        /^  "duration_seconds":/ { du = num("duration_seconds") }
        /^  "remote_check":/ { rc = str("target") " " str("status") " " str("error") }
        /^    \{"mode":/ {
            line = sprintf("  [%s] %s %s -> %s  files=%s bytes=%s deleted=%s", toupper(str("status")), str("mode"), \
                str("src"), str("dst"), num("files"), num("bytes"), num("deleted_remote"))
            if (str("error") != "") line = line "\n         error: " str("error")
            jobs = jobs line "\n"
        }
        END {
            printf "status:   %s   (trigger: %s, %ss)\nstarted:  %s\nfinished: %s\nremote:   %s\n\n%s", st, tr, du, sa, fa, rc, jobs
        }
    ' "$LAST"
fi
if [ -r "$STATE_DIR/last_success" ]; then
    now=$(date +%s)
    last=$(cat "$STATE_DIR/last_success")
    age=$((now - last))
    if [ "$age" -lt 120 ]; then when="${age} seconds"
    elif [ "$age" -lt 7200 ]; then when="$((age / 60)) minutes"
    elif [ "$age" -lt 172800 ]; then when="$((age / 3600)) hours"
    else when="$((age / 86400)) days"; fi
    echo "last success: $when ago"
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
