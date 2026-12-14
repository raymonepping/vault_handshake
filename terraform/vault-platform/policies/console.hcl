# hs-console (D14): what the console needs to show the handshake live, and
# nothing that changes it. No tier credential, no authorize, no unwrap, no
# revoke.
path "database/creds/observer" {
  capabilities = ["read"]
}
path "sys/leases/renew" {
  capabilities = ["update"]
}
path "sys/leases/lookup" {
  capabilities = ["update"]
}
path "sys/control-group/request" {
  capabilities = ["update"]
}
path "identity/entity/name/*" {
  capabilities = ["read"]
}
path "identity/entity/id/*" {
  capabilities = ["read"]
}
path "identity/group/name/*" {
  capabilities = ["read"]
}
path "auth/token/lookup-self" {
  capabilities = ["read"]
}
path "auth/token/renew-self" {
  capabilities = ["update"]
}
# No default policy on this token: introspection for make boundary and validate.
path "sys/capabilities-self" {
  capabilities = ["update"]
}
