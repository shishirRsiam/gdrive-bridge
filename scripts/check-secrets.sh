#!/bin/sh
# Fails when a secret seems to be tracked by git:
#   - a tracked file named rclone.conf or .env
#   - an OAuth token value: an access_token or refresh_token JSON key with a real value
#   - Google token prefixes (ya29. access tokens, 1// refresh tokens)
#   - a real Discord webhook URL (numeric id + token; docs use <id>/<token>)
set -eu
cd "$(dirname "$0")/.."

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    list_files() { git ls-files --cached --others --exclude-standard; }
else
    list_files() { find . -type f ! -path './.git/*' | sed 's#^\./##'; }
fi

bad=0
files=$(list_files)

for f in $files; do
    case "${f##*/}" in
        rclone.conf | .env)
            echo "secret file tracked: $f"
            bad=1
            ;;
    esac
done

# The pattern is split so this script never matches itself.
key='_token"[[:space:]]*:[[:space:]]*"[^".]{8,}'
hook='/api/webhooks/[0-9]{8,}/[A-Za-z0-9_-]{20,}'
pattern="\"(access|refresh)$key|ya29\\.[A-Za-z0-9_-]{20,}|1//0[A-Za-z0-9_-]{20,}|discord(app)?\\.com$hook"
for f in $files; do
    [ -f "$f" ] || continue
    if grep -IEq "$pattern" "$f"; then
        echo "token-like content in: $f"
        bad=1
    fi
done

if [ "$bad" -ne 0 ]; then
    echo "check-secrets: FAILED - remove the files above from git (git rm --cached) and rotate the token"
    exit 1
fi
echo "check-secrets: ok"
