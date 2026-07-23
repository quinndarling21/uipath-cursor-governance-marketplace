# uipath-governance

Governance guardrails for building UiPath automations with Cursor. One
always-on rule (soft guidance) plus four hooks (hard enforcement + visibility)
that keep agents and teammates on the governed `uip` lifecycle.

Everything here is a **starting point**. The hook scripts are short, readable
shell/Python and carry `CUSTOMIZE:` markers wherever a team usually edits.

## What it enforces

### Rule (always applied)

[`rules/uipath-governed-development.mdc`](rules/uipath-governed-development.mdc)
- prefer `uip` skills over ad-hoc CLI, native activities over raw `InvokeCode`,
read-only by default, no auto-deploy, no local scheduling, plan before
high-blast-radius changes, git safety. It is the soft twin of the hooks below,
so guidance and enforcement say the same thing.

### Hooks

| Hook | Event | Policy |
| ---- | ----- | ------ |
| [`uipath-guard.sh`](scripts/uipath-guard.sh) | `beforeShellExecution` | Denies raw `nuget pack/push` (bypasses analyzer + governed feed), direct Orchestrator API calls (`curl`/`wget` to `uipath.com`/`/odata/`), and local scheduling (`crontab`/`schtasks`/`launchctl`). Holds `uip ... deploy/publish/job start` until a human approves via `UIP_DEPLOY_APPROVED=1`. Every deny returns an `agent_message` that redirects to the correct `uip` path. |
| [`check-duplicates.py`](scripts/check-duplicates.py) | `beforeSubmitPrompt` | Classifies "build an automation" prompts, searches the Orchestrator / Automation Hub catalog, and blocks the prompt with a list of existing assets on a match. Resubmit with `[checked-hub]` to proceed (overrides are logged). |
| [`after-file-edit.sh`](scripts/after-file-edit.sh) | `afterFileEdit` | Flags raw `InvokeCode` in `.xaml` and shadow-automation Python (`openpyxl`/`xlsxwriter`/`pyautogui`/`win32com`/`schedule`). Writes a violation flag file (see the `stop` hook) and audits every edit. |
| [`stop-followup.sh`](scripts/stop-followup.sh) | `stop` | Turns a flagged violation into one automatic corrective follow-up: "rewrite with native activities / rebuild as a UiPath project." `loop_limit: 1` keeps it to a single nudge. |

## How it works

- **Working directory.** For plugin hooks, Cursor runs the command with the
  working directory set to the **user's workspace root**. That is why the
  scripts write their audit log and violation flag to
  `<workspace>/.cursor/uipath-governance/` - they land in the project the agent
  is actually working in.
- **Script paths.** `hooks/hooks.json` references scripts through
  `${CURSOR_PLUGIN_ROOT}`, which resolves to this plugin's install directory
  (paths relative to the workspace would not find the scripts). The duplicate
  check also receives `${CURSOR_PLUGIN_ROOT}` as an argument so it can locate its
  sample catalog.
- **Audit trail.** Every decision appends a JSON line to
  `<workspace>/.cursor/uipath-governance/audit.log`:

  ```bash
  cat .cursor/uipath-governance/audit.log | jq .
  ```

- **Duplicate catalog resolution** (first match wins):
  1. `<workspace>/.cursor/uipath-governance/orchestrator-assets.json` - your
     real inventory, if present.
  2. [`examples/orchestrator-assets.sample.json`](examples/orchestrator-assets.sample.json) -
     the shipped sample, so the hook works out of the box.
  3. none found -> allow.

## Make it yours

Grep for `CUSTOMIZE:` to find every intended edit point. The common ones:

- **Change what's denied.** Edit the regexes in
  [`uipath-guard.sh`](scripts/uipath-guard.sh), add new policy blocks, or remove
  ones that do not fit. Keep `permission: "deny"` as the primitive; `ask` is
  unreliable in current builds. Pair every deny with an `agent_message` so the
  agent self-corrects instead of dead-ending.
- **Change the deploy approval signal.** `UIP_DEPLOY_APPROVED=1` is a simple
  in-band toggle; swap it for whatever your team prefers.
- **Tune duplicate detection.** In [`check-duplicates.py`](scripts/check-duplicates.py),
  edit `BUILD_VERBS` / `AUTOMATION_NOUNS` (how build requests are recognized),
  `MATCH_THRESHOLD` (sensitivity), and `OVERRIDE_TOKEN` (the escape hatch).
- **Go live with real inventory.** Replace the sample catalog by writing
  `<workspace>/.cursor/uipath-governance/orchestrator-assets.json` from a live
  `uip` / UiPath MCP query (Orchestrator processes + Automation Hub ideas). The
  hook logic does not change - only the data source. Keep the shape:
  `{ "processes": [...], "automation_hub_ideas": [...] }` with `name`,
  `description`, `tags`, `owner`, `status`.
- **Flag more anti-patterns.** Add file globs / patterns to
  [`after-file-edit.sh`](scripts/after-file-edit.sh).
- **Ship the audit log.** Point `.cursor/uipath-governance/audit.log` at your
  central sink (Splunk / Databricks / etc.) so leads can answer "who is building
  what, and what got blocked."

## Hook-authoring notes (learned the hard way)

- `deny` + `agent_message` is the reliable enforcement primitive. Avoid `ask`.
- `afterFileEdit` and `beforeSubmitPrompt` cannot message the agent mid-run -
  hence the flag-file + `stop` follow-up pattern for corrections.
- `stop` can inject a follow-up; `sessionEnd` cannot (the agent is already
  gone), so use `sessionEnd` for audit only.
- Reference scripts with `${CURSOR_PLUGIN_ROOT}`, not workspace-relative paths.

## Test

```bash
bash scripts/test-hooks.sh
```

Runs all four hooks against synthetic payloads from a throwaway temp workspace -
the same way Cursor invokes them - and asserts every decision path. This is
wired into CI ([`.github/workflows/validate.yml`](../../.github/workflows/validate.yml)),
so policy changes are regression-tested on every PR.

## Requirements

- `jq` and `python3` available on the machine running the hooks (both are
  standard on macOS/Linux dev setups and GitHub Actions runners).
- The installed UiPath CLI (`uip`) for the governed lifecycle the hooks redirect
  to. See <https://docs.uipath.com/uipath-cli/standalone/latest/user-guide/about-uipath-cli>.
