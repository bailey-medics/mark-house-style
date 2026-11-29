#!/usr/bin/env python3
"""Record whether this Claude's chat is empty, for scripts/worktree.

install.sh wires it in ~/.claude/settings.json as a SessionStart and a
UserPromptSubmit hook, in every repository. It is not async, so a message
is recorded before Claude sees it. It keeps no words from the chat. See
scripts/worktree/chat_state.py.

It always exits 0 and prints nothing: a UserPromptSubmit hook that exits 2
blocks the prompt, and one that prints adds to the context. On a machine
with no /proc, such as a Mac, it does nothing.
"""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent.parent.parent / "scripts" / "worktree"))


def main() -> None:
    text = sys.stdin.read()

    from chat_state import record, state_root
    from processes import PROC, claude_above, read_process

    proc = Path(os.environ.get("CHAT_STATE_PROC") or PROC)
    pid = int(os.environ.get("CHAT_STATE_PID") or os.getpid())
    if not proc.is_dir():
        return

    try:
        event = json.loads(text)
    except ValueError:
        event = {}

    hook = read_process(pid, proc)
    claude = claude_above(pid, proc)
    if hook is not None and claude is not None:
        record(event if isinstance(event, dict) else {}, claude, hook.started, state_root(), proc)


if __name__ == "__main__":
    try:
        main()
    except Exception:  # noqa: BLE001 - a hook must never stop the person's prompt
        pass

    sys.exit(0)
