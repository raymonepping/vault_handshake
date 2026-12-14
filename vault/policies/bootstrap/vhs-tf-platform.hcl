# vhs-tf-platform: Terraform root vault-platform on the cluster (D7, prompt 05).
# Declared, plannable structure: the audit devices and audited headers and
# the Control Group config (root namespace), the namespace handshake and,
# inside it, the oidc/ and jwt/ auth mounts and roles, the people's entities
# and aliases, the groups and group aliases, the hs-* ACL policies, the EGP,
# the database mount, its connection and roles, the console's token role.
# It may NOT use any of it: no credentials, no approval, no token, no
# rotate-root, no lease (D8).
# Written complete in prompt 02: after root revocation nothing can widen it
# (make root-regen CLUSTER=vault is the user's deliberate act).
# A root-namespace token reaches namespace handshake through paths prefixed
# handshake/ (the provider sends X-Vault-Namespace; Vault checks the prefix).

# ── Audit, root namespace (sudo: Vault requires it) ──────────────────────────
path "sys/audit" { capabilities = ["read", "sudo"] }
path "sys/audit/file" { capabilities = ["create", "read", "update", "delete", "sudo"] }
path "sys/audit/stdout" { capabilities = ["create", "read", "update", "delete", "sudo"] }
path "sys/config/auditing/request-headers" { capabilities = ["read", "sudo"] }
path "sys/config/auditing/request-headers/*" { capabilities = ["create", "read", "update", "delete", "sudo"] }

# ── Control Group config: only the root one applies (measured, governor) ────
path "sys/config/control-group" { capabilities = ["create", "read", "update", "delete", "sudo"] }

# ── The namespace ────────────────────────────────────────────────────────────
path "sys/namespaces" { capabilities = ["list"] }
path "sys/namespaces/handshake" { capabilities = ["create", "read", "update", "delete"] }

# ── The database mount in handshake ──────────────────────────────────────────
path "handshake/sys/mounts" { capabilities = ["read"] }
path "handshake/sys/mounts/database" { capabilities = ["create", "read", "update", "delete"] }
path "handshake/sys/mounts/database/tune" { capabilities = ["read", "update"] }
path "handshake/database/config/marigold" { capabilities = ["create", "read", "update", "delete"] }
path "handshake/database/roles" { capabilities = ["list"] }
path "handshake/database/roles/*" { capabilities = ["create", "read", "update", "delete"] }

# ── Auth in handshake: oidc/ (CLI browser login) and jwt/ (console, stage-hand).
#    Enable, read and tune need sudo; the provider reads sys/mounts/auth/<path>.
path "handshake/sys/auth" { capabilities = ["read"] }
path "handshake/sys/auth/oidc" { capabilities = ["create", "read", "update", "delete", "sudo"] }
path "handshake/sys/auth/jwt" { capabilities = ["create", "read", "update", "delete", "sudo"] }
path "handshake/sys/auth/+/tune" { capabilities = ["read", "update", "sudo"] }
path "handshake/sys/mounts/auth/oidc" { capabilities = ["read"] }
path "handshake/sys/mounts/auth/jwt" { capabilities = ["read"] }
path "handshake/sys/mounts/auth/token" { capabilities = ["read"] }
path "handshake/sys/mounts/auth/+/tune" { capabilities = ["read", "update", "sudo"] }
path "handshake/sys/auth/token" { capabilities = ["read"] }
# auth/oidc/config holds the vault-cli client secret: written only with a
# write-only field, or by Ansible (D12, decided by the probe).
path "handshake/auth/oidc/config" { capabilities = ["create", "read", "update", "delete"] }
path "handshake/auth/oidc/role/*" { capabilities = ["create", "read", "update", "delete", "list"] }
path "handshake/auth/jwt/config" { capabilities = ["create", "read", "update", "delete"] }
path "handshake/auth/jwt/role/*" { capabilities = ["create", "read", "update", "delete", "list"] }

# ── The console's token role (D14) ───────────────────────────────────────────
path "handshake/auth/token/roles" { capabilities = ["list"] }
path "handshake/auth/token/roles/hs-console" { capabilities = ["create", "read", "update", "delete"] }

# ── Identity: entities, aliases, groups, group aliases ───────────────────────
path "handshake/identity/entity" { capabilities = ["create", "update"] }
path "handshake/identity/entity/id/*" { capabilities = ["create", "read", "update", "delete"] }
path "handshake/identity/entity/name/*" { capabilities = ["create", "read", "update", "delete"] }
path "handshake/identity/entity-alias" { capabilities = ["create", "update"] }
path "handshake/identity/entity-alias/id/*" { capabilities = ["create", "read", "update", "delete"] }
path "handshake/identity/group" { capabilities = ["create", "update"] }
path "handshake/identity/group/id/*" { capabilities = ["create", "read", "update", "delete"] }
path "handshake/identity/group/name/*" { capabilities = ["create", "read", "update", "delete"] }
path "handshake/identity/group-alias" { capabilities = ["create", "update"] }
path "handshake/identity/group-alias/id/*" { capabilities = ["create", "read", "update", "delete"] }
path "handshake/identity/lookup/entity" { capabilities = ["update"] }
path "handshake/identity/lookup/group" { capabilities = ["update"] }

# ── Policies: the story's hs-* ACLs and the EGP ─────────────────────────────
path "handshake/sys/policies/acl" { capabilities = ["list"] }
path "handshake/sys/policies/acl/hs-*" { capabilities = ["create", "read", "update", "delete"] }
path "handshake/sys/policy/hs-*" { capabilities = ["create", "read", "update", "delete"] }
path "handshake/sys/policies/egp" { capabilities = ["list"] }
path "handshake/sys/policies/egp/hs-*" { capabilities = ["create", "read", "update", "delete", "sudo"] }

# ── The provider ─────────────────────────────────────────────────────────────
path "auth/token/create" { capabilities = ["update"] }
path "auth/token/lookup-self" { capabilities = ["read"] }
path "sys/license/status" { capabilities = ["read"] }

# ── Never ────────────────────────────────────────────────────────────────────
path "handshake/database/creds/*" { capabilities = ["deny"] }
path "handshake/database/rotate-root/*" { capabilities = ["deny"] }
path "handshake/auth/token/create/*" { capabilities = ["deny"] }
path "handshake/sys/leases/*" { capabilities = ["deny"] }
path "handshake/sys/control-group/*" { capabilities = ["deny"] }
path "sys/control-group/*" { capabilities = ["deny"] }
path "handshake/sys/wrapping/*" { capabilities = ["deny"] }
path "sys/policies/acl/vhs-*" { capabilities = ["deny"] }
