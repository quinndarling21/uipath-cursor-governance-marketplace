#!/usr/bin/env bash
# after-file-edit.sh - Visibility + enforcement assist (afterFileEdit).
#
# Audits every agent file edit and flags "shadow automation" smells: raw
# InvokeCode in .xaml workflows, and ad-hoc automation Python. afterFileEdit
# output cannot message the agent mid-run, so a detected violation is written to
# a flag file that the `stop` hook turns into one corrective follow-up.
#
# Cursor contract for afterFileEdit:
#   stdin  = JSON { file_path, edits: [{ old_string, new_string }], ... }
#   stdout = ignored (informational hook)
set -uo pipefail

input=$(cat)
file_path=$(echo "$input" | jq -r '.file_path // empty')
new_content=$(echo "$input" | jq -r '[.edits[].new_string] | join("\n")')

log_dir=".cursor/uipath-governance"
mkdir -p "$log_dir"
printf '{"ts":"%s","hook":"afterFileEdit","file":%s}\n' \
  "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(echo "$file_path" | jq -Rs .)" \
  >> "$log_dir/audit.log"

flag="$log_dir/.pending-violation"

# CUSTOMIZE: add file globs + patterns for the anti-patterns your team cares
# about. Each case writes a corrective message the stop hook will deliver.
case "$file_path" in
  *.xaml)
    if echo "$new_content" | grep -q 'InvokeCode'; then
      echo "Edited $file_path uses raw InvokeCode. Rewrite with native UiPath activities (Object Repository selectors, built-in Excel/mail activities) - InvokeCode is unreviewable and ungoverned." > "$flag"
    fi
    ;;
  *.py)
    if echo "$new_content" | grep -Eq 'openpyxl|xlsxwriter|pyautogui|win32com|schedule\.' ; then
      echo "Edited $file_path looks like an ad-hoc automation script (Excel/UI automation in raw Python). This is the shadow-automation anti-pattern: no Orchestrator logs, no RBAC, no reuse. Rebuild it as a UiPath project ('uip agent init' / 'uip solution') so it deploys to Orchestrator." > "$flag"
    fi
    ;;
esac

exit 0
