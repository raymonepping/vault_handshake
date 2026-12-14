#!/usr/bin/env bash
# scripts/receipt.sh <run id> (make receipt RUN=<id>): a run's receipt as
# Markdown, from three sources that do not know each other: the run file
# (Ansible), PostgreSQL's change_log (its own record of the change) and the
# Vault audit log (issue and revoke of the lease). The console builds the
# same receipt live (prompt 07).
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"
run=${1:?Usage: receipt.sh <run id>}
[[ "$run" =~ ^hs-[0-9]{14}-[0-9a-f]{4}$ ]] || die "receipt: not a run id: $run"
f="$BUILD_DIR/runs/$run.json"
[ -s "$f" ] || die "receipt: no run $run (make runs)"
user=$(jq -r '.username // empty' "$f")
lease=$(jq -r '.lease_id // empty' "$f")
# PostgreSQL's own record: the row the trigger wrote for this run.
pg=$(podman exec -u postgres vhs-postgres psql -d marigold -Atc \
  "SELECT row_to_json(c) FROM ops.change_log c WHERE application_name = 'handshake:$run' ORDER BY id DESC LIMIT 1" 2>/dev/null || true)
# Vault's record: when the lease was issued (the response that carries it) and revoked.
issued=""
revoked=""
if [ -n "$lease" ]; then
  for n in vault-1 vault-2 vault-3; do
    podman exec "$(vault_container "$n")" cat /vault/audit/audit.log 2>/dev/null || true
  done | jq -c --arg l "$lease" 'select(.type == "response") | select((.response.secret.lease_id // "") == $l or ((.request.path // "") | endswith("leases/revoke/" + $l)))' 2>/dev/null >"$BUILD_DIR/.receipt-$run" || true
  issued=$(jq -r 'select(.response.secret.lease_id != null) | .time' "$BUILD_DIR/.receipt-$run" | sort | head -1)
  revoked=$(jq -r 'select(.request.path | test("leases/revoke/")) | .time' "$BUILD_DIR/.receipt-$run" | sort | tail -1)
  rm -f "$BUILD_DIR/.receipt-$run"
fi
lived=""
if [ -n "$issued" ] && [ -n "$revoked" ]; then
  lived=$(( $(date -ju -f '%Y-%m-%dT%H:%M:%S' "${revoked%%.*}" +%s) - $(date -ju -f '%Y-%m-%dT%H:%M:%S' "${issued%%.*}" +%s) ))
fi
col=$(jq -r --argjson t "$(jq .tier "$f")" '.tiers[] | select(.tier == $t) | .column' config/story.json)
cat <<MD
# Receipt $run

| | |
| --- | --- |
| Handshake | tier $(jq -r .tier "$f"), $(jq -r .name "$f") |
| Requested by | $(jq -r .requester "$f") (through the $(jq -r '.door // "?"' "$f") door) |
| Approved by | $(jq -r 'if .approvers then (.approvers | join(", ")) else "nobody needed: identity alone" end' "$f") |
| Credential | \`$user\` (database role $(jq -r .db_role "$f")) |
| Lived | ${lived:-?} s (Vault audit: issued ${issued:-not found}, revoked ${revoked:-not found}) |
| Change | ops.$(jq -r .table "$f").$col: $(jq -r --arg c "$col" '.before[$c] | tostring' "$f") to $(jq -r --arg c "$col" '.after[$c] | tostring' "$f") |
| PostgreSQL says | $(if [ -n "$pg" ]; then jq -r --arg c "$col" '"changed by \(.db_user) at \(.at), application_name \(.application_name), \(.old_row[$c]) to \(.new_row[$c])"' <<<"$pg"; else echo "no change_log row for this run"; fi) |
| Refused | $(jq -r 'if .refusals then (.refusals | map(.id + " " + .answer) | join("; ")) else "none tried" end' "$f") |
| Outcome | $(jq -r .status "$f") |

Joined by: the lease id (run file and Vault audit), the username and
\`application_name\` (run file and PostgreSQL). Nothing here is a secret.
MD
