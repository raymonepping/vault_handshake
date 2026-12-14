variable "vault_addr" {
  description = "The cluster on a published loopback port (scripts/tf.sh)."
  type        = string
}

variable "vault_cacert" {
  description = "The lab CA chain (vault-tls/ca-chain.pem); also the CA Vault trusts for Keycloak."
  type        = string
}

variable "namespace" {
  description = "The namespace every object of the story lives in (D9)."
  type        = string
  default     = "handshake"
}

variable "keycloak_issuer" {
  description = "Keycloak's realm URL, the same string inside and outside the network (D12)."
  type        = string
}

variable "vault_ui_ports" {
  description = "Published ports of vault-1..3, for the Vault UI's OIDC callback."
  type        = list(number)
}

variable "quorum_ttl" {
  description = "How long a held request waits for its approvers, in seconds (D9, VHS_QUORUM_TTL)."
  type        = number
}

variable "cred_ttl" {
  description = "Default lifetime of a tier's database credential, in seconds (D13, VHS_CRED_TTL)."
  type        = number
}

variable "vault_cli_client_secret" {
  description = "The vault-cli client secret (.secrets/identity/vault-cli-client-secret), written once and never stored (D12)."
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "vault_cli_secret_version" {
  description = "Bump to send vault_cli_client_secret again (after a Keycloak rebuild)."
  type        = number
  default     = 1
}

variable "pg_bootstrap_password" {
  description = "Postgres's bootstrap password (.secrets/data/pg-bootstrap), written once and never stored: Ansible rotates it away (D8)."
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "pg_password_version" {
  description = "Bump to send pg_bootstrap_password again (after a database rebuild)."
  type        = number
  default     = 1
}
