#!/usr/bin/env bash
# scripts/runs.sh [1] (make runs [LAST=1]): the runs in .build/runs/ as a
# table, newest last; with 1, only the newest run id (for scripts).
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
d="$BUILD_DIR/runs"
mapfile -t files < <(find "$d" -maxdepth 1 -name 'hs-*.json' 2>/dev/null | sort)
if [ "${1:-}" = 1 ]; then
  [ ${#files[@]} -gt 0 ] || die "runs: no runs yet"
  jq -r '.run' "${files[-1]}"
  exit 0
fi
[ ${#files[@]} -gt 0 ] || { echo "runs: no runs yet (make tier1)"; exit 0; }
printf '%-24s %-4s %-17s %-9s %-10s %s\n' RUN TIER NAME REQUESTER STATUS APPROVERS
for f in "${files[@]}"; do
  jq -r '[.run, (.tier | tostring), .name, .requester, .status, ((.approvers // []) | join(","))] | @tsv' "$f" |
    awk -F'\t' '{printf "%-24s %-4s %-17s %-9s %-10s %s\n", $1, $2, $3, $4, $5, $6}'
done
