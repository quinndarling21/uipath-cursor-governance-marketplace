#!/usr/bin/env python3
"""check-duplicates.py - Visibility layer (beforeSubmitPrompt).

If a prompt looks like a request to BUILD a new automation, search the
Orchestrator / Automation Hub catalog for existing assets. On a strong match,
block the submission and show the user what already exists. The duplicate
conversation then happens *before* any code is written. The user proceeds by
adding the override token to the prompt.

Catalog resolution (first match wins):
  1. <workspace>/.cursor/uipath-governance/orchestrator-assets.json
     -> your real inventory. CUSTOMIZE: generate this file from a live
        Orchestrator / Automation Hub query via `uip` / the UiPath MCP so the
        check runs against real data. The hook logic does not change - only the
        data source does.
  2. <plugin>/examples/orchestrator-assets.sample.json
     -> shipped sample so the hook is useful out of the box. The plugin root is
        passed as argv[1] from hooks.json.
  3. no catalog found -> allow.

Cursor contract for beforeSubmitPrompt:
  stdin  = JSON { prompt, ... }
  stdout = JSON { continue: bool, user_message?: str }
"""

import json
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

# CUSTOMIZE: tune these vocabularies to how your team phrases build requests.
BUILD_VERBS = {"build", "create", "make", "write", "scaffold", "develop", "automate", "spin"}
AUTOMATION_NOUNS = {"automation", "bot", "script", "workflow", "process", "job", "rpa", "pipeline", "extract", "sync", "report"}

# CUSTOMIZE: the escape-hatch phrase. Overrides are logged, so governance keeps
# a record of who bypassed the check and when.
OVERRIDE_TOKEN = "[checked-hub]"

# CUSTOMIZE: how many overlapping keywords count as a "match". Lower = stricter.
MATCH_THRESHOLD = 2

STOPWORDS = BUILD_VERBS | AUTOMATION_NOUNS | {
    "a", "an", "the", "that", "this", "our", "my", "to", "for", "and", "or",
    "quick", "simple", "new", "it", "up", "us", "into", "from", "with", "of",
    "in", "on", "hits", "dumps", "using", "please", "can", "you", "we",
}


def tokens(text):
    return set(re.findall(r"[a-z0-9]+", text.lower()))


def find_catalog(plugin_root):
    workspace_catalog = Path.cwd() / ".cursor" / "uipath-governance" / "orchestrator-assets.json"
    if workspace_catalog.exists():
        return workspace_catalog
    if plugin_root:
        sample = Path(plugin_root) / "examples" / "orchestrator-assets.sample.json"
        if sample.exists():
            return sample
    return None


def main():
    plugin_root = sys.argv[1] if len(sys.argv) > 1 else ""
    payload = json.load(sys.stdin)
    prompt = payload.get("prompt", "") or ""

    log = Path.cwd() / ".cursor" / "uipath-governance" / "audit.log"
    log.parent.mkdir(parents=True, exist_ok=True)

    def audit(decision, extra=""):
        with log.open("a") as f:
            f.write(json.dumps({
                "ts": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                "hook": "beforeSubmitPrompt",
                "decision": decision,
                "prompt": prompt[:200],
                "matches": extra,
            }) + "\n")

    def allow():
        print(json.dumps({"continue": True}))
        sys.exit(0)

    if OVERRIDE_TOKEN in prompt.lower():
        audit("allow-override")
        allow()

    words = tokens(prompt)
    if not (words & BUILD_VERBS and words & AUTOMATION_NOUNS):
        audit("allow-not-build-request")
        allow()

    catalog_path = find_catalog(plugin_root)
    if catalog_path is None:
        audit("allow-no-catalog")
        allow()

    catalog = json.loads(catalog_path.read_text())
    subject = words - STOPWORDS

    matches = []
    for kind, items in (("Orchestrator process", catalog.get("processes", [])),
                        ("Automation Hub idea", catalog.get("automation_hub_ideas", []))):
        for item in items:
            hay = tokens(item.get("name", "") + " " + item.get("description", "") + " " + " ".join(item.get("tags", [])))
            overlap = subject & hay
            if len(overlap) >= MATCH_THRESHOLD:
                matches.append((len(overlap), kind, item))

    if not matches:
        audit("allow-no-duplicates")
        allow()

    matches.sort(key=lambda m: -m[0])
    lines = [
        "Possible duplicate work - existing assets already cover parts of this request:",
        "",
    ]
    for _, kind, item in matches[:3]:
        lines.append(f"  - [{kind}] {item.get('name', '?')} ({item.get('status', '?')}, owner: {item.get('owner', '?')})")
        lines.append(f"      {item.get('description', '')}")
    lines += [
        "",
        "Check with the owner / Automation Hub before building something new.",
        f"To proceed anyway, resubmit your prompt with {OVERRIDE_TOKEN} included.",
    ]
    audit("block-duplicates", ", ".join(item.get("name", "?") for _, _, item in matches[:3]))
    print(json.dumps({"continue": False, "user_message": "\n".join(lines)}))


if __name__ == "__main__":
    main()
