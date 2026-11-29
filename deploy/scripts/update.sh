#!/bin/sh
# Upgrade this server to another image version.
#
#   sh scripts/update.sh v1.3 [--no-pull]
#
# 1. pulls <image>:v1.3 (nothing changes if that fails)
# 2. sets GDRIVE_BRIDGE_IMAGE in .env to it
# 3. refreshes the deploy files from the new image (.env and jobs.conf are kept)
# 4. recreates the running services
set -eu
# shellcheck source=deploy/scripts/lib.sh
. "$(dirname "$0")/lib.sh"

# Everything runs inside main(): step 3 rewrites this very file, and sh has
# then already parsed the whole function.
main() {
    version=${1:-}
    pull=1
    [ "${2:-}" = "--no-pull" ] && pull=0
    [ -n "$version" ] || die "usage: $0 <version-tag> [--no-pull], e.g. v1.3"
    current=$(env_get GDRIVE_BRIDGE_IMAGE "")
    [ -n "$current" ] || die "GDRIVE_BRIDGE_IMAGE is not set in .env"
    repo=${current%:*}
    new="$repo:$version"

    if [ "$pull" -eq 1 ]; then
        info "pulling $new"
        docker pull -q "$new" >/dev/null || die "cannot pull $new (wrong tag? private image: docker login ghcr.io)"
    else
        docker image inspect "$new" >/dev/null 2>&1 || die "$new is not available locally"
    fi

    sed -i "s#^GDRIVE_BRIDGE_IMAGE=.*#GDRIVE_BRIDGE_IMAGE=$new#" "$ENV_FILE"
    ok ".env: GDRIVE_BRIDGE_IMAGE=$new (was $current)"

    info "refreshing deploy files from the image"
    owner=$(stat -c %u:%g "$DEPLOY_DIR")
    docker run --rm -u "$owner" -v "$DEPLOY_DIR:/out" "$new" export /out

    info "recreating services"
    running=$(dc ps --status running --services 2>/dev/null | tr '\n' ' ')
    # shellcheck disable=SC2086
    dc --profile mount up -d ${running:-uploader}
    ok "now on $version. Compare .env with .env.example for new settings."
}

main "$@"; exit $?
