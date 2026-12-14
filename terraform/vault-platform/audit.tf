# Two devices per node (vault_identity D10): a file in the node's audit volume,
# which the console reads, and stdout (the container log). Vault refuses a
# request only if no device can write. HMAC stays on; the one exception is the
# generated database username (database.tf), an identifier, not a secret.
resource "vault_audit" "file" {
  type        = "file"
  path        = "file"
  description = "Evidence: read by the handshake console"
  options = {
    file_path = "/vault/audit/audit.log"
    mode      = "0640" # gid 1000: the console reads it
  }
}

resource "vault_audit" "stdout" {
  type        = "file"
  path        = "stdout"
  description = "Second device: the container log"
  options = {
    file_path = "stdout"
  }
}

# How long a held request waits for its approvers (D9). Only the root
# namespace's config applies (measured in vault_governor).
resource "vault_config_control_group" "quorum" {
  max_ttl = var.quorum_ttl
}
