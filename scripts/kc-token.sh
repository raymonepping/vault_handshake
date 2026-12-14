#!/usr/bin/env bash
# scripts/kc-token.sh <user>: a person's Keycloak access token on stdout, for a
# pipe (scripts/jwt-claims.js, a Vault login). Through the lab-only stage-hand
# client (D11). Never run it to a terminal.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
user=${1:?Usage: kc-token.sh <user>}
[[ "$user" =~ ^[a-z][a-z0-9-]{1,31}$ ]] || die "kc-token: not a user name: $user"
[ -t 1 ] && die "kc-token: refusing to print a token to a terminal; pipe it"
kc_token "$user"
