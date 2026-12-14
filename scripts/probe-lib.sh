#!/usr/bin/env bash
# scripts/probe-lib.sh: helpers for scripts/probe.sh. Source, do not execute.
# api <token|-> <METHOD> <path> [json body] [extra header]: sets ST (HTTP
# status), BODY (response) and ERR (Vault's errors[0], verbatim).
# Never prints a token; a body travels on stdin.

api() {
  local tok=$1 method=$2 path=$3 body=${4:-} hdr=${5:-} out args=()
  out=$(mktemp)
  args=(-sS -o "$out" -w '%{http_code}' --cacert "$VAULT_CACERT" -X "$method")
  [ -z "$hdr" ] || args+=(-H "$hdr")
  # The body may hold a JWT or a password: on stdin, never in curl's argv.
  [ -z "$body" ] || args+=(-H 'Content-Type: application/json' --data-binary @-)
  ST=$(printf '%s' "$body" | vcurl "$tok" "${args[@]}" "${PROBE_ADDR:-$VAULT_ADDR}/v1/$path" || echo 000)
  BODY=$(cat "$out")
  rm -f "$out"
  ERR=$(jq -r '.errors[0] // .data.error // empty' <<<"$BODY" 2>/dev/null | tr '\n\t' '  ' | tr -s ' ' | sed 's/ *$//' || true)
}

b64() { printf '%s' "$1" | base64; }

# A ciphertext shortened to its version prefix and 8 characters.
short() { sed -E 's/^(vault:v[0-9]+:)(.{8}).*/\1\2.../' <<<"$1"; }

row() { # <case> <act> <call> <expected> <answer> <yes|no>
  printf '| %s | %s | `%s` | %s | %s | %s |\n' "$1" "$2" "$3" "$4" "$(tr '|\n\t' '/  ' <<<"$5" | cut -c1-220)" "$6" >>"$ROWS"
  if [ "$6" = yes ]; then
    pass=$((pass + 1))
    printf '  \033[32mPASS\033[0m %-4s %s (%s)\n' "$1" "$3" "$(cut -c1-110 <<<"$5")"
  else
    fail=$((fail + 1))
    printf '  \033[31mFAIL\033[0m %-4s %s (%s)\n' "$1" "$3" "$(cut -c1-160 <<<"$5")"
  fi
}

# expect <case> <act> <call> <expected> <want status regex> [jq test on BODY]
expect() {
  local c=$1 a=$2 call=$3 want=$4 st=$5 test=${6:-} ans
  ans="HTTP $ST${ERR:+: $ERR}"
  if [[ "$ST" =~ ^($st)$ ]] && { [ -z "$test" ] || jq -e "$test" <<<"$BODY" >/dev/null 2>&1; }; then
    row "$c" "$a" "$call" "$want" "$ans" yes
  else
    row "$c" "$a" "$call" "$want" "$ans" no
  fi
}

# oidc_browserless <user> <namespace> <mount> <role>: Vault's OIDC login with
# the browser step scripted: ask Vault for the auth URL (with a client nonce,
# as the CLI does), fetch Keycloak's login form, post the person's password
# from its file, catch the redirect to localhost:8250 without following it,
# and hand state and code to Vault's callback. Sets ST, BODY, ERR (the login).
# Never prints a password, code or token.
oidc_browserless() {
  local user=$1 ns=$2 mount=$3 role=$4 jar form action loc nonce state code
  jar=$(mktemp)
  nonce=$(openssl rand -hex 16)
  api - POST "$ns/auth/$mount/oidc/auth_url" \
    "$(jq -nc --arg r "$role" --arg n "$nonce" '{role: $r, redirect_uri: "http://localhost:8250/oidc/callback", client_nonce: $n}')"
  local auth_url
  auth_url=$(jq -r '.data.auth_url // empty' <<<"$BODY")
  [ -n "$auth_url" ] || { rm -f "$jar"; return 1; }
  form=$(curl -sS --cacert "$VAULT_CACERT" -c "$jar" -b "$jar" "$auth_url")
  action=$(grep -oE 'action="[^"]+"' <<<"$form" | head -1 | sed -E 's/^action="//; s/"$//; s/&amp;/\&/g')
  [ -n "$action" ] || { rm -f "$jar"; ST=000 BODY='{}' ERR="no Keycloak login form"; return 1; }
  loc=$(curl -sS --cacert "$VAULT_CACERT" -o /dev/null -w '%{redirect_url}' -c "$jar" -b "$jar" \
    --data-urlencode "username=$user" --data-urlencode "password@$PW_DIR/$user" --data-urlencode credentialId= "$action")
  rm -f "$jar"
  case "$loc" in http://localhost:8250/oidc/callback\?*) ;; *) ST=000 BODY='{}' ERR="Keycloak did not redirect to the CLI listener"; return 1 ;; esac
  state=$(sed -nE 's/.*[?&]state=([^&]+).*/\1/p' <<<"$loc")
  code=$(sed -nE 's/.*[?&]code=([^&]+).*/\1/p' <<<"$loc")
  api - GET "$ns/auth/$mount/oidc/callback?state=$state&code=$code&client_nonce=$nonce"
}

# jwt_login <user> <namespace>: a person's Keycloak token (stage-hand) through
# Vault's jwt/ mount. Sets ST, BODY, ERR.
jwt_login() {
  local jwt
  jwt=$(kc_token "$1") || { ST=000 BODY='{}' ERR="Keycloak refused $1"; return 1; }
  api - POST "$2/auth/jwt/login" "$(jq -nc --arg j "$jwt" '{role: "person", jwt: $j}')"
}

# audit <node> <jq filter>: matching entries of the scratch audit log on one node.
audit() {
  podman exec "$(vault_container "$1")" cat /vault/audit/probe.log 2>/dev/null | jq -c "select($2)" 2>/dev/null || true
}
