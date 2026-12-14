#!/usr/bin/env bash
# scripts/identity-up.sh (make identity-up): OpenLDAP and Keycloak (D11), the
# directory loaded and the realm set up by two one-shots, which are removed
# after a successful start (a failed one keeps its container and logs).
# Idempotent: a re-run changes nothing that is already in place.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"
mkdir -p "$BUILD_DIR/logs"
./scripts/identity-secrets.sh
./scripts/network.sh
# --start (make up): the directory and the realm already exist on their
# volumes; start the two services and wait for Keycloak's realm to answer,
# without the one-shots.
if [ "${1:-}" = --start ]; then
  ./scripts/compose.sh identity up -d openldap keycloak >/dev/null
  url="https://keycloak.localhost:$(vhs_conf VHS_PORT_KEYCLOAK)/realms/handshake/.well-known/openid-configuration"
  for _ in $(seq 1 60); do
    curl -sf --cacert vault-tls/ca-chain.pem "$url" >/dev/null 2>&1 && break
    sleep 2
  done
  curl -sf --cacert vault-tls/ca-chain.pem "$url" >/dev/null || die "identity-up: Keycloak's realm does not answer (podman logs vhs-keycloak)"
  echo "identity-up: openldap and keycloak running; realm handshake answers"
  exit 0
fi
./scripts/compose.sh identity up -d openldap >/dev/null

one_shot() { # <service> <container>
  # A container kept by an earlier failed attempt would block the name; its
  # output is in .build/logs/identity-<service>.log.
  podman container rm -f "$2" >/dev/null 2>&1 || true
  ./scripts/compose.sh identity --profile init run --name "$2" "$1" >"$BUILD_DIR/logs/identity-$1.log" 2>&1 || {
    tail -15 "$BUILD_DIR/logs/identity-$1.log" >&2
    die "identity-up: $1 failed; its container $2 is kept (podman logs $2)"
  }
}
one_shot identity-init vhs-identity_init
podman container rm vhs-identity_init >/dev/null
./scripts/compose.sh identity up -d keycloak >/dev/null
one_shot ldap-bootstrap vhs-ldap_bootstrap
podman container rm vhs-ldap_bootstrap >/dev/null
./scripts/ldap-acl.sh
one_shot keycloak-bootstrap vhs-keycloak_bootstrap
podman container rm vhs-keycloak_bootstrap >/dev/null

grep -E 'LDAP fixture|LDAP passwords' "$BUILD_DIR/logs/identity-ldap-bootstrap.log" | sed 's/^/identity-up: /'
echo "identity-up: realm handshake ready at https://keycloak.localhost:$(vhs_conf VHS_PORT_KEYCLOAK) (one-shots removed)"
