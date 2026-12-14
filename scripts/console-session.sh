#!/usr/bin/env bash
# scripts/console-session.sh <person> [jar] [seat-url]: sign in to the console
# the way a browser does, with curl: the console's /api/auth/login, Keycloak's
# own form (the person's password from its file), the callback. Leaves the
# console's session cookie in a curl cookie jar (default
# .secrets/hands/console-<person>.jar, 0600) for scripted checks. With a
# seat URL (/api/seats/<run>/<person>/login) it presses that approver seat in
# the existing session instead and prints where the console sent the browser.
# Never prints a cookie, code or password.
set -euo pipefail
umask 077
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
person=${1:?Usage: console-session.sh <person> [jar] [seat-url]}
jar=${2:-$VHS_ROOT/.secrets/hands/console-$person.jar}
start=${3:-/api/auth/login}
mkdir -p "$(dirname "$jar")"
base="https://localhost:$(vhs_conf VHS_PORT_WEB)"
c=(-sS --cacert "$VAULT_CACERT" -c "$jar" -b "$jar")
# 1. The console sends us to Keycloak.
kc=$(curl "${c[@]}" -o /dev/null -w '%{redirect_url}' "$base$start")
[[ "$kc" == https://keycloak.localhost:* ]] || die "console-session: the console did not redirect to Keycloak (got: ${kc%%\?*})"
# 2. Keycloak's login form, then the person's password from its file.
form=$(curl "${c[@]}" "$kc")
action=$(grep -oE 'action="[^"]+"' <<<"$form" | sed -n 1p | sed -E 's/^action="//; s/"$//; s/&amp;/\&/g')
[ -n "$action" ] || die "console-session: no Keycloak login form"
back=$(curl "${c[@]}" -o /dev/null -w '%{redirect_url}' --data-urlencode "username=$person" \
  --data-urlencode "password@$VHS_ROOT/.secrets/identity/users/$person" --data-urlencode credentialId= "$action")
[[ "$back" == "$base/api/auth/callback"* ]] || die "console-session: Keycloak did not send us back (got: ${back%%\?*})"
# 3. The console's callback: a session, or a seat's answer.
final=$(curl "${c[@]}" -o /dev/null -w '%{http_code} %{redirect_url}' "$back")
case "$start" in
/api/auth/login)
  code=$(curl "${c[@]}" -o /dev/null -w '%{http_code}' "$base/api/me")
  [ "$code" = 200 ] || die "console-session: signed in, but /api/me answers $code"
  echo "console-session: $person signed in to the console (cookie jar ${jar#"$VHS_ROOT"/})"
  ;;
*)
  # The console redirects to /?run=...&seat=...&said=<Vault's answer>.
  said=$(sed -nE 's/.*[?&]said=([^&]*).*/\1/p' <<<"${final#* }" | python3 -c 'import sys, urllib.parse; print(urllib.parse.unquote(sys.stdin.read().strip()))')
  echo "console-session: seat pressed as $person: ${said:-(no answer, HTTP ${final%% *})}"
  ;;
esac
