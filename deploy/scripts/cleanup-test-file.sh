#!/bin/sh
# One-off: removes the test file from the first manual upload test.
set -eu
# shellcheck source=deploy/scripts/lib.sh
. "$(dirname "$0")/lib.sh"

TARGET=${1:-gdrive:pg-backups/test.txt}

if bridge_rclone lsf "$TARGET" >/dev/null 2>&1; then
    bridge_rclone deletefile "$TARGET"
    ok "deleted $TARGET"
else
    ok "$TARGET does not exist, nothing to do"
fi
