# Two doors for the same people (D11, probe Q2/Q3). A mount with
# oidc_client_id refuses direct JWT logins, so:
#   oidc/  Vault is the OIDC client (vault-cli): Sam's browser login from the
#          Mac, `make login`, and the Vault UI.
#   jwt/   Keycloak tokens presented by the console's approver seats and by
#          the lab-only stage-hand (make rehearsal, make approve).
# Both drop Vault's default policy: it grants sys/wrapping/unwrap to every
# token, and only a requester may collect a handshake (probe Q5).
resource "vault_jwt_auth_backend" "oidc" {
  provider                      = vault.handshake
  path                          = "oidc"
  type                          = "oidc"
  description                   = "Keycloak, browser login (vault login -method=oidc)"
  oidc_discovery_url            = var.keycloak_issuer
  oidc_discovery_ca_pem         = file(var.vault_cacert)
  oidc_client_id                = "vault-cli"
  oidc_client_secret_wo         = var.vault_cli_client_secret
  oidc_client_secret_wo_version = var.vault_cli_secret_version
  default_role                  = "person"
}

resource "vault_jwt_auth_backend_role" "oidc_person" {
  provider              = vault.handshake
  backend               = vault_jwt_auth_backend.oidc.path
  role_name             = "person"
  role_type             = "oidc"
  user_claim            = "preferred_username"
  groups_claim          = "groups"
  bound_audiences       = ["vault-cli"]
  oidc_scopes           = ["openid"]
  allowed_redirect_uris = concat(["http://localhost:8250/oidc/callback"], [for p in var.vault_ui_ports : "https://localhost:${p}/ui/vault/auth/oidc/oidc/callback"])
  # Longer than the quorum TTL: an approval dies with its approver's token.
  token_ttl               = 900
  token_max_ttl           = 3600
  token_type              = "service"
  token_no_default_policy = true
}

resource "vault_jwt_auth_backend" "jwt" {
  provider              = vault.handshake
  path                  = "jwt"
  type                  = "jwt"
  description           = "Keycloak tokens: the console's approver seats and the stage-hand"
  oidc_discovery_url    = var.keycloak_issuer
  oidc_discovery_ca_pem = file(var.vault_cacert)
  default_role          = "person"
}

resource "vault_jwt_auth_backend_role" "jwt_person" {
  provider                = vault.handshake
  backend                 = vault_jwt_auth_backend.jwt.path
  role_name               = "person"
  role_type               = "jwt"
  user_claim              = "preferred_username"
  groups_claim            = "groups"
  bound_audiences         = ["handshake-console"]
  token_ttl               = 900
  token_max_ttl           = 3600
  token_type              = "service"
  token_no_default_policy = true
}

# The console's own token (D14): periodic, orphan, minted by Ansible.
resource "vault_token_auth_backend_role" "console" {
  provider                = vault.handshake
  role_name               = "hs-console"
  allowed_policies        = [vault_policy.console.name]
  orphan                  = true
  renewable               = true
  token_period            = 86400
  token_no_default_policy = true
}
