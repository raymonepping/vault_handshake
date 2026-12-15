# State

What was built, deferred and learned per build prompt. Read this first.

## Prompt 01: Foundation (2026-12-14)

- Copied from `../vault_identity` git HEAD (`git archive`, not its working
  tree), renamed `vid`→`vhs`, `observatory`→`handshake`, `obs-`→`hs-`, ports
  195xx→198xx and 14001→14301. Removed what this lab does not use: Agentic
  IAM, the lab's OAuth issuer and its key in `gen-certs.sh`, the AppRole
  mailbox, `config/cases.json` and `cases-check`, the people and stage
  roles, the React console and the Node API (the console is Nuxt 4 in
  `ui/`, prompt 07), identity's probe, rehearsal and stage-reset scripts
  (rewritten in 04, 06 and 09). Removed the scaffold's `main.tf`,
  `FOLDER_TREE.md`, `sanity_check.md`, `.dockerignore` (replaced by
  `.containerignore`). Kept the scaffold's README, CHANGELOG, CONTRIBUTING
  and LICENSE until prompt 11.
- Playbooks stay flat in `ansible/*.yml` as in the template (the brief's
  `ansible/playbooks/` was a guess; the code wins).
- `config/story.json`: company, four people, three tiers, seven refusals;
  `scripts/story-check.js` validates it (6 unit tests: requester outside
  the approver groups, a quorum that leaves a choice, Carol as the
  self-approval case, tier tables, refusal layers).
- `make ansible-deps`: `.venv/` (Python 3.14.7) with ansible-core 2.22.1
  (latest stable; the brief said 2.21.x, the user's rule prefers the latest),
  hvac 2.4.0, psycopg2-binary 2.9.13 (`ansible/requirements.txt`);
  collections `community.hashi_vault` 7.1.0 and `community.postgresql` 5.1.5
  (latest on Galaxy; the host had 4.2.0) in `.venv/collections`
  (`ansible/requirements.yml`). Idempotent through a stamp of both files.
  `scripts/ansible.sh` and `scripts/lint.sh` use only the venv.
- The lab CA is "Vault Handshake Lab CA": the first CA carried the
  template's name; its certificate was re-issued from the same key and the
  leaf re-signed (`make certs-reissue`).
- `make check` first failed on the VM clock (1751 s behind the Mac);
  `make clock-sync` fixed it.
- Tool versions: Terraform 1.14.2, Node 26.14.0 on the host (containers run
  Node 24), Podman 6.2.1, jq 1.8.2, shellcheck 0.11.0, gitleaks 8.30.1,
  vault CLI 2.1.0+ent.
- `VAULT_LICENSE` was empty at first; `make license` stopped with the
  instruction (D2) until the user added it (same day).
- Left for their prompts: `scripts/boundary-check.sh` (02, 05) and
  `ansible/roles/data` (03) still carry identity's cases.

## Prompt 02: Seal, cluster, tool boundary (2026-12-14)

- Phases seal-up 3 s, seal-init 16 s, vault-seal 4 s, seal-tokens 5 s,
  vault-up 3 s, bootstrap 30 s. Restart (`vault-down`, `vault-up`) 28 s,
  back with one leader and three voters on 2.2.2+ent. No init JSON holds a
  root token (`.secrets/vault/{seal,vault}-init.json`).
- Bootstrap policies rewritten for namespace `handshake` (D7): tf-platform
  owns audit, audited headers, the root Control Group config, `oidc/`,
  `jwt/`, identity (entities, aliases, groups, group aliases), `hs-*` ACLs
  and EGPs, the database mount, connection `marigold` and roles, the console
  token role; ansible-platform owns `rotate-root/marigold`, the console
  token, `auth/oidc/config` (only if D12 falls back), `revoke-prefix` on the
  three tier roles, generate-root. Neither may approve, unwrap or request
  credentials. `make boundary`: 42 tool checks pass; the people and console
  rows wait for prompt 05.
- `person_login` (common.sh) now logs a person in the handshake way: a
  Keycloak direct grant on the lab-only stage-hand client, then Vault
  `jwt/` login, both bodies on stdin.
- Fixed before the first boot, from memory (vault_dance, 2026-12-04): the
  seal policy grants `auth/token/lookup-self` and `renew-self`; the token
  role drops the default policy, so without them the seal tokens die at
  their 30-day TTL. vault_identity (the template) still has the gap.
- Removed from the copied HCL: unauthenticated `/v1/sys/metrics` (identity's
  Stats page) and the userpass lockout stanza (no userpass mount here).

## Prompt 03: Identity and data stacks (2026-12-14)

- `make identity-up` 112 s from nothing (OpenLDAP 1.5.0, Keycloak 26.8.1,
  both arm64), second run 0 added, 11 present. Copied from vault_pipeline:
  `compose/identity`, `setup_ldap.sh`, `setup_keycloak.sh`, `ldap-acl.sh`,
  `identity-{secrets,up}.sh`. **Decision change (brief D11):** the
  directory and the realm come from these two one-shot containers, not an
  Ansible `identity` role; the phase list has `make identity-up` only.
- Improved over the copy: `setup_ldap.sh` and the OpenLDAP healthcheck read
  the admin and people's passwords from their files (`-y`, `-T`) instead of
  `-w`/`-s` arguments. Left as is: `kcadm.sh` takes the Keycloak admin
  password and the client secrets as arguments inside the one-shot
  container (no file option); the container is removed after success.
- Realm `handshake`: LDAP federation read-only, group mapper, clients
  `handshake-console` (confidential, PKCE, both console origins),
  `vault-cli` (confidential; redirects `http://localhost:8250/oidc/callback`
  and each node's Vault UI callback), `handshake-stagehand` (public, direct
  grants, lab only). Groups claim by name; `aud` gains `handshake-console`
  on the console and stage-hand tokens. Measured with
  `scripts/kc-token.sh <user> | node scripts/jwt-claims.js` (claims only):
  sam [engineers], alice and bob [change-approvers, crown-keepers], carol
  all three; `iss` `http://localhost:14302/realms/handshake` (provisional
  hostname until probe Q2).
- Passwords live in `.secrets/identity/users/<user>`; `kc_token`,
  `person_login`, `people-password.sh` and `boundary-check.sh` read there.
- `make data-up` 18 s, `make data` 2 s, second run `changed=0`. Database
  `marigold`, schema `ops` (owner NOLOGIN `ops_owner`), eight tables with
  synthetic rows, NOLOGIN group roles per tier plus `ops_observer`, the
  `change_log` trigger (SECURITY DEFINER, records `session_user` and
  `application_name`). Published on 127.0.0.1:14303 (TLS 1.3, SCRAM).
  **Decision change (D13):** Vault's connection user is the `postgres`
  superuser, rotated away in phase `platform` (identity's pattern), not a
  separate `vault_admin` role; `rotate-root` moved out of `data` because
  `data` now runs before Terraform.
- Measured in a rolled-back transaction as a fares writer: the update wrote
  `change_log` with `db_user` = the session user and `application_name`
  = `handshake:probe`; `UPDATE ops.feature_flags`: `permission denied for
  table feature_flags`; `DROP TABLE ops.fares`: `must be owner of table
  fares`.
- `make psql`: an operator session over the local socket (peer auth, no
  password on that path).

## Prompt 04: Probe (2026-12-14)

- `make probe`: 73 of 73 in 33 s, `docs/capabilities.md`; the contract for
  the rehearsal is `docs/test-cases.md`. Scratch namespace, scratch audit
  device and a scratch PostgreSQL superuser, all removed at the end. Runs on
  bootstrap's 4h probe token (no `make root-regen` was needed).
- **Q2 changed the identity stack:** Keycloak now serves HTTPS at
  `https://keycloak.localhost:14302` with the lab certificate (new SAN
  `keycloak.localhost`, `make certs-reissue`), the same port inside and out
  and a network alias. Plain HTTP failed: Keycloak sets its login cookies
  `Secure`, so a client drops them on `http://` and the login form answers
  400. A one-shot `identity-init` copies the certificate onto
  `vhs-keycloak_tls` for uid 1000 (vault_ultimate's pattern). No hosts entry
  was needed: macOS resolves `*.localhost` to loopback.
- The browser step of `vault login -method=oidc` is scripted in
  `probe-lib.sh` (`oidc_browserless`): Keycloak's form, the password from its
  file, the redirect to `localhost:8250` caught, the code handed to Vault.
- **Security finding (Q5):** a wrapping token is a bearer secret. With
  Vault's `default` policy, an approver who holds it unwraps the approved
  credential (HTTP 200), and the EGP does not see who unwraps. Fix carried
  into D9 and D11: the login roles set `token_no_default_policy` and only
  `hs-requester` may unwrap (approvers and the console then get 403). The
  token still unwraps as its own `X-Vault-Token` (P37, 200): that residual
  is refusal R6c, shown honestly; the token never leaves Sam's Ansible run.
- Q4: the PostgreSQL user exists from the unwrap on. Q8: the EGP needs a
  per-tier threshold of other approvers (1, 2), else Carol's own yes plus one
  other would satisfy tier 3. The Control Group lifetime key in a policy is
  `ttl` (`max_ttl` is silently ignored).
- Fixed on the way: `probe-lib.sh`'s `api` sends bodies on stdin (identity's
  put JWTs and passwords in curl's argv); `ansible/inventory.yml` pins the
  venv's Python (Homebrew's has no hvac).

## Prompt 05: Platform, lab and gates (2026-12-14)

- Terraform `vault-platform` (provider 5.13.0): audit devices `file` and
  `stdout`, the root Control Group config (`max_ttl` 600), namespace
  `handshake`, `oidc/` (Vault as client `vault-cli`, the secret sent with
  `oidc_client_secret_wo`, so D12's Ansible fallback was not needed and its
  path left `vhs-ansible-platform`) and `jwt/`, both with role `person` and
  `token_no_default_policy`; four entities with an alias on each door; six
  external and three internal groups (probe Q3); `hs-tier1`, `hs-requester`,
  `hs-approver`, `hs-console`; the EGP `hs-no-self-approval`; the database
  mount (`audit_non_hmac_response_keys = ["username"]`), connection
  `marigold` (`password_wo`) and four roles; token role `hs-console`. People
  and groups come from `config/story.json` (`jsondecode`). Plan empty after
  apply.
- The tokens without the default policy also lost `sys/capabilities-self`;
  `hs-requester`, `hs-approver` and `hs-console` grant it (validate and
  boundary need it).
- Ansible `platform`: `rotate-root/marigold` once (marker
  `.secrets/data/rotated`), the console token (re-minted only when it no
  longer looks up). `validate`: every person through Keycloak and `jwt/`,
  capabilities on the tier paths equal the story, one entity with both
  aliases, the four roles, the console token may watch and nothing more.
- `make boundary`: 69 checks (tools, people, console). `make layers` writes
  `.build/layers.json`.
- `make clean-slate CONFIRM=vhs && make lab` from nothing: 262 s, every gate
  green. Phases: seal-up 2 s, seal-init 14 s, vault-seal 4 s, seal-tokens
  5 s, vault-up 3 s, bootstrap 29 s, identity-up 116 s, data-up 36 s, data
  1 s, vault-platform 6 s, platform 3 s, validate 9 s.
- Fixed on the way: the installed collections moved from `.build/` to
  `.venv/collections` (their upstream test fixtures tripped the secret scan,
  and `.venv/` survives clean-slate); `ansible-deps.sh` no longer pipes into
  `head` under pipefail; clean-slate takes `CONFIRM=vhs`, refuses without a
  terminal otherwise, and covers the identity stack and `.secrets/identity`;
  the secret scan knows `.secrets/identity`, `.secrets/hands`,
  `.secrets/approvals` and both private keys.
- Decision for prompt 06: Sam's token and kept approver tokens live in
  `.secrets/hands/` and `.secrets/approvals/` (not `.build/`, which the
  secret scan reads and the console mounts).

## Prompt 06: The hands (2026-12-14)

- `make login [AS=sam] [HANDS=browser|stagehand|scripted]`
  (`scripts/login.sh`) writes the person's own Vault token to
  `.secrets/hands/<person>` (0600) and prints the door, entity, identity
  policies and the accessor's fingerprint. `browser` runs `vault login
  -method=oidc -no-store -token-only` with the lab's CLI config (token helper
  `/usr/bin/true`), so `~/.vault-token` is neither read nor written.
  `scripted` drives Keycloak's form with curl through the same `oidc/` door
  (tested: tier 1 ran on an `oidc`-door token). **Not run here:** the real
  browser step needs a person at the Mac; it is the one interactive step.
- `make tier1|tier2|tier3` (`scripts/tier.sh`, role `handshake`,
  `community.hashi_vault` with `token_file`, `community.postgresql` with
  `verify-full` TLS and `application_name=handshake:<run>`): request, wait on
  `sys/control-group/request` every 2 s until approved (or the TTL), unwrap,
  read the row, the one `UPDATE ... RETURNING`, R1 and R2 for tier 1
  (asserted on PostgreSQL's text), revoke the lease, wait until the user is
  gone from `pg_roles`, revoke the approvers' kept tokens, write
  `.build/runs/<run>.json` (accessor, never the wrapping token). Measured:
  tier 1 credential lived 4 s, tier 3 3 to 5 s.
- `make approve AS=<person> RUN=<id>` (`scripts/approve.sh`): stage-hand
  login, authorize with the run's accessor, the token kept in
  `.secrets/approvals/<run>/<person>` until the run collects (an approval dies
  with its token). Sam approving his own run: 403 (R7).
- `make refusals`: R3, R4, R5, R6a, R6b, R6c, R7, each asserted against
  `docs/test-cases.md` through `tasks/step.yml`, recorded in
  `.build/runs/rf-<time>.json`; every credential collected on the way is
  revoked at once; the held tier 3 request of R7 is left to expire (no
  cancel in Vault; it never had a credential).
- `make receipt RUN=<id>`: Markdown joined from the run file, PostgreSQL's
  `change_log` (by `application_name`) and the Vault audit (by lease id).
- `make stage-reset CONFIRM=yes`: revoke-prefix on the three tier roles,
  rows back to the story's "before" (only where they differ), kept approver
  tokens revoked, run files cleared; second run `changed=0`, and now part of
  `make idempotency`.
- Fixed on the way: GNU Make predefines `AS` (the assembler), so
  `make login` without `AS=` passed "as"; the Makefile only honours `AS`
  from the command line or environment. ansible-core 2.22's stricter
  templating fails on attribute access of a missing key before `default()`;
  answers are parsed with `.get()`. ansible-lint (production profile):
  role variables prefixed `handshake_`, every task named, long lines folded;
  `make lint` green.
- The `until` wait prints Ansible's `FAILED - RETRYING` line every 2 s while
  a tier is held: that is Ansible's wording for a wait, not a failure.

## Prompt 07: Console server (2026-12-14)

- `ui/`: Nuxt 4.7.1 (latest; pinned), `ssr: false`, Nitro `node-server`.
  Dependencies: `nuxt`, `vue`, `pg` 8.23.1 (the observer's queries). Nitro
  serves HTTPS itself: measured, `NITRO_SSL_CERT`/`NITRO_SSL_KEY` (the PEMs,
  set by `ui/entrypoint.sh` from the mounted pair) gives `Listening on
  https://`, plain HTTP gets nothing. No nginx. Image 17 s to build
  (`make app-build`, staged context, `--format docker`, arm64, HEALTHCHECK
  over HTTPS with the lab CA).
- Pure modules in `ui/server/lib/` (no Nuxt globals) with 19 unit tests
  (`node --test`, fixtures derived from the lab's own audit and PostgreSQL
  lines with HMACs and lease ids replaced): audit and jsonlog parsers,
  redaction, the event hub, the tailer (truncation, replacement), the receipt
  join, single-use login states, sessions (idle, maximum, sign-out).
- Sign-in: Authorization Code + PKCE on `handshake-console`, nonce and
  issuer checked, opaque cookie `hs_sid`. **Changed from the brief:**
  `SameSite=Lax`, not Strict: the return from `keycloak.localhost` is
  another site and must carry the session for a seat to bind to it;
  cross-site writes are refused by Origin and `Sec-Fetch-Site` (measured:
  403). Rate limit on sign-in routes.
- **Found and fixed:** Keycloak ignores `login_hint` while an SSO session
  exists (the seat re-authenticated Sam instead of Alice). The console now
  ends each Keycloak session right after the code exchange (back-channel
  logout with the refresh token): Keycloak vouches once, the console session
  and the approver's Vault token are independent of it.
- Approver seats: a seat's state is bound to the presenter session; the
  person who signs in must be the seat's person (measured: Bob at Alice's
  seat, "nothing was sent to Vault"); then `jwt/` login and
  `sys/control-group/authorize` with their own token; the token is kept
  server side and revoked by the collector once the run has collected or
  the request expired.
- Event stream (`/api/events`, SSE): audit logs and jsonlog tailed every
  500 ms from the console's start, `pg_roles` (the ghost), `change_log` and
  run files every 1 s with the Vault-issued observer credential (renewed at
  half TTL, re-issued on failure). **Fixed:** awaited pushes before
  `send()` deadlocked the stream; pushes now start once it is read.
  Measured on a tier 2 run: 17 live events across all five lanes, each with
  its source.
- Receipt (`/api/runs/:id/receipt`, `.md` as a download): lease id (audit
  issued and revoked), username (jsonlog), `application_name` and username
  (`change_log`), approvals by time window (Vault logs no accessor in
  clear). All six links matched on the tier 2 run; lived 3 s.
- `scripts/console-session.sh <person> [jar] [seat-url]` signs in (or
  presses a seat) the way a browser does, for checks; jars in
  `.secrets/hands/`.

## Prompt 08: Console screen (2026-12-14)

- The main screen of input 06's mockup, rebuilt in Vault daylight glass
  (`vault-ui-design`: `main.css` and the shell copied unchanged; Tailwind v4
  and the two `@fontsource-variable` fonts are the console's UI
  dependencies, as the skill's house stack). `DESIGN.md` states the meaning
  colours (gold human, blue machine, red refusal, green done as glass
  tokens) and the two departures from the skill.
- Pages: sign-in, main screen, Runs and receipts, Who owns what. Components:
  Swimlane, QuorumSeats, GhostCredential, BlastRadius, RefusedHandshakes,
  ReceiptCard. CSP without `unsafe-inline` scripts: a Nitro plugin hashes
  the shell's two inline scripts (import map, Nuxt config) per response.
- `make test-ui` (Playwright 1.66, axe 4.14): 15 of 15 in 1.4 to 3 minutes.
  Tier 1 (R1, R2, receipt joined), tier 2 (Bob at Alice's seat sends
  nothing to Vault; Alice through Keycloak's own page), tier 3 (one yes not
  enough, two are), every Vault refusal incl. Carol's EGP case, both
  wordings, ←/→, the served CSP and guards, axe WCAG 2.1 AA with zero
  violations on every page at 1440x900 and 390x844 and on the sign-in
  screen. Chromium trusts only the lab CA's and leaf's keys (no
  `ignoreHTTPSErrors`). `make screenshots` writes five PNGs to
  `docs/screenshots/`; I looked at each.
- Critique pass (`impeccable`, single context: the standing rule is not to
  spawn sub-agents unasked; its detector ran): fixed the lease bar's width
  animation (now `transform`), approver "said yes" in gold (it was blue,
  which means machine here), the swimlane hiding its newest events (now
  follows them), the lane names scrolling away (a sticky grid item cannot
  leave its cell; names now sit in their own column with fixed row heights),
  the console's own observer credential appearing as a story event (audit
  events from non-person tokens are no longer chips; unit test added, 20 of
  20), chip text clipped mid-line (clamped to three lines; full text in the
  title and accessible name), Tailwind's `ring` utility drawing a box around
  the countdown (class renamed). The detector's two remaining findings are in
  the skill's own files (`.vg-tile` stripe, unused here; the rail's width
  transition).
- Not run: the critique's question round, to keep the unattended build
  going; nothing in it needed a decision from the user.

## Prompt 09: Rehearsal and daily operations (2026-12-14)

- `make rehearsal` (`scripts/rehearsal.sh`): 36 checks in 63 s, no browser.
  Tier 1 (flag on, R1 and R2 recorded, user gone, receipt matched); tier 2
  (held with no user, the console token refused a tier credential with 403,
  Bob at Alice's seat sends nothing to Vault, Sam approving himself
  refused, Alice through the console's seat and Keycloak's real form,
  fare 13.75, the console's kept token revoked, receipt matched); tier 3
  (Alice: 1 of 2 and still held with no user, Alice again with the same
  token counted once, Bob: quorum, account replaced, kept tokens revoked by
  the run, receipt matched); every Vault refusal with its layer. Not
  rehearsed: a request past its 10-minute TTL (probe P59 to P61 measured it
  with a 20 s TTL), said in the output.
- Found by the rehearsal: an approver who says yes twice appeared twice in
  the receipt's audit join; Vault counts once, so the receipt now does too
  (unit test, 21 of 21).
- `make verify`: **68 checks, 0 failed, 169 s** (podman, vault, units,
  platform, identity, data, console, boundary, drift, idempotency, secrets,
  rehearsal). TLS 1.3 to the console is checked with Node (macOS curl is
  LibreSSL).
- `make down` 10 s, nothing left running, all 15 `vhs-` volumes kept. `make
  up RUNTIME=podman` from stopped: 227 s, of which Keycloak's cold start in
  `start-dev` about 186 s and Vault about 20 s; `identity-up.sh --start`
  starts the two services without re-running the bootstraps. `make
  show-ready` green in 190 s afterwards.
- `make doctor` rewritten for this lab (identity stack, issuer reachable
  from Vault, people's passwords, ghost users, the venv, Sam's hand, kept
  approvals, the console's reads): nothing wrong. `make backup`: Raft
  snapshots of both clusters, `pg_dump` of marigold, `.secrets`, 1.3 MB.
  `make update`: 2.2.2-ent pinned, running and newest; `make upgrade` not
  run (copied from vault_identity, checked for leftovers).

## Prompt 10: The Lab Index (2026-12-14)

- The dashboard is at <http://127.0.0.1:18850> (controller 18851); the brief
  said 18800 and is corrected. Both were already running; nothing in
  `../vault_lab_index` was changed.
- After a refresh (`POST /api/refresh` with the dashboard's Origin):
  vault_handshake is **eligible**, prefix `vhs-`, source `lab`, status
  `running`, 8 containers.
- Through the real dashboard (Playwright on its `data-lab` and
  `data-testid` hooks, a one-off script outside the repo): Stop and
  confirm, `stopped` after **14 s**, no `vhs-` container running, all 15
  `vhs-` volumes kept; Start, `running` again after **60 s**. Then `make
  verify`: 68 of 68 in 160 s. Only vault_handshake was stopped or started.
- Screenshots: `docs/screenshots/lab-index-{running,stopped,started,dashboard}.png`.
  The card's description still reads the scaffold's README line until
  prompt 11 rewrites the README.

## Prompt 11: Docs, public readiness, final runs (2026-12-14)

- Written: `README.md` (the Lab Index shows its first paragraph),
  `docs/architecture.md`, `docs/operations.md`, `docs/security-model.md`
  (trust boundaries, the residuals said out loud: the wrapping token as a
  bearer secret, the stage-hand client, kept approver tokens, cross-revoke of
  tier leases), `docs/ownership.md`, `CHANGELOG.md`, `CONTRIBUTING.md`;
  `docs/STORY.md` final (the console, the one refusal that does not hold, the corrected
  claim: only the requester's run ever holds the approved credential).
  `.version` left at v0.0.0 for the user's call.
- CI (`.github/workflows/ci.yml`): story-check, the console's unit tests
  and Nuxt build, and lint with the pinned collections installed for
  ansible-lint; dependabot on `ui/` and `e2e/`.
- Public readiness: markdownlint clean on every doc (`docs/capabilities.md`
  is generated by `make probe` with a lint directive for its measured long
  rows; the probe was re-run: 73 of 73); no em dash in anything published
  (three came from the skill's CSS comments, the copied shell styles and the
  scaffold's release checklist); no private path or personal name;
  `git check-ignore` holds for the private set and not for real sources;
  gitleaks on exactly the 248 files git would take: 0 findings.
- Final runs: from stopped, `make down` and `make up RUNTIME=podman` 68 s,
  `make verify` 68 of 68 in 163 s, `make test-ui` 15 of 15 in 83 s. From
  nothing, `make clean-slate CONFIRM=vhs && make lab` 270 s with every gate
  green (identity-up 111 s, bootstrap 35 s, data-up 34 s), then `make
  verify` 68 of 68 in 152 s.

## Prompt 99: clean loop (2026-12-14)

Round 0: the whole build committed and pushed, `72b75e1` (244 files, nothing
private; commit_gh's staged gitleaks scan clean).

### Round 1

Reviews: ponytail-audit (whole repo), ponytail-review (the last commit),
backend-design:audit (`ui/server/`, the `handshake` role),
backend-design:security-discipline. Eleven findings, all fixed:

1. A reused hand could expire while a tier waited for its quorum:
   `login.sh` now reuses a hand only if it outlives the quorum TTL plus 120 s.
2. A second `make approve` by the same person left the first token
   unrevoked: a kept token that still looks up says yes again.
3. Every open receipt re-read the whole audit and PostgreSQL logs every
   5 s: a finished run's receipt is fetched once and cached on the server
   once all its links match.
4. The Vault client's failover had no test: two local servers, the first
   with nothing listening (3 new tests, 24 of 24).
5. Dead code from the template: `probe-lib.sh` `login()`, `b64()`,
   `short()`; `fmtTime`; an unused `view` prop.
6. Abandoned console sessions were only removed when touched: swept on
   create (tested).
7. After `make show-ready`, the rehearsal's stage-hand hand made the show's
   first `make tier` skip the browser login: `login.sh --forget`, called by
   the rehearsal and the e2e teardown (checked: no hand left after either).
8. A second press of the same seat left the first approver token
   unrevoked: the console says yes again with a kept token that still looks
   up.
9. A failed revoke of a refused approver's token was swallowed: logged.
10. `/api/status` called Vault and Keycloak without a timeout: 5 s each.
11. The realm allowed plain HTTP (`sslRequired=NONE`): now `ALL`, set on
    every bootstrap. **Measured:** a password grant to the internal HTTP
    listener (`keycloak:8080`) is still processed, so this is recorded as a
    residual in `docs/security-model.md` (not published; every client uses
    HTTPS). Not a to-do: closing it means turning off that listener (moving
    the healthcheck to the management port and kcadm to HTTPS with the lab
    CA); left for a deliberate change.

Results: `make verify` 68 of 68 (154 s), `make test-ui` 15 of 15 (78 s),
stage reset.

### Round 2

The four lenses again, over round 1's changes and the copied lifecycle
scripts round 1 only grepped for identity names (a sweep for markers,
`shortcut:` comments and identity concepts). Two findings, both fixed:

- Finding 12: The upgrade gate (`scripts/vault-upgrade.sh`) and `make
  license-features` checked identity's licence features (Namespaces,
  Agentic IAM): a licence without Agentic IAM would have blocked an
  upgrade, one without Control Groups would have passed. Both now check
  Namespaces, Control Groups and Sentinel; proven with `make upgrade
  VERSION=2.2.2-ent GATE_ONLY=1` (gate passed, the throwaway container
  removed, the lab untouched).
- Finding 13: `vault/policies/probe.hcl`'s header named identity's prompt and objects;
  corrected.

Results: `make verify` 68 of 68 (156 s), `make test-ui` 15 of 15 (78 s),
stage reset.

### Round 3

The copied host checks, read in full. One finding, fixed:

- Finding 14: `make check` demanded a global `ansible-playbook` (this lab runs Ansible
  from its own venv) and did not check for the Python 3.12 to 3.14 that
  `make ansible-deps` needs. It now checks the Python instead.

Results: `make check` OK, `make verify` 68 of 68 (156 s), `make test-ui` 15
of 15 (81 s), stage reset.

### Round 4

The wiring and the docs against the code: every `make` target's script
exists, every stack list names the five stacks. One finding, fixed:

- Finding 15: README and CHANGELOG said the rehearsal has 36 checks; round 1 added
  one. Measured: 37 of 37 in 58 s. Both corrected.

Results: `make verify` 68 of 68 (156 s), `make test-ui` 15 of 15 (79 s),
stage reset.

### Round 5

The four lenses over round 4's change and the docs' claims against the
measurements (probe case numbers in `docs/test-cases.md` and
`docs/security-model.md`, check counts, timings). Zero to-dos: the loop
ends here.

Recorded decisions, not to-dos: the stage-hand client and the kept
approver tokens (`docs/security-model.md`), the wrapping token as a bearer
secret (R6c), Keycloak's internal HTTP listener (round 1, finding 11),
Ansible's `FAILED - RETRYING` wording while a tier waits (prompt 06), the
real browser login of `make login`, which needs a person at the Mac and
was not run here.

## Ask buttons: the console starts a tier (2026-12-14)

The console can start `make tier1..3` and `make refusals` itself.
`scripts/runner.js` (Node, standard library only; the Lab Index's host
controller, cut down) runs on the Mac on `127.0.0.1:14304`. It needs a bearer
token that is new on every start, refuses any `Origin` and any foreign
`Host`, runs one of four fixed targets and one at a time, and stops a run
after the quorum TTL plus ten minutes. `make up` (through `app-up.sh`)
starts it, and `make down` stops it. The console's `POST
/api/runner/<action>` allows only a session signed in as the requester. The
run uses the requester's hand as the terminal does, so an expired hand
opens Keycloak in the Mac's browser.

- Built: `scripts/runner.js`, `scripts/runner.sh`, `make runner-start`,
  `runner-stop`, `runner-status`; `ui/server/utils/runner.ts`,
  `ui/server/api/runner/`; `AskButton.vue`, `RunnerStatus.vue`.
- Tested: `scripts/runner.test.js` (token, Origin, Host, the fixed list,
  one at a time, make's flags dropped) and `e2e/tests/runner.spec.ts`
  (Ask as Sam runs tier 1 through the real runner and the receipt follows;
  Alice sees the button off and the console answers her POST with 403).
- Learned: rootless Podman reaches a port the Mac binds on `127.0.0.1`
  through `host.containers.internal`, and the console (uid 1000) can read
  the 0600 token through the directory mount.
- Fixed on the way: `.state-empty` is a flex column, so inline `code` in
  its text stacked one item per line; the swimlane and refusals empty
  states now wrap their text in one span.

### Review and audit after the Ask buttons (2026-12-14)

- A held run that never got its quorum failed without saying so: the run
  file stayed `held`, the life track pulsed on Held, and the seats still
  offered a sign-in for a request Vault had dropped. The role's wait now
  has a `rescue` that records `status: expired` and `at.expired`, then
  fails. The seats also treat a held run past its TTL as dropped (older
  run files, killed runs). Tested with `vhs_quorum_ttl=6`: `rescued=1`,
  status `expired`.
- `make doctor` reported the runner's own port 14304 as a conflict
  (`ports-check` knew only `vhs-` containers). It now recognises the
  runner's pid, and the doctor says whether the runner answers.
- The refusals panel shows its own run line (it was only at the top, and
  only while running), and a refused press stays with its button until
  the runner starts a new run.
- `make clean-slate` stops the runner.

## Stats page (2026-12-14)

The console has a fourth tab, **Stats**, ported from vault_identity's
(`6e974d4` there). "What happened" (`ui/server/lib/stats.ts`, pure): tiles,
runs per tier by outcome, quorum time and credential lifetime per run (the
newest 12), approvals per person, refusals per layer, Vault's audited
answers per minute from the event stream. "How Vault is doing"
(`ui/server/lib/metrics.ts`, `ui/server/plugins/metrics.ts`): every node's
`/v1/sys/metrics`, read every 5 s, 15 minutes in memory. The four Vault
configs got a listener `telemetry { unauthenticated_metrics_access = true }`
and a top-level `telemetry { disable_hostname, usage_gauge_period = "1m" }`;
`make down && make up` applied them. Charts in `ui/app/components/viz/`,
tokens in `ui/app/assets/css/charts.css`.

- Tested: `ui/test/stats.test.ts` (4), `ui/test/metrics.test.ts` (7, one
  new); `e2e/tests/stats.spec.ts` (3); axe on `/stats` at both widths;
  `make verify` checks every node's metrics without a token (70 checks).
- Learned: the usage gauges (tokens by policy, entities) can arrive in
  different intervals; the sampler now keeps each family on its own, or the
  policy chart went empty. A line across a stretch without samples (the lab
  was down) is broken, not bridged.
- Found on the way: a held run waited about twice its quorum TTL (each
  Ansible poll costs about as long as its 2 s delay, so `retries` alone was
  not a clock). The wait now ends on the clock (`now()` against `at.held`),
  then the rescue records `expired`. The console treats a held run past its
  TTL as expired too (a run stopped by the runner's limit stayed `held`).

## Ask buttons without the CLI's browser login (2026-12-14)

With Sam's hand expired, an Ask press made the runner's `make tier` start
`vault login -method=oidc`: Keycloak opened in a new tab and ended on the
CLI's own `localhost:8250` "close this window" page, not on the console
(reported by the user). Now the runner asks `scripts/login.sh --check`
first and answers 428 when the hand would not outlast a held tier. The
console then sends the same tab to Keycloak for the requester
(`/api/runner/hand/<action>`, PKCE, `login_hint`, bound to the session),
logs them in at `jwt/` (role `person`, 900 s) and posts the token to the
runner, which writes `.secrets/hands/<requester>` (0600, via a rename) and
starts the run. The browser lands on `/?ask=tier<n>` with that tier
selected. `e2e/tests/runner.spec.ts` covers it (Sam's hand forgotten first);
`scripts/runner.test.js` covers the 428 and the hand write.

- Fixed on the way: the event stream's keep-alive called `pushComment`,
  which h3 1.15 does not have: an uncaught `TypeError` every 15 s per open
  stream since prompt 07. It now pushes a `beat` event the page ignores.

## Interception: loud and short-lived (2026-12-15)

R6c stays (Vault leaves an approved wrapping token to possession), but a
stolen one no longer goes unnoticed. If Sam's run, after an approved
request, gets `wrapping token is not valid or does not exist`, someone else
collected it: the role's rescue revokes every lease on the tier's path
(`sys/leases/revoke-prefix/database/creds/tier2-fares` and `tier3-payout`,
update and sudo, added to `hs-requester`), records `status: intercepted`
and `at.intercepted`, and fails with INTERCEPTED. Any other unwrap error
fails as before. The receipt finds the other unwrap in the audit log (the
successful `sys/wrapping/unwrap` between the hold and the interception, by
time; a bare wrapping token has no entity) and adds a link for it; the ghost
credential's track ends on Intercepted.

- Tested: `make rehearsal` "tier 2, intercepted" (7 checks; the role's
  rehearsal-only `VHS_REHEARSE_INTERCEPTION=1` makes someone else collect
  first, as R6c does): 44 of 44, twice. `make boundary` 71 (Sam allowed,
  Alice refused on revoke-prefix). `ui/test/receipt.test.ts` covers the
  receipt's choice of the other unwrap.
- Measured: in a manual run the other unwrap was at 08:10:26.8 and the run
  had revoked and recorded the interception by 08:10:27 (whole seconds).
- Learned: right after Ansible rewrites a run file, the console reads it
  through the file share about 0.8 s late (`/api/runs/<id>/receipt` 404,
  then 200, measured every 200 ms). The page asks only after its own poll
  saw the new status; the rehearsal check retries for up to 5 s.
