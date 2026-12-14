#!/usr/bin/env bash
# scripts/probe.sh (make probe): measure what Vault, Keycloak and PostgreSQL
# actually do before anything is built on it (prompt 04, questions Q1 to Q10
# of prompts/00_brief.md). Scratch only: one namespace probe-<epoch> with its
# own oidc/ and jwt/ mounts, entities, groups, policies, EGP and database
# mount; a scratch audit device in the root namespace; a scratch superuser in
# PostgreSQL for the scratch connection. All removed at the end, also on
# failure (KEEP=1 keeps the namespace). Runs on the 4h probe token that
# bootstrap minted (vault/policies/probe.hcl), never a root token. The people
# log in with their own Keycloak passwords. Writes docs/capabilities.md and
# .build/probe/results.json. Never prints a token, code or password.
set -euo pipefail
umask 077
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
# shellcheck source=scripts/probe-lib.sh
source "$VHS_ROOT/scripts/probe-lib.sh"
cd "$VHS_ROOT"

OUT="$VHS_ROOT/docs/capabilities.md"
ROWS=$(mktemp)
NOTES=$(mktemp)
WORK=$(mktemp -d)
PW_DIR="$VHS_ROOT/.secrets/identity/users"
pass=0
fail=0
T=$(cat "$VHS_STATE/tokens/probe" 2>/dev/null) || die "probe: no probe token (.secrets/vault/tokens/probe); bootstrap mints one, make root-regen re-mints"
vault_active
api "$T" GET auth/token/lookup-self
[ "$ST" = 200 ] || die "probe: the probe token is not accepted (expired after 4h?): HTTP $ST $ERR"
VAULT_VERSION=$(vault_json | jq -r '.version')
KC="https://keycloak.localhost:$(vhs_conf VHS_PORT_KEYCLOAK)/realms/handshake"
note() { printf -- '- %s\n' "$*" >>"$NOTES"; }
EPOCH=$(date +%s)
NS="probe-$EPOCH"
PGADMIN="probe_admin_$EPOCH"
declare -A TOK ENT

psql_admin() { podman exec -i -u postgres vhs-postgres psql -d marigold -v ON_ERROR_STOP=1 -Atq; }
# ghosts <group role>: how many login roles are members of an ops group role.
ghosts() {
  psql_admin <<<"SELECT count(*) FROM pg_auth_members m JOIN pg_roles g ON g.oid = m.roleid JOIN pg_roles u ON u.oid = m.member WHERE g.rolname = '$1' AND u.rolcanlogin"
}
# as <user> <METHOD> <path> [body]: a call in the scratch namespace with a
# person's token.
as() { local u=$1; shift; api "${TOK[$u]}" "$1" "$NS/$2" "${3:-}"; }
login_jwt() { # <user>: TOK and ENT from jwt/
  jwt_login "$1" "$NS"
  TOK[$1]=$(jq -r '.auth.client_token // empty' <<<"$BODY")
  ENT[$1]=$(jq -r '.auth.entity_id // empty' <<<"$BODY")
}
# request <user> <role>: read database/creds/<role>; sets WT (wrapping token,
# memory only) and ACC (its accessor) when Vault holds it.
request() {
  as "$1" GET "database/creds/$2"
  WT=$(jq -r '.wrap_info.token // empty' <<<"$BODY")
  ACC=$(jq -r '.wrap_info.accessor // empty' <<<"$BODY")
}
authorize() { as "$1" POST sys/control-group/authorize "$(jq -nc --arg a "$2" '{accessor: $a}')"; }
lookup() { as "$1" POST sys/control-group/request "$(jq -nc --arg a "$2" '{accessor: $a}')"; }
unwrap() { as "$1" POST sys/wrapping/unwrap "$(jq -nc --arg t "$2" '{token: $t}')"; }

cleanup() {
  set +e
  if [ "${KEEP:-0}" = 1 ]; then
    echo "probe: KEEP=1, namespace $NS kept"
  else
    api "$T" POST "$NS/sys/leases/revoke-prefix/database/creds" '{}'
    api "$T" DELETE "sys/namespaces/$NS"
    printf 'DROP ROLE IF EXISTS %s;\n' "$PGADMIN" | psql_admin >/dev/null 2>&1
  fi
  api "$T" DELETE sys/audit/probe-file
  set -e
}
trap 'cleanup; rm -rf "$ROWS" "$NOTES" "$WORK"' EXIT

started=$(date +%s)
echo "probe: scratch namespace $NS"
api "$T" POST "sys/namespaces/$NS" '{}'
[ "$ST" = 200 ] || die "probe: could not create the scratch namespace: HTTP $ST $ERR"
api "$T" PUT sys/audit/probe-file '{"type":"file","options":{"file_path":"/vault/audit/probe.log","mode":"0600"}}'
[ "$ST" = 204 ] || die "probe: could not enable the scratch audit device: HTTP $ST $ERR"

# ── Q1: the licence ───────────────────────────────────────────────────────────
api "$T" GET sys/license/status
for f in "Control Groups" "Sentinel" "Namespaces"; do
  has=$(jq -r --arg f "$f" '[.data.autoloaded.features // .data.persisted_autoload.features // [] | .[] | select(. == $f)] | length' <<<"$BODY")
  row P1 Q1 "sys/license/status: $f" "listed" "$([ "$has" = 1 ] && echo listed || echo missing)" "$([ "$has" = 1 ] && echo yes || echo no)"
done

# ── Q2: Keycloak as the issuer for oidc/ (CLI) and jwt/ (console) ────────────
api "$T" POST "$NS/sys/auth/oidc" '{"type":"oidc"}'
api "$T" POST "$NS/sys/auth/jwt" '{"type":"jwt"}'
api "$T" POST "$NS/auth/oidc/config" "$(jq -nc --arg u "$KC" --rawfile s "$VHS_ROOT/.secrets/identity/vault-cli-client-secret" \
  --rawfile ca "$VAULT_CACERT" '{oidc_discovery_url: $u, oidc_discovery_ca_pem: $ca, oidc_client_id: "vault-cli", oidc_client_secret: $s, default_role: "person"}')"
expect P2 Q2 "auth/oidc/config (discovery $KC, from inside Vault)" "204: Vault resolves keycloak.localhost and the issuer matches" '204'
api "$T" POST "$NS/auth/oidc/role/person" "$(jq -nc '{role_type: "oidc", user_claim: "preferred_username", groups_claim: "groups",
  bound_audiences: ["vault-cli"], allowed_redirect_uris: ["http://localhost:8250/oidc/callback"], oidc_scopes: ["openid"], token_ttl: 900, token_type: "service", token_no_default_policy: true}')"
expect P3 Q2 "auth/oidc/role/person" "204" '204'
api "$T" POST "$NS/auth/jwt/config" "$(jq -nc --arg u "$KC" --rawfile ca "$VAULT_CACERT" '{oidc_discovery_url: $u, oidc_discovery_ca_pem: $ca, default_role: "person"}')"
expect P4 Q2 "auth/jwt/config (discovery, no client id)" "204" '204'
api "$T" POST "$NS/auth/jwt/role/person" "$(jq -nc '{role_type: "jwt", user_claim: "preferred_username", groups_claim: "groups",
  bound_audiences: ["handshake-console"], token_ttl: 900, token_type: "service", token_no_default_policy: true}')"
expect P5 Q2 "auth/jwt/role/person" "204" '204'
api - POST "$NS/auth/oidc/oidc/auth_url" '{"role":"person","redirect_uri":"http://localhost:8250/oidc/callback","client_nonce":"probe"}'
expect P6 Q2 "auth/oidc/oidc/auth_url" "200, an auth URL on keycloak.localhost the Mac's browser can open" '200' \
  ".data.auth_url | startswith(\"$KC/protocol/openid-connect/auth\")"

# ── Q3: one person, one entity on both mounts; groups ─────────────────────────
api "$T" GET "$NS/sys/auth"
ACC_OIDC=$(jq -r '.data["oidc/"].accessor' <<<"$BODY")
ACC_JWT=$(jq -r '.data["jwt/"].accessor' <<<"$BODY")
for u in sam alice bob carol; do
  api "$T" POST "$NS/identity/entity" "$(jq -nc --arg n "$u" '{name: $n}')"
  id=$(jq -r '.data.id' <<<"$BODY")
  for acc in "$ACC_OIDC" "$ACC_JWT"; do
    api "$T" POST "$NS/identity/entity-alias" "$(jq -nc --arg n "$u" --arg c "$id" --arg a "$acc" '{name: $n, canonical_id: $c, mount_accessor: $a}')"
  done
done
# External groups, one per (mount, directory group); an internal group per
# directory group whose members are its two external groups.
declare -A GID
for g in engineers change-approvers crown-keepers; do
  members=()
  for m in oidc jwt; do
    acc=$ACC_OIDC
    [ "$m" = jwt ] && acc=$ACC_JWT
    api "$T" POST "$NS/identity/group" "$(jq -nc --arg n "$g@$m" '{name: $n, type: "external"}')"
    eid=$(jq -r '.data.id' <<<"$BODY")
    api "$T" POST "$NS/identity/group-alias" "$(jq -nc --arg n "$g" --arg c "$eid" --arg a "$acc" '{name: $n, canonical_id: $c, mount_accessor: $a}')"
    members+=("$eid")
  done
  api "$T" POST "$NS/identity/group" "$(jq -nc --arg n "$g" --argjson m "$(printf '%s\n' "${members[@]}" | jq -R . | jq -s .)" '{name: $n, type: "internal", member_group_ids: $m}')"
  row P7 Q3 "identity/group $g (internal, members $g@oidc and $g@jwt)" "200" "HTTP $ST${ERR:+: $ERR}" "$([[ "$ST" =~ ^20 ]] && echo yes || echo no)"
  GID[$g]=$(jq -r '.data.id // empty' <<<"$BODY")
done

# Scratch copies of the hs-* policies on the internal groups.
cat >"$WORK/requester.hcl" <<'HCL'
path "database/creds/tier1-flags" { capabilities = ["read"] }
path "database/creds/tier2-fares" {
  capabilities = ["read"]
  control_group = {
    factor "change-approvers" {
      identity {
        group_names = ["change-approvers"]
        approvals   = 1
      }
    }
  }
}
path "database/creds/tier3-payout" {
  capabilities = ["read"]
  control_group = {
    factor "crown-keepers" {
      identity {
        group_names = ["crown-keepers"]
        approvals   = 2
      }
    }
  }
}
path "database/creds/probe-ttl" {
  capabilities = ["read"]
  control_group = {
    ttl = "20s"
    factor "change-approvers" {
      identity {
        group_names = ["change-approvers"]
        approvals   = 1
      }
    }
  }
}
path "sys/control-group/request" { capabilities = ["update"] }
path "sys/leases/revoke" { capabilities = ["update"] }
# The login roles drop the default policy, so only a requester may unwrap.
path "sys/wrapping/unwrap" { capabilities = ["update"] }
path "auth/token/lookup-self" { capabilities = ["read"] }
path "auth/token/revoke-self" { capabilities = ["update"] }
HCL
printf '%s\n' 'path "sys/control-group/authorize" { capabilities = ["update"] }' 'path "sys/control-group/request" { capabilities = ["update"] }' \
  'path "auth/token/lookup-self" { capabilities = ["read"] }' 'path "auth/token/revoke-self" { capabilities = ["update"] }' >"$WORK/approver.hcl"
printf '%s\n' 'path "sys/control-group/request" { capabilities = ["update"] }' 'path "database/creds/observer" { capabilities = ["read"] }' >"$WORK/console.hcl"
for p in requester approver console; do
  api "$T" PUT "$NS/sys/policies/acl/p-$p" "$(jq -nc --rawfile s "$WORK/$p.hcl" '{policy: $s}')"
  expect P8 Q3 "sys/policies/acl/p-$p (control_group factors)" "204" '204'
done
api "$T" POST "$NS/identity/group/id/${GID[engineers]}" '{"policies":["p-requester"]}'
api "$T" POST "$NS/identity/group/id/${GID[change-approvers]}" '{"policies":["p-approver"]}'
api "$T" POST "$NS/identity/group/id/${GID[crown-keepers]}" '{"policies":["p-approver"]}'

# Sam on jwt/ and on oidc/ (the browser step scripted): one entity?
login_jwt sam
expect P9 Q3 "auth/jwt/login as sam (Keycloak direct grant, stage-hand)" "200" '200' '.auth.client_token != null'
oidc_browserless sam "$NS" oidc person || true
expect P10 Q2 "auth/oidc/oidc/callback as sam (Keycloak login form, redirect to localhost:8250)" "200" '200' '.auth.client_token != null'
sam_oidc_ent=$(jq -r '.auth.entity_id // empty' <<<"$BODY")
sam_oidc_tok=$(jq -r '.auth.client_token // empty' <<<"$BODY")
row P11 Q3 "entity_id on oidc/ vs jwt/ for sam" "the same entity" "$([ -n "$sam_oidc_ent" ] && [ "$sam_oidc_ent" = "${ENT[sam]}" ] && echo same || echo different)" \
  "$([ -n "$sam_oidc_ent" ] && [ "$sam_oidc_ent" = "${ENT[sam]}" ] && echo yes || echo no)"
api "$sam_oidc_tok" GET auth/token/lookup-self '' "X-Vault-Namespace: $NS"
row P12 Q3 "lookup-self (oidc/) identity_policies for sam" "p-requester through the internal group" \
  "$(jq -c '.data.identity_policies' <<<"$BODY")" "$(jq -e '.data.identity_policies | index("p-requester")' <<<"$BODY" >/dev/null && echo yes || echo no)"
api "$sam_oidc_tok" POST auth/token/revoke-self '' "X-Vault-Namespace: $NS"
for u in alice bob carol; do login_jwt "$u"; done
api "${TOK[carol]}" GET auth/token/lookup-self '' "X-Vault-Namespace: $NS"
row P13 Q3 "lookup-self (jwt/) identity_policies for carol" "p-requester and p-approver" \
  "$(jq -c '.data.identity_policies' <<<"$BODY")" "$(jq -e '.data.identity_policies | (index("p-requester") and index("p-approver"))' <<<"$BODY" >/dev/null && echo yes || echo no)"

# ── The scratch database mount ───────────────────────────────────────────────
pgpw=$(openssl rand -hex 24)
printf "CREATE ROLE %s WITH LOGIN SUPERUSER PASSWORD '%s';\n" "$PGADMIN" "$pgpw" | psql_admin >/dev/null
api "$T" POST "$NS/sys/mounts/database" '{"type":"database"}'
api "$T" POST "$NS/database/config/marigold" "$(jq -nc --arg u "$PGADMIN" --arg p "$pgpw" '{plugin_name: "postgresql-database-plugin",
  connection_url: "postgresql://{{username}}:{{password}}@postgres:5432/marigold?sslmode=verify-full&sslrootcert=/vault/config/tls/ca-chain.pem",
  username: $u, password: $p, password_authentication: "scram-sha-256", allowed_roles: ["*"], verify_connection: true}')"
unset pgpw
expect P14 Q4 "database/config/marigold (TLS verify-full)" "200 or 204" '200|204'
revoke_sql='SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE usename = '"'"'{{name}}'"'"'; DROP ROLE IF EXISTS "{{name}}";'
for r in tier1-flags:ops_flags_writer tier2-fares:ops_fares_writer tier3-payout:ops_payout_writer probe-ttl:ops_fares_writer observer:ops_observer; do
  api "$T" POST "$NS/database/roles/${r%%:*}" "$(jq -nc --arg g "${r#*:}" --arg rv "$revoke_sql" '{db_name: "marigold",
    creation_statements: ["CREATE ROLE \"{{name}}\" WITH LOGIN PASSWORD '"'"'{{password}}'"'"' VALID UNTIL '"'"'{{expiration}}'"'"' IN ROLE " + $g + ";"],
    revocation_statements: [$rv], default_ttl: 300, max_ttl: 900}')"
done
expect P15 Q4 "database/roles/* (IN ROLE ops_*_writer, terminate then DROP ROLE)" "204" '204'

# ── Tier 1: identity alone ────────────────────────────────────────────────────
before=$(ghosts ops_flags_writer)
as sam GET database/creds/tier1-flags
expect P16 T1 "database/creds/tier1-flags as sam" "200 with a lease, no wrap" '200' '.lease_id != "" and .wrap_info == null'
T1=$(jq -c '{username: .data.username, password: .data.password, lease: .lease_id}' <<<"$BODY")
row P17 T1 "pg_roles members of ops_flags_writer, before and after" "one more" "$before -> $(ghosts ops_flags_writer)" \
  "$([ "$(ghosts ops_flags_writer)" -eq $((before + 1)) ] && echo yes || echo no)"
note "Generated username shape: \`$(jq -r '.username' <<<"$T1" | sed -E 's/[0-9]{6,}/<n>/g; s/[A-Za-z0-9]{20}/<random>/')\`"

# ── Q9: PostgreSQL's refusals with the tier 1 credential, and the revoke ────
coproc PG { "$VHS_ROOT/.venv/bin/python" "$VHS_ROOT/scripts/probe-pg.py" 2>&1; }
jq -c --argjson port "$(vhs_conf VHS_PORT_POSTGRES)" --arg ca "$VAULT_CACERT" '{username, password, port: $port, ca: $ca}' <<<"$T1" >&"${PG[1]}"
while IFS= read -r line <&"${PG[0]}"; do
  step=$(jq -r '.step // empty' <<<"$line" 2>/dev/null || true)
  case "$step" in
  r1) row P18 Q9 "UPDATE ops.fares with the tier 1 credential (R1)" "permission denied for table fares" "$(jq -r '.error // "allowed"' <<<"$line")" \
    "$(jq -e '.error | test("permission denied for table fares")' <<<"$line" >/dev/null && echo yes || echo no)" ;;
  r2) row P19 Q9 "DROP TABLE ops.feature_flags with it (R2)" "must be owner of table feature_flags" "$(jq -r '.error // "allowed"' <<<"$line")" \
    "$(jq -e '.error | test("must be owner")' <<<"$line" >/dev/null && echo yes || echo no)" ;;
  own) row P20 Q9 "UPDATE ops.feature_flags with it (its own table)" "allowed" "$(jq -r 'if .ok then "allowed" else .error end' <<<"$line")" \
    "$(jq -e '.ok' <<<"$line" >/dev/null && echo yes || echo no)" ;;
  ready)
    as sam POST sys/leases/revoke "$(jq -c '{lease_id: .lease}' <<<"$T1")"
    expect P21 Q9 "sys/leases/revoke of its own tier 1 lease, as sam" "204" '204'
    echo revoked >&"${PG[1]}"
    ;;
  after)
    row P22 Q9 "a query on the open session after the revoke" "the session is gone (backend terminated)" "$(jq -r 'if .ok then "still works" else .error end' <<<"$line")" \
      "$(jq -e '.ok | not' <<<"$line" >/dev/null && echo yes || echo no)"
    break
    ;;
  *) note "probe-pg: $line" ;;
  esac
done
[ -z "${PG_PID:-}" ] || wait "$PG_PID" 2>/dev/null || true
row P23 Q9 "pg_roles members of ops_flags_writer after the revoke" "back to $before" "$(ghosts ops_flags_writer)" \
  "$([ "$(ghosts ops_flags_writer)" -eq "$before" ] && echo yes || echo no)"
unset T1

# ── R3: a role Sam's policy does not name ─────────────────────────────────────
as sam GET database/creds/observer
expect P24 R3 "database/creds/observer as sam" "403 permission denied" '403'

# ── Tier 2: one approval; Q4 (when does the user exist), Q5, Q6 ──────────────
before=$(ghosts ops_fares_writer)
request sam tier2-fares
expect P25 T2 "database/creds/tier2-fares as sam" "200 with wrap_info only (held)" '200' '.wrap_info.accessor != null and .data == null'
row P26 Q4 "pg_roles members of ops_fares_writer while held" "unchanged ($before): no user yet" "$(ghosts ops_fares_writer)" \
  "$([ "$(ghosts ops_fares_writer)" -eq "$before" ] && echo yes || echo no)"
note "Held request wrap_info: $(jq -c '.wrap_info | {ttl, creation_path, has_token: (.token != null), has_accessor: (.accessor != null)}' <<<"$BODY")"
lookup sam "$ACC"
expect P27 Q6 "sys/control-group/request as sam (own request)" "200, approved false" '200' '.data.approved == false'
note "Request lookup shape: $(jq -c '.data | {approved, request_path, request_entity, authorizations}' <<<"$BODY")"
unwrap sam "$WT"
expect P28 R4 "sys/wrapping/unwrap as sam before any approval" "400 Request needs further authorization" '400' \
  '.errors[0] | test("further authorization")'
authorize sam "$ACC"
expect P29 R7 "sys/control-group/authorize as sam (not an approver)" "403" '403'
authorize alice "$ACC"
expect P30 T2 "sys/control-group/authorize as alice" "200, approved true" '200' '.data.approved == true'
row P31 Q4 "pg_roles members of ops_fares_writer after the approval" "unchanged: still no user" "$(ghosts ops_fares_writer)" \
  "$([ "$(ghosts ops_fares_writer)" -eq "$before" ] && echo yes || echo no)"
unwrap sam "$WT"
expect P32 T2 "sys/wrapping/unwrap as sam after the approval" "200 with the credential and a lease" '200' '.data.username != null and .lease_id != ""'
T2_LEASE=$(jq -r '.lease_id' <<<"$BODY")
row P33 Q4 "pg_roles members of ops_fares_writer after the unwrap" "one more: the user exists from the unwrap on" "$before -> $(ghosts ops_fares_writer)" \
  "$([ "$(ghosts ops_fares_writer)" -eq $((before + 1)) ] && echo yes || echo no)"
unwrap sam "$WT"
expect P34 R6 "sys/wrapping/unwrap as sam again (replayed handshake)" "400 wrapping token is not valid or does not exist" '400' '.errors[0] | test("not valid or does not exist")'
as sam POST sys/leases/revoke "$(jq -nc --arg l "$T2_LEASE" '{lease_id: $l}')"
expect P35 T2 "sys/leases/revoke of the tier 2 lease, as sam" "204" '204'
# Who else can collect an approved handshake (Q5)? Each on a fresh request.
request sam tier2-fares
authorize alice "$ACC"
unwrap alice "$WT"
expect P36 Q5 "unwrap of sam's approved request by alice (approver, no default policy), holding the token" "403: approvers may not unwrap" '403'
note "Q5: with the default policy (the first probe run) an approver holding the wrapping token unwrapped it (HTTP 200): the token is a bearer secret and the EGP does not see the unwrapper. With token_no_default_policy on the login roles and unwrap granted only to requesters: HTTP $ST${ERR:+ $ERR}. Approvers and the console still only ever get the accessor (D15, D18)."
[ "$ST" = 200 ] && as alice POST sys/leases/revoke "$(jq -c '{lease_id: .lease_id}' <<<"$BODY")"
request sam tier2-fares
authorize alice "$ACC"
api "$WT" POST sys/wrapping/unwrap '' "X-Vault-Namespace: $NS"
expect P37 Q5 "unwrap with the wrapping token itself as X-Vault-Token, no EGP" "measured" '[0-9]+'
note "Q5, no EGP: the wrapping token as its own X-Vault-Token: HTTP $ST${ERR:+ $ERR}."
[ "$ST" = 200 ] && api "$T" POST "$NS/sys/leases/revoke" "$(jq -c '{lease_id: .lease_id}' <<<"$BODY")"

# ── Tier 3: two approvals; one is not enough; double approval ────────────────
request sam tier3-payout
expect P38 T3 "database/creds/tier3-payout as sam" "200 held" '200' '.wrap_info.accessor != null'
authorize alice "$ACC"
expect P39 T3 "authorize as alice (1 of 2)" "200, approved false" '200' '.data.approved == false'
authorize alice "$ACC"
expect P40 Q8 "authorize as alice again (double approval)" "200, still approved false (counted once)" '200' '.data.approved == false'
lookup alice "$ACC"
row P41 Q8 "request lookup: authorizations after alice twice" "1" "$(jq -r '.data.authorizations | length' <<<"$BODY")" \
  "$([ "$(jq -r '.data.authorizations | length' <<<"$BODY")" = 1 ] && echo yes || echo no)"
unwrap sam "$WT"
expect P42 T3 "unwrap as sam after one of two approvals" "400 Request needs further authorization" '400' '.errors[0] | test("further authorization")'
authorize bob "$ACC"
expect P43 T3 "authorize as bob (2 of 2)" "200, approved true" '200' '.data.approved == true'
unwrap sam "$WT"
expect P44 T3 "unwrap as sam after two approvals" "200 with the credential" '200' '.data.username != null'
as sam POST sys/leases/revoke "$(jq -c '{lease_id: .lease_id}' <<<"$BODY")"

# ── Q8: self-approval without and with the EGP (Carol) ───────────────────────
request carol tier2-fares
authorize carol "$ACC"
expect P45 Q8 "carol authorizes her own tier 2 request, no EGP" "measured (governor: allowed)" '200'
self_no_egp=$(jq -r '.data.approved' <<<"$BODY")
note "Without the EGP, carol's self-approval of tier 2 answered approved=$self_no_egp."
cat >"$WORK/egp.sentinel" <<'SENTINEL'
import "controlgroup"
import "strings"

# Only approvals from someone other than the requester count. The request
# itself (no authorizations yet) passes; at authorize and unwrap time the
# others must reach the tier's quorum on their own.
authz = controlgroup.authorizations else []
requester = identity.entity.id else ""
others = filter authz as a { a.entity.id is not requester }
needed = 1
if strings.has_suffix(request.path, "tier3-payout") {
  needed = 2
}
main = rule { length(authz) is 0 or length(others) >= needed }
SENTINEL
api "$T" PUT "$NS/sys/policies/egp/p-no-self-approval" "$(jq -nc --rawfile s "$WORK/egp.sentinel" \
  '{policy: $s, paths: ["database/creds/tier2-fares", "database/creds/tier3-payout"], enforcement_level: "hard-mandatory"}')"
expect P46 Q8 "sys/policies/egp/p-no-self-approval (per-tier quorum of others)" "204" '204'
request carol tier2-fares
expect P47 Q8 "carol asks for tier 2 with the EGP on" "200 held (no authorizations yet: passes)" '200' '.wrap_info.accessor != null'
authorize carol "$ACC"
expect P48 R5 "carol authorizes her own tier 2 request, EGP on" "200, approved false" '200' '.data.approved == false'
unwrap carol "$WT"
expect P49 R5 "carol unwraps after her own approval" "refused" '4[0-9][0-9]'
note "Unwrap after self-approval (EGP on): HTTP $ST $ERR"
authorize alice "$ACC"
expect P50 R5 "alice approves carol's request" "200, approved true" '200' '.data.approved == true'
unwrap carol "$WT"
expect P51 R5 "carol unwraps after alice's approval" "200 (her own approval did not poison it)" '200' '.data.username != null'
as carol POST sys/leases/revoke "$(jq -c '{lease_id: .lease_id}' <<<"$BODY")" || true
request carol tier3-payout
authorize carol "$ACC"
authorize alice "$ACC"
expect P52 R5 "tier 3: carol (self) + alice, EGP on" "200, approved false (one other is not two)" '200' '.data.approved == false'
unwrap carol "$WT"
expect P53 R5 "tier 3: carol unwraps with self + one other" "refused" '4[0-9][0-9]'
authorize bob "$ACC"
expect P54 R5 "tier 3: bob approves too" "200, approved true" '200' '.data.approved == true'
unwrap carol "$WT"
expect P55 R5 "tier 3: carol unwraps with two others" "200" '200' '.data.username != null'
as carol POST sys/leases/revoke "$(jq -c '{lease_id: .lease_id}' <<<"$BODY")" || true
request sam tier2-fares
authorize alice "$ACC"
unwrap carol "$WT"
expect P56 Q5 "EGP on: carol (an engineer, so she may unwrap) unwraps sam's approved request, holding the token" "measured: the residual" '[0-9]+'
note "Q5 residual: an engineer who gets hold of another requester's wrapping token: HTTP $ST${ERR:+ $ERR}. The token never leaves the requester's Ansible run (memory, no_log)."
[ "$ST" = 200 ] && as carol POST sys/leases/revoke "$(jq -c '{lease_id: .lease_id}' <<<"$BODY")"
request sam tier2-fares
authorize alice "$ACC"
unwrap bob "$WT"
expect P57 Q5 "EGP on: bob (an approver) unwraps sam's approved request, holding the token" "403" '403'
unwrap sam "$WT"
expect P58 Q8 "EGP on: sam unwraps his own approved tier 2 request" "200 (the EGP does not get in the way of the normal path)" '200' '.data.username != null'
as sam POST sys/leases/revoke "$(jq -c '{lease_id: .lease_id}' <<<"$BODY")" || true

# ── Q8: a request past its control group ttl (20 s) ──────────────────────
request sam probe-ttl
ttl_acc=$ACC
ttl_wt=$WT
for _ in $(seq 1 40); do
  lookup alice "$ttl_acc"
  [ "$ST" = 200 ] || break
  sleep 1
done
expect P59 Q8 "request lookup after the control group ttl (20 s)" "refused: the request is gone" '4[0-9][0-9]'
authorize alice "$ttl_acc"
expect P60 Q8 "authorize after the ttl" "refused" '4[0-9][0-9]'
unwrap sam "$ttl_wt"
expect P61 Q8 "unwrap after the ttl" "refused" '4[0-9][0-9]'

# ── Console-style token (D14) ─────────────────────────────────────────────────
api "$T" POST "$NS/auth/token/create" '{"policies":["p-console"],"ttl":"10m","no_default_policy":true}'
CT=$(jq -r '.auth.client_token' <<<"$BODY")
TOK[console]=$CT
request sam tier2-fares
lookup console "$ACC"
expect P62 Q5 "sys/control-group/request with a console-style token" "200: the console can show the seats" '200' '.data.approved == false'
unwrap console "$WT"
expect P63 Q5 "sys/wrapping/unwrap with the console-style token" "refused" '4[0-9][0-9]'
as console GET database/creds/observer
expect P64 Q5 "database/creds/observer with the console-style token" "200 (the console's live view)" '200' '.data.username != null'
as console POST sys/leases/revoke "$(jq -c '{lease_id: .lease_id}' <<<"$BODY")" || true

# ── Q7: community.hashi_vault ────────────────────────────────────────────────
hdr=$(ANSIBLE_COLLECTIONS_PATH="$VHS_ROOT/.venv/collections" "$VHS_ROOT/.venv/bin/ansible-doc" community.hashi_vault.vault_read 2>/dev/null |
  grep -ciE '^\s*-?\s*(headers|extra_headers)\b' || true)
row P65 Q7 "ansible-doc community.hashi_vault.vault_read: a headers option" "none (correlate by lease id, username, application_name)" \
  "$([ "${hdr:-0}" = 0 ] && echo none || echo "$hdr")" "$([ "${hdr:-0}" = 0 ] && echo yes || echo no)"
printf '%s' "${TOK[sam]}" >"$WORK/sam.token"
cat >"$WORK/q7.yml" <<YML
- hosts: localhost
  gather_facts: false
  tasks:
    - name: A held read through community.hashi_vault
      community.hashi_vault.vault_read:
        url: "$VAULT_ADDR"
        ca_cert: "$VAULT_CACERT"
        namespace: "$NS"
        auth_method: token
        token_file: "$WORK/sam.token"
        path: database/creds/tier2-fares
      register: held
      no_log: true
    - name: What came back (no token)
      ansible.builtin.debug:
        msg: "{{ {'keys': held.data | dict2items | map(attribute='key') | list, 'wrap_keys': ((held.data.wrap_info | default({}, true)) | dict2items | map(attribute='key') | list), 'data': held.data.data | default(none) } | to_json }}"
YML
q7=$(cd "$WORK" && ANSIBLE_COLLECTIONS_PATH="$VHS_ROOT/.venv/collections" ANSIBLE_STDOUT_CALLBACK=ansible.builtin.default \
  "$VHS_ROOT/.venv/bin/ansible-playbook" -i localhost, -c local -e ansible_python_interpreter="$VHS_ROOT/.venv/bin/python" q7.yml </dev/null 2>&1 | cat) || true
q7msg=$(grep -oE '"msg": "\{.*\}"' <<<"$q7" | head -1 | sed -E 's/^"msg": "//; s/"$//; s/\\"/"/g' || true)
q7err=$(grep -m1 -oE '"msg": "[^"]{0,300}' <<<"$q7" | sed 's/^"msg": "//' || true)
row P66 Q7 "vault_read on a held path" "returns the response with wrap_info (accessor and token keys), no data" "${q7msg:-failed: ${q7err:-$(grep -m1 -E 'FAILED|ERROR' <<<"$q7" | cut -c1-200)}}" \
  "$(jq -e '.wrap_keys | index("accessor")' <<<"${q7msg:-null}" >/dev/null 2>&1 && echo yes || echo no)"
rm -f "$WORK/sam.token"

# ── Audit: what a held request and an unwrap leave behind ────────────────────
held_req=0
held_resp=0
for n in vault-1 vault-2 vault-3; do
  c=$(audit "$n" '.type == "request" and (.request.path // "" | endswith("database/creds/tier2-fares"))' | wc -l | tr -d ' ')
  held_req=$((held_req + c))
  c=$(audit "$n" '.type == "response" and (.request.path // "" | endswith("database/creds/tier2-fares"))' | wc -l | tr -d ' ')
  held_resp=$((held_resp + c))
done
row P67 Q10 "audit: entries for the tier 2 reads (all nodes), request and response" "request entries present (memory: no response entry while held)" "requests $held_req, responses $held_resp" "$([ "$held_req" -gt 0 ] && echo yes || echo no)"
sample=$(for n in vault-1 vault-2 vault-3; do audit "$n" '.type == "request" and (.request.path // "" | endswith("database/creds/tier2-fares"))'; done | head -1)
note "Held read, audit request entry: $(jq -c '{error: .error, entity: (.auth.entity_id != null), wrap_ttl: .request.wrap_ttl}' <<<"${sample:-{\}}" 2>/dev/null)"
sample=$(for n in vault-1 vault-2 vault-3; do audit "$n" '.type == "response" and .request.path == "sys/wrapping/unwrap" and (.response.secret.lease_id // "" | contains("tier2-fares"))'; done | head -1)
note "Unwrap response audit fields: $(jq -c '{path: .request.path, entity: .auth.entity_id != null, lease_in_clear: (.response.secret.lease_id // "" | startswith("database/")), username_hmac: (.response.data.username // "" | startswith("hmac-"))}' <<<"${sample:-{\}}" 2>/dev/null)"
sample=$(for n in vault-1 vault-2 vault-3; do audit "$n" '.type == "response" and .request.path == "sys/control-group/authorize"'; done | head -1)
note "Authorize audit fields: $(jq -c '{entity: .auth.entity_id != null, display_name: .auth.display_name, accessor_in_request: (.request.data.accessor // "" | startswith("hmac-") | not)}' <<<"${sample:-{\}}" 2>/dev/null)"

# ── Write docs/capabilities.md ───────────────────────────────────────────────
took=$(($(date +%s) - started))
mkdir -p "$BUILD_DIR/probe"
{
  echo "<!-- markdownlint-disable MD013 -->"
  echo "<!-- Generated by make probe; long rows and notes are measured data. -->"
  echo
  echo "# What Vault, Keycloak and PostgreSQL actually do"
  echo
  echo "Measured by \`make probe\` on $(date -u +%Y-%m-%d) against Vault $VAULT_VERSION, Keycloak 26.8.1 and PostgreSQL 17.11,"
  echo "in a scratch namespace that the probe deletes. $pass of $((pass + fail)) cases matched in ${took} s."
  echo "Every answer is verbatim (HTTP status and Vault's first error). The design of prompts 05 to 08 follows these rows."
  echo
  echo "| Case | Question | Call | Expected | Answer | Match |"
  echo "| --- | --- | --- | --- | --- | --- |"
  cat "$ROWS"
  echo
  echo "## Notes"
  echo
  cat "$NOTES"
} >"$OUT"
jq -n --argjson pass "$pass" --argjson fail "$fail" --argjson took "$took" --arg v "$VAULT_VERSION" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  '{at: $at, vault: $v, pass: $pass, fail: $fail, seconds: $took}' >"$BUILD_DIR/probe/results.json"
echo "probe: $pass of $((pass + fail)) matched in ${took}s; docs/capabilities.md written"
[ "$fail" -eq 0 ]
