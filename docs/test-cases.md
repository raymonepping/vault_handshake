# Test cases

Every scene and refusal of the story with the answer `make probe` measured
on 2026-12-14 (Vault 2.2.2+ent, Keycloak 26.8.1, PostgreSQL 17.11). This is
the contract `make rehearsal` asserts. The probe row behind each line is in
`docs/capabilities.md`.

## The three handshakes

| # | Step | Expected answer | Probe |
| --- | --- | --- | --- |
| T1.1 | Sam reads `database/creds/tier1-flags` | 200 with a lease, no `wrap_info` | P16 |
| T1.2 | A `v-...-tier1-...` user appears in `pg_roles` (member of `ops_flags_writer`) | one more member | P17 |
| T1.3 | The credential flips `online_checkin` | allowed; `ops.change_log` gets a row with the generated user and `application_name` | P20, prompt 03 |
| T1.4 | Sam revokes his own lease (`sys/leases/revoke`) | 204; the open session ends ("SSL connection has been closed unexpectedly"); the user is gone | P21, P22, P23 |
| T2.1 | Sam reads `database/creds/tier2-fares` | 200 with `wrap_info` (token, accessor, `creation_path`) and no data | P25 |
| T2.2 | While held, and after the approval | no new PostgreSQL user: the user exists from the unwrap on | P26, P31, P33 |
| T2.3 | Sam looks up his own request (`sys/control-group/request`) | 200, `approved: false`, `request_entity` = sam | P27 |
| T2.4 | Alice authorizes with the accessor | 200, `approved: true` | P30 |
| T2.5 | Sam unwraps | 200 with username, password, lease | P32 |
| T3.1 | Sam reads `database/creds/tier3-payout` | 200 held | P38 |
| T3.2 | Alice authorizes | 200, `approved: false` (1 of 2) | P39 |
| T3.3 | Sam unwraps after one approval | 400 `Request needs further authorization` | P42 |
| T3.4 | Bob authorizes | 200, `approved: true` | P43 |
| T3.5 | Sam unwraps | 200 with the credential | P44 |

## Refused handshakes

| # | What happens | Expected answer | Layer | Probe |
| --- | --- | --- | --- | --- |
| R1 | Tier 1 credential: `UPDATE ops.fares` | `ERROR: permission denied for table fares` | PostgreSQL grant | P18 |
| R2 | Tier 1 credential: `DROP TABLE ops.feature_flags` | `ERROR: must be owner of table feature_flags` | PostgreSQL grant | P19 |
| R3 | Sam reads `database/creds/observer` | 403 `permission denied` | Vault policy | P24 |
| R4 | Sam unwraps before any approval | 400 `Request needs further authorization` | missing approval | P28 |
| R5a | Carol authorizes her own tier 2 request (EGP on) | 200, `approved: false` | EGP | P48 |
| R5b | Carol unwraps after only her own approval | 400 `Request needs further authorization` | EGP | P49 |
| R5c | Alice approves Carol's request; Carol unwraps | 200: her own approval did not poison it | EGP | P50, P51 |
| R5d | Tier 3: Carol (self) and Alice | `approved: false`; unwrap refused; Bob too: 200 | EGP | P52 to P55 |
| R6a | Sam unwraps the same handshake again (replay) | 400 `wrapping token is not valid or does not exist` | Vault wrapping | P34 |
| R6b | Bob (an approver) unwraps Sam's approved request with his own token, holding the wrapping token | 403 `permission denied` (no default policy, unwrap only for requesters) | Vault policy | P36, P57 |
| R6c | The wrapping token used as its own `X-Vault-Token` | **200**: a wrapping token is a bearer secret for its TTL | none: possession | P37 |
| R7 | Sam (not an approver) authorizes his own tier 3 request | 403 `permission denied` | Vault policy | P29 |

The lab shows R6c on purpose: whoever holds an approved wrapping token
can collect the credential once. The protection is that only Sam's Ansible
run ever holds it (memory, `no_log`), approvers and the console get only the
accessor, and the run collects it within about two seconds of the quorum.
If someone collects it first anyway, E8 is what happens.

## More measured edges

| # | What | Expected answer | Probe |
| --- | --- | --- | --- |
| E1 | Without the EGP, Carol's self-approval | `approved: true` (a Control Group alone counts the requester) | P45 |
| E2 | One approver authorizes twice | counted once (`authorizations` length 1, still `approved: false`) | P40, P41 |
| E3 | A request past its Control Group TTL | lookup and authorize 400 `control group: invalid accessor`; unwrap 400 `wrapping token is not valid or does not exist` | P59 to P61 |
| E4 | The console's token: request lookup | 200 (the seats) | P62 |
| E5 | The console's token: unwrap | 403 | P63 |
| E6 | The console's token: `database/creds/observer` | 200 (the live grid) | P64 |
| E7 | Sam on `oidc/` (browser login) and on `jwt/` (stage-hand) | the same entity; `identity_policies` from the internal group | P10 to P13 |
| E8 | Someone else collects Sam's approved handshake first (R6c), then Sam's run tries | Sam's unwrap: 400 `wrapping token is not valid or does not exist`; the run revokes every lease on the tier's path, records `intercepted`, fails with INTERCEPTED; no tier user alive; the receipt names the other unwrap | `make rehearsal` |
