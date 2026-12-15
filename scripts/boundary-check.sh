#!/usr/bin/env bash
# scripts/boundary-check.sh (make boundary): prove the Terraform/Ansible
# boundary Vault enforces (golden_ticket's format). Each scoped token asks
# sys/capabilities-self what it may do on paths it must and must not touch.
# Never prints a token. Rows: token|vault|path|allow:cap or deny:cap.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"

checks=(
  # vault-s (prompt 02)
  "tf-seal|seal|sys/mounts/transit|allow:create"
  "tf-seal|seal|auth/token/roles/autounseal|allow:update"
  "tf-seal|seal|sys/audit/file|allow:sudo"
  "tf-seal|seal|auth/token/create/autounseal|deny:update"
  "tf-seal|seal|sys/policies/acl/vhs-tf-seal|deny:update"
  "ansible-seal|seal|auth/token/create/autounseal|allow:update"
  "ansible-seal|seal|auth/token/roles/autounseal|deny:update"
  "ansible-seal|seal|sys/policies/acl/autounseal|deny:update"
  "ansible-seal|seal|sys/mounts/transit|deny:create"
  "ansible-seal|seal|sys/policies/acl/vhs-ansible-seal|deny:update"
  # the cluster: tool tokens (prompt 02). A root-namespace token reaches
  # namespace handshake through handshake/ paths.
  "tf-platform|vault|sys/namespaces/handshake|allow:create"
  "tf-platform|vault|sys/audit/file|allow:sudo"
  "tf-platform|vault|sys/config/control-group|allow:update"
  "tf-platform|vault|sys/config/auditing/request-headers/x-handshake-run|allow:sudo"
  "tf-platform|vault|handshake/sys/mounts/database|allow:create"
  "tf-platform|vault|handshake/sys/auth/oidc|allow:sudo"
  "tf-platform|vault|handshake/sys/auth/jwt|allow:sudo"
  "tf-platform|vault|handshake/auth/jwt/role/person|allow:update"
  "tf-platform|vault|handshake/database/roles/tier3-payout|allow:update"
  "tf-platform|vault|handshake/sys/policies/acl/hs-requester|allow:update"
  "tf-platform|vault|handshake/sys/policies/egp/hs-no-self-approval|allow:update"
  "tf-platform|vault|handshake/identity/group|allow:update"
  "tf-platform|vault|handshake/identity/entity-alias|allow:update"
  "tf-platform|vault|handshake/database/creds/tier3-payout|deny:read"
  "tf-platform|vault|handshake/database/rotate-root/marigold|deny:update"
  "tf-platform|vault|handshake/auth/token/create/hs-console|deny:update"
  "tf-platform|vault|sys/control-group/authorize|deny:update"
  "tf-platform|vault|handshake/sys/control-group/authorize|deny:update"
  "tf-platform|vault|handshake/sys/leases/revoke|deny:update"
  "tf-platform|vault|sys/policies/acl/vhs-tf-platform|deny:update"
  "ansible-platform|vault|handshake/database/rotate-root/marigold|allow:update"
  "ansible-platform|vault|handshake/auth/token/create/hs-console|allow:update"
  "ansible-platform|vault|handshake/sys/leases/revoke-prefix/database/creds/tier3-payout|allow:update"
  "ansible-platform|vault|sys/generate-root/attempt|allow:update"
  "ansible-platform|vault|handshake/database/creds/tier1-flags|deny:read"
  "ansible-platform|vault|handshake/database/creds/observer|deny:read"
  "ansible-platform|vault|handshake/sys/control-group/authorize|deny:update"
  "ansible-platform|vault|handshake/sys/wrapping/unwrap|deny:update"
  "ansible-platform|vault|handshake/sys/mounts/database|deny:create"
  "ansible-platform|vault|handshake/sys/policies/acl/hs-requester|deny:update"
  "ansible-platform|vault|handshake/sys/policies/egp/hs-no-self-approval|deny:update"
  "ansible-platform|vault|sys/policies/acl/vhs-ansible-platform|deny:update"
)

fails=0
checked=0
skipped=0
for check in "${checks[@]}"; do
  IFS='|' read -r name cluster path expect <<<"$check"
  file="$VHS_STATE/tokens/$name"
  if [ ! -s "$file" ]; then
    skipped=$((skipped + 1))
    continue
  fi
  if [ "$cluster" = seal ]; then vault_node vault-s; else vault_cluster; fi
  caps=$(vcurl "$(cat "$file")" -sS --cacert "$VAULT_CACERT" \
    -X POST -d "{\"paths\":[\"$path\"]}" "$VAULT_ADDR/v1/sys/capabilities-self" |
    jq -r --arg p "$path" 'if .errors then "ERROR" else ((.data // .)[$p] // [] | join(",")) end')
  mode=${expect%%:*}
  cap=${expect#*:}
  if [ "$caps" = ERROR ]; then
    # A refused question proves nothing, also not a deny.
    printf '  \033[31mFAIL\033[0m %-17s %-5s %-6s %s (capabilities-self refused)\n' "${who:-$name}" "$mode" "$cap" "$path"
    fails=$((fails + 1))
    checked=$((checked + 1))
    continue
  fi
  has=no
  [[ ",$caps," == *",$cap,"* || ",$caps," == *",root,"* ]] && has=yes
  if { [ "$mode" = allow ] && [ "$has" = yes ]; } || { [ "$mode" = deny ] && [ "$has" = no ]; }; then
    printf '  \033[32mok\033[0m   %-17s %-5s %-6s %s\n' "$name" "$mode" "$cap" "$path"
  else
    printf '  \033[31mFAIL\033[0m %-17s %-5s %-6s %s (has: %s)\n' "$name" "$mode" "$cap" "$path" "${caps:-none}"
    fails=$((fails + 1))
  fi
  checked=$((checked + 1))
done
# ── People and the console in namespace handshake (prompt 05) ────────────
# who|path|allow:cap or deny:cap. A person logs in through jwt/ with their own
# Keycloak password (person_login, the stage-hand client); console is a token
# file. Paths are relative to the namespace. Login tokens are revoked after
# the check. A capability is not a quorum: the tiers' Control Groups and the
# EGP are proven by make rehearsal with real requests.
ns=$(vhs_conf VHS_NAMESPACE)
people_checks=(
  "sam|database/creds/tier1-flags|allow:read"
  "sam|database/creds/tier2-fares|allow:read"
  "sam|database/creds/tier3-payout|allow:read"
  "sam|database/creds/observer|deny:read"
  "sam|sys/control-group/authorize|deny:update"
  "sam|sys/leases/revoke-prefix/database/creds/tier3-payout|allow:update"
  "alice|sys/leases/revoke-prefix/database/creds/tier3-payout|deny:update"
  "sam|database/roles/tier1-flags|deny:update"
  "sam|sys/policies/acl/hs-requester|deny:update"
  "alice|sys/control-group/authorize|allow:update"
  "alice|sys/control-group/request|allow:update"
  "alice|database/creds/tier1-flags|deny:read"
  "alice|database/creds/tier2-fares|deny:read"
  "alice|database/creds/tier3-payout|deny:read"
  "bob|sys/control-group/authorize|allow:update"
  "bob|database/creds/tier3-payout|deny:read"
  "carol|database/creds/tier2-fares|allow:read"
  "carol|sys/control-group/authorize|allow:update"
  "carol|database/creds/observer|deny:read"
  "console|database/creds/observer|allow:read"
  "console|sys/control-group/request|allow:update"
  "console|sys/leases/lookup|allow:update"
  "console|database/creds/tier1-flags|deny:read"
  "console|database/creds/tier2-fares|deny:read"
  "console|database/creds/tier3-payout|deny:read"
  "console|sys/control-group/authorize|deny:update"
  "console|sys/wrapping/unwrap|deny:update"
  "console|sys/leases/revoke|deny:update"
  "console|sys/policies/acl/hs-console|deny:update"
)
vault_cluster
for check in "${people_checks[@]}"; do
  IFS='|' read -r who path expect <<<"$check"
  revoke=false
  case "$who" in
  console)
    file="$VHS_STATE/tokens/$who"
    if [ ! -s "$file" ]; then skipped=$((skipped + 1)); continue; fi
    tok=$(cat "$file")
    ;;
  *)
    if [ ! -s "$VHS_ROOT/.secrets/identity/users/$who" ]; then skipped=$((skipped + 1)); continue; fi
    person_login "$who" || { fails=$((fails + 1)); checked=$((checked + 1)); continue; }
    tok=$VAULT_TOKEN
    unset VAULT_TOKEN
    revoke=true
    ;;
  esac
  caps=$(vcurl "$tok" -sS --cacert "$VAULT_CACERT" -H "X-Vault-Namespace: $ns" \
    -X POST -d "{\"paths\":[\"$path\"]}" "$VAULT_ADDR/v1/sys/capabilities-self" |
    jq -r --arg p "$path" 'if .errors then "ERROR" else ((.data // .)[$p] // [] | join(",")) end')
  [ "$revoke" = false ] || vcurl "$tok" -sS -o /dev/null --cacert "$VAULT_CACERT" -H "X-Vault-Namespace: $ns" \
    -X POST "$VAULT_ADDR/v1/auth/token/revoke-self" || true
  unset tok
  mode=${expect%%:*}
  cap=${expect#*:}
  if [ "$caps" = ERROR ]; then
    # A refused question proves nothing, also not a deny.
    printf '  \033[31mFAIL\033[0m %-17s %-5s %-6s %s (capabilities-self refused)\n' "${who:-$name}" "$mode" "$cap" "$path"
    fails=$((fails + 1))
    checked=$((checked + 1))
    continue
  fi
  has=no
  [[ ",$caps," == *",$cap,"* || ",$caps," == *",root,"* ]] && has=yes
  if { [ "$mode" = allow ] && [ "$has" = yes ]; } || { [ "$mode" = deny ] && [ "$has" = no ]; }; then
    printf '  \033[32mok\033[0m   %-17s %-5s %-6s %s\n' "$who" "$mode" "$cap" "$path"
  else
    printf '  \033[31mFAIL\033[0m %-17s %-5s %-6s %s (has: %s)\n' "$who" "$mode" "$cap" "$path" "${caps:-none}"
    fails=$((fails + 1))
  fi
  checked=$((checked + 1))
done
mkdir -p "$BUILD_DIR/gates"
jq -n --arg result "$([ "$fails" -eq 0 ] && echo pass || echo fail)" --argjson checked "$checked" \
  --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{gate: "boundary", result: $result, checks: $checked, at: $at}' >"$BUILD_DIR/gates/boundary.json"
[ "$fails" -eq 0 ] || die "$fails boundary check(s) failed."
[ "$checked" -gt 0 ] || die "no scoped token found: run make lab"
note=""
[ "$skipped" -eq 0 ] || note=", $skipped skipped: token not issued yet"
info "Token boundary holds ($checked checks$note)"
