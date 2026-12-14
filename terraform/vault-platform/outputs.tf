output "namespace" {
  value = vault_namespace.handshake.path_fq
}

output "accessors" {
  value = {
    oidc = vault_jwt_auth_backend.oidc.accessor
    jwt  = vault_jwt_auth_backend.jwt.accessor
  }
}

output "entities" {
  value = { for k, e in vault_identity_entity.person : k => e.id }
}

output "groups" {
  value = { for k, g in vault_identity_group.internal : k => g.id }
}

output "database_roles" {
  value = sort(keys(local.db_roles))
}
