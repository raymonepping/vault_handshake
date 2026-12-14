#!/usr/bin/env bash
# scripts/verify.sh [section...]: end-to-end checks of the running lab.
# Sections: podman vault units platform identity data console boundary drift
# idempotency secrets rehearsal (default: all). Read-only except rehearsal,
# which runs every case and ends with make stage-reset. The browser-level checks are Playwright's: make test-ui.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"

pass=0
fail=0
ok() {
  printf '  \033[32m✓\033[0m %s\n' "$*"
  pass=$((pass + 1))
}
bad() {
  printf '  \033[31m✗\033[0m %s\n' "$*"
  fail=$((fail + 1))
}
check() {
  local msg=$1
  shift
  if "$@" >/dev/null 2>&1; then ok "$msg"; else bad "$msg"; fi
}
healthy() {
  local _
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ "$(podman container inspect "$1" --format '{{.State.Health.Status}}' 2>/dev/null)" = healthy ] && return 0
    sleep 3
  done
  return 1
}
native() { # <image>: pulled and the host's architecture, not emulated
  [ "$(podman image inspect "$1" --format '{{.Architecture}}' 2>/dev/null)" = "$(podman info --format '{{.Host.Arch}}')" ]
}

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

section_podman() {
  echo "podman"
  check "Podman machine answers" podman info
  check "network vhs-internal exists" podman network exists vhs-internal
  check "Vault Enterprise image is native arm64" native "$(vhs_conf VAULT_ENT_IMAGE)"
  local skew=99 vm
  if vm=$(podman machine ssh date +%s 2>/dev/null | tr -d '\r' | tail -1) && [ -n "$vm" ]; then
    skew=$(($(date +%s) - vm))
    skew=${skew#-}
  fi
  check "VM clock within 5s of the Mac (${skew}s; fix: make clock-sync)" test "$skew" -le 5
}

section_vault() {
  echo "vault"
  check "listener certificate chains to the lab CA" openssl verify -CAfile vault-tls/ca-chain.pem vault-tls/vault.crt
  local node s want
  # The pin decides (make upgrade moves it), never a fixed version.
  want=$(vhs_conf VAULT_ENT_IMAGE)
  want=${want##*:}
  want="${want%-ent}+ent"
  for node in vault-s $VHS_CLUSTER_NODES; do
    check "$(vault_container "$node") healthy" healthy "$(vault_container "$node")"
    vault_node "$node"
    s=$(vault_json 2>/dev/null || echo '{}')
    check "$node initialized and unsealed" jq -e '.initialized and (.sealed | not)' <<<"$s"
    check "$node runs $want (the pin)" jq -e --arg v "$want" '.version == $v' <<<"$s"
  done
  vault_node vault-s
  check "vault-s is Shamir-sealed" jq -e '.type == "shamir"' <<<"$(vault_json 2>/dev/null || echo '{}')"
  for node in $VHS_CLUSTER_NODES; do
    vault_node "$node"
    check "$node is Transit-sealed" jq -e '.type == "transit"' <<<"$(vault_json 2>/dev/null || echo '{}')"
  done
  check "every node's own seal token is accepted by vault-s" ./scripts/seal-token-status.sh

  vault_cluster
  vault_token ansible-platform
  local peers leaders
  peers=$(vault operator raft list-peers -format=json 2>/dev/null || echo '{}')
  check "three Raft voters" jq -e '[.data.config.servers[] | select(.voter)] | length == 3' <<<"$peers"
  leaders=$(jq '[.data.config.servers[] | select(.leader)] | length' <<<"$peers" 2>/dev/null || echo 0)
  check "exactly one leader" test "$leaders" = 1
  check "licence autoloaded on the cluster" bash -c 'vault read -format=json sys/license/status | jq -e ".data.autoloaded.license_id != null"'
  unset VAULT_TOKEN

  check "no root token in the seal init file" jq -e 'has("root_token") | not' .secrets/vault/seal-init.json
  check "no root token in the cluster init file" jq -e 'has("root_token") | not' .secrets/vault/vault-init.json
  check "no regenerated root token lying around (make root-revoke)" bash -c '! compgen -G ".secrets/vault/root-*" >/dev/null'
  local t
  for t in tf-seal ansible-seal tf-platform ansible-platform; do
    check "scoped token $t is 0600" test "$(stat -f '%Lp' ".secrets/vault/tokens/$t")" = 600
  done
  check "Terraform state is 0600" bash -c '! find .secrets/terraform -name "*.tfstate*" ! -perm 600 | grep . >/dev/null'
}

ns=$(vhs_conf VHS_NAMESPACE)

section_platform() {
  echo "platform"
  check "every person through Keycloak and jwt/: capabilities equal the story; one entity, two doors; the console watches only (make validate)" ./scripts/ansible.sh validate
  vault_active
  vault_token ansible-platform
  check "namespace $ns exists" vault read "sys/namespaces/$ns"
  check "oidc/ and jwt/ enabled in $ns" bash -c "vault read -format=json -namespace=$ns sys/auth | jq -e '.data | has(\"oidc/\") and has(\"jwt/\")'"
  check "the EGP hs-no-self-approval is hard-mandatory" bash -c "vault read -format=json -namespace=$ns sys/policies/egp/hs-no-self-approval | jq -e '.data.enforcement_level == \"hard-mandatory\"'"
  check "the Control Group TTL is $(vhs_conf VHS_QUORUM_TTL) s (root config)" bash -c "vault read -format=json sys/config/control-group | jq -e '.data.max_ttl == $(vhs_conf VHS_QUORUM_TTL)'"
  check "the tier roles exist on connection marigold" bash -c "vault read -format=json -namespace=$ns database/roles/tier3-payout | jq -e '.data.db_name == \"marigold\"'"
  unset VAULT_TOKEN
}

section_identity() {
  echo "identity"
  check "vhs-keycloak healthy" healthy vhs-keycloak
  check "vhs-openldap healthy" healthy vhs-openldap
  local kc
  kc="https://keycloak.localhost:$(vhs_conf VHS_PORT_KEYCLOAK)/realms/handshake"
  check "the realm answers at keycloak.localhost, issuer the same string" bash -c "curl -sf --cacert vault-tls/ca-chain.pem '$kc/.well-known/openid-configuration' | jq -e '.issuer == \"$kc\"'"
  local u want
  for u in $(jq -r '.people | keys[]' config/story.json); do
    want=$(jq -c --arg u "$u" '.people[$u].groups | sort' config/story.json)
    check "$u's token carries the groups $want" bash -c "./scripts/kc-token.sh $u | node scripts/jwt-claims.js | jq -e --argjson w '$want' '(.groups | sort) == \$w'"
  done
}

section_data() {
  echo "data"
  check "vhs-postgres healthy" healthy vhs-postgres
  check "eight tables in schema ops" test "$(podman exec -u postgres vhs-postgres psql -d marigold -Atc "select count(*) from information_schema.tables where table_schema='ops'")" = 8
  check "Vault rotated the bootstrap password away (it no longer logs in)" bash -c "! podman exec -i vhs-postgres sh -c 'IFS= read -r PGPASSWORD; export PGPASSWORD; psql \"host=postgres dbname=marigold user=postgres sslmode=require\" -Atc \"select 1\"' <.secrets/data/pg-bootstrap >/dev/null 2>&1"
  check "TLS on, network logins need it (pg_hba)" test "$(podman exec -u postgres vhs-postgres psql -d marigold -Atc 'show ssl')" = on
  check "a tier writer cannot drop a table: tables belong to ops_owner" test "$(podman exec -u postgres vhs-postgres psql -d marigold -Atc "select count(*) from pg_tables where schemaname='ops' and tableowner <> 'ops_owner'")" = 0
}

section_console() {
  echo "console"
  check "vhs-ui healthy" healthy vhs-ui
  local web
  web="https://localhost:$(vhs_conf VHS_PORT_WEB)"
  check "the console answers with the lab certificate" curl -sf --cacert vault-tls/ca-chain.pem "$web/api/healthz"
  # Node, not macOS curl (LibreSSL): the protocol actually negotiated.
  check "TLS 1.3 negotiated, hostname and chain verified against the lab CA" node -e "
    const s = require('node:tls').connect({ host: 'localhost', port: $(vhs_conf VHS_PORT_WEB), ca: require('node:fs').readFileSync('vault-tls/ca-chain.pem') },
      () => { const p = s.getProtocol(); s.end(); process.exit(p === 'TLSv1.3' ? 0 : 1); });
    s.on('error', () => process.exit(1));"
  check "the shell carries a CSP with hashed scripts and no unsafe-inline script" bash -c "curl -sI --cacert vault-tls/ca-chain.pem $web/ | grep -i content-security-policy | grep -q \"script-src 'self' 'sha256-\" && ! curl -sI --cacert vault-tls/ca-chain.pem $web/ | grep -i content-security-policy | grep -qE \"script-src[^;]*unsafe-inline\""
  check "the API is closed without a session (401)" test "$(curl -s -o /dev/null -w '%{http_code}' --cacert vault-tls/ca-chain.pem $web/api/me)" = 401
  check "a cross-site write is refused (403)" test "$(curl -s -o /dev/null -w '%{http_code}' --cacert vault-tls/ca-chain.pem -X POST -H 'Origin: https://evil.example' $web/api/auth/logout)" = 403
  check "the console reads the three audit files and the PostgreSQL log" bash -c "podman exec vhs-ui test -r /audit/vault-1/audit.log -a -r /audit/vault-2/audit.log -a -r /audit/vault-3/audit.log -a -r /pglog/postgresql.json"
  check "the runner answers (the console's Ask buttons)" ./scripts/runner.sh status
  check "every Vault node's /v1/sys/metrics answers without a token (the Stats page)" bash -c "for p in $(vhs_conf VHS_PORT_VAULT_S) $(vhs_conf VHS_PORT_VAULT_1) $(vhs_conf VHS_PORT_VAULT_2) $(vhs_conf VHS_PORT_VAULT_3); do curl -sf --cacert vault-tls/ca-chain.pem https://127.0.0.1:\$p/v1/sys/metrics | jq -e '.Gauges | length > 0' >/dev/null || exit 1; done"
  check "no one-shot init container left behind" bash -c "! podman ps -a --filter name=^vhs-.*_init --format '{{.Names}}' | grep . >/dev/null"
}

section_units() {
  echo "units"
  check "lint (shellcheck, terraform fmt and validate, ansible-lint, node --check)" ./scripts/lint.sh
  check "story-check and its unit tests" bash -c "node scripts/story-check.js && node --test scripts/"
  check "console unit tests (parsers, redaction, receipt, sessions, stats, metrics)" bash -c "cd ui && npm test"
}

section_idempotency() {
  echo "idempotency"
  check "every Ansible phase again: changed=0, stage-reset twice (make idempotency)" ./scripts/idempotency.sh
}

section_secrets() {
  echo "secrets"
  check "no known secret value or secret shape in state, .build/ or container logs (make secret-scan)" ./scripts/secret-scan.sh
}

section_rehearsal() {
  echo "rehearsal"
  check "the whole story without a browser, every negative (make rehearsal)" ./scripts/rehearsal.sh
}

section_boundary() {
  echo "boundary"
  check "each scoped token does its own job and nothing else (make boundary)" ./scripts/boundary-check.sh
}

section_drift() {
  echo "drift"
  check "Terraform: every root plans clean (make tf-plan-all)" make -s tf-plan-all
  check "Ansible: every phase changes nothing in check mode (make drift)" ./scripts/drift.sh
}

all="podman vault units platform identity data console boundary drift idempotency secrets rehearsal"
sections=${*:-$all}
for s in $sections; do
  if declare -F "section_$s" >/dev/null; then
    "section_$s"
  else
    echo "$s"
    echo "  - not built yet"
  fi
done

echo
echo "verify: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
