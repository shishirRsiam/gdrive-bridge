#!/bin/sh
# gdrive-bridge "token": create rclone.conf (remote "gdrive") on your own
# computer, where a browser is at hand, then copy the file to the servers.
#
#   docker run --rm -it -p 127.0.0.1:53682:53683 -v "${PWD}:/config/rclone" \
#       ghcr.io/shishirrsiam/gdrive-bridge:<version> token
#
# rclone's login page listens on 127.0.0.1:53682 inside the container, which a
# published port cannot reach. A small nc forwarder on 0.0.0.0:53683 passes the
# browser's requests on to it; docker publishes 53683 as 127.0.0.1:53682 on
# your computer, the address Google sends the browser back to.
#
# The token is never printed: rclone's output is thrown away, only its notices
# (the login link) are shown.
set -eu

DIR=/config/rclone
CONF=$DIR/rclone.conf
REMOTE=${TOKEN_REMOTE:-gdrive}

FWD="" DONE=0
die() { echo "error: $*" >&2; exit 1; }
# rclone writes a half-made rclone.conf before the login; remove it when we
# did not finish (the file did not exist when we started).
cleanup() {
    if [ "$DONE" -ne 1 ]; then rm -f "$CONF" || true; fi
    if [ -n "$FWD" ]; then kill "$FWD" 2>/dev/null || true; fi
    stty echo 2>/dev/null || true
}

grep -q " $DIR " /proc/mounts ||
    die "no folder mounted. Add -v \"\${PWD}:/config/rclone\" to docker run (see docs/guide/02-token-on-your-computer.md)"
[ -t 0 ] || die "this asks questions: add -it to docker run"
[ ! -e "$CONF" ] ||
    die "this folder already has an rclone.conf. Use a new empty folder, or move that file away first"
trap cleanup EXIT
trap 'exit 130' INT TERM

echo "gdrive-bridge ${GDRIVE_BRIDGE_VERSION:-dev}: Google Drive login on this computer"
echo
echo "Your own Client ID and Client secret (docs/guide/01-google-client-id.md, part ঘ)."
echo "Leave both empty to use rclone's shared client ID (often slow, not recommended)."
printf 'client_id: '
read -r CID
CSEC=""
if [ -n "$CID" ]; then
    printf 'client_secret (not shown while typing): '
    stty -echo 2>/dev/null || true
    read -r CSEC
    stty echo 2>/dev/null || true
    echo
    [ -n "$CSEC" ] || die "client_secret is empty"
fi

# Forward 0.0.0.0:53683 -> 127.0.0.1:53682 (rclone's login page).
nc -lk -p 53683 -e nc 127.0.0.1 53682 &
FWD=$!

set -- config create "$REMOTE" drive scope drive.file config_change_team_drive false
[ -n "$CID" ] && set -- "$@" client_id "$CID" client_secret "$CSEC"

echo
echo "In a moment a link http://127.0.0.1:53682/auth?state=... appears below."
echo "Open it in your browser, choose the Google account of the backup Drive and allow access."
echo "If Google says \"Google hasn't verified this app\": Advanced > Go to ... (unsafe) > Continue."
echo
if ! rclone "$@" --log-level NOTICE >/tmp/create.out; then
    rm -f /tmp/create.out
    die "rclone could not finish the login (see the lines above). Nothing was saved, try again"
fi
rm -f /tmp/create.out
[ -s "$CONF" ] || die "rclone did not write $CONF"

# Readable only by you; owned by the owner of the mounted folder (Linux).
chmod 600 "$CONF"
chown "$(stat -c %u:%g "$DIR")" "$CONF" 2>/dev/null || true
DONE=1

echo
if rclone lsd "$REMOTE:" --log-level ERROR >/dev/null; then
    echo "ok: login works, rclone.conf saved in this folder."
else
    die "rclone.conf was saved, but listing the Drive failed (see above)"
fi
echo
echo "Keep this file for now. Next: set up each server and copy rclone.conf there"
echo "(docs/guide/03-server-setup.md, step 3). Delete it here when all servers are done."
