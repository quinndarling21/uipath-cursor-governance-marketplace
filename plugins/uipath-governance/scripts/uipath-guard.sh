#!/usr/bin/env bash
# uipath-guard.sh - Hard enforcement (beforeShellExecution).
#
# Denies shell commands that bypass the governed UiPath lifecycle and redirects
# the agent onto the `uip` CLI / installed UiPath skills. Rules are advice a
# model can ignore; a hook is physics it cannot.
#
# Cursor contract for beforeShellExecution:
#   stdin  = JSON { command, cwd, ... }
#   stdout = JSON { permission: "allow"|"deny", agent_message?, user_message? }
#
# CUSTOMIZE: the four policy blocks below are worked examples. Edit the regexes,
# add blocks, or delete ones that do not apply. Keep `deny` as the primitive -
# `ask` is unreliable in current builds, and a `deny` with a good agent_message
# redirects the agent instead of dead-ending it.
set -uo pipefail

input=$(cat)
cmd=$(echo "$input" | jq -r '.command // empty')

# Audit + flag files live in the *workspace* (for plugin hooks the working
# directory is the user's project root, not the plugin install dir).
log_dir=".cursor/uipath-governance"
mkdir -p "$log_dir"
audit() {
  printf '{"ts":"%s","hook":"beforeShellExecution","decision":"%s","command":%s}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$(echo "$cmd" | jq -Rs .)" \
    >> "$log_dir/audit.log"
}

deny() {
  local agent_msg="$1" user_msg="$2"
  audit "deny"
  jq -n --arg am "$agent_msg" --arg um "$user_msg" \
    '{permission:"deny", agent_message:$am, user_message:$um}'
  exit 0
}

# 1. Raw package/publish outside `uip` (bypasses analyzer + governed feed)
if echo "$cmd" | grep -Eq '(^|[;&| ])(nuget|dotnet[[:space:]]+nuget)[[:space:]]+(pack|push)'; then
  deny \
    "Blocked by policy: raw NuGet pack/push bypasses the governed UiPath lifecycle. Use the UiPath CLI instead: 'uip solution pack' then 'uip solution publish' (run validate/analyzer first)." \
    "Hook denied a raw NuGet command - redirected agent to 'uip solution pack/publish'."
fi

# 2. Direct Orchestrator / Automation Cloud API calls (bypasses uip auth + audit)
if echo "$cmd" | grep -Eq '(curl|wget|http)[^|;]*(uipath\.com|/odata/|orchestrator_)'; then
  deny \
    "Blocked by policy: direct Orchestrator API calls are not allowed from the agent. Use the 'uip' CLI so calls stay authenticated, scoped, and audited." \
    "Hook denied a direct Orchestrator API call - redirected agent to the uip CLI."
fi

# 3. Ad-hoc scheduling on this machine (the shadow-automation anti-pattern)
if echo "$cmd" | grep -Eq '(^|[;&| ])(crontab|schtasks|launchctl[[:space:]]+(load|bootstrap))'; then
  deny \
    "Blocked by policy: do not schedule automations on individual machines. Scheduled/unattended work must run in UiPath Orchestrator (governed runtime, logs, RBAC). Scaffold a proper project ('uip agent init' or 'uip solution') and deploy to Orchestrator." \
    "Hook denied local scheduling (cron/schtasks/launchctl) - automations belong in Orchestrator."
fi

# 4. Deploy/publish/job-start requires an explicit human-approved env toggle.
# CUSTOMIZE: swap UIP_DEPLOY_APPROVED for your own approval signal if desired.
if echo "$cmd" | grep -Eq '(^|[;&| ])uip[[:space:]].*(deploy|publish|job[[:space:]]+start)' \
   && [ "${UIP_DEPLOY_APPROVED:-0}" != "1" ]; then
  deny \
    "Blocked by policy: Orchestrator deploy/publish/job-start requires explicit human approval. Ask the user to confirm; on a clear yes in this turn, re-run the command prefixed with UIP_DEPLOY_APPROVED=1." \
    "Hook held a deploy/publish for human confirmation (re-run with UIP_DEPLOY_APPROVED=1 to approve)."
fi

audit "allow"
echo '{"permission":"allow"}'
exit 0
