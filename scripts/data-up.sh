#!/usr/bin/env bash
# scripts/data-up.sh (make data-up): PostgreSQL, then wait until it answers.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"
./scripts/data-secrets.sh
./scripts/network.sh
./scripts/compose.sh data up -d >/dev/null
for _ in $(seq 1 60); do
  [ "$(podman inspect vhs-postgres --format '{{.State.Health.Status}}' 2>/dev/null)" = healthy ] && break
  sleep 2
done
[ "$(podman inspect vhs-postgres --format '{{.State.Health.Status}}')" = healthy ] ||
  die "data-up: vhs-postgres is not healthy (podman logs vhs-postgres)"
echo "data-up: postgres healthy (database marigold; 127.0.0.1:$(vhs_conf VHS_PORT_POSTGRES))"
