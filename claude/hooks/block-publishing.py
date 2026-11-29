#!/usr/bin/env python3
"""Refuse a Bash command that commits, pushes or runs gh, for a build.

/build-user-story names it in its own header as a PreToolUse hook, so it
runs from when a build starts until the chat is cleared. The skill's
disallowed-tools lasts only until the next message, which a background
task's notice counts as, and its patterns miss `git -C <path> push`.

It reads the command's text, so it can be got round, and it can refuse a
harmless command that only mentions one of these. It lowers the risk and
does not fence the session in. Exit code 2 refuses the command. Anything
that cannot be read is refused too.
"""

from __future__ import annotations

import json
import re
import sys

# A command starts a line, or follows a space, a quote, a bracket or an
# operator, and may have a path in front. Its words run to the next one.
START = r"(?:^|[\s;&|()`'\"])(?:[^\s;&|()`'\"]*/)?"
REST = r"[^;&|\n]*?[\s'\"]"
END = r"(?=$|[\s;&|()`'\"])"

# The stack recipes commit, push or open pull requests. stack-fresh is here
# too: start_build.py has already run it, and it would move the work.
REFUSED = (
    (
        rf"{START}git{REST}(?:commit|commit-tree|push|send-pack|send-email){END}",
        "commits and pushes",
    ),
    (rf"{START}gh{END}", "gh"),
    (rf"{START}just{REST}(?:stack-[a-z-]+|st[a-z]{{1,2}}){END}", "the stack recipes"),
)


def why_refused(command: str) -> str | None:
    """What in the command is blocked, or None."""
    joined = command.replace("\\\n", " ")

    for pattern, name in REFUSED:
        if re.search(pattern, joined, re.MULTILINE):
            return name

    return None


def main() -> int:
    try:
        command = json.load(sys.stdin)["tool_input"]["command"]
        reason = why_refused(command)
    except (ValueError, KeyError, TypeError, AttributeError):
        print("This command could not be read, so a build may not run it.", file=sys.stderr)
        return 2

    if reason is None:
        return 0

    print(
        f"A build may not use {reason}. Leave the work uncommitted for Mark to review. "
        "This stays until /clear.",
        file=sys.stderr,
    )

    return 2


if __name__ == "__main__":
    sys.exit(main())
