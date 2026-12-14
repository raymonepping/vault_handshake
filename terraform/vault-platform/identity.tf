# One person, one entity, an alias on each door (probe Q3: the same entity on
# oidc/ and jwt/, so Vault counts Carol once whichever door she used).
resource "vault_identity_entity" "person" {
  for_each = toset(local.people)
  provider = vault.handshake
  name     = each.key
  metadata = { display_name = local.story.people[each.key].name }
}

resource "vault_identity_entity_alias" "oidc" {
  for_each       = toset(local.people)
  provider       = vault.handshake
  name           = each.key
  mount_accessor = vault_jwt_auth_backend.oidc.accessor
  canonical_id   = vault_identity_entity.person[each.key].id
}

resource "vault_identity_entity_alias" "jwt" {
  for_each       = toset(local.people)
  provider       = vault.handshake
  name           = each.key
  mount_accessor = vault_jwt_auth_backend.jwt.accessor
  canonical_id   = vault_identity_entity.person[each.key].id
}

# Group membership comes from OpenLDAP through Keycloak's groups claim. An
# external group takes one alias, so one per (door, directory group); an
# internal group per directory group holds both, carries the policies and is
# what a Control Group factor names (probe Q3).
locals {
  doors = {
    oidc = vault_jwt_auth_backend.oidc.accessor
    jwt  = vault_jwt_auth_backend.jwt.accessor
  }
  external = { for pair in setproduct(local.groups, keys(local.doors)) : "${pair[0]}@${pair[1]}" => { group = pair[0], door = pair[1] } }
  group_policies = {
    engineers        = [vault_policy.tier1.name, vault_policy.requester.name]
    change-approvers = [vault_policy.approver.name]
    crown-keepers    = [vault_policy.approver.name]
  }
}

resource "vault_identity_group" "external" {
  for_each = local.external
  provider = vault.handshake
  name     = each.key
  type     = "external"
}

resource "vault_identity_group_alias" "external" {
  for_each       = local.external
  provider       = vault.handshake
  name           = each.value.group
  mount_accessor = local.doors[each.value.door]
  canonical_id   = vault_identity_group.external[each.key].id
}

resource "vault_identity_group" "internal" {
  for_each         = toset(local.groups)
  provider         = vault.handshake
  name             = each.key
  type             = "internal"
  policies         = local.group_policies[each.key]
  member_group_ids = [for d in keys(local.doors) : vault_identity_group.external["${each.key}@${d}"].id]
}
