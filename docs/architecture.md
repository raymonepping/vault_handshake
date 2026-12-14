# Architecture

```text
network vhs-internal                              every Vault listener: TLS 1.3, lab CA
 ├─ seal:     vault-s (Shamir 1/1, Raft) ── transit autounseal
 ├─ vault:    vault-1..3 (Raft, seal "transit"), file audit device per node
 │            namespace handshake/: oidc/, jwt/, database/, hs-* policies,
 │            EGP hs-no-self-approval
 ├─ identity: openldap (dc=handshake,dc=lab) ── keycloak (realm handshake,
 │            https://keycloak.localhost:14302)
 ├─ data:     postgres 17 (database marigold, schema ops; 127.0.0.1:14303)
 ├─ app:      ui (Nuxt 4: SPA and Nitro server, https://localhost:14301)
 └─ on the Mac: Make, Terraform, Ansible (.venv), the vault CLI, the browser,
              the runner (scripts/runner.js, 127.0.0.1:14304: the console's Ask buttons)
```

## One request, end to end (tier 2)

1. **Sam's hand.** `make login` runs `vault login -method=oidc` on the Mac.
   The browser opens Keycloak's page; Keycloak federates OpenLDAP and puts
   Sam's groups in the token; Vault's `oidc/` mount maps `engineers` to the
   internal group `engineers` and its policies `hs-tier1`, `hs-requester`.
   The token lands in `.secrets/hands/sam`.
2. **The ask.** `make tier2` runs the role `handshake` with
   `community.hashi_vault` on Sam's token file. Vault answers the read of
   `database/creds/tier2-fares` with a wrapping token only: the policy's
   Control Group factor needs one approval from `change-approvers`. No
   PostgreSQL user exists yet. Ansible keeps the wrapping token in memory and
   writes the accessor to `.build/runs/<run>.json`.
3. **The wait.** Ansible looks up its own request every 2 seconds.
4. **The yes.** In the console, Alice presses her seat. The console's server
   sends her to Keycloak's login page, exchanges the code, ends that Keycloak
   session, logs her in to Vault's `jwt/` mount with her own token and calls
   `sys/control-group/authorize` with the accessor. The EGP counts only
   approvals from people other than the requester. The console keeps Alice's
   token until the run has collected (revoking it would delete the approval).
5. **The credential.** Ansible unwraps, once. Vault creates a PostgreSQL user
   that joins `ops_fares_writer` and nothing else.
6. **The change.** Ansible connects over TLS with
   `application_name=handshake:<run>` and runs one `UPDATE`. A trigger writes
   PostgreSQL's own record into `ops.change_log`.
7. **The return.** Ansible revokes the lease; Vault's revocation SQL ends the
   user's sessions and drops the user. The run file says `done`.
8. **The receipt.** The console joins the run file, the Vault audit log (by
   lease id, approvals by time window) and PostgreSQL (by username and
   `application_name`).

## Two doors, one person

Vault's `oidc/` mount is Keycloak's client for the browser login; a mount
with a client id refuses presented JWTs, so `jwt/` takes the console's and
the stage-hand's Keycloak tokens. Terraform creates one entity per person
with an alias on each door, an external group per door and directory group,
and an internal group per directory group that holds both. The Control Group
names the internal group. Probe Q3 measured it.

## The console

The browser holds an opaque session cookie and receives server-sent events.
The Nitro server holds everything else: the presenter's session, the
approvers' kept tokens, the console's own Vault token (`hs-console`: watch,
never act) and a PostgreSQL user for itself (`database/creds/observer`,
read-only). It tails the three audit files and PostgreSQL's jsonlog, polls
`pg_roles`, the grants and `ops.change_log`, and watches the run files.
Every event cites its source; nothing is sample data.

The console acts in one way only: signed in as the requester, its Ask
buttons ask the runner on the Mac (bearer token, a fixed list of four make
targets) to start `make tier<n>` or `make refusals`, which then run with
the requester's own hand. When that hand has run out the runner answers
428; the console then signs the requester in through Keycloak in the same
tab, logs them in at `jwt/`, and passes the token to the runner as the
hand. For the Stats tab it also reads every node's
`/v1/sys/metrics` every 5 s (no token) and keeps 15 minutes in memory.
