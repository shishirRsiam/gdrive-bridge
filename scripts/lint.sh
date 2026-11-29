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
# The server compose file with the example settings (HOST_LABEL must be set).
HOST_LABEL=lint docker compose --project-directory deploy --env-file deploy/.env.example \
    -f deploy/docker-compose.yml --profile mount --profile setup config -q
# Without HOST_LABEL it must refuse to start.
if HOST_LABEL='' GDRIVE_BRIDGE_IMAGE=x docker compose --project-directory deploy --env-file /dev/null \
    -f deploy/docker-compose.yml config -q 2>/dev/null; then
    echo "deploy/docker-compose.yml accepts an empty HOST_LABEL" >&2
    exit 1
fi
PG_MAJOR=16 PG_BACKUP_HOST=db PG_BACKUP_DB=x PG_BACKUP_USER=x POSTGRES_PASSWORD=x \
    docker compose -f deploy/examples/postgres-backup/compose.snippet.yml config -q
GDRIVE_BRIDGE_IMAGE=x ODOO_DB=x ODOO_DATA_VOLUME=/var/lib/odoo-data \
    docker compose -f deploy/examples/odoo-filestore/compose.snippet.yml config -q
docker compose -f deploy/examples/any-app/compose.snippet.yml config -q
echo " ok"
