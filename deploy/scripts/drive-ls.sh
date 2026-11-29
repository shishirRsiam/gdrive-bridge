#!/bin/sh
# Lists files on the remote through the uploader container (rclone lsl).
#
#   scripts/drive-ls.sh                       -> whole gdrive:
#   scripts/drive-ls.sh pg-backups/daily      -> gdrive:pg-backups/daily
#   scripts/drive-ls.sh gdrive:uploads 2      -> max depth 2
set -eu
# shellcheck source=deploy/scripts/lib.sh
. "$(dirname "$0")/lib.sh"

path=${1:-}
depth=${2:-}
case "$path" in
    *:*) target=$path ;;
    *) target="gdrive:$path" ;;
esac

if [ -n "$depth" ]; then
    bridge_rclone lsl "$target" --max-depth "$depth"
else
    bridge_rclone lsl "$target"
fi
