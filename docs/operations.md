# Operations

Every operation is a `make` target; `make help` lists them all.

## Start and stop

| Situation | Command |
| --- | --- |
| Never built | `make env-init`, set `VAULT_LICENSE`, `make license gen-certs ansible-deps lab` |
| Daily start, or the Lab Index's Start | `make up` (one to four minutes from stopped; Keycloak's cold start is the long part) |
| Stop, keeping everything | `make down` |
| Before a talk | `make show-ready` (up, a fresh stage, `make verify`, about three minutes) |
| After the Mac slept | `make clock-sync` (logins fail with `permission denied` when the VM clock lags) |
| Something is wrong | `make doctor` |
| Start over (destroys data) | `make backup`, then `make clean-slate CONFIRM=vhs && make lab` |

## The show

| Step | Command |
| --- | --- |
| Sam's hand (browser) | `make login` |
| A tier | `make tier1`, `make tier2`, `make tier3`, or **Ask as Sam** in the console (signed in as Sam) |
| Approve without the console | `make approve AS=alice RUN=<id>` |
| The refusals | `make refusals`, or **Run the refusals** in the console |
| The runs, a receipt | `make runs`, `make receipt RUN=<id>` |
| Back to the start | `make stage-reset CONFIRM=yes` |

`HANDS=stagehand` gets Sam's hand without a browser (lab-only direct grant).
A held tier waits for its quorum for 10 minutes (`VHS_QUORUM_TTL`); after
that Vault has dropped the request and the run fails without a credential.

## Upgrades and backups

- `make update` says whether a newer Vault Enterprise build exists
  (read-only). `make upgrade VERSION=X.Y.Z-ent` gates, backs up, rolls the
  followers, the leader and vault-s, then re-pins `config/defaults.conf`.
- `make backup`: Raft snapshots of vault-s and the cluster, a `pg_dump` of
  marigold and `.secrets`, into `backups/<time>/` (0700).

## When something fails

| Symptom | Cause, and fix |
| --- | --- |
| A login answers `permission denied` | VM clock behind the Mac: `make clock-sync` |
| The seat sign-in shows the wrong person | it was opened in another console session: sign in again, press the seat again |
| A tier fails with INTERCEPTED | someone else collected the approved handshake first; the run already revoked every lease on that tier's path. The receipt names the other unwrap (`make receipt RUN=<id>`); find who held the token |
| `make tier2` waits and then fails | nobody approved within 10 minutes: the run file says `expired`, the console shows the seats as too late; `make stage-reset CONFIRM=yes` |
| `control group: invalid accessor` | the request expired |
| The console has no Ask button | the runner is not running: `make runner-start` (`make runner-status`) |
| The console shows nothing live | `make doctor` (the console must read the audit files and the PostgreSQL log) |
| A Vault node restarts in a loop with 403 in its log | its seal token: `make seal-token-status`, `make seal-token-rotate NODE=<node>` |
