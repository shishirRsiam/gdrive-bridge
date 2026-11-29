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
mkdir -p "$T/config" "$T/outbox/odoo/nested" "$T/outbox/pg" "$T/pg/daily" \
    "$R/uploads/odoo" "$R/uploads/olddir" "$R/pg-backups/daily" \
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
PG_BACKUP_DIR=$T/pg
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
echo filestore >"$T/outbox/odoo/old.tar.gz"
echo deep >"$T/outbox/odoo/nested/deep.txt"
echo loose >"$T/outbox/root.txt"
echo partial >"$T/outbox/odoo/upload.tar.gz.part"
echo young >"$T/outbox/odoo/fresh.txt"
old "10 minutes ago" "$T/outbox/odoo/old.tar.gz"
old "10 minutes ago" "$T/outbox/odoo/nested/deep.txt"
old "10 minutes ago" "$T/outbox/root.txt"
old "10 minutes ago" "$T/outbox/odoo/upload.tar.gz.part"

# Postgres backup folder, laid out like postgres-backup-local does it
echo dump >"$T/pg/daily/erp-20261101.sql.gz"
old "10 minutes ago" "$T/pg/daily/erp-20261101.sql.gz"
ln -s erp-20261101.sql.gz "$T/pg/daily/erp-latest.sql.gz"

# Remote content for the retention test
echo a >"$R/uploads/odoo/ancient.txt"
echo b >"$R/uploads/odoo/recent.txt"
echo c >"$R/uploads/olddir/x.txt"
echo d >"$R/pg-backups/daily/erp-20260901.sql.gz"
old "100 days ago" "$R/uploads/odoo/ancient.txt"
old "10 days ago" "$R/uploads/odoo/recent.txt"
old "100 days ago" "$R/uploads/olddir/x.txt"
old "61 days ago" "$R/pg-backups/daily/erp-20260901.sql.gz"

cat >"$T/jobs.conf" <<'EOF'
# test jobs
move /outbox gdrive:servers/${HOST_LABEL}/uploads 90
move /outbox/pg nosuchremote:somewhere
copy /pg-backups/daily gdrive:servers/${HOST_LABEL}/pg-backups/daily 60
EOF

echo "== run 1: move / copy / retention / failing job"
rc=0
compose run --rm -T uploader --once >"$T/run1.out" 2>&1 || rc=$?
check "run with a failing job exits 1" [ "$rc" -eq 1 ]
check "outbox file moved to remote" exists "$R/uploads/odoo/old.tar.gz"
check "moved file removed from outbox" missing "$T/outbox/odoo/old.tar.gz"
check "nested file moved" exists "$R/uploads/odoo/nested/deep.txt"
check "empty nested folder removed locally" missing "$T/outbox/odoo/nested"
check "loose top-level file moved" exists "$R/uploads/root.txt"
check "project folder odoo/ kept" [ -d "$T/outbox/odoo" ]
check "empty project folder pg/ kept" [ -d "$T/outbox/pg" ]
check ".part file stays in outbox" exists "$T/outbox/odoo/upload.tar.gz.part"
check ".part file not uploaded" missing "$R/uploads/odoo/upload.tar.gz.part"
check "file younger than MIN_AGE stays" exists "$T/outbox/odoo/fresh.txt"
check "young file not uploaded" missing "$R/uploads/odoo/fresh.txt"
check "copy job uploaded the dump" exists "$R/pg-backups/daily/erp-20261101.sql.gz"
check "copy job kept the local dump" exists "$T/pg/daily/erp-20261101.sql.gz"
check "symlink *-latest not uploaded" missing "$R/pg-backups/daily/erp-latest.sql.gz"
check "retention deleted 100-day-old file (90d)" missing "$R/uploads/odoo/ancient.txt"
check "retention kept 10-day-old file" exists "$R/uploads/odoo/recent.txt"
check "retention removed emptied remote folder" missing "$R/uploads/olddir"
check "retention deleted 61-day-old dump (60d)" missing "$R/pg-backups/daily/erp-20260901.sql.gz"
check "last_run.json written" exists "$T/state/last_run.json"
check "overall status fail" json_has '"status": "fail"'
check "bad remote job marked fail" grep -q '"dst": "nosuchremote:somewhere".*"status": "fail"' "$T/state/last_run.json"
check "job after the failing one still ran ok" grep -q '"dst": "gdrive:servers/testhost/pg-backups/daily".*"status": "ok", "files": 1' "$T/state/last_run.json"
check "move job counted 3 files" grep -q '"dst": "gdrive:servers/testhost/uploads".*"status": "ok", "files": 3' "$T/state/last_run.json"
check "retention count recorded (uploads: 2)" grep -q '"dst": "gdrive:servers/testhost/uploads".*"deleted_remote": 2' "$T/state/last_run.json"
check "retention count recorded (pg: 1)" grep -q '"dst": "gdrive:servers/testhost/pg-backups/daily".*"deleted_remote": 1' "$T/state/last_run.json"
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
copy /pg-backups/daily gdrive:servers/${HOST_LABEL}/pg-backups/daily 60
EOF
rc=0
compose run --rm -T uploader --once >"$T/run2.out" 2>&1 || rc=$?
check "clean run exits 0" [ "$rc" -eq 0 ]
check "last_run.json status ok" json_has '^  "status": "ok"'
check "last_success written" exists "$T/state/last_success"

check "per-server Drive folder used (servers/testhost)" [ -d "$R/uploads/odoo" ]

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
check "export wrote examples" exists "$T/export/examples/postgres-backup/compose.snippet.yml"
check "export kept the existing .env" grep -qx 'HOST_LABEL=keepme' "$T/export/.env"
check "export kept the existing jobs.conf" grep -qx '# my jobs' "$T/export/jobs.conf"
check "export wrote VERSION" exists "$T/export/VERSION"
if [ -z "${TEST_IMAGE:-}" ]; then
    check "export pinned the image version in .env.example" \
        grep -qx 'GDRIVE_BRIDGE_IMAGE=ghcr.io/example/gdrive-bridge:test' "$T/export/.env.example"
    check "version command" sh -c "docker run --rm '$IMAGE' version | grep -qx test"
fi
check "other commands go to rclone" sh -c "docker run --rm '$IMAGE' --version | grep -q '^rclone v1\.68'"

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
EOF
compose up -d hook uploader >"$T/up.out" 2>&1
check "daemon did a startup run" wait_trigger startup
echo late >"$T/outbox/odoo/late.txt"
old "10 minutes ago" "$T/outbox/odoo/late.txt"
compose exec -T uploader touch /state/run-now
check "run-now flag triggers a run" wait_trigger run-now
check "run-now flag consumed" missing "$T/state/run-now"
check "run-now run moved the new file" exists "$R/uploads/odoo/late.txt"
check "healthcheck reports healthy" health_ok
check "webhook received a JSON POST" grep -q '"service": "gdrive-bridge"' "$T/hook/request.txt"
check "webhook used POST" grep -q '^POST /backup-status' "$T/hook/request.txt"
compose exec -T uploader /bin/sh -c 'echo 1 > /state/last_success'
check "healthcheck fails when last success is old" health_fails

echo
echo "passed: $PASS  failed: $FAIL"
if [ "$FAIL" -ne 0 ]; then
    echo "--- run1 output (tail) ---"
    tail -n 40 "$T/run1.out" || true
    exit 1
fi
