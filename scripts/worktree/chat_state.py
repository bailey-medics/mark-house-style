"""Whether each running Claude's chat is empty: just started, or just cleared.

claude/hooks/chat-state.py records it, in one file for each Claude process.
What was seen of Claude Code 2.1.332, on 29 November 2026, and is relied on
here:

- /clear runs SessionEnd and then SessionStart, with a new session id, in
  the same process. It does not run UserPromptSubmit.
- SessionStart hooks run in the background, so one may finish after the
  first message's UserPromptSubmit.

So a chat never goes back from used to empty, and a hook that began before
the last one recorded is too late to say a chat is empty. Only a Claude
with a file of its own that says "empty" counts as empty.
"""

from __future__ import annotations

import fcntl
import json
import os
from pathlib import Path
from typing import Any, Literal

from processes import PROC, Process, read_process

State = Literal["empty", "used"]

# A chat that begins in these ways has nothing in it.
EMPTY_SOURCES = ("startup", "clear")


def state_root() -> Path:
    """Where this is all kept, outside every repository."""
    base = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local" / "state")

    return base / "mark-house-style"


def _read(path: Path) -> dict[str, Any] | None:
    try:
        found = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None

    return found if isinstance(found, dict) else None


def next_state(event: dict[str, Any], began: int, old: dict[str, Any] | None) -> State:
    """What a hook's event makes the chat. Anything not understood makes it used."""
    starts = event.get("hook_event_name") == "SessionStart"
    if not starts or event.get("source") not in EMPTY_SOURCES or not event.get("session_id"):
        return "used"

    if old is None:
        return "empty"

    late = began <= old.get("began", 0)
    same_chat = old.get("session_id") == event["session_id"]
    if late or (same_chat and old.get("state") != "empty"):
        return "empty" if old.get("state") == "empty" else "used"

    return "empty"


def record(
    event: dict[str, Any], claude: Process, began: int, root: Path, proc: Path = PROC
) -> State:
    """Record what a hook saw. began is when the hook's own process started."""
    folder = root / "chat-state"
    folder.mkdir(parents=True, exist_ok=True, mode=0o700)
    path = folder / f"{claude.pid}.json"

    with open(folder / "lock", "w", encoding="utf-8") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)

        for other in folder.glob("*.json"):
            if other.stem.isdecimal() and read_process(int(other.stem), proc) is None:
                other.unlink(missing_ok=True)

        old = _read(path)
        if old is not None and old.get("started") != claude.started:
            old = None  # an earlier process with the same pid

        state = next_state(event, began, old)
        newest = old is None or began > old.get("began", 0)
        session = event.get("session_id") if newest or old is None else old.get("session_id")
        new = {
            "state": state,
            "session_id": session,
            "started": claude.started,
            "began": max(began, old.get("began", 0) if old is not None else 0),
        }
        part = path.with_suffix(".new")
        part.write_text(json.dumps(new), encoding="utf-8")
        part.replace(path)

    return state


def state_of(claude: Process, root: Path) -> State | None:
    """What is recorded for this very process, or None when nothing is."""
    found = _read(root / "chat-state" / f"{claude.pid}.json")
    if found is None or found.get("started") != claude.started:
        return None

    return "empty" if found.get("state") == "empty" else "used"


def is_empty(claude: Process, root: Path) -> bool:
    """Whether this very process is recorded as having an empty chat."""
    return state_of(claude, root) == "empty"
