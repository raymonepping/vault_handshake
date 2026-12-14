#!/usr/bin/env bash
# scripts/down.sh (make down, and the Lab Index's Stop): stop the console,
# PostgreSQL, Keycloak and OpenLDAP, the cluster, then vault-s. Containers and
# volumes are kept. It says it stopped only when podman shows no running vhs-
# container; otherwise it names what still runs and fails (the Lab Index then
# shows a failed stop, not a false one).
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
podman info >/dev/null 2>&1 || die "down: Podman does not answer (is the machine running?); nothing was stopped"
"$VHS_ROOT/scripts/runner.sh" stop >/dev/null
for stack in app data identity vault seal; do
  "$VHS_ROOT/scripts/compose.sh" "$stack" stop >/dev/null 2>&1 || true
done
left=$(podman ps --filter name=^vhs- --filter status=running --format '{{.Names}}' | paste -sd' ' -)
[ -z "$left" ] || die "down: still running: $left (podman logs <name>, then make down again)"
echo "down: runner, console, postgres, keycloak, openldap, vault-1..3 and vault-s stopped; every vhs- volume kept (make up starts it again)"
