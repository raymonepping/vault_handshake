#!/usr/bin/env bash
# scripts/app-up.sh [--recreate] (make app-up, phase 13): build the console
# image if missing, start the runner (the console's Ask buttons, scripts/
# runner.js), start the console, wait until it answers over HTTPS.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"

prefix=$(vhs_conf VHS_IMAGE_PREFIX)
tag=$(vhs_conf VHS_IMAGE_TAG)
if ! podman image exists "$prefix/ui:$tag"; then
  echo "app-up: $prefix/ui:$tag not found, building"
  ./scripts/app-build.sh
fi
# The bind-mounted run directories and layers file must exist before start.
mkdir -p .build/runs .build/run/runner
# Without the runner the console still works; only its Ask buttons are off.
./scripts/runner.sh start || echo "app-up: the runner did not start; the console's Ask buttons stay off (make runner-start)" >&2
[ -f .build/layers.json ] || ./scripts/layers.sh >/dev/null
args=(up -d)
[ "${1:-}" != --recreate ] || args+=(--force-recreate ui)
./scripts/compose.sh app "${args[@]}"
url="https://localhost:$(vhs_conf VHS_PORT_WEB)/api/healthz"
for _ in $(seq 1 40); do
  curl -sf --cacert vault-tls/ca-chain.pem "$url" >/dev/null 2>&1 && break
  sleep 2
done
curl -sf --cacert vault-tls/ca-chain.pem "$url" >/dev/null || die "app-up: the console does not answer (make app-logs)"
# Only after a successful start: the one-shot goes; a failed start keeps it.
./scripts/compose.sh app rm -f volume-init >/dev/null 2>&1 || true
echo "app-up: the console answers; one-shot volume-init removed"
echo "  Console: https://localhost:$(vhs_conf VHS_PORT_WEB)/   (lab CA; make trust-root to trust it)"
