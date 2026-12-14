# Changelog

All notable changes to this project are documented here. The format is based
on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- The lab: a seal Vault and a three-node Vault Enterprise 2.2.2 Raft cluster,
  OpenLDAP federated into Keycloak, PostgreSQL, and a Nuxt 4 console, built by
  Make, Terraform and Ansible (`make lab`, about five minutes from nothing).
- Three handshakes: identity alone (tier 1), a Control Group with one of
  three approvers (tier 2), two of three (tier 3); a Sentinel EGP that keeps a
  requester's own approval from counting.
- Ansible's hand on the Mac (`make login`, `make tier1..3`) with
  `community.hashi_vault` and `community.postgresql` in a project venv.
- Seven refused handshakes (`make refusals`) and two from PostgreSQL in tier 1.
- The console: a live swimlane from the audit and PostgreSQL logs, approver
  seats through Keycloak's own login, the ghost credential, the blast radius,
  the refusals and a receipt joined from three sources.
- `make probe` (73 measured cases), `make rehearsal` (37), `make verify` (68),
  `make test-ui` (Playwright and axe), the Lab Index's Stop and Start.
