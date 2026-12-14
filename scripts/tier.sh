#!/usr/bin/env bash
# scripts/tier.sh <1|2|3> (make tier1 / tier2 / tier3 [AS=sam] [HANDS=...]):
# make sure the requester holds a hand (scripts/login.sh), then let Ansible
# reach out with it. A held tier waits for its approvers: approve in the
# console, or make approve AS=<person> RUN=<id> in another terminal.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"
tier=${1:?Usage: tier.sh <1|2|3>}
case "$tier" in
1) playbook=tier1_fist_bump ;;
2) playbook=tier2_handshake ;;
3) playbook=tier3_secret_handshake ;;
*) die "tier: no tier $tier (1, 2 or 3)" ;;
esac
person=${AS:-$(jq -r '.requester' config/story.json)}
./scripts/login.sh "$person"
exec ./scripts/ansible.sh "$playbook" -e "requester=$person"
