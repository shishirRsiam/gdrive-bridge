#!/bin/sh
# Lint: runs shellcheck on every shell script and validates the compose files.
# Uses a local shellcheck if present, otherwise the pinned docker image.
set -eu
cd "$(dirname "$0")/.."

SHELLCHECK_IMAGE=koalaman/shellcheck:v0.10.0
files=$(find . -name '*.sh' -not -path './.git/*' | sort)

echo "==> shellcheck"
# shellcheck disable=SC2086
if command -v shellcheck >/dev/null 2>&1; then
    shellcheck -x $files
else
    docker run --rm -v "$PWD:/mnt" -w /mnt "$SHELLCHECK_IMAGE" -x $files
fi
echo " ok"

echo "==> docker compose config"
docker compose --env-file .env.example --profile mount --profile setup config -q
docker compose config -q
PG_MAJOR=16 PG_BACKUP_HOST=db PG_BACKUP_DB=x PG_BACKUP_USER=x POSTGRES_PASSWORD=x \
    docker compose -f examples/postgres-backup/compose.snippet.yml config -q
ODOO_DB=x ODOO_DATA_VOLUME=/var/lib/odoo-data GDRIVE_BRIDGE_DIR="$PWD" \
    docker compose -f examples/odoo-filestore/compose.snippet.yml config -q
docker compose -f examples/any-app/compose.snippet.yml config -q
echo " ok"
