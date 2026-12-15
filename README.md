# vault_handshake: The Handshake

Authorization with a quorum on Vault Enterprise 2.2, on one Mac with Podman.
Ansible, on the Mac, reaches out its hand for a person; Vault shakes it, or
holds it until enough other people say yes, and hands out a PostgreSQL user
that lives for minutes and can change exactly one table. Three tiers (fist
bump, handshake, secret handshake), seven refused handshakes, and a console
that shows it live from Vault's audit log and PostgreSQL's own log.

> **Terraform builds the house. Ansible decorates it. Vault keeps the keys.
> Make is the front door.**

![A secret handshake, one of two approvals in](docs/screenshots/main-held-desktop.png)

## What it proves, and what it does not

**Proves:** a person's own identity (an LDAP group, through Keycloak) is
enough for the small change and only for that; a Vault Control Group holds
a request until enough distinct members of a named group approve; one
approval is not enough for tier 3; a Sentinel rule (EGP) stops a requester
counting their own approval; only the requester's run ever holds the
approved credential, and it can be collected once; the credential is a
PostgreSQL user whose grants limit the blast radius a second time; the
receipt joins Vault's audit log, PostgreSQL's log and its change log by
identifiers each of them records.

**Does not prove:** that an approver made a good decision. A yes proves that
a person in the right group agreed. Marigold Ferries, its people and its
data are fictional; three approvers are not an organisation; one Mac is not
production. The story is in [docs/STORY.md](docs/STORY.md).

## The three handshakes

| Tier | Name | What Vault needs | What the credential may change |
| --- | --- | --- | --- |
| 1 | Fist bump | Sam is in `engineers` | `ops.feature_flags` |
| 2 | Handshake | 1 of 3 `change-approvers` says yes | `ops.fares` |
| 3 | Secret handshake | 2 of 3 `crown-keepers` say yes | `ops.payout_accounts` |

Every answer is measured: [docs/capabilities.md](docs/capabilities.md) (the
probe, 73 cases) and [docs/test-cases.md](docs/test-cases.md) (what the
rehearsal asserts).

## Prerequisites

- An Apple Silicon Mac with a Podman machine (rootless), Terraform 1.14,
  Node 24 or later, Python 3.12 to 3.14, jq, openssl, the `vault` CLI.
- A Vault Enterprise licence with Control Groups, Sentinel and Namespaces:
  `VAULT_LICENSE` in `.env` (the string or a path to the `.hclic` file).
- Free ports on 127.0.0.1: 19800 to 19803, 14301 to 14303
  (`make ports-check`; override in `.env`).
- `*.localhost` resolves to loopback (macOS does): Keycloak lives at
  `https://keycloak.localhost:14302` for the browser and for Vault alike.

## First run

```bash
make env-init                 # .env from .env.example; put VAULT_LICENSE in it
make license && make gen-certs
make ansible-deps             # .venv: ansible-core, hvac, psycopg2, the collections
make lab                      # from nothing to a ready stage, every gate checked
make trust-root               # optional: trust the lab CA in the macOS keychain (sudo)
```

`make lab` takes about five minutes from nothing.

## The show

```bash
make login                    # your browser opens Keycloak: sign in as sam
make tier1                    # identity is enough
make tier2                    # held: press Alice's seat in the console
make tier3                    # held: Alice and Bob
make refusals                 # R3 to R7, each with the layer that said no
make receipt RUN=<id>         # the receipt as Markdown
make stage-reset CONFIRM=yes  # back to the start
```

The console is at <https://localhost:14301/>. Sign in as any cast member
(`make people-copy-password U=sam` puts a password on the clipboard). An
approver's seat opens Keycloak's own page for that person; their own token
says yes. Without a browser: `HANDS=stagehand make tier2` and
`make approve AS=alice RUN=<id>`.

Or start a tier from the console itself: signed in as Sam, **Ask as Sam**
runs `make tier<n>` on the Mac for the selected tier, and **Run the
refusals** runs `make refusals`. A small runner (`scripts/runner.js`,
started by `make up`) does the asking with Sam's own hand. If that hand has
expired, the same browser tab goes to Keycloak's sign-in for Sam and comes
back to the console, and the tier starts with the fresh hand.

The **Stats** tab counts what happened (runs per tier and how they ended,
how long each quorum took, how long each credential lived, who said yes,
which layer said no, Vault's audited answers per minute) and shows how Vault
carried it: requests, request time, Raft commit time and audit write time
per node, and response codes and tokens created over all nodes, from each
node's `/v1/sys/metrics`, sampled every 5 s for the last 15 minutes. Every
chart has its numbers behind "Show the numbers".

## Daily

```bash
make up                       # also the Lab Index's Start (RUNTIME=podman)
make down                     # stops everything, keeps every volume
make show-ready               # before a talk: up, a fresh stage, make verify
make doctor                   # what is wrong, and the command that fixes it
make backup                   # Raft snapshots, a pg_dump, .secrets
```

## Checks

| Command | What it checks |
| --- | --- |
| `make lint` | shellcheck, terraform fmt and validate, ansible-lint, node --check |
| `make test-unit` | story-check, the console's parsers, redaction, receipt, sessions |
| `make boundary` | 71 allow and deny checks for every token and person |
| `make tf-plan-all` | every Terraform plan empty |
| `make idempotency` | every Ansible phase, and the stage reset, `changed=0` the second time |
| `make secret-scan` | no known secret value or secret shape in state, logs or `.build/` |
| `make rehearsal` | the whole story without a browser, an interception included, 44 checks |
| `make verify` | all of the above, 68 checks |
| `make test-ui` | Playwright through Keycloak's real pages, axe WCAG 2.1 AA |
| `make probe` | re-measures `docs/capabilities.md` in a scratch namespace |

## Where things are

| Path | What |
| --- | --- |
| `config/` | `defaults.conf` (pins, ports), `story.json` (people, tiers, refusals) |
| `scripts/` | every operation; `phases.txt` is the only phase list |
| `terraform/` | `vault-seal`, `vault-platform`: the declared structure |
| `ansible/` | phases, the tiers (role `handshake`), the refusals, the stage reset |
| `vault/` | server HCL, bootstrap and seal policies, the Sentinel EGP |
| `compose/` | stacks `seal`, `vault`, `identity`, `data`, `app` |
| `ui/` | the console: Nuxt 4, its server is the BFF and the event stream |
| `e2e/` | Playwright |
| `docs/` | [architecture](docs/architecture.md), [operations](docs/operations.md), [security model](docs/security-model.md), [ownership](docs/ownership.md), [STATE](docs/STATE.md) |
