#!/usr/bin/env bash
# scripts/rehearsal.sh (make rehearsal): the whole story without a browser,
# each answer asserted against docs/test-cases.md, a negative for every beat.
# Sam's hand comes from the stage-hand (HANDS=stagehand); approvals from
# make approve and from the console's own seat flow (scripts/console-session.sh,
# Keycloak's real form). Starts and ends with make stage-reset. Prints each
# check; never a token, password or wrapping token.
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"
export HANDS=stagehand

pass=0
fail=0
ok() {
  printf '  \033[32m✓\033[0m %s\n' "$*"
  pass=$((pass + 1))
}
bad() {
  printf '  \033[31m✗\033[0m %s\n' "$*"
  fail=$((fail + 1))
}
check() { # <message> <command...>
  local msg=$1
  shift
  if "$@" >/dev/null 2>&1; then ok "$msg"; else bad "$msg"; fi
}
ns=$(vhs_conf VHS_NAMESPACE)
web="https://localhost:$(vhs_conf VHS_PORT_WEB)"
jar="$VHS_ROOT/.secrets/hands/console-rehearsal.jar"
psqlq() { podman exec -u postgres vhs-postgres psql -d marigold -Atc "$1"; }
ghosts() { psqlq "select count(*) from pg_roles where rolname like 'v-%tier%'"; }
field() { jq -r "$2" "$BUILD_DIR/runs/$1.json"; }
newest() { # <tier> <since epoch>: the newest run of a tier started after since
  local f
  for f in $(find "$BUILD_DIR/runs" -name 'hs-*.json' 2>/dev/null | sort -r); do
    if [ "$(jq -r .tier "$f")" = "$1" ] && [ "$(date -ju -f '%Y-%m-%dT%H:%M:%SZ' "$(jq -r .at.requested "$f")" +%s)" -ge "$2" ]; then
      jq -r .run "$f"
      return 0
    fi
  done
  return 1
}
wait_status() { # <tier> <status> <since>: prints the run id once it has the status
  local r
  for _ in $(seq 1 120); do
    if r=$(newest "$1" "$3") && [ "$(field "$r" .status)" = "$2" ]; then
      echo "$r"
      return 0
    fi
    sleep 1
  done
  return 1
}
receipt_matched() { # <run>: every receipt link matched, through the console
  curl -sf --cacert "$VAULT_CACERT" -b "$jar" "$web/api/runs/$1/receipt" | jq -e '[.links[] | select(.state != "matched")] | length == 0'
}
names_other_unwrap() { # <run>: the receipt names the other unwrap. Right after the run
  # rewrote its file the console reads it through the file share about 0.8 s
  # late (404, measured), so ask for up to 5 s.
  local _
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    curl -sf --cacert "$VAULT_CACERT" -b "$jar" "$web/api/runs/$1/receipt" |
      jq -e '.interception.at and ([.links[] | select(.to == "Vault audit (the other unwrap)" and .state == "matched")] | length == 1)' >/dev/null && return 0
    sleep 0.5
  done
  return 1
}
kept_lookup() { # <run> <person>: authorizations on the run's request, with the person's kept token
  jq -nc --arg a "$(field "$1" .accessor)" '{accessor: $a}' |
    vcurl "$(cat "$VHS_ROOT/.secrets/approvals/$1/$2")" -sf --cacert "$VAULT_CACERT" -H "X-Vault-Namespace: $ns" --data @- \
      "$VAULT_ADDR/v1/sys/control-group/authorize"
}

approves() { ./scripts/approve.sh "$1" "$2" | grep -q "approved=$3"; }
refused_approve() { ! ./scripts/approve.sh "$1" "$2"; }
twice() { kept_lookup "$2" "$1" | jq -e '.data.approved == false'; }
no_kept_in_console() { # the console's own count, a few seconds after the collect
  local n
  for _ in 1 2 3 4 5; do
    n=$(curl -sf --cacert "$VAULT_CACERT" -b "$jar" "$web/api/state" | jq -r '.sources.kept_approvals')
    [ "$n" = 0 ] && return 0
    sleep 1
  done
  return 1
}

t0=$(date +%s)
vault_active
echo "stage"
check "make stage-reset: a fresh stage" env CONFIRM=yes ./scripts/stage-reset.sh
check "no tier credential alive" test "$(ghosts)" = 0
check "Sam holds a hand (stage-hand login)" ./scripts/login.sh sam
check "the presenter signs in to the console through Keycloak's form" ./scripts/console-session.sh sam "$jar"

echo "tier 1, fist bump"
since=$(date +%s)
check "make tier1 succeeds (R1 and R2 asserted inside, on PostgreSQL's text)" ./scripts/tier.sh 1
r1=$(newest 1 "$since" || true)
check "the run is done, on identity alone" test "$(field "$r1" '.status + "/" + (.approvers // [] | length | tostring)')" = "done/0"
check "the flag is on (PostgreSQL)" test "$(psqlq "select enabled from ops.feature_flags where flag='online_checkin'")" = t
check "the run recorded both refusals" test "$(field "$r1" '.refusals | map(.id) | join(",")')" = "R1,R2"
check "the generated user is gone" test "$(ghosts)" = 0
check "every receipt link matched (console)" receipt_matched "$r1"

echo "tier 2, handshake"
since=$(date +%s)
./scripts/tier.sh 2 >"$BUILD_DIR/rehearsal-tier2.log" 2>&1 &
t2=$!
r2=$(wait_status 2 held "$since" || true)
check "the request is held" test -n "$r2"
check "no PostgreSQL user while held (Q4)" test "$(ghosts)" = 0
code=$(vcurl "$(cat "$VHS_STATE/tokens/console")" -s -o /dev/null -w '%{http_code}' --cacert "$VAULT_CACERT" -H "X-Vault-Namespace: $ns" "$VAULT_ADDR/v1/database/creds/tier2-fares")
check "the console's token asking for database/creds/tier2-fares: 403 (got $code)" test "$code" = 403
out=$(./scripts/console-session.sh bob "$jar" "/api/seats/$r2/alice/login" 2>&1 || true)
check "Bob at Alice's seat: the console sends nothing to Vault" grep -q "nothing was sent to Vault" <<<"$out"
check "Sam approving his own request: refused (make approve)" refused_approve sam "$r2"
out=$(./scripts/console-session.sh alice "$jar" "/api/seats/$r2/alice/login" 2>&1 || true)
check "Alice at her seat through Keycloak: Vault 200, approved=true" grep -q "Vault: 200, approved=true" <<<"$out"
wait "$t2" && rc=0 || rc=$?
check "make tier2 succeeds after the quorum" test "$rc" = 0
check "the run is done, approved by alice" test "$(field "$r2" '.status + "/" + (.approvers | join(","))')" = "done/alice"
check "the fare is 13.75 (PostgreSQL)" test "$(psqlq "select price_eur from ops.fares where route='HARBOUR-ISLAND'")" = 13.75
check "the console revoked Alice's kept token after the collect" no_kept_in_console
check "every receipt link matched (console)" receipt_matched "$r2"

echo "tier 3, secret handshake"
since=$(date +%s)
./scripts/tier.sh 3 >"$BUILD_DIR/rehearsal-tier3.log" 2>&1 &
t3=$!
r3=$(wait_status 3 held "$since" || true)
check "the request is held" test -n "$r3"
check "Alice approves: 1 of 2, still held" approves alice "$r3" false
check "Alice again with the same token (double approval): counted once, still held" twice alice "$r3"
sleep 3
check "still held after one approval, no user yet" test "$(field "$r3" .status)/$(ghosts)" = "held/0"
check "Bob approves: quorum" approves bob "$r3" true
wait "$t3" && rc=0 || rc=$?
check "make tier3 succeeds after two approvals" test "$rc" = 0
check "the run is done, approved by alice and bob" test "$(field "$r3" '.status + "/" + (.approvers | sort | join(","))')" = "done/alice,bob"
check "the payout account is replaced (PostgreSQL)" test "$(psqlq "select account from ops.payout_accounts")" = "XX00 LAB0 0000 0000 02"
check "the kept approver tokens were revoked by the run" test ! -d "$VHS_ROOT/.secrets/approvals/$r3"
check "every receipt link matched (console)" receipt_matched "$r3"

echo "tier 2, intercepted"
# Someone else collects Sam's approved handshake first (the R6c bearer
# property; VHS_REHEARSE_INTERCEPTION makes the role do it, rehearsal only).
# The run must notice, revoke every lease on the tier's path and say so.
since=$(date +%s)
VHS_REHEARSE_INTERCEPTION=1 ./scripts/tier.sh 2 >"$BUILD_DIR/rehearsal-intercepted.log" 2>&1 &
ti=$!
ri=$(wait_status 2 held "$since" || true)
check "the request is held" test -n "$ri"
check "Alice approves: quorum" approves alice "$ri" true
wait "$ti" && rc=0 || rc=$?
check "make tier2 fails loudly: INTERCEPTED" bash -c "test $rc != 0 && grep -q INTERCEPTED '$BUILD_DIR/rehearsal-intercepted.log'"
check "the run file says intercepted" test "$(field "$ri" .status)" = intercepted
check "the other credential is gone: no tier user alive (revoke-prefix)" test "$(ghosts)" = 0
check "the fare did not change (13.75)" test "$(psqlq "select price_eur from ops.fares where route='HARBOUR-ISLAND'")" = 13.75
check "the receipt names the other unwrap (console)" names_other_unwrap "$ri"

echo "refusals"
check "make refusals: R3, R4, R5, R6a, R6b, R6c, R7 as measured" ./scripts/ansible.sh refusals
rf=$(find "$BUILD_DIR/runs" -name 'rf-*.json' | sort | tail -1)
check "the record names every refusal and its layer" test "$(jq -r '.refusals | map(.id + ":" + .layer) | join(" ")' "$rf")" = "R3:vault-policy R4:missing-approval R6a:vault-wrapping R6b:vault-policy R6c:none: possession R5:egp R7:vault-policy"
echo "  - a request past its TTL is not rehearsed: the quorum TTL is 10 minutes; probe P59 to P61 measured it with a 20 s TTL"

echo "end"
check "no tier credential alive" test "$(ghosts)" = 0
check "make stage-reset: the stage as the show starts it" env CONFIRM=yes ./scripts/stage-reset.sh
check "the rows are back" test "$(psqlq "select price_eur from ops.fares where route='HARBOUR-ISLAND'")" = 12.50
curl -s --cacert "$VAULT_CACERT" -b "$jar" -X POST -H "Origin: $web" -o /dev/null "$web/api/auth/logout" || true
rm -f "$jar"
# The stage-hand hand goes too: the show's first make tier opens the browser.
check "the rehearsal's stage-hand hand is revoked and forgotten" ./scripts/login.sh --forget sam

echo
echo "rehearsal: $pass passed, $fail failed in $(($(date +%s) - t0))s"
[ "$fail" -eq 0 ]
