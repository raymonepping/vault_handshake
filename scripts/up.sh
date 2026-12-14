#!/usr/bin/env bash
# scripts/up.sh (make up, D20): the daily start, and the Lab Index's Start
# button (it runs `make up RUNTIME=podman` with stdin closed). Idempotent:
#   - no licence installed: install it from .env, or stop with the instruction;
#   - no project venv: make ansible-deps;
#   - never built (no cluster init file): make lab, the whole build;
#   - otherwise: clock, vault-s and vault-1..3 (Transit auto-unseal) with a
#     leader, OpenLDAP and Keycloak, PostgreSQL, the console token checked
#     (re-minted only when invalid), the console; one-shots removed.
# Each step says what it found. Volumes are never touched. It never asks.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"
step() { printf '\033[1m%-12s\033[0m %s\n' "$1" "$2"; }
was() { vhs_container_state "$1"; }
quiet() { # <label> <fix> <command...>: run, keep the log, fail with the fix
  local label=$1 fix=$2
  shift 2
  "$@" >"$BUILD_DIR/up-$label.log" 2>&1 || {
    tail -20 "$BUILD_DIR/up-$label.log" >&2
    die "up: $label failed ($fix)"
  }
}
mkdir -p "$BUILD_DIR"

if [ ! -s "$VHS_STATE/vault.hclic" ]; then
  ./scripts/license.sh </dev/null || die "up: no Vault Enterprise licence. Put VAULT_LICENSE in .env (see .env.example), then make up again."
fi
[ -s vault-tls/vault.crt ] || ./scripts/gen-certs.sh
[ -x .venv/bin/ansible-playbook ] || quiet ansible-deps "make ansible-deps" ./scripts/ansible-deps.sh
if [ ! -s "$VHS_STATE/vault-init.json" ]; then
  step build "this lab has never been built: make lab (about five minutes)"
  ./scripts/lab.sh </dev/null
  step built "from nothing; make show-ready before a talk"
  exit 0
fi

step clock-sync "$(./scripts/clock-sync.sh 2>&1 | tail -1)"
before=$(was "$(vault_container vault-s)")
quiet vault "make vault-status, make vault-logs" ./scripts/vault-up.sh
step vault "$([ "$before" = running ] && echo "kept: ")$(tail -1 "$BUILD_DIR/up-vault.log" | sed 's/^vault-up: //')"
before=$(was vhs-keycloak)
quiet identity "podman logs vhs-keycloak" ./scripts/identity-up.sh --start
step identity "$([ "$before" = running ] && echo "kept: ")openldap and keycloak, realm handshake answers"
before=$(was vhs-postgres)
quiet data "podman logs vhs-postgres" ./scripts/data-up.sh
step data "$([ "$before" = running ] && echo "kept: postgres running" || echo "postgres started ($before before)")"
quiet platform "make platform" ./scripts/ansible.sh platform
step credentials "$(jq -r 'if .changed_total == 0 then "kept: console token valid, root rotated" else "re-minted (\(.changed_total) changes)" end' "$BUILD_DIR/ansible-stats/platform.json")"
before=$(was vhs-ui)
quiet app "make app-logs" ./scripts/app-up.sh
step console "$([ "$before" = running ] && echo "kept: running" || echo "started ($before before)"), https://localhost:$(vhs_conf VHS_PORT_WEB)/"
echo "up: done. make verify to check, make doctor if something looks wrong, make show-ready before a talk."
