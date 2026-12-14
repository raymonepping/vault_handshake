#!/usr/bin/env bash
# scripts/doctor.sh (make doctor): what is wrong, and which command fixes it.
# Read-only: it never changes anything, it only tells you what to run.
set -uo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
set +e
cd "$VHS_ROOT"

problems=0
fine() { printf '  \033[32m✓\033[0m %s\n' "$*"; }
fix() { # <problem> <command>
  printf '  \033[31m✗\033[0m %s\n      fix: %s\n' "$1" "$2"
  problems=$((problems + 1))
}
running() { [ "$(vhs_container_state "$1")" = running ]; }
api() { # <token file> <path>: GET on the cluster, JSON or nothing
  vcurl "$(cat "$1" 2>/dev/null)" -sf --cacert "$VAULT_CACERT" "$VAULT_ADDR/v1/$2" 2>/dev/null
}
days_left() { echo $((($(date -j -u -f '%Y-%m-%dT%H:%M:%S' "${1%%.*}" +%s 2>/dev/null || echo 0) - $(date +%s)) / 86400)); }

echo "machine"
if podman info >/dev/null 2>&1; then fine "Podman answers"; else fix "Podman does not answer" "podman machine start (ask first: it affects every lab)"; fi
vm=$(podman machine ssh date +%s 2>/dev/null | tr -d '\r' | tail -1)
if [ -n "$vm" ]; then
  skew=$(($(date +%s) - vm))
  skew=${skew#-}
  if [ "$skew" -le 5 ]; then fine "VM clock within ${skew}s"; else fix "VM clock is ${skew}s off the Mac: JWTs (5 min), leases and tokens expire early or late" "make clock-sync"; fi
fi
# Free space, not percent used (the user's call: 29 GiB free on a 460 GiB
# disk is plenty). On macOS / is the sealed system volume; $HOME's is the data.
avail=$(df -g "$HOME" | awk 'NR==2 {print $4}')
[ "${avail:-0}" -ge 10 ] && fine "Mac disk: ${avail} GiB free" || fix "Mac disk: ${avail:-?} GiB free (under 10 GiB; a full disk corrupts writes in the VM)" "free space on the Mac (ask before any podman prune)"
for img in "$(vhs_conf VAULT_ENT_IMAGE)" "$(vhs_conf POSTGRES_IMAGE)" "$(vhs_conf NODE_IMAGE)" "$(vhs_conf KEYCLOAK_IMAGE)" "$(vhs_conf OPENLDAP_IMAGE)" "$(vhs_conf ALPINE_IMAGE)"; do
  podman image exists "$img" || fix "image $img is missing" "make lab (compose pulls what is missing)"
done
podman image exists "$(vhs_conf VHS_IMAGE_PREFIX)/ui:$(vhs_conf VHS_IMAGE_TAG)" || fix "image ui is not built" "make app-build"
busy=$("$VHS_ROOT/scripts/ports-check.sh" 2>/dev/null | grep -vE ' free$|\(this stack\)' | awk '{print $1}' | paste -sd' ' - || true)
[ -z "$busy" ] && fine "every port is free or held by this lab" || fix "a port this lab needs is held by something else: $busy" "make ports-check, then override it in .env"

echo "vault"
[ -s .secrets/vault/vault.hclic ] || fix "no Vault Enterprise licence" "make license"
if ! running "$(vault_container vault-s)"; then
  fix "vault-s is not running: nothing can unseal or restart" "make up"
else
  vault_node vault-s
  if vault_json 2>/dev/null | jq -e '.sealed' >/dev/null; then fix "vault-s is sealed: cluster nodes cannot restart" "make unseal"; else fine "vault-s unsealed"; fi
fi
up=0
for n in $VHS_CLUSTER_NODES; do
  if ! running "$(vault_container "$n")"; then
    fix "$n is not running" "make up"
    continue
  fi
  vault_node "$n"
  if vault_json 2>/dev/null | jq -e '.sealed | not' >/dev/null; then up=$((up + 1)); else fix "$n is sealed (its seal token, or vault-s?)" "make seal-token-status; podman logs $(vault_container "$n") | grep 403"; fi
done
[ "$up" = 3 ] && fine "three cluster nodes unsealed"
if running "$(vault_container vault-s)"; then
  vault_node vault-s
  bad=$("$VHS_ROOT/scripts/seal-token-status.sh" 2>/dev/null | awk 'NR>1 && ($3+0 < 604800 || $5 != "accepted") {print $1}' | paste -sd' ' -)
  [ -z "$bad" ] && fine "every node's seal token accepted, more than 7 days left" || fix "seal token(s) rejected or expiring within 7 days: $bad" "make seal-token-rotate NODE=<node>"
fi
for t in tf-seal ansible-seal tf-platform ansible-platform; do
  [ -s ".secrets/vault/tokens/$t" ] || fix "scoped token $t is missing" "make lab"
done
if jq -e 'has("root_token")' .secrets/vault/seal-init.json .secrets/vault/vault-init.json 2>/dev/null | grep -F true >/dev/null; then
  fix "an init file still holds a root token (bootstrap did not finish)" "make lab"
fi
compgen -G ".secrets/vault/root-*" >/dev/null && fix "a regenerated root token is lying around" "make root-revoke CLUSTER=seal|vault"
if [ "$up" -gt 0 ]; then
  vault_cluster
  for t in tf-platform ansible-platform; do
    ttl=$(api ".secrets/vault/tokens/$t" auth/token/lookup-self | jq -r '.data.ttl // empty')
    if [ -z "$ttl" ]; then fix "the $t token is rejected (unused for 32 days?)" "make root-regen CLUSTER=vault, VHS_ROOT_FILE=.secrets/vault/root-vault scripts/ansible.sh bootstrap, make root-revoke CLUSTER=vault"
    elif [ "$ttl" -lt 604800 ]; then fix "the $t token expires in $((ttl / 3600))h (it renews on use)" "make lab (every run renews it)"
    else fine "$t valid"; fi
  done
  lic=$(api .secrets/vault/tokens/ansible-platform sys/license/status | jq -r '.data.autoloaded.expiration_time // empty')
  if [ -n "$lic" ]; then
    d=$(days_left "$lic")
    [ "$d" -gt 30 ] && fine "licence valid for $d days" || fix "the licence expires in $d days" "renew VAULT_LICENSE in .env, then make license"
  fi
  voters=$(api .secrets/vault/tokens/ansible-platform sys/storage/raft/configuration | jq '[.data.config.servers[] | select(.voter)] | length')
  [ "${voters:-0}" = 3 ] && fine "three Raft voters" || fix "${voters:-0} Raft voters" "make vault-status; make up"
  ns=$(vhs_conf VHS_NAMESPACE)
  roles=$(api .secrets/vault/tokens/ansible-platform "$ns/database/roles/tier3-payout" | jq -r '.data.db_name // empty')
  [ "$roles" = marigold ] && fine "the tier roles exist on connection marigold" || fix "the database roles are missing" "make vault-platform"
fi

echo "identity"
for c in vhs-openldap vhs-keycloak; do running "$c" || fix "$c is not running" "make up"; done
kc="https://keycloak.localhost:$(vhs_conf VHS_PORT_KEYCLOAK)/realms/handshake/.well-known/openid-configuration"
if curl -sf --cacert vault-tls/ca-chain.pem "$kc" >/dev/null 2>&1; then
  fine "Keycloak's realm answers at keycloak.localhost (the Mac resolves *.localhost)"
else
  fix "Keycloak's realm does not answer at keycloak.localhost" "make up; podman logs vhs-keycloak"
fi
if running "$(vault_container vault-1)"; then
  # Name and port from inside Vault's network (TLS discovery itself is what
  # every login does; the image's wget does not know the lab CA).
  podman exec "$(vault_container vault-1)" nc -z keycloak.localhost "$(vhs_conf VHS_PORT_KEYCLOAK)" 2>/dev/null &&
    fine "Vault reaches keycloak.localhost:$(vhs_conf VHS_PORT_KEYCLOAK) from inside the network" || fix "Vault cannot reach Keycloak (logins will fail)" "make identity-up"
fi
for u in $(jq -r '.people | keys[]' config/story.json); do
  [ -s ".secrets/identity/users/$u" ] || fix "no password for $u" "make identity-up"
done

echo "data"
if running vhs-postgres; then
  rows=$(podman exec -u postgres vhs-postgres psql -d marigold -Atc 'select count(*) from ops.fares' 2>/dev/null)
  [ "${rows:-0}" -ge 1 ] && fine "Marigold's tables have their rows" || fix "schema ops is empty or missing" "make data"
  [ -f .secrets/data/rotated ] && fine "Vault rotated the database root password away" || fix "the bootstrap password was never rotated" "make platform"
  ghosts=$(podman exec -u postgres vhs-postgres psql -d marigold -Atc "select count(*) from pg_roles where rolname like 'v-%tier%'" 2>/dev/null)
  [ "${ghosts:-0}" = 0 ] && fine "no tier credential alive" || fix "$ghosts tier credential(s) alive (a run is going on, or one failed)" "make stage-reset CONFIRM=yes"
else
  fix "vhs-postgres is not running" "make up"
fi

echo "hands"
[ -x .venv/bin/ansible-playbook ] && fine "project venv (ansible-core, hvac, psycopg2)" || fix "no project venv" "make ansible-deps"
[ -s .secrets/vault/tokens/console ] || fix "the console token is missing" "make platform"
if [ -s .secrets/hands/sam ] && vcurl "$(cat .secrets/hands/sam)" -sf --cacert vault-tls/ca-chain.pem -H "X-Vault-Namespace: $(vhs_conf VHS_NAMESPACE)" \
  "https://127.0.0.1:$(vhs_conf VHS_PORT_VAULT_1)/v1/auth/token/lookup-self" >/dev/null 2>&1; then
  fine "Sam holds a hand (make tier1..3 will not ask for a login)"
else
  fine "Sam holds no hand yet (make login before the show, or the first make tier asks)"
fi
kept=$(find .secrets/approvals -type f 2>/dev/null | wc -l | tr -d ' ')
[ "$kept" = 0 ] && fine "no approver token kept" || fix "$kept approver token(s) kept from an unfinished run" "make stage-reset CONFIRM=yes"

echo "console"
running vhs-ui || fix "vhs-ui is not running" "make up"
"$VHS_ROOT/scripts/runner.sh" status >/dev/null 2>&1 && fine "the runner answers (the console's Ask buttons work)" || fix "the runner is not running: the console has no Ask buttons" "make runner-start"
if running vhs-ui; then
  curl -sf --cacert vault-tls/ca-chain.pem "https://localhost:$(vhs_conf VHS_PORT_WEB)/api/healthz" >/dev/null && fine "the console answers over HTTPS" || fix "the console does not answer" "make app-logs"
  for n in 1 2 3; do
    podman exec vhs-ui test -r "/audit/vault-$n/audit.log" || fix "the console cannot read vault-$n's audit file (the stream misses events)" "make app-logs"
  done
  podman exec vhs-ui test -r /pglog/postgresql.json && fine "the console reads the audit files and PostgreSQL's log" || fix "the console cannot read PostgreSQL's log" "make up"
fi
podman ps -a --filter name=^vhs-volume_init --format '{{.Names}}' | grep . >/dev/null && fix "a one-shot init container was left behind" "./scripts/compose.sh app rm -f volume-init"

echo "drift"
if [ "$up" -gt 0 ]; then
  make -s tf-plan-all >/dev/null 2>&1 && fine "Terraform: every plan empty" || fix "Terraform drift" "make tf-plan-all, then make lab"
  out=$(TF_ONLY=0 "$VHS_ROOT/scripts/drift.sh" 2>&1 | grep -E 'ansible +(DRIFT|ERROR)' || true)
  [ -z "$out" ] && fine "Ansible: check mode changes nothing" || fix "Ansible drift: $out" "make lab"
fi

echo
if [ "$problems" -eq 0 ]; then echo "doctor: nothing wrong"; else echo "doctor: $problems problem(s)"; fi
[ "$problems" -eq 0 ]
