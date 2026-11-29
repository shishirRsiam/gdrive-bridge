#!/bin/sh
# Restore test for the Postgres dumps on Google Drive.
#
# Default: download the newest *.sql.gz from RESTORE_REMOTE into a temp dir
# and check it with gzip -t. Nothing on the database side is touched.
#
# --into-db: also restore it into a NEW database restore_test_<date> through
#            docker compose -f <PG_COMPOSE_FILE> exec -T <PG_SERVICE> psql,
#            and print the number of tables.
# --cleanup: with --into-db, drop the test database afterwards.
# --drop NAME: only drop a leftover restore_test_* database.
#
# The production database is never touched: the target must start with
# restore_test_ and must differ from PG_DB.
#
# Options (defaults from .env):
#   --remote REMOTE   (RESTORE_REMOTE, default gdrive:servers/<HOST_LABEL>/pg-backups/daily)
#   --match '*.sql.gz'                 file pattern
#   --compose-file PATH                (PG_COMPOSE_FILE)
#   --service NAME                     (PG_SERVICE)
#   --db-user NAME                     (PG_USER)
#   --prod-db NAME                     (PG_DB)
#   --keep                             keep the downloaded file
set -eu
# shellcheck source=deploy/scripts/lib.sh
. "$(dirname "$0")/lib.sh"

REMOTE=$(env_get RESTORE_REMOTE "")
if [ -z "$REMOTE" ]; then
    _label=$(env_get HOST_LABEL "")
    valid_label "$_label" || die "set HOST_LABEL (or RESTORE_REMOTE) in .env"
    REMOTE="gdrive:servers/$_label/pg-backups/daily"
fi
PG_COMPOSE_FILE=$(env_get PG_COMPOSE_FILE "")
PG_SERVICE=$(env_get PG_SERVICE "")
PG_USER=$(env_get PG_USER "")
PG_DB=$(env_get PG_DB "")
MATCH='*.sql.gz'
INTO_DB=0
CLEANUP=0
KEEP=0
DROP=""

usage() {
    sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'
    exit "${1:-0}"
}

while [ $# -gt 0 ]; do
    case "$1" in
        --into-db) INTO_DB=1 ;;
        --cleanup) CLEANUP=1 ;;
        --keep) KEEP=1 ;;
        --drop) DROP=${2:?--drop needs a name}; shift ;;
        --remote) REMOTE=${2:?}; shift ;;
        --match) MATCH=${2:?}; shift ;;
        --compose-file) PG_COMPOSE_FILE=${2:?}; shift ;;
        --service) PG_SERVICE=${2:?}; shift ;;
        --db-user) PG_USER=${2:?}; shift ;;
        --prod-db) PG_DB=${2:?}; shift ;;
        -h | --help) usage 0 ;;
        *) warn "unknown option $1"; usage 2 ;;
    esac
    shift
done

# ---- database helpers --------------------------------------------------------

need_db_settings() {
    if [ -z "$PG_COMPOSE_FILE" ] || [ ! -f "$PG_COMPOSE_FILE" ]; then
        die "PG_COMPOSE_FILE not set or not found ($PG_COMPOSE_FILE)"
    fi
    [ -n "$PG_SERVICE" ] || die "PG_SERVICE not set"
    [ -n "$PG_USER" ] || die "PG_USER not set"
    case "$PG_DB" in "" | CHANGE_ME) die "PG_DB (the production db name) must be set so it can be protected" ;; esac
}

# Refuses anything that is not clearly a test database.
guard_target() {
    _t=$1
    case "$_t" in
        restore_test_*) ;;
        *) die "refusing: '$_t' does not start with restore_test_" ;;
    esac
    case "$_t" in *[!a-z0-9_]*) die "refusing: '$_t' has unexpected characters" ;; esac
    _a=$(printf '%s' "$_t" | tr '[:upper:]' '[:lower:]')
    _b=$(printf '%s' "$PG_DB" | tr '[:upper:]' '[:lower:]')
    [ "$_a" != "$_b" ] || die "refusing: target equals the production database '$PG_DB'"
}

psql_exec() {
    docker compose -f "$PG_COMPOSE_FILE" exec -T "$PG_SERVICE" psql -U "$PG_USER" -v ON_ERROR_STOP=1 "$@"
}

drop_db() {
    guard_target "$1"
    psql_exec -d postgres -q -c "DROP DATABASE IF EXISTS \"$1\""
    ok "dropped database $1"
}

if [ -n "$DROP" ]; then
    need_db_settings
    drop_db "$DROP"
    exit 0
fi

# ---- download + gzip test ----------------------------------------------------

info "looking for the newest $MATCH in $REMOTE"
newest=$(bridge_rclone lsf "$REMOTE" --files-only --format tp --separator '|' --include "$MATCH" |
    sort | tail -n 1 | cut -d'|' -f2-)
[ -n "$newest" ] || die "no $MATCH files found in $REMOTE"
ok "newest: $newest"

TMPD=$(mktemp -d "${TMPDIR:-/tmp}/restore-test.XXXXXX")
cleanup_tmp() {
    if [ "$KEEP" -eq 0 ]; then
        rm -f "$TMPD/$newest" "$TMPD/restore.err"
        rmdir "$TMPD" 2>/dev/null || true
    else
        echo "kept: $TMPD/$newest"
    fi
}
trap cleanup_tmp EXIT

info "downloading to $TMPD"
dc run --rm -T --no-deps -v "$TMPD:/restore" --entrypoint rclone uploader \
    copyto "$REMOTE/$newest" "/restore/$newest" --log-level NOTICE
FILE="$TMPD/$newest"
[ -s "$FILE" ] || die "download failed or file is empty"
ok "downloaded $(du -h "$FILE" | cut -f1)"

info "gzip -t"
gzip -t "$FILE" || die "gzip integrity check FAILED for $newest"
ok "gzip integrity ok"

[ "$INTO_DB" -eq 1 ] || {
    info "done (use --into-db to also restore into a test database)"
    exit 0
}

# ---- restore into a new database ----------------------------------------------

need_db_settings
TARGET="restore_test_$(date +%Y%m%d_%H%M%S)"
guard_target "$TARGET"

info "creating database $TARGET in service '$PG_SERVICE'"
psql_exec -d postgres -q -c "CREATE DATABASE \"$TARGET\""

info "restoring $newest into $TARGET (this can take a while)"
# Plain SQL dump: keep going on errors, count them afterwards.
gunzip -c "$FILE" |
    docker compose -f "$PG_COMPOSE_FILE" exec -T "$PG_SERVICE" psql -U "$PG_USER" -d "$TARGET" -q >/dev/null 2>"$TMPD/restore.err" || true
errors=$(grep -c 'ERROR' "$TMPD/restore.err" || true)
if [ "$errors" -gt 0 ]; then
    warn "psql reported $errors errors, first ones:"
    grep 'ERROR' "$TMPD/restore.err" | head -n 5 >&2
fi

tables=$(psql_exec -d "$TARGET" -tAc \
    "SELECT count(*) FROM information_schema.tables WHERE table_schema NOT IN ('pg_catalog','information_schema')")
ok "restored: $tables tables in $TARGET"

if [ "$CLEANUP" -eq 1 ]; then
    drop_db "$TARGET"
else
    info "test database kept. Drop it with: $0 --drop $TARGET"
fi
