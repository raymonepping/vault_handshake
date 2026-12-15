# The Handshake

Marigold Ferries runs its bookings, fares and payouts from one PostgreSQL
database. Sam, an engineer, needs to change things in it. Sam does not get a
database password. Ansible, on Sam's laptop, reaches out its hand on Sam's
behalf, and Vault decides whether to shake it.

Everything here is fictional: the company, the people, the routes, the
fares and the payout accounts.

## The people

| Person | Groups (OpenLDAP, through Keycloak) | Part |
| --- | --- | --- |
| Sam Okafor | engineers | Asks for every change |
| Alice Moreau | change-approvers, crown-keepers | Approver |
| Bob Lindqvist | change-approvers, crown-keepers | Approver |
| Carol Mendes | engineers, change-approvers, crown-keepers | Approver who also asks |

## Three handshakes

| Tier | Name | What Vault needs | What the credential may change |
| --- | --- | --- | --- |
| 1 | Fist bump | Sam's identity: being an engineer is enough | Turn the `online_checkin` feature flag on |
| 2 | Handshake | One yes from a change approver | The Harbour to Island fare, 12.50 to 13.75 |
| 3 | Secret handshake | Two yeses from three crown keepers | The account Marigold's payouts go to |

In every tier the credential is a PostgreSQL user that Vault creates for
minutes, which can touch one table, and which disappears when Ansible hands
it back. If a policy were wrong, the database grants would still say no.

## Refused handshakes

| # | What happens | Who says no |
| --- | --- | --- |
| R1 | The tier 1 credential tries to change a fare | PostgreSQL (grant) |
| R2 | The tier 1 credential tries to drop a table | PostgreSQL (grant) |
| R3 | Sam asks for a credential his policy does not name | Vault (policy) |
| R4 | Sam collects a held credential before anyone approved | Vault (missing approval) |
| R5 | Carol approves her own request | Vault (Sentinel rule) |
| R6 | A handshake is replayed (refused), collected by an approver (refused), or by whoever holds it (works once: R6c) | Vault (wrapping, policy) |
| R7 | Sam approves his own tier 3 request | Vault (not an approver) |

The exact answers are measured in `docs/capabilities.md` and listed in
`docs/test-cases.md`.

## What the room sees

A console, live from the logs. Five lanes (Person, Keycloak, Vault,
Approvers, PostgreSQL) fill as things happen. For tiers 2 and 3 the approver
seats wait with a countdown ring; pressing a seat opens Keycloak's own login
page for that person, and only their own yes counts. The ghost credential
reads "not issued" while Vault holds the request, then shows the
short-lived database user and its lease until Ansible hands it back. The
blast radius lights the one table that user can touch. Every run ends with a
receipt: who asked, who approved, how long the credential lived, what
changed, and how Vault's audit log and PostgreSQL's own records were joined.
An Engineer view shows the systems' own words; an Executive view says the
same events in plain sentences.

## The one refusal that does not hold

A handshake Vault has approved is a bearer secret until it is used: whoever
holds it can collect the credential once (R6c). That is the bearer property
of every Vault token, Sam's own included, and stealing it takes the same
access as stealing Sam's token. The lab keeps it inside Sam's Ansible run,
and the console and the approvers only ever see its accessor. If someone
else collects it first anyway, Sam's run notices at once, revokes every
lease on that tier's path (the stolen credential with them), records the run
as `intercepted`, and the receipt names the other unwrap.

## What it proves, and what it does not

**Proves:** a person's own identity is enough for the small change and only
for that; a held request waits until enough distinct members of a named
group approve; the requester cannot approve their own request; only the
requester's run ever holds the approved credential, and it can be collected
once; the credential is
short-lived and limited by database grants as well as by Vault policy; the
audit log and PostgreSQL's own log tell the same story.

**Does not prove:** that an approver made a good decision. A yes proves that
a person in the right group agreed, nothing more. Three approvers in a lab
are not an organisation, and one Mac is not production.
