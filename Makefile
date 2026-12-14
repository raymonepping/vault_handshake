SHELL := /bin/sh

.DEFAULT_GOAL := help

# Terraform builds the house. Ansible decorates it. Vault keeps the keys.
# Make is the front door.
#
# First run:  make env-init && make license && make gen-certs && make ansible-deps && make lab
# Daily:      make up / make down / make show-ready
# The show:   make login, make tier1 / tier2 / tier3, approve in the console

STACKS   := seal vault identity data app
NETWORK  := vhs-internal
TF_ROOTS := vault-seal vault-platform

# The Lab Index (and anyone) may pass RUNTIME=podman; nothing else runs this lab.
RUNTIME ?= podman
ifneq ($(RUNTIME),podman)
$(error RUNTIME=$(RUNTIME) is not supported: this lab runs on Podman only (RUNTIME=podman))
endif

# AS names a person (make login AS=carol, make approve AS=alice). GNU Make
# predefines AS as the assembler, so only a value from the command line or
# the environment counts.
PERSON := $(if $(filter command line environment,$(origin AS)),$(AS),)

# run <script> [args]: a target whose script a later prompt adds says so.
define run
	@if [ -x ./scripts/$(firstword $(1)) ]; then ./scripts/$(1); \
	else echo "$(firstword $(1)) is not built yet (see prompts/)." >&2; exit 2; fi
endef

.PHONY: help check clock-sync status ps volumes network ports-check compose-config env-init license license-status license-features \
	gen-certs certs-reissue certs-status trust-root untrust-root ansible-deps \
	lab phases seal-up seal-init vault-seal seal-tokens vault-up bootstrap identity-up identity-down identity data-up data-down data \
	vault-platform platform app-up validate \
	unseal vault-down vault-status vault-stepdown update upgrade vault-login seal-token-status seal-token-rotate root-regen root-revoke \
	people-copy-password psql tf-plan-all boundary idempotency drift secret-scan \
	story-check login tier1 tier2 tier3 refusals runner-start runner-stop runner-status approve runs receipt stage-reset probe rehearsal show-ready \
	app-build app-down app-rebuild open \
	up down verify lint test-unit ui-test e2e-install test-ui test-ui-headed test-ui-report screenshots layers \
	doctor backup clean-slate $(addsuffix -logs,$(STACKS))

help: ## Show available commands
	@awk 'BEGIN {FS = ":.*## "; printf "vault_handshake: The Handshake. Authorization with a quorum on Vault Enterprise 2.2 (Make + Terraform + Ansible)\n"} \
	  /^# ── / {gsub(/─/, ""); gsub(/^# +| +$$/, ""); printf "\n%s\n", $$0} \
	  /^[a-zA-Z0-9_-]+:.*## / {printf "  %-24s %s\n", $$1, $$2}' $(MAKEFILE_LIST)
	@printf '\nStacks (each has <stack>-logs):\n  %s\n' "$(STACKS)"

# ── Podman ────────────────────────────────────────────────────────────────────

check: ## Verify Podman machine, compose provider, VM clock, memory and host tools
	@./scripts/podman-check.sh

status: ## Show this project's containers and network
	@podman ps -a --filter name=^vhs- --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
	@podman network exists $(NETWORK) && echo '$(NETWORK): present' || echo '$(NETWORK): not created'

ps: ## List this project's containers
	@podman ps -a --filter name=^vhs-

volumes: ## List this project's named volumes and whether a container uses them
	@for v in $$(podman volume ls -q --filter name=^vhs-); do \
		used=$$(podman ps -a --filter volume=$$v --format '{{.Names}}' | tr '\n' ' '); \
		data=$$(podman volume inspect $$v --format '{{index .Labels "io.vhs.data"}}'); \
		printf '  %-40s %-11s %s\n' "$$v" "$${data:+persistent}" "$${used:-(unattached)}"; \
	done

network: ## (changes state) Create the vhs-internal network if absent
	@./scripts/network.sh
	@echo "$(NETWORK): ready"

ports-check: ## Report host ports this stack wants that something else already holds
	@./scripts/ports-check.sh

compose-config: ## Validate every compose.yaml
	@for stack in $(STACKS); do \
		if [ -f compose/$$stack/compose.yaml ]; then \
			./scripts/compose.sh "$$stack" config --quiet || exit $$?; \
			echo "compose/$$stack/compose.yaml: ok"; \
		else echo "compose/$$stack/compose.yaml: not built yet"; fi; \
	done

clock-sync: ## (changes state) Step the Podman VM's clock to the host's (after the Mac slept)
	@./scripts/clock-sync.sh

env-init: ## (changes state) Create .env from .env.example; never overwrites
	@./scripts/env-init.sh

license: ## (changes state) Install the Vault Enterprise licence: make license [LICENSE_FILE=path]
	@./scripts/license.sh

license-status: ## Is the Vault Enterprise licence file present? (never prints it)
	@./scripts/license.sh --status

license-features: ## Which licensed features the lab needs, and whether the cluster has them (names only)
	$(call run,license-features.sh)

ansible-deps: ## (changes state) Project venv .venv/ (ansible-core, hvac, psycopg2) and the pinned collections
	$(call run,ansible-deps.sh)

define STACK_LOGS
$(1)-logs: ## Follow $(1) logs
	@./scripts/compose.sh "$(1)" logs -f
endef
$(foreach stack,$(STACKS),$(eval $(call STACK_LOGS,$(stack))))

# ── TLS ───────────────────────────────────────────────────────────────────────

gen-certs: ## (changes state) Create the lab CA and the shared listener certificate; idempotent
	@./scripts/gen-certs.sh

certs-reissue: ## (changes state) Re-sign the listener certificate and SIGHUP running nodes
	@./scripts/gen-certs.sh --reissue

certs-status: ## Show issuer, expiry and SANs of the listener certificate
	@./scripts/gen-certs.sh --status

trust-root: ## (changes state, sudo) Trust the lab CA in the macOS System keychain so browsers accept the console
	$(call run,trust-root.sh add)

untrust-root: ## (changes state, sudo) Remove the lab CA from the macOS System keychain
	$(call run,trust-root.sh remove)

# ── Lab: the phases of scripts/phases.txt ─────────────────────────────────────

lab: ## (changes state) Every phase in order, then the gates; idempotent
	$(call run,lab.sh)

phases: ## List the phases in run order with their tool
	@grep -vE '^(#|$$)' scripts/phases.txt

seal-up: ## (changes state) Phase 1, make: start vault-s (Shamir, Raft)
	$(call run,seal-up.sh)

seal-init: ## (changes state) Phase 2, ansible: init and unseal vault-s, seal bootstrap policies and tokens, revoke root
	$(call run,ansible.sh seal-init)

vault-seal: ## (changes state) Phase 3, tf: Transit mount and key, token role autounseal, audit on vault-s
	$(call run,tf.sh vault-seal apply)

seal-tokens: ## (changes state) Phase 4, ansible: one seal token per node from the token role
	$(call run,ansible.sh seal-tokens)

vault-up: ## (changes state) Phase 5, make: vault-s up and unsealed, then vault-1..3 (auto-unseal), wait for a leader
	$(call run,vault-up.sh)

bootstrap: ## (changes state) Phase 6, ansible: init the cluster, three voters, platform bootstrap policies and tokens, revoke root
	$(call run,ansible.sh bootstrap)

identity-up: ## (changes state) Phase 7, make: OpenLDAP and Keycloak
	$(call run,identity-up.sh)

identity: ## (changes state) Phase 8, ansible: the four people in LDAP, the Keycloak realm, federation and clients
	$(call run,ansible.sh identity)

data-up: ## (changes state) Phase 9, make: PostgreSQL (database marigold, connection logs as jsonlog)
	$(call run,data-up.sh)

data: ## (changes state) Phase 10, ansible: schema ops, the eight tables, the change-log trigger, Vault's connection role
	$(call run,ansible.sh data)

vault-platform: ## (changes state) Phase 11, tf: audit, namespace handshake, oidc/ and jwt/, people, groups, policies, EGP, database
	$(call run,tf.sh vault-platform apply)

platform: ## (changes state) Phase 12, ansible: rotate the database root away, the console token
	$(call run,ansible.sh platform)

app-up: ## (changes state) Phase 13, make: the console (builds if missing)
	$(call run,app-up.sh)

validate: ## Phase 14, ansible: every person on both mounts, capabilities per tier, the roles, the console token
	$(call run,ansible.sh validate)

# ── Gates ─────────────────────────────────────────────────────────────────────

boundary: ## Each scoped token, person and the console may do their own job and nothing else
	$(call run,boundary-check.sh)

idempotency: ## Every Ansible phase again: changed=0 (exceptions in scripts/idempotency-allow.txt)
	$(call run,idempotency.sh)

drift: ## Read-only: every Terraform plan empty, every Ansible phase changed=0 in check mode
	$(call run,drift.sh)

secret-scan: ## Known secret values and secret-shaped patterns in state, .build/ and logs (names only)
	$(call run,secret-scan.sh)

tf-plan-all: ## Plan every Terraform root; fails if any has pending changes
	@for r in $(TF_ROOTS); do \
		[ -f terraform/$$r/versions.tf ] || { echo "$$r: not built yet"; continue; }; \
		out=$$(mktemp); code=0; ./scripts/tf.sh $$r plan -no-color >$$out 2>&1 || code=$$?; \
		case $$code in \
		0) echo "$$r: No changes." ;; \
		2) echo "$$r: CHANGES PENDING" >&2; grep -E '^  [#~+-]|Plan:' $$out >&2; rm -f $$out; exit 2 ;; \
		*) cat $$out >&2; rm -f $$out; exit $$code ;; \
		esac; rm -f $$out; \
	done

layers: ## Write .build/layers.json: which tool owns which object
	$(call run,layers.sh)

# ── Vault ─────────────────────────────────────────────────────────────────────

unseal: ## (changes state) Unseal vault-s (idempotent); the cluster then unseals itself via Transit
	$(call run,vault-unseal.sh)

vault-down: ## (changes state) Stop the cluster then vault-s (containers and volumes are kept)
	@./scripts/compose.sh vault stop 2>/dev/null || true
	@./scripts/compose.sh seal stop 2>/dev/null || true

identity-down: ## (changes state) Stop Keycloak and OpenLDAP (volumes are kept)
	@./scripts/compose.sh identity stop

data-down: ## (changes state) Stop PostgreSQL (volumes are kept)
	@./scripts/compose.sh data stop

vault-status: ## Every node: container, init, seal, HA role, Raft index, version, voters
	$(call run,vault-status.sh)

vault-stepdown: ## (changes state) Ask the active node to step down; another voter takes over
	$(call run,vault-stepdown.sh)

update: ## Is there a newer Vault Enterprise build than the pinned one? (read-only)
	$(call run,vault-update.sh)

upgrade: ## (changes state) Rolling upgrade: gate, backup, followers, leader, vault-s last, then re-pin: make upgrade VERSION=2.2.2-ent
	$(call run,vault-upgrade.sh $(VERSION))

vault-login: ## Print the export line that points your shell at a node: make vault-login NODE=vault-1 [TOKEN=ansible-platform]
	$(call run,vault-login.sh $(or $(NODE),vault-1) $(or $(TOKEN),ansible-platform))

seal-token-status: ## Each node's seal token: accessor fingerprint, TTL, accepted by vault-s
	$(call run,seal-token-status.sh)

seal-token-rotate: ## (changes state) Replace one node's seal token and recreate only that node: make seal-token-rotate NODE=vault-2
	$(call run,seal-token-rotate.sh $(NODE))

root-regen: ## (changes state) Generate a root token from the saved key, only when you ask: make root-regen CLUSTER=seal|vault
	$(call run,root-regen.sh $(or $(CLUSTER),vault))

root-revoke: ## (changes state) Revoke and delete a regenerated root token: make root-revoke CLUSTER=seal|vault
	$(call run,root-regen.sh --revoke $(or $(CLUSTER),vault))

# ── The handshakes ────────────────────────────────────────────────────────────

story-check: ## Validate config/story.json and print its digest
	@node scripts/story-check.js

people-copy-password: ## Put a person's Keycloak password on the clipboard (never printed): make people-copy-password U=sam
	$(call run,people-password.sh $(or $(U),sam))

psql: ## Operator session in PostgreSQL (database marigold; password via PGPASSFILE)
	$(call run,psql.sh)

login: ## Sam's hand: browser login through Keycloak into .build/hands/sam [HANDS=stagehand]
	$(call run,login.sh $(or $(PERSON),sam))

tier1: ## (changes state) Fist bump: identity is enough; flips a feature flag [HANDS=browser|stagehand]
	$(call run,tier.sh 1)

tier2: ## (changes state) Handshake: 1 of 3 approvers; changes a fare [HANDS=browser|stagehand]
	$(call run,tier.sh 2)

tier3: ## (changes state) Secret handshake: 2 of 3 approvers; replaces the payout account [HANDS=browser|stagehand]
	$(call run,tier.sh 3)

refusals: ## Every refused handshake (R1 to R7) with the layer that refused
	$(call run,ansible.sh refusals)

runner-start: ## (changes state) The console's hand on the Mac: its Ask buttons start make tier1..3 and refusals (make up starts it)
	$(call run,runner.sh start)

runner-stop: ## (changes state) Stop the runner (a run in progress is stopped); the console's Ask buttons go off
	$(call run,runner.sh stop)

runner-status: ## Is the runner up and answering?
	$(call run,runner.sh status)

approve: ## (changes state) Approve a held run as a person, without the console: make approve AS=alice RUN=<id>
	$(call run,approve.sh $(PERSON) $(RUN))

runs: ## List the runs in .build/runs/ [LAST=1 prints the newest run id]
	$(call run,runs.sh $(LAST))

receipt: ## A run's receipt as Markdown: make receipt RUN=<id>
	$(call run,receipt.sh $(RUN))

stage-reset: ## (changes state) Revoke the runs' credentials and kept approvals, rows back, runs cleared (CONFIRM=yes)
	$(call run,stage-reset.sh)

probe: ## (changes state, scratch namespace only) Measure control groups, OIDC, database creds; writes docs/capabilities.md
	$(call run,probe.sh)

rehearsal: ## (changes state) All three tiers and every refusal without a browser; ends with a fresh stage
	$(call run,rehearsal.sh)

show-ready: ## (changes state) Before the talk: clock-sync, up, stage-reset, checks, open the console
	$(call run,show-ready.sh)

# ── App ───────────────────────────────────────────────────────────────────────

app-build: ## (changes state) Build the console image
	$(call run,app-build.sh)

app-down: ## (changes state) Stop the app stack
	@./scripts/compose.sh app stop

app-rebuild: ## (changes state) Rebuild the console image and recreate it
	$(call run,app-build.sh)
	$(call run,app-up.sh --recreate)

open: ## Print the console, Keycloak and Vault addresses
	@bash -c '. ./scripts/common.sh && \
		echo "Console:            https://localhost:$$(vhs_conf VHS_PORT_WEB)/" && \
		echo "Keycloak:           http://localhost:$$(vhs_conf VHS_PORT_KEYCLOAK)/" && \
		echo "Vault UI (vault-1): https://localhost:$$(vhs_conf VHS_PORT_VAULT_1)/ui" && \
		echo "Vault seal:         https://localhost:$$(vhs_conf VHS_PORT_VAULT_S)"'

# ── Lifecycle ─────────────────────────────────────────────────────────────────

up: ## (changes state) Daily start (and the Lab Index's Start): clock-sync, seal, cluster, identity, data, console; builds the lab once if it never ran
	$(call run,up.sh)

down: ## (changes state) Stop app, data, identity, vault, seal; containers and volumes are kept; fails if one still runs
	$(call run,down.sh)

# ── Tests ─────────────────────────────────────────────────────────────────────

verify: ## End-to-end checks: lint, unit tests, boundary, drift, idempotency, secret-scan, rehearsal
	$(call run,verify.sh)

lint: ## Static checks, as in CI: shellcheck, terraform fmt and validate, ansible syntax, node --check
	$(call run,lint.sh)

test-unit: ## Unit tests, no stack needed: story-check, the console server
	@node --test scripts/*.test.js
	@if [ -f ui/package.json ]; then cd ui && npm test; fi

ui-test: ## The console's unit tests only
	@cd ui && npm test

# Playwright against the live stack; nothing is mocked.
E2E := cd e2e && npx playwright test

e2e-install: ## (changes state) Install Playwright and Chromium for the UI suite
	@cd e2e && npm ci --no-audit --no-fund && npx playwright install chromium

test-ui: ## Playwright: every UI journey, headless (needs make up)
	@$(E2E) --grep-invert "@shots"

test-ui-headed: ## Playwright: every UI journey in a visible browser
	@$(E2E) --grep-invert "@shots" --headed

test-ui-report: ## Open the last Playwright HTML report
	@cd e2e && npx playwright show-report

screenshots: ## Playwright: refresh docs/screenshots (desktop + phone)
	@$(E2E) --grep @shots

# ── Maintenance ───────────────────────────────────────────────────────────────

doctor: ## Explain what is wrong and which command fixes it (read-only)
	$(call run,doctor.sh)

backup: ## (changes state) Raft snapshots of vault-s and the cluster, a pg_dump of marigold, and .secrets, into backups/<timestamp>/
	$(call run,backup.sh)

clean-slate: ## (changes state) DESTRUCTIVE: remove vhs- containers and volumes, move credentials aside (CONFIRM=vhs)
	$(call run,clean-slate.sh)
