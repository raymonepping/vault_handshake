# vhs-ansible-platform: Ansible on the cluster (D7). Order and moment: rotate
# the database root away, the console token, the stage reset (revoke the
# runs' leases and the kept approver tokens), Raft health and snapshots,
# step-down, and the read-only checks of validate and verify.
# It may NOT create a mount, write a policy, request database credentials,
# approve or unwrap anything (D8). The hands (tier1..3) run on the person's
# own token, never on this one.
# Written complete in prompt 02: after root revocation nothing can widen it.

# ── Database: rotate the bootstrap password away (once) ──────────────────────
path "handshake/database/rotate-root/marigold" { capabilities = ["update"] }
path "handshake/database/config/marigold" { capabilities = ["read"] }
path "handshake/database/roles/*" { capabilities = ["read"] }

# ── The console token from Terraform's role (D14); sudo: minting in a child
#    namespace from a root-namespace token needs it (measured in vault_governor) ────
path "handshake/auth/token/create/hs-console" { capabilities = ["update", "sudo"] }
path "handshake/auth/token/lookup" { capabilities = ["update"] }
path "handshake/auth/token/lookup-accessor" { capabilities = ["update"] }
path "handshake/auth/token/revoke-accessor" { capabilities = ["update"] }
path "handshake/auth/token/roles/*" { capabilities = ["read"] }

# ── Stage reset (D20): revoke every credential the runs issued ──────────────
path "handshake/sys/leases/revoke-prefix/database/creds/tier1-flags" { capabilities = ["update", "sudo"] }
path "handshake/sys/leases/revoke-prefix/database/creds/tier2-fares" { capabilities = ["update", "sudo"] }
path "handshake/sys/leases/revoke-prefix/database/creds/tier3-payout" { capabilities = ["update", "sudo"] }
path "handshake/sys/leases/lookup" { capabilities = ["update"] }
path "handshake/sys/leases/lookup/database/creds/*" { capabilities = ["list", "sudo"] }

# ── Cluster operations ───────────────────────────────────────────────────────
path "sys/storage/raft/configuration" { capabilities = ["read"] }
path "sys/storage/raft/snapshot" { capabilities = ["read"] }
path "sys/step-down" { capabilities = ["update", "sudo"] }
path "sys/license/status" { capabilities = ["read"] }
path "sys/health" { capabilities = ["read"] }
path "auth/token/lookup" { capabilities = ["update"] }

# ── Read-only checks (validate, verify, doctor) ──────────────────────────────
path "sys/audit" { capabilities = ["read", "sudo"] }
path "sys/config/auditing/request-headers" { capabilities = ["read", "sudo"] }
path "sys/config/control-group" { capabilities = ["read"] }
path "sys/namespaces" { capabilities = ["list"] }
path "sys/namespaces/handshake" { capabilities = ["read"] }
path "handshake/sys/mounts" { capabilities = ["read"] }
path "handshake/sys/auth" { capabilities = ["read"] }
path "handshake/sys/policies/acl/hs-*" { capabilities = ["read"] }
path "handshake/sys/policies/egp/hs-*" { capabilities = ["read"] }
path "handshake/identity/entity/name/*" { capabilities = ["read"] }
path "handshake/identity/entity/id/*" { capabilities = ["read"] }
path "handshake/identity/group/name/*" { capabilities = ["read"] }
path "handshake/identity/group/id/*" { capabilities = ["read"] }
path "handshake/auth/jwt/role/*" { capabilities = ["read"] }
path "handshake/auth/oidc/role/*" { capabilities = ["read"] }

# Break glass (make root-regen): Vault 2.0 requires a token as well as the
# key share for sys/generate-root (HCSEC-2026-08). root-regen.sh sends this token.
path "sys/generate-root/*" { capabilities = ["create", "read", "update", "delete", "sudo"] }

# ── Never ────────────────────────────────────────────────────────────────────
path "handshake/database/creds/*" { capabilities = ["deny"] }
path "handshake/sys/control-group/*" { capabilities = ["deny"] }
path "sys/control-group/*" { capabilities = ["deny"] }
path "handshake/sys/wrapping/*" { capabilities = ["deny"] }
path "handshake/sys/mounts/*" { capabilities = ["deny"] }
path "sys/mounts/*" { capabilities = ["deny"] }
path "sys/policies/acl/vhs-*" { capabilities = ["deny"] }
