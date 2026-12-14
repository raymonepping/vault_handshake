# Contributing

This is a lab: a demonstration on one Mac, with fictional data.

## Before a change

- Read `docs/STATE.md` (what was built and learned) and `docs/capabilities.md`
  (what Vault, Keycloak and PostgreSQL measurably do).
- Keep the split: Terraform declares structure, Ansible owns runtime state,
  Make is the only entry point, Vault makes every decision.

## The checks

```bash
make lint && make test-unit       # no stack needed (CI runs these)
make verify                       # the running lab: 68 checks, about three minutes
make test-ui                      # Playwright through Keycloak's real pages, axe WCAG 2.1 AA
```

A change that touches Vault behaviour re-runs `make probe` and updates
`docs/capabilities.md` and `docs/test-cases.md`.

## Rules

- Never commit `.env`, `.secrets/`, `.build/`, `.venv/` or `backups/`.
  Fixtures use synthetic values; gitleaks runs in CI.
- Never weaken a policy, the EGP, a database grant or a check to make a test
  pass.
- Scripts are bash with `set -euo pipefail`; commit messages say what changed
  and why.
