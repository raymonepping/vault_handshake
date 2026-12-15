# hs-requester (engineers): the handshakes that need a quorum (D9). Vault
# answers these reads with a wrapping token and holds them until the named
# group's approvals are in; the EGP hs-no-self-approval counts only other
# people's approvals.
path "database/creds/tier2-fares" {
  capabilities = ["read"]
  control_group = {
    factor "change-approvers" {
      identity {
        group_names = ["change-approvers"]
        approvals   = 1
      }
    }
  }
}

path "database/creds/tier3-payout" {
  capabilities = ["read"]
  control_group = {
    factor "crown-keepers" {
      identity {
        group_names = ["crown-keepers"]
        approvals   = 2
      }
    }
  }
}

# Wait on the request without unwrapping it (probe Q6).
path "sys/control-group/request" {
  capabilities = ["update"]
}

# Collect the approved handshake. The login roles drop the default policy, so
# only requesters may unwrap (probe Q5).
path "sys/wrapping/unwrap" {
  capabilities = ["update"]
}

# Give the credential back when the change is done.
path "sys/leases/revoke/database/creds/tier1-flags/*" {
  capabilities = ["update"]
}
path "sys/leases/revoke/database/creds/tier2-fares/*" {
  capabilities = ["update"]
}
path "sys/leases/revoke/database/creds/tier3-payout/*" {
  capabilities = ["update"]
}

# A run that finds its approved handshake already collected by someone else
# revokes every lease on that tier's path at once, the thief's included.
# revoke-prefix needs sudo; only the two tiers that are ever held.
path "sys/leases/revoke-prefix/database/creds/tier2-fares" {
  capabilities = ["update", "sudo"]
}
path "sys/leases/revoke-prefix/database/creds/tier3-payout" {
  capabilities = ["update", "sudo"]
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
