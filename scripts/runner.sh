#!/usr/bin/env bash
# scripts/runner.sh start|stop|status (make runner-start, runner-stop,
# runner-status; make up starts it, make down stops it): the console's hand on
# the Mac, scripts/runner.js. Its pid lives in .build/run/runner/runner.pid; a
# pid is trusted only while its command line is still this runner (macOS
# reuses pids).
set -euo pipefail
umask 077 # pid, log and token are private to this user
# shellcheck source=scripts/common.sh
source "$(dirname -- "$0")/common.sh"
cd "$VHS_ROOT"
RUN=$BUILD_DIR/run/runner
PID=$RUN/runner.pid
LOG=$RUN/runner.log
port=$(vhs_conf VHS_PORT_RUNNER)

ours() { # ours <pid>: is it this project's runner?
  local cmd
  cmd=$(/bin/ps -p "$1" -o command= 2>/dev/null) || return 1
  [[ $cmd == *"$VHS_ROOT/scripts/runner.js"* ]]
}
running_pid() {
  [[ -f $PID ]] || return 1
  local pid
  pid=$(cat "$PID")
  if ours "$pid"; then
    echo "$pid"
    return 0
  fi
  rm -f "$PID" # stale: the process is gone or is someone else's now
  return 1
}
healthy() { curl -sf --max-time 2 "http://127.0.0.1:$port/healthz" >/dev/null; }

case "${1:-}" in
start)
  if pid=$(running_pid) && healthy; then
    echo "runner: already running (pid $pid, 127.0.0.1:$port)"
    exit 0
  fi
  healthy && die "runner: port $port answers but is not this runner; stop that first"
  mkdir -p "$RUN" && chmod 700 "$RUN"
  VHS_PORT_RUNNER=$port VHS_QUORUM_TTL=$(vhs_conf VHS_QUORUM_TTL) nohup node "$VHS_ROOT/scripts/runner.js" >>"$LOG" 2>&1 </dev/null &
  echo $! >"$PID"
  for _ in $(seq 100); do
    healthy && break
    ours "$(cat "$PID")" || break
    sleep 0.1
  done
  healthy || {
    tail -5 "$LOG" >&2
    die "runner: did not start; see $LOG"
  }
  echo "runner: running (pid $(cat "$PID"), 127.0.0.1:$port); the console's Ask buttons work"
  ;;
stop)
  pid=$(running_pid) || {
    echo "runner: not running"
    exit 0
  }
  kill -TERM "$pid"
  for _ in $(seq 100); do
    ours "$pid" || break
    sleep 0.1
  done
  ours "$pid" && die "runner: still running after 10 s (pid $pid); not killing it blindly"
  rm -f "$PID"
  echo "runner: stopped"
  ;;
status)
  if pid=$(running_pid); then
    healthy || die "runner: pid $pid, not answering"
    echo "runner: running (pid $pid, 127.0.0.1:$port, healthy)"
  else
    echo "runner: not running (make runner-start)"
    exit 3
  fi
  ;;
*)
  echo "usage: $0 start|stop|status" >&2
  exit 64
  ;;
esac
