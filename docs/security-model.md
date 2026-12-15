# Security model

What each part may do, what it holds, and what the lab only illustrates.
Every claim here is checked by `make boundary`, `make rehearsal` or
`make probe`; the probe's answers are in `docs/capabilities.md`.

## Trust boundaries

| Party | Authenticates with | May | May not |
| --- | --- | --- | --- |
| A person (Sam, Carol) | Keycloak, federated from OpenLDAP; Vault `oidc/` (browser) or `jwt/` | tier 1 directly; ask for tiers 2 and 3; collect their own approved request; revoke their own tier leases | the observer credential; approve (Sam); any policy, mount or role |
| An approver (Alice, Bob, Carol) | Keycloak through the console's seat, Vault `jwt/` | `sys/control-group/authorize` and `request` | any credential; unwrap (403: the login roles drop Vault's `default` policy) |
| Ansible on the Mac | the person's own token file (`.secrets/hands/<person>`) | what that person may | anything with a token of its own during a tier |
| Ansible, setup phases | scoped tokens `ansible-seal`, `ansible-platform` | init, unseal, root rotation, the console token, revoke the tier leases on reset | read a credential, approve, unwrap, write a policy |
| Terraform | scoped tokens `tf-seal`, `tf-platform` | declare mounts, roles, policies, the EGP, identity | use any of it |
| The console | its own token `hs-console`; Vault-issued PostgreSQL user `observer` | look up requests and leases, read the eight tables | a tier credential, authorize, unwrap, revoke |
| The runner (`scripts/runner.js`, on the Mac) | the console, with a bearer token new on every runner start (`.build/run/runner/`, 0600) | start `make tier1`, `tier2`, `tier3` or `refusals`, one at a time, when the console's signed-in person is the requester; write the requester's hand from a Vault token the console got through that person's own Keycloak sign-in | any other target or argument; a request from a browser (any `Origin`); a foreign `Host`; a hand that is not shaped like a Vault token |
| Vault | | every decision and the audit record | |

No root token is valid after bootstrap. No tool token can rewrite its own
policy (`make boundary`).

## The handshake's own guarantees

- **Quorum:** a Control Group factor names an internal group; Vault counts
  distinct entities. One person approving twice counts once.
- **No self-approval:** the EGP `hs-no-self-approval` (hard-mandatory) counts
  only approvals from someone other than the requester, and needs as many of
  those as the tier's quorum. Without it, a requester in the approver group
  could approve their own request (measured).
- **Only the requester collects:** approvers and the console cannot unwrap.
- **Twice enforced:** each tier's database user joins one group role with
  `SELECT, UPDATE` on one table; tables belong to a `NOLOGIN` owner, so a
  tier user cannot drop or alter them.
- **Short-lived:** tier credentials live 5 minutes at most by default;
  revocation ends the user's sessions and drops the user.

## Residuals, said out loud

- **A wrapping token is a bearer secret.** Whoever holds an approved wrapping
  token can collect the credential once, even with no Vault token of their
  own (refusal R6c, probe P37). Vault leaves this to possession by design;
  stealing it takes the same access as stealing the requester's own token,
  which can do more. The protection is that it never leaves the requester's
  Ansible run: it is held in memory under `no_log`; the run file, the
  console and the approvers only ever see the accessor. If someone collects
  it first anyway, the run gets `wrapping token is not valid or does not
  exist` after an approved request, revokes every lease on that tier's path
  (`sys/leases/revoke-prefix`), records `intercepted` and fails loudly; the
  receipt names the other unwrap (`make rehearsal` stages it).
- **The stage-hand client** (`handshake-stagehand`, direct grants) exists for
  `make rehearsal`, `make approve` and `HANDS=stagehand`. It is lab-only;
  a production realm would not have it.
- **Approver tokens are kept** server side by the console (and in
  `.secrets/approvals/` by `make approve`) until the run collects or the
  request expires, because revoking an approver's token deletes the
  approval.
- **A requester can revoke another requester's tier lease** (the revoke paths
  are per tier role, not per owner), and on tiers 2 and 3 every lease on the
  path at once (`revoke-prefix` with `sudo`, for the interception alarm). That
  allows sabotage but no escalation.
- **Keycloak's plain HTTP listener** (`keycloak:8080`, for its healthcheck
  and kcadm) is reachable from any container on `vhs-internal`, and it still
  processes a password grant although the realm says `sslRequired=ALL`
  (measured). It is not published on the Mac; every client of the realm
  (Vault, the console, the scripts, the browser) uses
  `https://keycloak.localhost:14302`.
- **The runner acts with the requester's hand.** The console's Ask buttons
  start `make tier<n>` on the Mac, and that run uses
  `.secrets/hands/<requester>` as the terminal does. The console allows it
  only for a session signed in as the requester; the runner itself only
  checks its bearer token. When the hand has run out, the console signs the
  requester in through Keycloak (same tab), logs them in at `jwt/` and
  passes that Vault token to the runner, which writes it as the hand: for a
  moment the console holds the requester's token, as it holds an
  approver's. It listens on `127.0.0.1:14304`, but any
  container on the Podman machine can reach that port, so the token is the
  boundary. Its output reaches a browser only through the console's
  redactor.
- **Vault's telemetry is readable without a token.** Each listener serves
  `/v1/sys/metrics` unauthenticated (`unauthenticated_metrics_access`) for
  the Stats page: request counts and timings, response codes, token counts
  per policy, lease and entity counts. No secret and no token value, but
  anyone who can reach a Vault port can read them.
- **The approver decides alone.** The lab proves that the right people said
  yes, not that the change was a good idea.

## Where the secrets are

All under `.secrets/` (0600 files, 0700 directories), never committed, never
printed: the licence, the lab CA key, init files (no root token), seal and
scoped tokens, the console token, people's and service passwords
(`identity/`), Keycloak client secrets, Sam's hand, kept approvals, Terraform
state. The database bootstrap password is sent to Vault write-only and then
rotated away; the `vault-cli` client secret reaches Vault write-only too.
`make secret-scan` looks for every one of these values in state, `.build/`
and the container logs.

## What is synthetic

Marigold Ferries, its people, routes, fares, passengers and the payout
account strings (`XX00 LAB0 ...`) are invented. Test fixtures are derived
from the lab's own logs with every HMAC and lease id replaced.

## Transport

Every Vault listener, Keycloak, PostgreSQL and the console use TLS with the
lab CA (`make gen-certs`). The console sets a CSP without `unsafe-inline`
scripts, HSTS, `frame-ancestors 'none'`, and refuses cross-site writes.
Ports are published on 127.0.0.1 only.
