#!/usr/bin/env bash
# Golden chronicle test harness.
#
# Drives the running app through agent-browser, advances a fixed number of
# sim-days on three fixed seeds, and dumps the chronicle entries falling in a
# fixed day range as "day|cls|text" lines. Determinism per seed (same seed =>
# same history, see CLAUDE.md) means these dumps should be bit-exact across
# runs and across refactors that don't change simulation behavior.
#
# Usage:
#   tests/golden/run.sh capture   # (re)generate golden files, verifying each
#                                  # seed is internally deterministic first
#   tests/golden/run.sh check     # regenerate and diff against golden files
#
# Requires: a dev server already running (see CLAUDE.md: `node server.js`),
# an agent-browser session already open, and `jq` on PATH.
set -euo pipefail

SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
BASE_URL="${ANNALS_BASE_URL:-http://localhost:8544}"
SEEDS="gold-alpha gold-beta gold-gamma gold-delta-92"
SIM_DAYS=600
DAY_MIN=80
DAY_MAX=580
# cls values found to be non-deterministic across independent runs of the
# same seed (e.g. frame-driven rather than day-driven events) are excluded
# from the dump. Empty: no non-determinism was found for these three seeds
# in the current build (see README.md).
EXCLUDE_CLS_JSON='[]'

preflight() {
  command -v agent-browser >/dev/null 2>&1 || { echo "agent-browser not found on PATH" >&2; exit 2; }
  command -v jq >/dev/null 2>&1 || { echo "jq not found on PATH" >&2; exit 2; }
}

# Loads the given seed fresh, advances SIM_DAYS deterministically, and prints
# the chronicle slice for [DAY_MIN, DAY_MAX] as "day|cls|text" lines.
dump_seed() {
  local seed="$1"
  # `open` to a URL that only differs by hash does not force a real page
  # reload (it's a same-document navigation), so the old JS execution
  # context — and any stale in-memory code — can survive across seeds.
  # `reload` guarantees a fresh script evaluation for every dump.
  agent-browser open "${BASE_URL}/#s=${seed}" >/dev/null
  agent-browser reload >/dev/null
  agent-browser wait --fn "window.ANNALS && window.ANNALS.ready === true" >/dev/null
  local result
  result="$(cat <<JS | agent-browser eval --stdin --json | jq -r '.data.result'
(function(){
  ANNALS.speed(0);
  ANNALS.simDays(${SIM_DAYS});
  var W = ANNALS.world;
  var exclude = ${EXCLUDE_CLS_JSON};
  var rows = W.chron.filter(function(e){
    return e.day >= ${DAY_MIN} && e.day <= ${DAY_MAX} && exclude.indexOf(e.cls) === -1;
  }).sort(function(a,b){ return a.day - b.day; })
    .map(function(e){ return e.day + '|' + e.cls + '|' + ANNALS.chronText(e); });
  return rows.join('\n');
})();
JS
)"
  printf '%s\n' "$result"
}

capture() {
  local seed run1 run2 lines ok
  ok=1
  for seed in $SEEDS; do
    echo "== capture: ${seed} =="
    run1="$(dump_seed "$seed")"
    run2="$(dump_seed "$seed")"
    if [ "$run1" = "$run2" ]; then
      printf '%s\n' "$run1" > "${SCRIPT_DIR}/${seed}.chron.txt"
      lines="$(printf '%s\n' "$run1" | wc -l | tr -d ' ')"
      echo "  OK: two independent runs matched (${lines} lines) -> ${seed}.chron.txt"
    else
      echo "  NG: two independent runs of ${seed} differ (non-determinism):" >&2
      diff <(printf '%s\n' "$run1") <(printf '%s\n' "$run2") >&2 || true
      ok=0
    fi
  done
  if [ "$ok" -ne 1 ]; then
    echo "capture FAILED: non-determinism detected, golden not fully (re)written for offending seeds" >&2
    exit 1
  fi
  echo "capture OK: all seeds deterministic"
}

check() {
  local seed golden actual ok
  ok=1
  for seed in $SEEDS; do
    golden="${SCRIPT_DIR}/${seed}.chron.txt"
    if [ ! -f "$golden" ]; then
      echo "  MISSING golden for ${seed} (run: $0 capture)" >&2
      ok=0
      continue
    fi
    actual="$(dump_seed "$seed")"
    if diff -q "$golden" <(printf '%s\n' "$actual") >/dev/null; then
      echo "  OK: ${seed}"
    else
      echo "  FAIL: ${seed} differs from golden:" >&2
      diff "$golden" <(printf '%s\n' "$actual") >&2 || true
      ok=0
    fi
  done
  if [ "$ok" -ne 1 ]; then
    exit 1
  fi
  echo "check OK: all seeds match golden"
}

preflight
case "${1:-}" in
  capture) capture ;;
  check) check ;;
  *) echo "Usage: $0 {capture|check}" >&2; exit 2 ;;
esac
