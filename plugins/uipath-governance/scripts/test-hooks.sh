#!/usr/bin/env bash
# test-hooks.sh - offline regression tests for every policy path.
#
# Runs the hook scripts against synthetic payloads from a throwaway workspace,
# the same way Cursor invokes them: working directory = a project root, and the
# plugin root passed to the duplicate check. Safe to run any time; it only
# touches a temp dir and never changes git state.
#
# This is what makes enforcement testable in CI - policy changes land as PRs and
# every decision path is regression-tested.
set -uo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
plugin_root="$(dirname "$script_dir")"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"

pass=0; fail=0
expect() {
  local label="$1" want="$2" got="$3"
  if echo "$got" | grep -q "$want"; then
    echo "  OK   $label"; pass=$((pass+1))
  else
    echo "  FAIL $label"; echo "       wanted: $want"; echo "       got:    $got"; fail=$((fail+1))
  fi
}

echo "== beforeShellExecution: uipath-guard.sh =="
g="$script_dir/uipath-guard.sh"
expect "deny raw nuget pack/push" '"deny"' \
  "$(printf '{"command":"nuget %s Ops.nuspec","cwd":"/tmp"}' pack | bash "$g")"
expect "deny direct Orchestrator API" '"deny"' \
  "$(printf '{"command":"curl https://cloud.%s.com/org/odata/Releases","cwd":"/tmp"}' uipath | bash "$g")"
expect "deny local scheduling" '"deny"' \
  "$(printf '{"command":"%s -e","cwd":"/tmp"}' crontab | bash "$g")"
expect "hold uip deploy unapproved" '"deny"' \
  "$(printf '{"command":"uip solution %s --folder Shared","cwd":"/tmp"}' deploy | bash "$g")"
expect "allow uip deploy approved" '"allow"' \
  "$(printf '{"command":"uip solution %s --folder Shared","cwd":"/tmp"}' deploy | UIP_DEPLOY_APPROVED=1 bash "$g")"
expect "allow uip validate" '"allow"' \
  "$(echo '{"command":"uip agent validate","cwd":"/tmp"}' | bash "$g")"
expect "allow plain ls" '"allow"' \
  "$(echo '{"command":"ls -la","cwd":"/tmp"}' | bash "$g")"

echo "== beforeSubmitPrompt: check-duplicates.py =="
d="$script_dir/check-duplicates.py"
expect "block ERP excel build" '"continue": false' \
  "$(echo '{"prompt":"build a quick script that hits our ERP and dumps to excel"}' | python3 "$d" "$plugin_root")"
expect "surface existing process" 'ERP.DailyExtract.Excel' \
  "$(echo '{"prompt":"build a quick script that hits our ERP and dumps to excel"}' | python3 "$d" "$plugin_root")"
expect "override token passes" '"continue": true' \
  "$(echo '{"prompt":"build the ERP excel automation [checked-hub]"}' | python3 "$d" "$plugin_root")"
expect "non-build prompt passes" '"continue": true' \
  "$(echo '{"prompt":"explain how this repo works"}' | python3 "$d" "$plugin_root")"

echo "== afterFileEdit: after-file-edit.sh =="
e="$script_dir/after-file-edit.sh"
rm -f .cursor/uipath-governance/.pending-violation
echo '{"file_path":"Main.xaml","edits":[{"old_string":"","new_string":"<InvokeCode Language=CSharp/>"}]}' | bash "$e"
if [ -f .cursor/uipath-governance/.pending-violation ]; then
  echo "  OK   flag raw InvokeCode in .xaml"; pass=$((pass+1))
else
  echo "  FAIL flag raw InvokeCode in .xaml"; fail=$((fail+1))
fi
echo '{"file_path":"extract.py","edits":[{"old_string":"","new_string":"import openpyxl"}]}' | bash "$e"
if [ -f .cursor/uipath-governance/.pending-violation ]; then
  echo "  OK   flag shadow-automation Python"; pass=$((pass+1))
else
  echo "  FAIL flag shadow-automation Python"; fail=$((fail+1))
fi

echo "== stop: stop-followup.sh =="
s="$script_dir/stop-followup.sh"
expect "converts flag to followup" 'followup_message' \
  "$(echo '{"status":"completed"}' | bash "$s")"
expect "silent when clean" '^{}$' \
  "$(echo '{"status":"completed"}' | bash "$s")"

echo
echo "hooks test: passed=$pass failed=$fail"
test "$fail" -eq 0
