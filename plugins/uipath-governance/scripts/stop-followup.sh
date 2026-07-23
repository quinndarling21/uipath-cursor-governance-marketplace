#!/usr/bin/env bash
# stop-followup.sh - Enforcement assist (stop).
#
# When after-file-edit.sh flagged a violation during the run, auto-submit one
# corrective follow-up so the agent fixes its own drift. `loop_limit: 1` in
# hooks.json keeps this to a single follow-up per run.
#
# Cursor contract for stop:
#   stdin  = JSON { status, ... }
#   stdout = JSON {} | { followup_message: str }
set -uo pipefail

cat > /dev/null  # consume stdin

log_dir=".cursor/uipath-governance"
flag="$log_dir/.pending-violation"
if [ -f "$flag" ]; then
  msg=$(cat "$flag")
  rm -f "$flag"
  printf '{"ts":"%s","hook":"stop","action":"followup"}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$log_dir/audit.log"
  jq -n --arg m "POLICY FOLLOW-UP (automated): $msg" '{followup_message:$m}'
else
  echo '{}'
fi
exit 0
