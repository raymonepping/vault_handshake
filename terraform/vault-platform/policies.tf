resource "vault_policy" "tier1" {
  provider = vault.handshake
  name     = "hs-tier1"
  policy   = file("${path.module}/policies/tier1.hcl")
}

resource "vault_policy" "requester" {
  provider = vault.handshake
  name     = "hs-requester"
  policy   = file("${path.module}/policies/requester.hcl")
}

resource "vault_policy" "approver" {
  provider = vault.handshake
  name     = "hs-approver"
  policy   = file("${path.module}/policies/approver.hcl")
}

resource "vault_policy" "console" {
  provider = vault.handshake
  name     = "hs-console"
  policy   = file("${path.module}/policies/console.hcl")
}

resource "vault_egp_policy" "no_self_approval" {
  provider          = vault.handshake
  name              = "hs-no-self-approval"
  paths             = ["database/creds/tier2-fares", "database/creds/tier3-payout"]
  enforcement_level = "hard-mandatory"
  policy            = file("${path.module}/../../vault/sentinel/no-self-approval.sentinel")
}
