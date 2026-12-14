#!/usr/bin/env bash
# scripts/layers.sh (make layers): which tool owns which object, from what
# each tool actually holds: Terraform's state lists, the Ansible phases, the
# compose stacks. Writes .build/layers.json (non-secret; the console's Layers
# page reads it). Read-only towards Vault.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"
mkdir -p "$BUILD_DIR"
tf_json='{}'
for r in vault-seal vault-platform; do
  st=".secrets/terraform/$r/terraform.tfstate"
  [ -s "$st" ] || continue
  tf_json=$(jq --arg r "$r" --slurpfile s "$st" \
    '. + {($r): [$s[0].resources[] | select(.mode == "managed") | .type + "." + .name + (if (.instances | length) > 1 then "[" + ((.instances | length) | tostring) + "]" else "" end)]}' <<<"$tf_json")
done
jq -n --argjson tf "$tf_json" \
  --argjson ansible "$(phases ansible | jq -R . | jq -s .)" \
  --argjson make "$(phases make | jq -R . | jq -s .)" \
  --argjson stacks '["seal","vault","identity","data","app"]' \
  --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  '{at: $at, split: "Terraform builds the house. Ansible decorates it. Vault keeps the keys. Make is the front door.",
    terraform: $tf, ansible: $ansible, make: $make, compose: $stacks,
    vault: ["every decision: policy, quorum, EGP, credential, audit record"]}' >"$BUILD_DIR/layers.json"
echo "layers: .build/layers.json ($(jq '[.terraform[] | length] | add // 0' "$BUILD_DIR/layers.json") Terraform resources, $(jq '.ansible | length' "$BUILD_DIR/layers.json") Ansible phases)"
