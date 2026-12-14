#!/usr/bin/env bash
# scripts/approve.sh <person> <run id> (make approve AS=alice RUN=<id>): say
# yes to a held run without the console, as that person: their own Keycloak
# login (lab-only stage-hand client) through Vault's jwt/ door, then
# sys/control-group/authorize with the run's accessor (the run file holds the
# accessor, never the wrapping token). The person's token is kept in
# .secrets/approvals/<run>/<person> (0600) because revoking it deletes the
# approval; the run revokes it after collecting (ansible handshake sweep), or
# make stage-reset does. Prints Vault's answer, never a token.
set -euo pipefail
umask 077
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"
person=${1:?Usage: approve.sh <person> <run id>}
run=${2:?Usage: approve.sh <person> <run id>}
[[ "$person" =~ ^[a-z][a-z0-9-]{1,31}$ ]] || die "approve: not a person: $person"
[[ "$run" =~ ^hs-[0-9]{14}-[0-9a-f]{4}$ ]] || die "approve: not a run id: $run"
f="$BUILD_DIR/runs/$run.json"
[ -s "$f" ] || die "approve: no run $run (make runs)"
acc=$(jq -r '.accessor // empty' "$f")
[ -n "$acc" ] || die "approve: run $run was never held (tier $(jq -r .tier "$f"): identity alone)"
ns=$(vhs_conf VHS_NAMESPACE)
vault_active
kept="$VHS_ROOT/.secrets/approvals/$run/$person"
# A token already kept for this run says yes again (Vault counts it once);
# a second login would leave the first token behind, unrevoked.
if [ -s "$kept" ] && vcurl "$(cat "$kept")" -sf -o /dev/null --cacert "$VAULT_CACERT" -H "X-Vault-Namespace: $ns" "$VAULT_ADDR/v1/auth/token/lookup-self"; then
  tok=$(cat "$kept")
else
  person_login "$person"
  tok=$VAULT_TOKEN
  unset VAULT_TOKEN
fi
body=$(jq -nc --arg a "$acc" '{accessor: $a}' | vcurl "$tok" -sS --cacert "$VAULT_CACERT" -H "X-Vault-Namespace: $ns" \
  -w '\n%{http_code}' --data @- "$VAULT_ADDR/v1/sys/control-group/authorize")
code=$(tail -1 <<<"$body")
body=$(sed '$d' <<<"$body")
if [ "$code" = 200 ]; then
  d="$VHS_ROOT/.secrets/approvals/$run"
  mkdir -p "$d" && chmod 700 "$d"
  printf '%s' "$tok" >"$d/$person"
  chmod 600 "$d/$person"
  echo "approve: Vault: $code, approved=$(jq -r '.data.approved' <<<"$body") ($person's yes on run $run; their token is kept until the run collects)"
else
  # Nothing to keep: revoke the login at once.
  vcurl "$tok" -sS -o /dev/null --cacert "$VAULT_CACERT" -H "X-Vault-Namespace: $ns" -X POST "$VAULT_ADDR/v1/auth/token/revoke-self" || true
  echo "approve: Vault: $code $(jq -r '.errors[0] // empty' <<<"$body" | tr '\n\t' '  ')" >&2
  exit 1
fi
