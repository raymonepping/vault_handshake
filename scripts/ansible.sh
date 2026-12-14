#!/usr/bin/env bash
# scripts/ansible.sh <playbook> [--check] [ansible-playbook args...]
# scripts/ansible.sh --version-check
#
# The only supported way to run Ansible here. Runs the project venv's
# ansible-core (make ansible-deps: hvac and psycopg2 for community.hashi_vault
# and community.postgresql) from the repo root with ansible.cfg. Ansible
# refuses non-blocking stdio (agent shells, some CI), so stdin comes from /dev/null and output goes through cat. Passes token file
# PATHS (vhs_tokens_dir), never a token, plus the non-secret lab settings in
# .build/ansible-vars.json. The vhs_stats callback writes the play recap
# counts to .build/ansible-stats/<playbook>[.check].json.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"
export ANSIBLE_CONFIG="$VHS_ROOT/ansible.cfg"
ANSIBLE_PLAYBOOK="$VHS_ROOT/.venv/bin/ansible-playbook"
[ -x "$ANSIBLE_PLAYBOOK" ] || die "ansible: no project venv; run make ansible-deps"
export ANSIBLE_COLLECTIONS_PATH="$VHS_ROOT/.venv/collections"

if [ "${1:-}" = --version-check ]; then
  v=$("$ANSIBLE_PLAYBOOK" --version </dev/null 2>&1 | cat | head -1)
  echo "$v"
  [[ "$v" == *"core 2.2"[1-9]* ]] || die "ansible-core 2.21 or later is required"
  exit 0
fi

playbook=${1:?Usage: ansible.sh <playbook> [--check] [args]}
shift
playbook=${playbook%.yml}
[ -f "ansible/$playbook.yml" ] || die "ansible: unknown playbook ansible/$playbook.yml"

mkdir -p "$BUILD_DIR/ansible-stats"
jq -n \
  --arg root "$VHS_ROOT" \
  --arg tokens "$VHS_STATE/tokens" \
  --arg state "$VHS_STATE" \
  --arg ca "$VAULT_CACERT" \
  --arg seal "https://127.0.0.1:$(vhs_conf VHS_PORT_VAULT_S)" \
  --argjson nodes "$(for n in vault-1 vault-2 vault-3; do jq -n --arg n "$n" --arg a "https://127.0.0.1:$(vault_port_of "$n")" '{($n): $a}'; done | jq -s add)" \
  --arg web "https://localhost:$(vhs_conf VHS_PORT_WEB)" \
  --arg namespace "$(vhs_conf VHS_NAMESPACE)" \
  --argjson session_idle "$(vhs_conf VHS_SESSION_IDLE)" \
  --argjson quorum_ttl "$(vhs_conf VHS_QUORUM_TTL)" \
  --argjson cred_ttl "$(vhs_conf VHS_CRED_TTL)" \
  --arg keycloak "https://keycloak.localhost:$(vhs_conf VHS_PORT_KEYCLOAK)" \
  --argjson pg_port "$(vhs_conf VHS_PORT_POSTGRES)" \
  --arg hands "${HANDS:-browser}" \
  '{vhs_root: $root, vhs_tokens_dir: $tokens, vhs_state_dir: $state, vhs_ca: $ca,
    vhs_seal_addr: $seal, vhs_node_addrs: $nodes, vhs_cluster_addr: $nodes["vault-1"],
    vhs_web_url: $web, vhs_namespace: $namespace,
    vhs_session_idle: $session_idle, vhs_quorum_ttl: $quorum_ttl, vhs_cred_ttl: $cred_ttl,
    vhs_keycloak_url: $keycloak, vhs_pg_port: $pg_port, vhs_hands: $hands}' >"$BUILD_DIR/ansible-vars.json"

# A user-run make root-regen leaves a root token file; bootstrap phases may
# use it (never revoke it: make root-revoke does) to re-apply a policy change.
if [ -n "${VHS_ROOT_FILE:-}" ]; then
  [ -s "$VHS_ROOT_FILE" ] || die "VHS_ROOT_FILE=$VHS_ROOT_FILE is not a file"
  jq --arg f "$(cd "$(dirname "$VHS_ROOT_FILE")" && pwd)/$(basename "$VHS_ROOT_FILE")" '. + {vhs_root_file: $f}' \
    "$BUILD_DIR/ansible-vars.json" >"$BUILD_DIR/ansible-vars.json.tmp" && mv "$BUILD_DIR/ansible-vars.json.tmp" "$BUILD_DIR/ansible-vars.json"
fi

export VHS_PHASE="$playbook" VHS_STATS_DIR="$BUILD_DIR/ansible-stats"
set -o pipefail
"$ANSIBLE_PLAYBOOK" "ansible/$playbook.yml" -e "@$BUILD_DIR/ansible-vars.json" "$@" </dev/null 2>&1 | cat
