#!/usr/bin/env bash
# scripts/clean-slate.sh: DESTRUCTIVE. Removes this lab's containers and
# volumes (vhs- only) and moves its Vault credentials, Terraform state and
# the people's and clients' secrets aside to .secrets/legacy/<timestamp>/.
# Keeps the lab CA, the licence, the images and .venv/. Type vhs (or
# CONFIRM=vhs).
# Back up first (make backup).
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"

answer=${CONFIRM:-}
if [ "$answer" != vhs ]; then
  [ -t 0 ] || die "clean-slate: refusing without a terminal; pass CONFIRM=vhs"
  printf 'This removes every vhs- container and volume (Vault data, audit logs, LDAP, Keycloak, PostgreSQL) and moves credentials aside. Type vhs: '
  read -r answer
fi
[ "$answer" = vhs ] || {
  echo "Aborted."
  exit 1
}
"$VHS_ROOT/scripts/runner.sh" stop >/dev/null || true
for stack in app data identity vault seal; do
  "$VHS_ROOT/scripts/compose.sh" "$stack" down -v --remove-orphans 2>/dev/null || true
done
# Anything left with the prefix (one-shot containers, external volumes).
podman ps -a --filter name=^vhs- --format '{{.Names}}' | xargs -r podman rm -f >/dev/null
podman volume ls -q --filter name=^vhs- | xargs -r podman volume rm -f >/dev/null
podman network exists vhs-internal && podman network rm vhs-internal >/dev/null
legacy=".secrets/legacy/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$legacy"
for p in .secrets/vault/seal-init.json .secrets/vault/vault-init.json .secrets/vault/seal .secrets/vault/tokens \
  .secrets/terraform .secrets/identity .secrets/data .secrets/hands .secrets/approvals; do
  [ -e "$p" ] && mv "$p" "$legacy/"
done
echo "clean-slate: containers, volumes and network removed; credentials moved to $legacy"
echo "clean-slate: start again with make lab"
