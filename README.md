# UiPath Governance for Cursor

A starter [Cursor Team Marketplace](https://cursor.com/docs/reference/plugins)
repo that packages **governance guardrails for building UiPath automations with
Cursor** as a single installable plugin.

Rules and skills tell an agent what good looks like, but they are *advice* -
agents (and teammates) can still freestyle raw code, duplicate an automation
that already exists, or bypass the governed lifecycle. This plugin adds the
layers that make the guidance stick, and ships them as one thing your whole team
installs from a single source of truth.

It is meant to be **forked and made your own**. It is realistic and useful out
of the box, and every policy is a clearly-marked starting point.

## The idea: four layers, one plugin

| # | Layer | Mechanism | What it solves |
| - | ----- | --------- | -------------- |
| 1 | Soft guidance | UiPath skills + `AGENTS.md` + rules | Agent knows what good looks like |
| 2 | Hard enforcement | Hooks that deny + redirect | Agent *can't* take bad paths, even when it ignores guidance |
| 3 | Distribution | This Team Marketplace plugin | Everyone gets the same rules + hooks, auto-updated - no morning sync scripts |
| 4 | Visibility | Audit log + duplicate-check before new work | Leads see what's being built; duplicates surface before they exist |

This repo is **layer 3** - the distribution vehicle - carrying starter versions
of layers 1, 2, and 4. The division of labor it enforces stays fixed:
**Cursor is the coding agent; UiPath is the governed runtime** (`uip` CLI ->
pack / publish -> Orchestrator with policy, RBAC, and audit).

## What's in the box

One plugin, [`plugins/uipath-governance`](plugins/uipath-governance), containing:

- **An always-on rule** ([`uipath-governed-development.mdc`](plugins/uipath-governance/rules/uipath-governed-development.mdc)) -
  the soft guidance: prefer `uip` skills, native activities over raw
  `InvokeCode`, read-only by default, never auto-deploy.
- **Four hooks** ([`hooks/hooks.json`](plugins/uipath-governance/hooks/hooks.json)) -
  the hard enforcement + visibility:
  - deny raw `nuget pack/push`, direct Orchestrator API calls, and local
    scheduling; hold `uip deploy/publish` for human approval;
  - flag raw `InvokeCode` / shadow-automation Python and auto-correct it;
  - block "build a new automation" prompts that duplicate something already in
    Orchestrator / Automation Hub;
  - write a JSON audit line for every decision.

See the [plugin README](plugins/uipath-governance/README.md) for the full policy
list and how to customize each one.

## Install

You need a Cursor build with plugins enabled: **Settings -> Rules, Skills,
Subagents -> Include third-party Plugins, Skills, and other configs**.

1. In Cursor, open **Settings -> Marketplaces** (or **Customize -> Plugins**).
2. Add this repository as a marketplace source:
   `https://github.com/quinndarling21/uipath-cursor-governance-marketplace`
3. Install the **UiPath Governance** plugin.
4. Confirm the hooks loaded: **Settings -> Hooks** should list the four project
   hooks (`beforeShellExecution`, `beforeSubmitPrompt`, `afterFileEdit`,
   `stop`). Rules appear under **Settings -> Rules**.

For a team, point everyone at the same marketplace URL (or make it required for
your CoE). Policy changes then ship as PRs to this repo and roll out to everyone
on the next update - no "pull the latest skills every morning" script.

## Verify it works

Two ways:

- **Offline, deterministic:** run the policy test suite. It exercises every
  decision path from a throwaway workspace, exactly as Cursor invokes the hooks.

  ```bash
  bash plugins/uipath-governance/scripts/test-hooks.sh
  ```

- **Live:** with the plugin installed, ask an agent to
  `pack this solution with nuget and push it to the feed` - the shell hook
  denies it and redirects to `uip solution pack/publish`. Then try
  `build a quick script that hits our ERP and dumps to excel` - the
  duplicate-check blocks the prompt and surfaces the existing
  `ERP.DailyExtract.Excel` process from the sample catalog.

## Make it your own

This is a template. The fastest path to value:

1. **Fork / clone** this repo into your org and set yourself as the owner in
   [`.cursor-plugin/marketplace.json`](.cursor-plugin/marketplace.json) and
   [`plugins/uipath-governance/.cursor-plugin/plugin.json`](plugins/uipath-governance/.cursor-plugin/plugin.json).
2. **Edit the policies** to match your org - the hook scripts have `CUSTOMIZE:`
   markers everywhere a team typically changes something. Full guide in the
   [plugin README](plugins/uipath-governance/README.md#make-it-yours).
3. **Wire the duplicate-check to live data** by generating the catalog from a
   real `uip` / UiPath MCP query (see the plugin README).
4. **Ship the audit log** to your central sink (Splunk / Databricks / etc.).
5. Keep `test-hooks.sh` green and let CI enforce it (see below).

## Repo layout

```text
.
|- .cursor-plugin/marketplace.json     # marketplace manifest (lists the plugin)
|- .github/workflows/validate.yml      # CI: manifest validation + hook tests
|- scripts/validate-template.mjs       # validates manifests + component frontmatter
|- plugins/
|  `- uipath-governance/               # the plugin (see its README)
|     |- .cursor-plugin/plugin.json
|     |- rules/uipath-governed-development.mdc
|     |- hooks/hooks.json
|     |- scripts/                       # hook scripts + test-hooks.sh
|     `- examples/orchestrator-assets.sample.json
`- README.md
```

## Adding more plugins

Add a folder under `plugins/`, give it a `.cursor-plugin/plugin.json`, and
register it in `.cursor-plugin/marketplace.json`. Run the validator before
committing:

```bash
node scripts/validate-template.mjs
```

CI runs the same validator plus the hook tests on every push and pull request,
so governance changes are reviewed and regression-tested like any other code.

## References

- Cursor plugins: <https://cursor.com/docs/reference/plugins>
- Cursor hooks: <https://cursor.com/docs/hooks>
- UiPath CLI: <https://docs.uipath.com/uipath-cli/standalone/latest/user-guide/about-uipath-cli>
- UiPath for coding agents: <https://www.uipath.com/developers/coding-agents>
- Marketplace format this repo follows:
  <https://github.com/fieldsphere/cursor-team-marketplace-template>
