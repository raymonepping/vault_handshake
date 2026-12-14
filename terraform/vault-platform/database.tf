# Marigold's database (D13). The connection user is the postgres superuser:
# Terraform sends its bootstrap password write-only, Ansible's platform phase
# rotates it away, and from then on only Vault knows it (D8).
resource "vault_mount" "database" {
  provider    = vault.handshake
  path        = "database"
  type        = "database"
  description = "Short-lived PostgreSQL users, one tier each"
  # The generated username is an identifier the receipt joins on; the
  # password stays HMAC'd.
  audit_non_hmac_response_keys = ["username"]
}

resource "vault_database_secret_backend_connection" "marigold" {
  provider      = vault.handshake
  backend       = vault_mount.database.path
  name          = "marigold"
  allowed_roles = [for r in keys(local.db_roles) : r]
  postgresql {
    # TLS, verified against the lab CA (the certificate names postgres).
    connection_url          = "postgresql://{{username}}:{{password}}@postgres:5432/marigold?sslmode=verify-full&sslrootcert=/vault/config/tls/ca-chain.pem"
    username                = "postgres"
    password_wo             = var.pg_bootstrap_password
    password_wo_version     = var.pg_password_version
    password_authentication = "scram-sha-256"
  }
}

# Each role's user joins one NOLOGIN group role, whose grants are the whole
# blast radius (ansible/roles/data/files/schema.sql). Revocation ends the
# user's sessions first, then drops it: the ghost credential dissolves
# (probe P22, P23).
locals {
  db_roles = {
    "tier1-flags"  = "ops_flags_writer"
    "tier2-fares"  = "ops_fares_writer"
    "tier3-payout" = "ops_payout_writer"
    "observer"     = "ops_observer"
  }
}

resource "vault_database_secret_backend_role" "role" {
  for_each              = local.db_roles
  provider              = vault.handshake
  backend               = vault_mount.database.path
  name                  = each.key
  db_name               = vault_database_secret_backend_connection.marigold.name
  creation_statements   = ["CREATE ROLE \"{{name}}\" WITH LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}' IN ROLE ${each.value};"]
  revocation_statements = [trimspace(file("${path.module}/sql/revoke.sql"))]
  default_ttl           = var.cred_ttl
  max_ttl               = 900
}
