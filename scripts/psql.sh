#!/usr/bin/env bash
# scripts/psql.sh (make psql): an operator session in Marigold's database, as
# the postgres OS user over the local socket inside vhs-postgres (peer auth:
# no password exists for it on this path). Not for the story: the tiers use
# Vault's short-lived users.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
podman container inspect vhs-postgres >/dev/null 2>&1 || die "psql: vhs-postgres is not running (make data-up)"
exec podman exec -it -u postgres vhs-postgres psql -d marigold "$@"
