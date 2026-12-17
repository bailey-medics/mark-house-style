#!/usr/bin/env bash
# Points one Turva checkout or worktree at mark-house-style: the Turva-only
# instructions through CLAUDE.local.md, the Turva-only rules in .claude/rules,
# and the hooks at the scripts here. Replaces the old links into
# .claude-personal/mark/. Safe to run again.
set -euo pipefail

house="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
top="$(git rev-parse --show-toplevel)"

# --quiet, for the session-start hook, says nothing unless something fails.
quiet=""
[ "${1:-}" = "--quiet" ] && quiet=1
say() { [ -n "${quiet}" ] || echo "$@"; }
folder="$(basename "${top}")"

case "${folder}" in
    turva | turva-[2-9] | turva-[1-9][0-9]) ;;
    *) echo "✗ This folder is ${folder}, not a Turva checkout (turva or turva-<number>)." >&2; exit 1 ;;
esac

cd "${top}"
mkdir -p .claude

# The old links into .claude-personal/mark/ would load everything twice.
for item in CLAUDE.md skills rules; do
    path=".claude/${item}"
    if [ -L "${path}" ]; then
        case "$(readlink "${path}")" in
            *.claude-personal/*) rm "${path}"; say "removed ${path} (pointed into .claude-personal)" ;;
        esac
    fi
done

# The Turva rules: turva.md has no paths, so it always loads, and the others
# are path-scoped. Claude Code will not load a project rule that is a link to
# a file outside the project, so these are copies, made read-only so a change
# is made here instead. The session-start hook below refreshes them.
[ -L .claude/rules ] && rm .claude/rules
mkdir -p .claude/rules
for rule in "${house}"/projects/turva/rules/*.md; do
    copy=".claude/rules/$(basename "${rule}")"
    if [ -L "${copy}" ] || ! cmp -s "${rule}" "${copy}"; then
        rm -f "${copy}"
        install -m 444 "${rule}" "${copy}"
        say "${copy} copied from ${rule}"
    fi
done

# Turva's own CLAUDE.md only links to AGENTS.md, so import it.
if [ "$(cat CLAUDE.local.md 2>/dev/null)" != "@AGENTS.md" ]; then
    printf '%s\n' '@AGENTS.md' > CLAUDE.local.md
    say "CLAUDE.local.md written"
fi

# The hooks, and the rules that keep a merge a person's, go in
# .claude/settings.local.json, which Turva's git ignores. Turva commits
# .claude/settings.json since 16 December 2026, for its attribution
# settings, so personal settings kept there were replaced whenever a
# worktree moved onto main, and would be committed with the next unit.
# A settings.json that git does not track yet is the old personal file:
# its settings move across, so a hook never runs twice.
python3 - "${house}" "${quiet}" <<'PY'
import json, pathlib, subprocess, sys

house, quiet = sys.argv[1], sys.argv[2]
local = pathlib.Path(".claude/settings.local.json")
shared = pathlib.Path(".claude/settings.json")
banner = f"{house}/scripts/notification/notification.sh"
topic = f"{house}/claude/hooks/tab-topic.sh"

# (event, matcher, command, timeout, async), in the order they are added.
HOOKS = [
    ("SessionStart", None, f"{house}/scripts/turva-link.sh --quiet", 15, False),
    ("SessionStart", None, f"{topic} reset", 5, False),
    ("UserPromptSubmit", None, f"{topic} prompt", 90, True),
    ("Stop", None, banner, 15, False),
    ("PreToolUse", "AskUserQuestion", f"{banner} needs-input", 15, True),
    ("Notification", "permission_prompt", f"{banner} needs-input", 15, True),
]
DENY = [
    "Bash(gh pr merge:*)",
    "Bash(gh stack merge:*)",
    "mcp__github__merge_pull_request",
    "mcp__github__enable_pr_auto_merge",
]
OLD = {
    "$CLAUDE_PROJECT_DIR/s/notification/notification.sh": banner,
    "$CLAUDE_PROJECT_DIR/.claude/hooks/tab-topic.sh": topic,
}


def read(path: pathlib.Path) -> dict:
    if not path.exists():
        return {}
    text = path.read_text()
    for old, now in OLD.items():
        text = text.replace(old, now)
    return json.loads(text) if text.strip() else {}


def merge(into: dict, other: dict) -> None:
    """Add what other holds and into lacks: list items, hook groups, keys."""
    for key, value in other.items():
        if key not in into:
            into[key] = value
        elif isinstance(value, dict) and isinstance(into[key], dict):
            merge(into[key], value)
        elif isinstance(value, list) and isinstance(into[key], list):
            into[key].extend(item for item in value if item not in into[key])


settings = read(local)
before = json.dumps(settings, indent=2) + "\n" if local.exists() else None
tracked = subprocess.run(
    ["git", "ls-files", "--error-unmatch", str(shared)], capture_output=True
).returncode == 0
moved = shared.exists() and not tracked
if moved:
    merge(settings, read(shared))

hooks = settings.setdefault("hooks", {})
for event, matcher, command, timeout, run_async in HOOKS:
    groups = hooks.setdefault(event, [])
    if any(h.get("command") == command for g in groups for h in g.get("hooks", [])):
        continue
    hook = {"type": "command", "command": command, "timeout": timeout}
    if run_async:
        hook["async"] = True
    group = {"hooks": [hook]}
    if matcher:
        group = {"matcher": matcher, **group}
    if event == "SessionStart" and command.endswith("turva-link.sh --quiet"):
        groups.insert(0, group)
    else:
        groups.append(group)

deny = settings.setdefault("permissions", {}).setdefault("deny", [])
deny.extend(rule for rule in DENY if rule not in deny)

new = json.dumps(settings, indent=2) + "\n"
if new != before:
    local.write_text(new)
    if not quiet:
        print(f"{local}: hooks run from {house}")
if moved:
    shared.unlink()
    if not quiet:
        print(f"{shared} moved into {local}")
PY

say "✓ ${folder} now uses mark-house-style."
