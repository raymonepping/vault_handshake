#!/usr/bin/env bash
# scripts/login.sh [person] (make login [AS=sam] [HANDS=browser|stagehand|scripted]):
# the person's hand, a Vault token from their own Keycloak login, written to
# .secrets/hands/<person> (0600) for Ansible's token_file (D17).
#   browser    vault login -method=oidc on the Mac: the browser opens Keycloak's
#              page, the CLI catches the redirect on localhost:8250. The
#              story's way. -no-store: ~/.vault-token is never read or written.
#   stagehand  the lab-only direct-grant client and Vault's jwt/ door: no
#              browser (make rehearsal, scripts).
#   scripted   the oidc/ door with Keycloak's login form driven by curl (the
#              browser step scripted, as the probe does): proves the CLI's
#              door without a person at the keyboard.
# Prints the entity, its identity policies and the accessor's fingerprint,
# never the token. FORCE=1 logs in again even when the hand still works.
# --check <person>: exit 0 if the hand outlives a held tier's wait, 3 if not;
# never logs in (the runner asks before the console's Ask buttons start a run).
# --forget <person>: revoke the hand (revoke-self) and delete its file; the
# rehearsal and the e2e suite forget the stage-hand hand they made, so the
# show's first `make tier` still opens the browser.
set -euo pipefail
umask 077
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"
forget=false
check=false
if [ "${1:-}" = --forget ]; then
  forget=true
  shift
elif [ "${1:-}" = --check ]; then
  check=true
  shift
fi
person=${1:-sam}
[[ "$person" =~ ^[a-z][a-z0-9-]{1,31}$ ]] || die "login: not a person: $person"
jq -e --arg p "$person" '.people | has($p)' config/story.json >/dev/null || die "login: $person is not in config/story.json"
hands=${HANDS:-browser}
ns=$(vhs_conf VHS_NAMESPACE)
dir="$VHS_ROOT/.secrets/hands"
file="$dir/$person"
mkdir -p "$dir" && chmod 700 "$dir"
vault_active

lookup() { # prints lookup-self JSON for the token in $file, or fails
  [ -s "$file" ] || return 1
  vcurl "$(cat "$file")" -sf --cacert "$VAULT_CACERT" -H "X-Vault-Namespace: $ns" "$VAULT_ADDR/v1/auth/token/lookup-self"
}

if [ "$forget" = true ]; then
  if [ -s "$file" ]; then
    vcurl "$(cat "$file")" -s -o /dev/null --cacert "$VAULT_CACERT" -H "X-Vault-Namespace: $ns" -X POST "$VAULT_ADDR/v1/auth/token/revoke-self" || true
    rm -f "$file"
  fi
  echo "login: $person holds no hand now"
  exit 0
fi

# A held tier waits up to the quorum TTL before it collects, so a hand is
# reused only if it outlives that wait with room to spare.
need=$(($(vhs_conf VHS_QUORUM_TTL) + 120))
if [ "$check" = true ]; then
  info_json=$(lookup) && [ "$(jq -r '.data.ttl' <<<"$info_json")" -gt "$need" ] && exit 0
  exit 3
fi
if [ "${FORCE:-0}" != 1 ] && info_json=$(lookup) && [ "$(jq -r '.data.ttl' <<<"$info_json")" -gt "$need" ]; then
  echo "login: $person's hand still works ($(jq -r '.data.ttl' <<<"$info_json") s left); FORCE=1 to log in again"
  exit 0
fi

tmp=$(mktemp "$dir/.login.XXXXXX")
trap 'rm -f "$tmp"' EXIT
case "$hands" in
browser)
  echo "login: your browser opens Keycloak's sign-in page; sign in as $person (password: make people-copy-password U=$person)" >&2
  # The lab's CLI config (no token helper) and no VAULT_TOKEN: nothing is read
  # from or written to ~/.vault-token.
  env -u VAULT_TOKEN VAULT_CONFIG_PATH="$VHS_ROOT/scripts/vault-cli.hcl" VAULT_ADDR="$VAULT_ADDR" VAULT_CACERT="$VAULT_CACERT" \
    VAULT_NAMESPACE="$ns" vault login -method=oidc -path=oidc -no-store -token-only role=person >"$tmp" ||
    die "login: the OIDC login did not complete"
  ;;
stagehand)
  person_login "$person"
  printf '%s' "$VAULT_TOKEN" >"$tmp"
  unset VAULT_TOKEN
  ;;
scripted)
  # shellcheck source=scripts/probe-lib.sh
  source "$VHS_ROOT/scripts/probe-lib.sh"
  PW_DIR="$VHS_ROOT/.secrets/identity/users"
  oidc_browserless "$person" "$ns" oidc person || die "login: scripted OIDC login failed: HTTP ${ST:-000} ${ERR:-}"
  [ "$ST" = 200 ] || die "login: Vault refused the OIDC callback: HTTP $ST $ERR"
  jq -j '.auth.client_token' <<<"$BODY" >"$tmp"
  BODY=''
  ;;
*) die "login: HANDS=$hands is not one of browser, stagehand, scripted" ;;
esac
tr -d '\n' <"$tmp" >"$file"
chmod 600 "$file"
info_json=$(lookup) || die "login: the new token does not look up"
printf 'login: %s holds a hand (%s door), entity %s, identity policies %s, accessor %s\n' "$person" \
  "$(jq -r '.data.path | split("/")[1]' <<<"$info_json")" "$(jq -r '.data.entity_id[0:8]' <<<"$info_json")" \
  "$(jq -rc '.data.identity_policies' <<<"$info_json")" "$(fingerprint "$(jq -r '.data.accessor' <<<"$info_json")")"
