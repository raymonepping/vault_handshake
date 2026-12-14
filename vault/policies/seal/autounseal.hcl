# autounseal (vault-s): the only thing a cluster node's seal token may do.
path "transit/encrypt/autounseal" {
  capabilities = ["update"]
}

path "transit/decrypt/autounseal" {
  capabilities = ["update"]
}

# The transit seal renews its own token only if it may look itself up and
# renew itself; the token role drops the default policy, so grant both here
# (measured in vault_dance: without them the seal token dies at its TTL).
path "auth/token/lookup-self" {
  capabilities = ["read"]
}

path "auth/token/renew-self" {
  capabilities = ["update"]
}
