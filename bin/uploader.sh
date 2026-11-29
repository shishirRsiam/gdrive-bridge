#!/bin/sh
# gdrive-bridge uploader.
#
# Every UPLOAD_INTERVAL seconds it reads jobs.conf and runs each job in order:
#   <mode> <path_in_container> <remote_path> [retention_days]
#     move  upload, then delete the local file (outbox style)
#     copy  upload, keep the local file
#   path <host-path>
#     back up a file or folder of the host (copy, keeps local files) to
#     gdrive:servers/<HOST_LABEL>/files/<host-path>
#
# Usage:
#   uploader.sh            run forever (the container's default)
#   uploader.sh --once     do a single run and exit
#                          (exit 0 = ok, 1 = a job failed, 75 = another run holds the lock)
#   uploader.sh --notify-test   send a test message to Discord / the webhook
#
# Runs on the busybox userland of the rclone image: POSIX sh only.

set -u
# No globbing anywhere: exclude patterns such as *.part must reach rclone untouched.
set -f

APP_DIR=$(dirname "$0")
JOBS_FILE=${JOBS_FILE:-/etc/gdrive-bridge/jobs.conf}
STATE_DIR=${STATE_DIR:-/state}
LOG_DIR=${LOG_DIR:-/logs}
LOG_FILE="$LOG_DIR/uploader.log"
LOG_MAX_BYTES=${LOG_MAX_BYTES:-5242880}
UPLOAD_INTERVAL=${UPLOAD_INTERVAL:-300}
RUN_NOW_POLL=${RUN_NOW_POLL:-10}
MIN_AGE=${MIN_AGE:-2m}
UPLOAD_EXCLUDES=${UPLOAD_EXCLUDES-*.part,*.tmp,.~*}
RCLONE_LOG_LEVEL=${RCLONE_LOG_LEVEL:-INFO}
RCLONE_EXTRA_FLAGS=${RCLONE_EXTRA_FLAGS:-}
HEALTH_REMOTE=${HEALTH_REMOTE-gdrive:}
LOCK_STALE_AFTER=${LOCK_STALE_AFTER:-21600}
NOTIFY_WEBHOOK_URL=${NOTIFY_WEBHOOK_URL:-}
NOTIFY_ON=${NOTIFY_ON:-failure}
NOTIFY_AUTH_HEADER=${NOTIFY_AUTH_HEADER:-}
NOTIFY_TIMEOUT=${NOTIFY_TIMEOUT:-15}
# Discord: a short readable message, separate from the JSON webhook above.
DISCORD_WEBHOOK_URL=${DISCORD_WEBHOOK_URL:-}
DISCORD_NOTIFY_ON=${DISCORD_NOTIFY_ON:-change}
# A remote check slower than this many seconds is logged with a hint.
SLOW_CHECK_SECS=${SLOW_CHECK_SECS:-10}
case "$SLOW_CHECK_SECS" in '' | *[!0-9]*) SLOW_CHECK_SECS=10 ;; esac
# Name of this server. jobs.conf may use ${HOST_LABEL} in paths, e.g.
# gdrive:servers/${HOST_LABEL}/uploads, so servers never overwrite each other.
HOST_LABEL=${HOST_LABEL:-}

# "path" jobs: the host's / is mounted read-only at HOST_ROOT.
HOST_ROOT=${HOST_ROOT:-/host}
PATHS_REMOTE=${PATHS_REMOTE:-gdrive:}
# Minutes between two "path" scans in scheduled runs (big folders are costly
# to compare). startup, run-now and --once runs always scan.
PATHS_INTERVAL=${PATHS_INTERVAL:-60}
case "$PATHS_INTERVAL" in '' | *[!0-9]*) PATHS_INTERVAL=60 ;; esac
# Host folder of rclone.conf: never uploaded by a path job.
HOST_RCLONE_CONFIG_DIR=${HOST_RCLONE_CONFIG_DIR:-/opt/gdrive-bridge/rclone}

LOCK_DIR="$STATE_DIR/.lock"
RUN_NOW_FLAG="$STATE_DIR/run-now"
HAVE_LOCK=0
TMP=""

# Flags added to every rclone call. JSON logs give us exact per-call stats;
# fmtlog.awk turns them back into readable lines.
# --skip-links: symlinks are skipped quietly. We never use --copy-links (a link
# would upload the same file twice, or something outside the source folder).
# shellcheck disable=SC2086
COMMON_FLAGS="--log-level $RCLONE_LOG_LEVEL --use-json-log --stats-one-line --stats-log-level NOTICE --skip-links $RCLONE_EXTRA_FLAGS"

# ---------------------------------------------------------------- helpers ---

ts() { date '+%Y-%m-%d %H:%M:%S'; }

log() {
    _logline="$(ts) [uploader] $*"
    printf '%s\n' "$_logline"
    printf '%s\n' "$_logline" >>"$LOG_FILE" 2>/dev/null || true
}

iso_now() {
    _d=$(date '+%Y-%m-%dT%H:%M:%S%z')
    # +0600 -> +06:00
    printf '%s:%s' "${_d%??}" "${_d#"${_d%??}"}"
}

json_esc() {
    printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | tr -d '\000-\037'
}

# HOST_LABEL is used in remote paths: one plain path segment, explicitly set.
host_label_ok() {
    case "$HOST_LABEL" in '' | CHANGE_ME | . | .. | *[!A-Za-z0-9._-]*) return 1 ;; *) return 0 ;; esac
}

is_uint() {
    case "$1" in '' | *[!0-9]*) return 1 ;; *) return 0 ;; esac
}

rotate_log() {
    [ -f "$LOG_FILE" ] || return 0
    _size=$(wc -c <"$LOG_FILE" 2>/dev/null || echo 0)
    if [ "$_size" -gt "$LOG_MAX_BYTES" ]; then
        mv -f "$LOG_FILE.1" "$LOG_FILE.2" 2>/dev/null || true
        mv -f "$LOG_FILE" "$LOG_FILE.1" 2>/dev/null || true
    fi
}

# Join a remote path and a child name: "gdrive:" + x -> "gdrive:x", "gdrive:a" + x -> "gdrive:a/x".
join_remote() {
    case "$1" in
        *: | */) printf '%s%s' "$1" "$2" ;;
        *) printf '%s/%s' "$1" "$2" ;;
    esac
}

# Prints the backend type of a remote path ("drive", "alias", ...),
# "local" for a plain path, or nothing when the remote is not configured.
remote_type() {
    case "$1" in
        /* | ./*) echo local; return 0 ;;
        *:*) ;;
        *) echo local; return 0 ;;
    esac
    printf '%s\n' "$REMOTES" | awk -v n="${1%%:*}:" '$1 == n { print $2; exit }'
}

# ------------------------------------------------------------------ lock ---
# mkdir is atomic. The lock records "hostname pid"; a lock left by a dead
# process in this container, or one older than LOCK_STALE_AFTER, is stale.

acquire_lock() {
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        echo "$(hostname) $$" >"$LOCK_DIR/owner"
        HAVE_LOCK=1
        return 0
    fi
    _owner=$(cat "$LOCK_DIR/owner" 2>/dev/null || true)
    _ohost=${_owner% *}
    _opid=${_owner##* }
    _mtime=$(stat -c %Y "$LOCK_DIR" 2>/dev/null || echo 0)
    _age=$(($(date +%s) - _mtime))
    _stale=0
    if [ "$_age" -gt "$LOCK_STALE_AFTER" ]; then
        _stale=1
    elif [ -n "$_owner" ] && [ "$_ohost" = "$(hostname)" ]; then
        if [ "$_opid" = "$$" ] || ! kill -0 "$_opid" 2>/dev/null; then _stale=1; fi
    fi
    [ "$_stale" -eq 1 ] || return 1
    log "removing stale lock (owner: ${_owner:-unknown}, age ${_age}s)"
    release_lock_force
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        echo "$(hostname) $$" >"$LOCK_DIR/owner"
        HAVE_LOCK=1
        return 0
    fi
    return 1
}

release_lock_force() {
    rm -f "$LOCK_DIR/owner"
    rmdir "$LOCK_DIR" 2>/dev/null || true
}

release_lock() {
    if [ "$HAVE_LOCK" -eq 1 ]; then
        release_lock_force
        HAVE_LOCK=0
    fi
}

cleanup_tmp() {
    if [ -n "$TMP" ] && [ -d "$TMP" ]; then
        rm -f "$TMP"/* 2>/dev/null
        rmdir "$TMP" 2>/dev/null || true
    fi
    TMP=""
}

on_signal() {
    log "stop signal received, exiting"
    release_lock
    cleanup_tmp
    exit 143
}
trap on_signal TERM INT

# ---------------------------------------------------------------- rclone ---

# rc_job [--allow-missing] <rclone args...>
# Runs one rclone call, streams its log, adds its stats to the current job.
# --allow-missing: exit code 3 ("directory not found") counts as success.
rc_job() {
    _allow_missing=0
    if [ "$1" = "--allow-missing" ]; then _allow_missing=1; shift; fi
    log "+ rclone $* $COMMON_FLAGS"
    # shellcheck disable=SC2086
    { rclone "$@" $COMMON_FLAGS </dev/null 2>&1; echo "$?" >"$TMP/rc"; } |
        awk -v logfile="$LOG_FILE" -v statsfile="$TMP/stats" -v prefix="[rclone]" -f "$APP_DIR/fmtlog.awk"
    _rc=$(cat "$TMP/rc" 2>/dev/null || echo 1)
    _t=0 _b=0 _d=0 _err=""
    if [ -f "$TMP/stats" ]; then
        read -r _t _b _d <"$TMP/stats" || true
        _err=$(sed -n '2p' "$TMP/stats")
    fi
    J_FILES=$((J_FILES + ${_t:-0}))
    J_BYTES=$((J_BYTES + ${_b:-0}))
    # Remote deletions are counted from rclone's "Deleted" lines (INFO level).
    [ "$1" = delete ] && J_DELETED=$((J_DELETED + ${_d:-0}))
    if [ "$_rc" -eq 0 ]; then return 0; fi
    if [ "$_rc" -eq 3 ] && [ "$_allow_missing" -eq 1 ]; then return 0; fi
    J_STATUS=fail
    J_ERR=${_err:-"rclone $1 exited with code $_rc"}
    return 1
}

# ------------------------------------------------------------------ jobs ---

# run_job <mode> <src> <dst> [retention_days]
# Sets J_STATUS (ok|fail|skipped), J_FILES, J_BYTES, J_DELETED, J_ERR.
run_job() {
    _mode=$1 _src=$2 _dst=$3 _ret=${4:-}
    J_STATUS=ok J_FILES=0 J_BYTES=0 J_DELETED=0 J_ERR=""

    case "$_mode" in move | copy) ;; *)
        J_STATUS=fail J_ERR="unknown mode '$_mode' (use move or copy)"; return ;;
    esac
    case "$_src" in /*) ;; *)
        J_STATUS=fail J_ERR="source must be an absolute path inside the container"; return ;;
    esac
    case "$_dst" in *:*) ;; *)
        J_STATUS=fail J_ERR="destination must be a remote path like gdrive:folder"; return ;;
    esac
    if [ -n "$_ret" ] && ! is_uint "$_ret"; then
        J_STATUS=fail J_ERR="retention_days must be a whole number"; return
    fi
    _rtype=$(remote_type "$_dst")
    if [ -z "$_rtype" ]; then
        J_STATUS=fail J_ERR="remote '${_dst%%:*}' is not defined in rclone.conf"; return
    fi
    if [ ! -d "$_src" ]; then
        J_STATUS=skipped J_ERR="source directory $_src does not exist yet"; return
    fi

    # Create the destination first. A new Google account or a new rclone.conf
    # starts with an empty Drive, and rclone creates folders only when it
    # uploads a file; until then retention would find no folder. mkdir does
    # nothing when the folder exists.
    rc_job mkdir "$_dst" || true

    # Filters for uploads: skip partial files and files that are still young.
    set -- --min-age "$MIN_AGE"
    _ifs=$IFS
    IFS=,
    for _p in $UPLOAD_EXCLUDES; do
        [ -n "$_p" ] && set -- "$@" --exclude "$_p"
    done
    IFS=$_ifs

    if [ "$_mode" = move ]; then
        # rclone never removes the root of a move, so moving each top-level
        # folder on its own keeps the per-project folders (misc/, <project>/, ...)
        # alive. Other containers bind-mount them; deleting one would leave
        # those containers writing into a removed directory.
        find "$_src" -mindepth 1 -maxdepth 1 -type d | sort >"$TMP/dirs"
        while IFS= read -r _dir; do
            rc_job move "$_dir" "$(join_remote "$_dst" "${_dir##*/}")" --delete-empty-src-dirs "$@" || true
        done <"$TMP/dirs"
        # Loose files directly in the outbox root.
        rc_job move "$_src" "$_dst" --max-depth 1 "$@" || true
    else
        rc_job copy "$_src" "$_dst" "$@" || true
    fi

    # Retention runs only after a clean upload, so a broken source never
    # combines with remote deletions.
    if [ -n "$_ret" ] && [ "$J_STATUS" = ok ]; then
        if [ "$_rtype" = drive ]; then
            # Delete for real: trashed files still count against the Drive quota.
            # --drive-use-created-date: the age counts from the upload to Drive.
            # rclone keeps a file's own modification time, so without it an old
            # file put in the outbox would be deleted right after its upload.
            rc_job --allow-missing delete "$_dst" --min-age "${_ret}d" \
                --drive-use-trash=false --drive-use-created-date || true
        else
            rc_job --allow-missing delete "$_dst" --min-age "${_ret}d" || true
        fi
        [ "$J_STATUS" = ok ] && { rc_job --allow-missing rmdirs "$_dst" --leave-root || true; }
    fi
}

# run_path_job <host-path>
# Copies a host file or folder to $PATHS_REMOTE servers/<HOST_LABEL>/files/<path>.
# Sets the same J_* variables as run_job, plus P_DST.
run_path_job() {
    _hp=$1
    J_STATUS=ok J_FILES=0 J_BYTES=0 J_DELETED=0 J_ERR="" P_DST=""

    # "/etc/nginx/" -> "/etc/nginx"
    while [ "$_hp" != / ] && [ "${_hp%/}" != "$_hp" ]; do _hp=${_hp%/}; done
    case "$_hp" in /*) ;; *)
        J_STATUS=fail J_ERR="path must be a full path starting with /"; return ;;
    esac
    case "$_hp/" in */../* | */./*)
        J_STATUS=fail J_ERR="path must not contain . or .. parts"; return ;;
    esac
    # Never the whole disk, kernel/virtual folders, docker's live data (copying
    # running database files gives broken backups) or our own mount.
    case "$_hp" in
        / | /proc | /proc/* | /sys | /sys/* | /dev | /dev/* | /run | /run/* | \
            /var/lib/docker | /var/lib/docker/* | "$HOST_ROOT" | "$HOST_ROOT"/*)
            J_STATUS=fail J_ERR="path $_hp is not allowed (whole disk, system or docker folder)"; return ;;
    esac
    case "$_hp" in "$HOST_RCLONE_CONFIG_DIR" | "$HOST_RCLONE_CONFIG_DIR"/*)
        J_STATUS=fail J_ERR="the rclone config folder is never uploaded"; return ;;
    esac
    if ! host_label_ok; then
        J_STATUS=fail J_ERR="HOST_LABEL is empty or invalid ('$HOST_LABEL'): set it in .env"; return
    fi
    _rel=${_hp#/}
    _base=$(join_remote "$PATHS_REMOTE" "servers/$HOST_LABEL/files")
    P_DST=$(join_remote "$_base" "$_rel")
    if [ -z "$(remote_type "$PATHS_REMOTE")" ]; then
        J_STATUS=fail J_ERR="remote '${PATHS_REMOTE%%:*}' is not defined in rclone.conf"; return
    fi

    # rclone.conf (and the temp files rclone writes next to it) are never
    # uploaded; the whole config folder is skipped when it is inside the path.
    set -- --min-age "$MIN_AGE" --exclude 'rclone.conf*'
    case "$HOST_RCLONE_CONFIG_DIR" in "$_hp"/*)
        set -- "$@" --exclude "/${HOST_RCLONE_CONFIG_DIR#"$_hp"/}/**" ;;
    esac
    _ifs=$IFS
    IFS=,
    for _p in $UPLOAD_EXCLUDES; do
        [ -n "$_p" ] && set -- "$@" --exclude "$_p"
    done
    IFS=$_ifs

    _src="$HOST_ROOT$_hp"
    if [ -d "$_src" ]; then
        rc_job copy "$_src" "$P_DST" "$@" || true
    elif [ -f "$_src" ]; then
        # A single file goes into its parent folder on the remote.
        case "$_rel" in */*) _dir=$(join_remote "$_base" "${_rel%/*}") ;; *) _dir=$_base ;; esac
        rc_job copy "$_src" "$_dir" "$@" || true
    else
        J_STATUS=skipped J_ERR="$_hp does not exist on the host"
    fi
}

# Appends one job object to $TMP/jobs.json (comma handling included).
# job_done <job line>: adds the job to the run totals and the failure list.
job_done() {
    _tfiles=$((_tfiles + J_FILES)) _tbytes=$((_tbytes + J_BYTES))
    [ "$J_STATUS" = fail ] || return 0
    printf '• %s: %s\n' "$1" "$(printf '%s' "$J_ERR" | cut -c1-200)" >>"$TMP/failures"
}

add_job_json() {
    [ "$_n" -gt 1 ] && printf ',\n' >>"$TMP/jobs.json"
    printf '    {"mode": "%s", "src": "%s", "dst": "%s", "retention_days": %s, "status": "%s", "files": %s, "bytes": %s, "deleted_remote": %s, "error": "%s"}' \
        "$(json_esc "$1")" "$(json_esc "$2")" "$(json_esc "$3")" "$4" \
        "$J_STATUS" "$J_FILES" "$J_BYTES" "$J_DELETED" "$(json_esc "$J_ERR")" >>"$TMP/jobs.json"
}

# -------------------------------------------------------------- one run ---

# Webhook URLs are never logged: they carry a token.
webhook_post() {
    set -- -q -T "$NOTIFY_TIMEOUT" -O /dev/null --header 'Content-Type: application/json'
    [ -n "$NOTIFY_AUTH_HEADER" ] && set -- "$@" --header "$NOTIFY_AUTH_HEADER"
    wget "$@" --post-file "$STATE_DIR/last_run.json" "$NOTIFY_WEBHOOK_URL"
}

notify() {
    _status=$1 _prev=$2
    [ -n "$NOTIFY_WEBHOOK_URL" ] || return 0
    case "$NOTIFY_ON" in
        always) ;;
        change) [ "$_status" != "$_prev" ] || return 0 ;;
        *) [ "$_status" != ok ] || return 0 ;;
    esac
    if webhook_post; then
        log "webhook: sent (status=$_status)"
    else
        log "webhook: POST failed (status=$_status)"
    fi
}

# human_bytes <n>: 1536 -> "1.5 KB"
human_bytes() {
    awk -v b="${1:-0}" 'BEGIN {
        split("B KB MB GB TB", u, " "); i = 1
        while (b >= 1024 && i < 5) { b /= 1024; i++ }
        if (i == 1) printf "%d %s", b, u[i]; else printf "%.1f %s", b, u[i]
    }'
}

# discord_send <text file>: posts the file as one Discord message.
discord_send() {
    _content=$(tr -d '\000-\011\013-\037' <"$1" |
        sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | awk '{ printf "%s\\n", $0 }')
    printf '{"username": "gdrive-bridge", "content": "%s"}' "$_content" >"$1.json"
    wget -q -T "$NOTIFY_TIMEOUT" -O /dev/null \
        -U "DiscordBot (https://github.com/shishirRsiam/gdrive-bridge, ${GDRIVE_BRIDGE_VERSION:-dev})" \
        --header 'Content-Type: application/json' --post-file "$1.json" "$DISCORD_WEBHOOK_URL"
}

# discord_when: "2026-11-30 01:30:46 UTC+06:00" (TZ from .env)
discord_when() {
    _z=$(date +%z)
    printf '🕐 %s UTC%s:%s\n' "$(ts)" "${_z%??}" "${_z#???}"
}

# discord_log_block <first log line> <max bytes>
# This run's log lines, shortened for Discord (a message holds 2000 characters):
# date dropped (the header has it); rclone's common flags, excludes and
# fixed flags and the rate-limiter line left out. Too long: rclone INFO/STATS
# lines go first, then the oldest lines.
discord_log_block() {
    tail -n +"$1" "$LOG_FILE" 2>/dev/null |
        grep -v 'Starting transaction limiter' |
        sed -e 's/^[0-9-]* \([0-9:]*\) /\1 /' -e '/+ rclone /s/ --log-level .*//' \
            -e '/+ rclone /s/ --exclude [^ ]*//g' \
            -e '/+ rclone /s/ --\(delete-empty-src-dirs\|leave-root\|drive-use-trash=false\|drive-use-created-date\)//g' \
            -e 's/ \[uploader\] / /' -e 's/ \[rclone\] /   /' -e "s/\`\`\`/'''/g" |
        awk -v max="$2" '
            {
                line[NR] = $0; all += length($0) + 1
                if ($0 !~ /^[0-9:]+   (INFO|STATS) /) { keep[NR] = 1; kept += length($0) + 1 }
            }
            END {
                if (all <= max) { for (i = 1; i <= NR; i++) print line[i]; exit }
                if (kept + 40 <= max) {
                    print "(rclone INFO lines left out)"
                    for (i = 1; i <= NR; i++) if (keep[i]) print line[i]
                    exit
                }
                n = 0; used = 70
                for (i = NR; i >= 1; i--) {
                    if (!keep[i]) continue
                    if (used + length(line[i]) + 1 > max) break
                    used += length(line[i]) + 1; out[++n] = line[i]
                }
                print "(older lines cut, full log: docker compose logs uploader)"
                for (i = n; i >= 1; i--) print out[i]
            }'
}

# discord_notify <status> <previous status> <trigger>
# Uses run_once's totals (_n _nfail _tfiles _tbytes _dur _logstart) and $TMP/failures.
#   change   (default) startup, every failure that follows an ok run, and recovery
#   failure  every failed run
#   always   every run
discord_notify() {
    _st=$1 _pv=$2 _tr=$3
    [ -n "$DISCORD_WEBHOOK_URL" ] || return 0
    case "$DISCORD_NOTIFY_ON" in
        always) ;;
        failure) [ "$_st" != ok ] || return 0 ;;
        *) [ "$_st" != "$_pv" ] || [ "$_tr" = startup ] || return 0 ;;
    esac
    _who=${HOST_LABEL:-$(hostname)}
    _msg="$TMP/discord.txt"
    if [ "$_st" = ok ]; then
        _head="✅ **$_who**: backup ok"
        [ -n "$_pv" ] && [ "$_pv" != ok ] && _head="✅ **$_who**: backup ok again"
        printf '%s (%s, %ss): %s jobs, %s files, %s\n' "$_head" "$_tr" "$_dur" \
            "$_n" "$_tfiles" "$(human_bytes "$_tbytes")" >"$_msg"
    else
        printf '❌ **%s**: backup FAILED (%s, %ss): %s of %s jobs failed\n' \
            "$_who" "$_tr" "$_dur" "$_nfail" "$_n" >"$_msg"
        head -n 3 "$TMP/failures" 2>/dev/null | cut -c1-160 >>"$_msg" || true
    fi
    discord_when >>"$_msg"
    _left=$((1850 - $(wc -c <"$_msg")))
    {
        echo '```'
        discord_log_block "$_logstart" "$_left"
        echo '```'
    } >>"$_msg"
    if discord_send "$_msg"; then
        log "discord: sent (status=$_st)"
    else
        log "discord: POST failed (status=$_st)"
    fi
}

# --notify-test: one test message to every configured target.
notify_test() {
    _rc=0 _any=0
    TMP=$(mktemp -d)
    if [ -n "$DISCORD_WEBHOOK_URL" ]; then
        _any=1
        {
            printf '🔔 **%s**: gdrive-bridge %s test message. Notifications work.\n' \
                "${HOST_LABEL:-$(hostname)}" "${GDRIVE_BRIDGE_VERSION:-dev}"
            discord_when
            echo '```'
            echo "$(date +%H:%M:%S) every message shows its run's log in a block like this"
            echo '```'
        } >"$TMP/discord.txt"
        if discord_send "$TMP/discord.txt"; then echo "discord: sent"; else
            echo "discord: FAILED (check DISCORD_WEBHOOK_URL in .env)"; _rc=1
        fi
    fi
    if [ -n "$NOTIFY_WEBHOOK_URL" ]; then
        _any=1
        if [ ! -f "$STATE_DIR/last_run.json" ]; then
            echo "webhook: skipped (no last_run.json yet, wait for the first run)"
        elif webhook_post; then echo "webhook: sent last_run.json"; else
            echo "webhook: FAILED (check NOTIFY_WEBHOOK_URL in .env)"; _rc=1
        fi
    fi
    cleanup_tmp
    if [ "$_any" -eq 0 ]; then
        echo "no notification target: set DISCORD_WEBHOOK_URL or NOTIFY_WEBHOOK_URL in .env"
        return 1
    fi
    return "$_rc"
}

run_once() {
    _trigger=$1
    rotate_log
    if ! acquire_lock; then
        log "another run is still in progress (lock $LOCK_DIR), skipping"
        return 75
    fi
    TMP=$(mktemp -d)
    _started=$(iso_now)
    _t0=$(date +%s)
    # Where this run's lines start in the log file (for the Discord message).
    _logstart=$(($(wc -l <"$LOG_FILE" 2>/dev/null || echo 0) + 1))
    log "run started (trigger: $_trigger)"

    # rclone listremotes never prints secrets, only "name: type".
    REMOTES=$(rclone listremotes --long 2>/dev/null || true)

    # One cheap remote check per run (the healthcheck itself only reads files).
    _hc_status=skipped _hc_err="" _hc_secs=0
    : >"$TMP/failures"
    if [ -n "$HEALTH_REMOTE" ]; then
        _hc_t0=$(date +%s)
        if rclone lsd "$HEALTH_REMOTE" --log-level ERROR >/dev/null 2>"$TMP/hc"; then
            _hc_status=ok
        else
            _hc_status=fail
            _hc_err=$(tail -n 1 "$TMP/hc" | cut -c1-300)
        fi
        _hc_secs=$(($(date +%s) - _hc_t0))
        if [ "$_hc_status" = fail ]; then
            log "remote check FAILED for $HEALTH_REMOTE (${_hc_secs}s): $_hc_err"
            printf '• remote check %s: %s\n' "$HEALTH_REMOTE" "$_hc_err" >>"$TMP/failures"
        elif [ "$_hc_secs" -ge "$SLOW_CHECK_SECS" ]; then
            # rclone waits quietly when Google rate limits it. That is common with
            # rclone's shared client ID; an own client ID fixes it.
            log "remote check: ok but slow (${_hc_secs}s), Google is probably rate limiting." \
                "Use your own client ID: docs/guide/01-google-client-id.md"
        else
            log "remote check: ok (${_hc_secs}s)"
        fi
    fi

    _overall=ok _n=0 _nfail=0 _npaths=0 _tfiles=0 _tbytes=0
    : >"$TMP/jobs.json"
    # Path scans run on every non-scheduled run, otherwise every PATHS_INTERVAL minutes.
    _paths_due=1
    if [ "$_trigger" = schedule ] && [ -s "$STATE_DIR/paths_last_run" ]; then
        _since=$(($(date +%s) - $(cat "$STATE_DIR/paths_last_run")))
        [ "$_since" -lt $((PATHS_INTERVAL * 60)) ] && _paths_due=0
    fi
    if [ ! -r "$JOBS_FILE" ]; then
        log "jobs file $JOBS_FILE not readable"
        _overall=fail
    else
        # Read the jobs into a file first: job runs must not consume this loop's stdin.
        grep -v '^[[:space:]]*#' "$JOBS_FILE" | grep -v '^[[:space:]]*$' >"$TMP/jobs.list" || true
        while IFS= read -r _line; do
            # "path <host-path>": the rest of the line is the path (spaces allowed).
            case "$_line" in "path "* | "path	"*)
                _npaths=$((_npaths + 1))
                [ "$_paths_due" -eq 1 ] || continue
                _hp=$(printf '%s\n' "$_line" | sed 's/^path[[:space:]]*//; s/[[:space:]]*$//')
                _n=$((_n + 1))
                log "job $_n: path $_hp"
                run_path_job "$_hp"
                [ "$J_STATUS" = fail ] && { _overall=fail; _nfail=$((_nfail + 1)); }
                log "job $_n: $J_STATUS (files=$J_FILES bytes=$J_BYTES)${J_ERR:+ - $J_ERR}"
                job_done "$_line"
                add_job_json path "$_hp" "$P_DST" null
                continue
                ;;
            esac
            _label_err=""
            # shellcheck disable=SC2016  # the literal text ${HOST_LABEL}
            case "$_line" in *'${HOST_LABEL}'*)
                if host_label_ok; then
                    _line=$(printf '%s\n' "$_line" | sed "s/\${HOST_LABEL}/$HOST_LABEL/g")
                else
                    _label_err="HOST_LABEL is empty or invalid ('$HOST_LABEL'): set it in .env (letters, digits, . _ -)"
                fi
                ;;
            esac
            # shellcheck disable=SC2086
            set -- $_line
            _n=$((_n + 1))
            log "job $_n: $*"
            if [ -n "$_label_err" ]; then
                # Never fall back to a shared path: that is how servers overwrite each other.
                J_STATUS=fail J_FILES=0 J_BYTES=0 J_DELETED=0 J_ERR=$_label_err
            elif [ $# -lt 3 ] || [ $# -gt 4 ]; then
                J_STATUS=fail J_FILES=0 J_BYTES=0 J_DELETED=0
                J_ERR="bad line, expected: <mode> <path> <remote> [retention_days]"
            else
                run_job "$@"
            fi
            [ "$J_STATUS" = fail ] && { _overall=fail; _nfail=$((_nfail + 1)); }
            log "job $_n: $J_STATUS (files=$J_FILES bytes=$J_BYTES deleted=$J_DELETED)${J_ERR:+ - $J_ERR}"
            job_done "$_line"
            _retjson=null
            is_uint "${4:-}" && _retjson=$4
            add_job_json "${1:-}" "${2:-}" "${3:-}" "$_retjson"
        done <"$TMP/jobs.list"
        if [ "$_npaths" -gt 0 ]; then
            if [ "$_paths_due" -eq 1 ]; then
                date +%s >"$STATE_DIR/paths_last_run"
            else
                log "path jobs: next scan within ${PATHS_INTERVAL} min (PATHS_INTERVAL)"
            fi
        fi
    fi
    [ "$_hc_status" = fail ] && _overall=fail

    _finished=$(iso_now)
    _dur=$(($(date +%s) - _t0))
    _prev=$(cat "$STATE_DIR/last_status" 2>/dev/null || true)
    {
        printf '{\n  "service": "gdrive-bridge",\n  "host": "%s",\n' "$(json_esc "${HOST_LABEL:-$(hostname)}")"
        printf '  "trigger": "%s",\n  "started_at": "%s",\n  "finished_at": "%s",\n' "$_trigger" "$_started" "$_finished"
        printf '  "duration_seconds": %s,\n  "status": "%s",\n' "$_dur" "$_overall"
        printf '  "remote_check": {"target": "%s", "status": "%s", "seconds": %s, "error": "%s"},\n' \
            "$(json_esc "$HEALTH_REMOTE")" "$_hc_status" "$_hc_secs" "$(json_esc "$_hc_err")"
        printf '  "paths_scanned": %s,\n' "$([ "$_npaths" -gt 0 ] && [ "$_paths_due" -eq 1 ] && echo true || echo false)"
        printf '  "jobs_total": %s,\n  "jobs_failed": %s,\n  "jobs": [\n' "$_n" "$_nfail"
        cat "$TMP/jobs.json"
        printf '\n  ]\n}\n'
    } >"$STATE_DIR/last_run.json.tmp"
    # Atomic replace: readers never see a half-written file.
    mv -f "$STATE_DIR/last_run.json.tmp" "$STATE_DIR/last_run.json"
    echo "$_overall" >"$STATE_DIR/last_status"
    [ "$_overall" = ok ] && date +%s >"$STATE_DIR/last_success"

    log "run finished: $_overall ($_n jobs, $_nfail failed, ${_dur}s)"
    # Discord first: its log block then ends with the "run finished" line.
    discord_notify "$_overall" "$_prev" "$_trigger"
    notify "$_overall" "$_prev"
    cleanup_tmp
    release_lock
    [ "$_overall" = ok ]
}

# ------------------------------------------------------------------ main ---

mkdir -p "$STATE_DIR" "$LOG_DIR"

case "${1:-}" in
    --once)
        run_once once
        exit $?
        ;;
    --notify-test)
        notify_test
        exit $?
        ;;
    "" | --daemon) ;;
    *)
        echo "usage: $0 [--once | --notify-test]" >&2
        exit 2
        ;;
esac

# Daemon mode. Only one daemon may use a state dir, so a lock found now is
# left over from a previous life of this container.
release_lock_force
rm -f "$RUN_NOW_FLAG"
date +%s >"$STATE_DIR/daemon_started"
log "starting: interval=${UPLOAD_INTERVAL}s min_age=$MIN_AGE jobs=$JOBS_FILE tz=${TZ:-UTC}"

trigger=startup
while :; do
    run_once "$trigger" || true
    trigger=schedule
    waited=0
    while [ "$waited" -lt "$UPLOAD_INTERVAL" ]; do
        if [ -e "$RUN_NOW_FLAG" ]; then
            rm -f "$RUN_NOW_FLAG"
            trigger=run-now
            log "run-now flag found"
            break
        fi
        # Background sleep + wait so TERM is handled at once.
        sleep "$RUN_NOW_POLL" &
        wait $!
        waited=$((waited + RUN_NOW_POLL))
    done
done
