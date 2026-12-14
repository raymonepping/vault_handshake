# Ownership

> **Terraform builds the house. Ansible decorates it. Vault keeps the keys.
> Make is the front door.**

Who owns each object. One owner per object; `make tf-plan-all` stays empty
and every Ansible phase reports `changed=0` on a second run.

| Object | Owner | Where |
| --- | --- | --- |
| Containers, network, volumes | Compose, through `scripts/compose.sh` | `compose/` |
| vault-s Transit key, token role `autounseal`, seal audit | Terraform `vault-seal` | `terraform/vault-seal` |
| Init, unseal, seal tokens, scoped tokens, root revocation | Ansible `seal-init`, `seal-tokens`, `bootstrap` | `ansible/` |
| OpenLDAP entries and passwords | `make identity-up` (one-shot `setup_ldap.sh`) | `compose/identity/ldap/` |
| Keycloak realm, federation, clients, client secrets | `make identity-up` (one-shot `setup_keycloak.sh`) | `compose/identity/keycloak/` |
| Schema `ops`, tables, group roles, the change-log trigger, seed rows | Ansible `data` | `ansible/roles/data/files/schema.sql` |
| Audit devices, the root Control Group config | Terraform `vault-platform` | `terraform/vault-platform/audit.tf` |
| Namespace, `oidc/` (client secret write-only), `jwt/`, roles | Terraform `vault-platform` | `auth.tf` |
| Entities, aliases, external and internal groups | Terraform `vault-platform` | `identity.tf` |
| `hs-*` policies, the EGP | Terraform `vault-platform` | `policies.tf`, `policies/`, `vault/sentinel/` |
| Database mount, connection (password write-only), roles | Terraform `vault-platform` | `database.tf` |
| Token role `hs-console` | Terraform `vault-platform` | `auth.tf` |
| The connection's password (rotated away) | Ansible `platform` | `ansible/roles/platform` |
| The console token | Ansible `platform` | `.secrets/vault/tokens/console` |
| A person's hand | `make login` | `.secrets/hands/` |
| Leases, wrapping tokens, the rows the tiers change, run files | the run (Ansible role `handshake`) | `.build/runs/` |
| Approvals | the approvers, through the console or `make approve` | Vault |
| Stage reset (leases, rows, kept approvals, run files) | Ansible `stage-reset` | `ansible/stage-reset.yml` |
| Every authorization decision, the audit record | Vault | |
