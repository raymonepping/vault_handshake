#!/usr/bin/env bash
# scripts/ansible-deps.sh (make ansible-deps): the project venv .venv/ with the
# pinned ansible-core, hvac and psycopg2 (ansible/requirements.txt), and the
# pinned collections (ansible/requirements.yml) in .venv/collections.
# Homebrew's ansible has neither hvac nor psycopg2, and a brew upgrade would
# drop anything added to it, so the lab owns its own (D16). Idempotent.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"

py=""
for c in python3.14 python3.13 python3.12; do
  if command -v "$c" >/dev/null 2>&1; then py=$(command -v "$c") && break; fi
done
[ -n "$py" ] || die "ansible-deps: Python 3.12 to 3.14 is required (brew install python@3.14)"

stamp=.venv/.requirements.sha256
want=$(cat ansible/requirements.txt ansible/requirements.yml | shasum -a 256 | cut -d' ' -f1)
if [ -x .venv/bin/ansible-playbook ] && [ -d "$VHS_ROOT/.venv/collections/ansible_collections/community/hashi_vault" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$want" ]; then
  echo "ansible-deps: .venv and collections are current ($(.venv/bin/ansible-playbook --version </dev/null 2>/dev/null | sed -n 1p))"
  exit 0
fi

[ -x .venv/bin/python ] || "$py" -m venv .venv
.venv/bin/python -m pip install --quiet --disable-pip-version-check -r ansible/requirements.txt
mkdir -p .venv/collections
.venv/bin/ansible-galaxy collection install --force -r ansible/requirements.yml -p "$VHS_ROOT/.venv/collections" </dev/null 2>&1 | cat
echo "$want" >"$stamp"
.venv/bin/python -c 'import hvac, psycopg2; print("ansible-deps: hvac", hvac.__version__ if hasattr(hvac, "__version__") else "ok", "psycopg2", psycopg2.__version__.split()[0])'
.venv/bin/ansible-playbook --version </dev/null 2>/dev/null | sed -n 1p
