# hs-approver (change-approvers, crown-keepers): say yes, and nothing else
# (D9). No credential, no unwrap.
path "sys/control-group/authorize" {
  capabilities = ["update"]
}
path "sys/control-group/request" {
  capabilities = ["update"]
}
path "auth/token/lookup-self" {
  capabilities = ["read"]
}
path "auth/token/revoke-self" {
  capabilities = ["update"]
}

# The default policy is gone (probe Q5): introspection for make boundary and
# validate.
path "sys/capabilities-self" {
  capabilities = ["update"]
}
