#!/bin/sh
# End-to-end tests for the gdrive-bridge image. No Google access needed: the
# remote "gdrive" is an rclone alias that points to a local temp directory.
#
#   sh tests/run.sh                         builds the image from this checkout
#   TEST_IMAGE=ghcr.io/...:v1.0 sh tests/run.sh   tests an existing image
#
# Needs docker + docker compose v2.
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d "${TMPDIR:-/tmp}/gdrive-bridge-test.XXXXXX")
PROJECT="gdbtest$$"
# What HOST_LABEL turns into on the fake remote.
R="$T/remote/servers/testhost"
PASS=0
FAIL=0

compose() {
    docker compose -p "$PROJECT" --env-file "$T/test.env" \
        -f "$ROOT/deploy/docker-compose.yml" -f "$ROOT/tests/compose.test.yml" "$@"
}

cleanup() {
    compose down --remove-orphans --timeout 5 >/dev/null 2>&1 || true
    if [ "${KEEP_TEST_DIR:-0}" = 1 ]; then
        echo "test dir kept: $T"
    else
        rm -rf "$T"
    fi
}
trap cleanup EXIT

check() {
    _desc=$1
    shift
    if "$@"; then
        PASS=$((PASS + 1))
        echo "  PASS  $_desc"
    else
        FAIL=$((FAIL + 1))
        echo "  FAIL  $_desc"
    fi
}

exists() { [ -e "$1" ]; }
missing() { [ ! -e "$1" ] && [ ! -L "$1" ]; }
json_has() { grep -q -- "$1" "$T/state/last_run.json"; }
log_has() { grep -q -- "$1" "$T/logs/uploader.log"; }
log_lacks() { ! grep -q -- "$1" "$T/logs/uploader.log"; }
old() { touch -d "$1" "$2"; }
hook_has() { cat "$T"/hook/request.*.txt 2>/dev/null | grep -q -- "$1"; }
wait_hook() { _i=0; while [ "$_i" -lt 60 ]; do hook_has "$1" && return 0; sleep 1; _i=$((_i + 1)); done; return 1; }
health_ok() { compose exec -T uploader /bin/sh /app/healthcheck.sh >/dev/null; }
health_fails() { ! compose exec -T uploader /bin/sh /app/healthcheck.sh >/dev/null; }

# Waits until last_run.json mentions the given trigger (max 60 s).
wait_trigger() {
    _i=0
    while [ "$_i" -lt 60 ]; do
        grep -q "\"trigger\": \"$1\"" "$T/state/last_run.json" 2>/dev/null && return 0
        sleep 1
        _i=$((_i + 1))
    done
    return 1
}

# ------------------------------------------------------------------ image ---
if [ -n "${TEST_IMAGE:-}" ]; then
    IMAGE=$TEST_IMAGE
else
    IMAGE=gdrive-bridge:test
    echo "== building $IMAGE"
    docker build -q --build-arg VERSION=test --build-arg IMAGE_REF=ghcr.io/example/gdrive-bridge \
        -t "$IMAGE" "$ROOT" >/dev/null
fi

# ------------------------------------------------------------------ setup ---
mkdir -p "$T/config" "$T/outbox/app/nested" "$T/outbox/pg" "$T/data/daily" "$T/data/empty" \
    "$R/uploads/app" "$R/uploads/olddir" "$R/reports/daily" \
    "$T/state" "$T/logs" "$T/hook"

cat >"$T/config/rclone.conf" <<'EOF'
[gdrive]
type = alias
remote = /remote
EOF

cat >"$T/test.env" <<EOF
GDRIVE_BRIDGE_IMAGE=$IMAGE
HOST_LABEL=testhost
RCLONE_CONFIG_DIR=$T/config
OUTBOX_DIR=$T/outbox
TEST_DATA_DIR=$T/data
STATE_DIR=$T/state
LOG_DIR=$T/logs
JOBS_FILE=$T/jobs.conf
TEST_REMOTE_DIR=$T/remote
TEST_HOOK_DIR=$T/hook
UPLOADER_USER=$(id -u):$(id -g)
UPLOAD_INTERVAL=3600
MIN_AGE=2m
RCLONE_LOG_LEVEL=INFO
RCLONE_EXTRA_FLAGS=
HEALTH_REMOTE=gdrive:
TZ=Asia/Dhaka
EOF

# Outbox content
echo archive >"$T/outbox/app/old.tar.gz"
echo deep >"$T/outbox/app/nested/deep.txt"
echo loose >"$T/outbox/root.txt"
echo partial >"$T/outbox/app/upload.tar.gz.part"
echo young >"$T/outbox/app/fresh.txt"
old "10 minutes ago" "$T/outbox/app/old.tar.gz"
old "10 minutes ago" "$T/outbox/app/nested/deep.txt"
old "10 minutes ago" "$T/outbox/root.txt"
old "10 minutes ago" "$T/outbox/app/upload.tar.gz.part"

# A read-only folder for the copy job (mounted at /data by compose.test.yml),
# with a symlink that must never be uploaded.
echo report >"$T/data/daily/report-20261101.csv"
old "10 minutes ago" "$T/data/daily/report-20261101.csv"
ln -s report-20261101.csv "$T/data/daily/report-latest.csv"

# Remote content for the retention test
echo a >"$R/uploads/app/ancient.txt"
echo b >"$R/uploads/app/recent.txt"
echo c >"$R/uploads/olddir/x.txt"
echo d >"$R/reports/daily/report-20260901.csv"
old "100 days ago" "$R/uploads/app/ancient.txt"
old "10 days ago" "$R/uploads/app/recent.txt"
old "100 days ago" "$R/uploads/olddir/x.txt"
old "61 days ago" "$R/reports/daily/report-20260901.csv"

cat >"$T/jobs.conf" <<'EOF'
# test jobs
move /outbox gdrive:servers/${HOST_LABEL}/uploads 90
move /outbox/pg nosuchremote:somewhere
copy /data/daily gdrive:servers/${HOST_LABEL}/reports/daily 60
EOF

echo "== run 1: move / copy / retention / failing job"
rc=0
compose run --rm -T uploader --once >"$T/run1.out" 2>&1 || rc=$?
check "run with a failing job exits 1" [ "$rc" -eq 1 ]
check "outbox file moved to remote" exists "$R/uploads/app/old.tar.gz"
check "moved file removed from outbox" missing "$T/outbox/app/old.tar.gz"
check "nested file moved" exists "$R/uploads/app/nested/deep.txt"
check "empty nested folder removed locally" missing "$T/outbox/app/nested"
check "loose top-level file moved" exists "$R/uploads/root.txt"
check "project folder app/ kept" [ -d "$T/outbox/app" ]
check "empty project folder pg/ kept" [ -d "$T/outbox/pg" ]
check ".part file stays in outbox" exists "$T/outbox/app/upload.tar.gz.part"
check ".part file not uploaded" missing "$R/uploads/app/upload.tar.gz.part"
check "file younger than MIN_AGE stays" exists "$T/outbox/app/fresh.txt"
check "young file not uploaded" missing "$R/uploads/app/fresh.txt"
check "copy job uploaded the file" exists "$R/reports/daily/report-20261101.csv"
check "copy job kept the local file" exists "$T/data/daily/report-20261101.csv"
check "symlink not uploaded" missing "$R/reports/daily/report-latest.csv"
check "retention deleted 100-day-old file (90d)" missing "$R/uploads/app/ancient.txt"
check "retention kept 10-day-old file" exists "$R/uploads/app/recent.txt"
check "retention removed emptied remote folder" missing "$R/uploads/olddir"
check "retention deleted 61-day-old file (60d)" missing "$R/reports/daily/report-20260901.csv"
check "last_run.json written" exists "$T/state/last_run.json"
check "overall status fail" json_has '"status": "fail"'
check "bad remote job marked fail" grep -q '"dst": "nosuchremote:somewhere".*"status": "fail"' "$T/state/last_run.json"
check "job after the failing one still ran ok" grep -q '"dst": "gdrive:servers/testhost/reports/daily".*"status": "ok", "files": 1' "$T/state/last_run.json"
check "move job counted 3 files" grep -q '"dst": "gdrive:servers/testhost/uploads".*"status": "ok", "files": 3' "$T/state/last_run.json"
check "retention count recorded (uploads: 2)" grep -q '"dst": "gdrive:servers/testhost/uploads".*"deleted_remote": 2' "$T/state/last_run.json"
check "retention count recorded (reports: 1)" grep -q '"dst": "gdrive:servers/testhost/reports/daily".*"deleted_remote": 1' "$T/state/last_run.json"
check "retention ran on the alias remote" log_has '+ rclone delete gdrive:servers/testhost/uploads --min-age 90d'
check "no Drive-only flag for a non-Drive remote" log_lacks '--drive-use-trash'
if command -v jq >/dev/null 2>&1; then
    check "last_run.json is valid JSON" jq -e . "$T/state/last_run.json" >/dev/null
fi
check "no leftover tmp state file" missing "$T/state/last_run.json.tmp"
check "lock released" missing "$T/state/.lock"

echo "== run 2: only good jobs -> ok"
cat >"$T/jobs.conf" <<'EOF'
move /outbox gdrive:servers/${HOST_LABEL}/uploads 90
copy /data/daily gdrive:servers/${HOST_LABEL}/reports/daily 60
copy /data/empty gdrive:servers/${HOST_LABEL}/fresh 30
EOF
rc=0
compose run --rm -T uploader --once >"$T/run2.out" 2>&1 || rc=$?
check "clean run exits 0" [ "$rc" -eq 0 ]
check "missing remote folder created even with nothing to upload" [ -d "$R/fresh" ]
check "no 'directory not found' when the remote folder was new" sh -c "! grep -q 'directory not found' '$T/run2.out'"
check "remote check time logged" grep -q 'remote check: ok (' "$T/run2.out"
check "remote check seconds in last_run.json" json_has '"remote_check": {"target": "gdrive:", "status": "ok", "seconds": '
check "last_run.json status ok" json_has '^  "status": "ok"'
check "last_success written" exists "$T/state/last_success"

check "per-server Drive folder used (servers/testhost)" [ -d "$R/uploads/app" ]

echo "== HOST_LABEL missing/invalid: no fallback to a shared folder"
rc=0
compose run --rm -T -e HOST_LABEL=CHANGE_ME uploader --once >"$T/label.out" 2>&1 || rc=$?
check "run with invalid HOST_LABEL exits 1" [ "$rc" -eq 1 ]
check "label error recorded in last_run.json" json_has 'HOST_LABEL is empty or invalid'
check "nothing written to servers/CHANGE_ME" missing "$T/remote/servers/CHANGE_ME"
check "no literal \${HOST_LABEL} folder on the remote" missing "$T/remote/servers/\${HOST_LABEL}"
# Restore the ok state for the following tests.
compose run --rm -T uploader --once >/dev/null 2>&1 || true

echo "== image commands: export, version, rclone passthrough"
mkdir -p "$T/export"
echo "HOST_LABEL=keepme" >"$T/export/.env"
echo "# my jobs" >"$T/export/jobs.conf"
docker run --rm -u "$(id -u):$(id -g)" -v "$T/export:/out" "$IMAGE" export >"$T/export.out" 2>&1 || true
check "export wrote docker-compose.yml" exists "$T/export/docker-compose.yml"
check "export wrote install.sh and scripts" exists "$T/export/scripts/update.sh"
check "export wrote examples" exists "$T/export/examples/any-app/compose.snippet.yml"
check "export has no Odoo filestore example" missing "$T/export/examples/odoo-filestore"
check "export has no Postgres example" missing "$T/export/examples/postgres-backup"
check "export has no restore-test script" missing "$T/export/scripts/restore-test.sh"
check "no filestore command in the image" sh -c "! docker run --rm '$IMAGE' --help 2>/dev/null | grep -q filestore && ! docker run --rm --entrypoint grep '$IMAGE' -q filestore /app/entrypoint.sh"
check "export kept the existing .env" grep -qx 'HOST_LABEL=keepme' "$T/export/.env"
check "export kept the existing jobs.conf" grep -qx '# my jobs' "$T/export/jobs.conf"
check "export wrote VERSION" exists "$T/export/VERSION"
if [ -z "${TEST_IMAGE:-}" ]; then
    check "export pinned the image version in .env.example" \
        grep -qx 'GDRIVE_BRIDGE_IMAGE=ghcr.io/example/gdrive-bridge:test' "$T/export/.env.example"
    check "version command" sh -c "docker run --rm '$IMAGE' version | grep -qx test"
fi
docker run --rm "$IMAGE" token >"$T/token1.out" 2>&1 || true
check "token: refuses without a mounted folder" grep -q 'no folder mounted' "$T/token1.out"
mkdir -p "$T/tok"
docker run --rm -v "$T/tok:/config/rclone" "$IMAGE" token </dev/null >"$T/token2.out" 2>&1 || true
check "token: refuses without a terminal (-it)" grep -q 'add -it' "$T/token2.out"
check "token: wrote nothing on refusal" missing "$T/tok/rclone.conf"
check "other commands go to rclone" sh -c "docker run --rm '$IMAGE' --version | grep -q '^rclone v1\.68'"

echo "== path jobs: back up host files and folders by their path"
H="$T/hostfiles"
F="$R/files${H}"                 # where they land: servers/testhost/files/<host path>
mkdir -p "$H/conf/sub" "$H/with space" "$H/secret"
echo a >"$H/conf/app.ini"
echo b >"$H/conf/sub/nested.ini"
echo c >"$H/conf/upload.part"
echo token >"$H/conf/rclone.conf"
echo d >"$H/single.txt"
echo e >"$H/with space/x.txt"
for f in "$H/conf/app.ini" "$H/conf/sub/nested.ini" "$H/conf/upload.part" "$H/conf/rclone.conf" \
    "$H/single.txt" "$H/with space/x.txt"; do old "10 minutes ago" "$f"; done
cp "$T/jobs.conf" "$T/jobs.conf.saved"
{
    echo "path $H/conf"
    echo "path $H/single.txt"
    echo "path $H/with space"
    echo "path $H/does-not-exist"
    echo "path /"
    echo "path /proc/sys"
    echo "path /var/lib/docker/volumes"
    echo "path $T/config"
} >"$T/jobs.conf"
rc=0
compose run --rm -T uploader --once >"$T/paths.out" 2>&1 || rc=$?
check "path run exits 1 (forbidden paths fail)" [ "$rc" -eq 1 ]
check "folder copied under files/<host path>" exists "$F/conf/app.ini"
check "nested file copied" exists "$F/conf/sub/nested.ini"
check "local files kept (copy, not move)" exists "$H/conf/app.ini"
check "single file copied into its parent folder" exists "$F/single.txt"
check "path with a space works" exists "$F/with space/x.txt"
check ".part not uploaded by path job" missing "$F/conf/upload.part"
check "rclone.conf never uploaded" missing "$F/conf/rclone.conf"
check "missing path is skipped, not failed" grep -q '"src": "'"$H"'/does-not-exist".*"status": "skipped"' "$T/state/last_run.json"
check "/ refused" grep -q '"src": "/", .*"status": "fail"' "$T/state/last_run.json"
check "/proc refused" grep -q '"src": "/proc/sys".*"status": "fail"' "$T/state/last_run.json"
check "/var/lib/docker refused" grep -q '"src": "/var/lib/docker/volumes".*"status": "fail"' "$T/state/last_run.json"
check "rclone config folder refused" grep -q '"src": "'"$T"'/config".*never uploaded' "$T/state/last_run.json"
check "path job mode is path" grep -q '"mode": "path", "src": "'"$H"'/conf"' "$T/state/last_run.json"
check "paths_scanned recorded" json_has '"paths_scanned": true'
check "nothing written for refused paths" missing "$R/files/proc"
echo f >"$H/conf/app.ini"
old "5 minutes ago" "$H/conf/app.ini"
echo "path $H/conf" >"$T/jobs.conf"
compose run --rm -T uploader --once >/dev/null 2>&1 || true
check "changed file uploaded again" grep -qx f "$F/conf/app.ini"
echo token >"$H/secret/token.txt"
echo tmp >"$H/conf/rclone.conf123456"
old "10 minutes ago" "$H/secret/token.txt"
old "10 minutes ago" "$H/conf/rclone.conf123456"
echo "path $H" >"$T/jobs.conf"
compose run --rm -T -e HOST_RCLONE_CONFIG_DIR="$H/secret" uploader --once >/dev/null 2>&1 || true
check "parent path still uploads normal files" exists "$F/single.txt"
check "config folder inside a path is skipped" missing "$F/secret/token.txt"
check "rclone.conf temp files never uploaded" missing "$F/conf/rclone.conf123456"
cat "$T/jobs.conf.saved" >"$T/jobs.conf"

echo "== lock: overlapping runs"
head -c 300000 /dev/zero >"$T/outbox/misc-big.bin"
old "10 minutes ago" "$T/outbox/misc-big.bin"
# shellcheck disable=SC2016  # expanded inside the container
compose run --rm -T -e RCLONE_EXTRA_FLAGS="--bwlimit 50k" --entrypoint /bin/sh uploader -c '
    /bin/sh /app/uploader.sh --once >/dev/null 2>&1 &
    first=$!
    sleep 3
    /bin/sh /app/uploader.sh --once >/dev/null 2>&1
    echo "second_rc=$?"
    wait "$first"
    echo "first_rc=$?"
' >"$T/lock.out" 2>&1 || true
check "second run refused while first runs (75)" grep -q '^second_rc=75' "$T/lock.out"
check "first run finished ok" grep -q '^first_rc=0' "$T/lock.out"
check "lock message logged" log_has 'another run is still in progress'
check "slow file uploaded by the first run" exists "$R/uploads/misc-big.bin"

echo "== lock: stale lock from a dead process is removed"
# shellcheck disable=SC2016  # expanded inside the container
compose run --rm -T --entrypoint /bin/sh uploader -c '
    mkdir /state/.lock && echo "$(hostname) 99999" > /state/.lock/owner
    /bin/sh /app/uploader.sh --once >/dev/null 2>&1
    echo "rc=$?"
' >"$T/stale.out" 2>&1 || true
check "run proceeds over a stale lock" grep -q '^rc=0' "$T/stale.out"
check "stale lock message logged" log_has 'removing stale lock'

echo "== daemon: startup run, run-now flag, healthcheck, webhook"
cat >>"$T/test.env" <<'EOF'
NOTIFY_WEBHOOK_URL=http://hook:8080/backup-status
NOTIFY_ON=always
DISCORD_WEBHOOK_URL=http://hook:8080/discord
DISCORD_NOTIFY_ON=change
EOF
compose up -d hook uploader >"$T/up.out" 2>&1
check "daemon did a startup run" wait_trigger startup
echo late >"$T/outbox/app/late.txt"
old "10 minutes ago" "$T/outbox/app/late.txt"
compose exec -T uploader touch /state/run-now
check "run-now flag triggers a run" wait_trigger run-now
check "run-now flag consumed" missing "$T/state/run-now"
check "run-now run moved the new file" exists "$R/uploads/app/late.txt"
check "healthcheck reports healthy" health_ok
check "webhook received a JSON POST" hook_has '"service": "gdrive-bridge"'
check "webhook used POST" hook_has '^POST /backup-status'
check "discord message sent at startup" hook_has '^POST /discord'
check "discord message is readable text" hook_has '"content": "✅ \*\*testhost\*\*: backup ok (startup, '
check "discord request has a User-Agent" hook_has '^User-Agent: DiscordBot'
check "discord message has the time with its UTC offset" hook_has '🕐 [0-9-]* [0-9:]* UTC+06:00'
check "discord message has a code block" hook_has 'UTC+06:00\\n```\\n'
check "discord log block has the run's lines" hook_has '\\n[0-9:]* run started (trigger: startup)\\n'
check "discord log block drops rclone common flags" sh -c "! cat '$T'/hook/request.*.txt | grep '\"content\"' | grep -q -- '--use-json-log'"
check "discord log ends with the run summary" hook_has 'run finished: ok ([0-9]* jobs, 0 failed, [0-9]*s)\\n```'
check "discord: no message for an ok run after an ok run (change)" [ "$(cat "$T"/hook/request.*.txt | grep -c '^POST /discord')" -eq 1 ]
compose exec -T uploader /bin/sh /app/entrypoint.sh notify-test >"$T/notify.out" 2>&1 || true
check "notify-test sends to discord" grep -q '^discord: sent' "$T/notify.out"
check "notify-test message received" hook_has 'test message. Notifications work.'
echo 'move /outbox/pg nosuchremote:somewhere' >>"$T/jobs.conf"
compose exec -T uploader touch /state/run-now
check "discord message when a run fails" wait_hook 'backup FAILED (run-now, '
check "discord failure lists the failing job" hook_has 'move /outbox/pg nosuchremote:somewhere: '
cat "$T/jobs.conf.saved" >"$T/jobs.conf"
compose exec -T uploader /bin/sh -c 'echo 1 > /state/last_success'
check "healthcheck fails when last success is old" health_fails

echo
echo "passed: $PASS  failed: $FAIL"
if [ "$FAIL" -ne 0 ]; then
    echo "--- run1 output (tail) ---"
    tail -n 40 "$T/run1.out" || true
    exit 1
fi
