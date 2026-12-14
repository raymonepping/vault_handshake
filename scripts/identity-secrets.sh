#!/usr/bin/env bash
# scripts/identity-secrets.sh: the identity stack's secrets (D11), generated
# once into .secrets/identity/ (0700, files 0600), never overwritten, never
# printed. Not in Vault: the people exist before Vault trusts them.
#   ldap-admin-password, keycloak-admin-password, console-client-secret,
#   vault-cli-client-secret, system/keycloak-bind, users/{sam,alice,bob,carol}
set -euo pipefail
umask 077
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
d="$VHS_ROOT/.secrets/identity"
mkdir -p "$d/users" "$d/system"
chmod 700 "$d" "$d/users" "$d/system"
made=0
for f in ldap-admin-password keycloak-admin-password console-client-secret vault-cli-client-secret \
  system/keycloak-bind $(jq -r '.people | keys[] | "users/" + .' "$VHS_ROOT/config/story.json"); do
  [ -s "$d/$f" ] && continue
  openssl rand -base64 24 | tr -d '\n/+=' >"$d/$f"
  chmod 600 "$d/$f"
  made=$((made + 1))
done
echo "identity-secrets: $made generated, the rest kept (.secrets/identity/)"
