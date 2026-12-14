#!/usr/bin/env bash
# scripts/stage-reset.sh (make stage-reset CONFIRM=yes): the stage back to the
# start of the show (D20, ansible/stage-reset.yml). Sam's hand is kept.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"
[ "${CONFIRM:-}" = yes ] || die "stage-reset: revokes the runs' credentials, puts the rows back and clears the receipts; run with CONFIRM=yes"
exec ./scripts/ansible.sh stage-reset
