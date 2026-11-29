#!/usr/bin/env python3
"""Find a free numbered worktree for a build, and reserve it.

Usage:
  worktrees.py free <checkout>                  reserve the first free worktree
  worktrees.py check <worktree> [--own <id>]    say why a worktree is in use
  worktrees.py release <id>                     give a reservation back
  worktrees.py list                             show every reservation

A worktree is free only when there is no work in it and nobody is using
it: nothing changed or untracked, HEAD already in origin/main, no git
operation under way, no reservation, and either no Claude inside it, or
only the one in its own tmux session, with an empty chat and nothing typed.
The main checkout never counts. A squash-merged branch counts as in use,
and so does anything that cannot be read: the safe mistake is to leave a
worktree alone.

A reservation is a file outside the worktree, made in one step that only
one caller can win. It is never taken over, however old: `list` shows it,
and `release` gives it back.

`free` prints {"worktree", "reservation"} as JSON, and says on standard
error why each other worktree is in use. Exit codes: 0 done, or free for
`check`; 1 something went wrong; 3 none is free, or in use for `check`.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import secrets
import subprocess
import sys
import tempfile
from collections.abc import Callable, Sequence
from dataclasses import dataclass, field
from datetime import UTC, datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from chat_state import is_empty, state_root  # noqa: E402
from processes import PROC, Process, Unreadable, claudes_inside  # noqa: E402
from prompt import is_empty_prompt  # noqa: E402

CHECKOUT_NAMES = Path(__file__).resolve().parent.parent / "tmux" / "checkout-names.sh"

# Each of these in a worktree's git folder is an operation under way.
OPERATIONS = (
    "rebase-merge",
    "rebase-apply",
    "MERGE_HEAD",
    "CHERRY_PICK_HEAD",
    "REVERT_HEAD",
    "BISECT_LOG",
    "index.lock",
)

NONE_FREE = 3

Run = Callable[[Sequence[str]], "subprocess.CompletedProcess[str]"]


class WorktreeError(Exception):
    """Something went wrong. The message says what."""


def run_command(command: Sequence[str]) -> subprocess.CompletedProcess[str]:
    # Looking must never take git's locks, which would get in a person's way.
    env = {**os.environ, "GIT_OPTIONAL_LOCKS": "0"}

    try:
        return subprocess.run(command, capture_output=True, text=True, check=False, env=env)
    except FileNotFoundError as error:
        return subprocess.CompletedProcess(command, 127, "", str(error))


@dataclass(frozen=True)
class Reservation:
    id: str
    worktree: str
    at: str


@dataclass(frozen=True)
class Machine:
    """What is looked at: the real machine, or the tests' stand-in."""

    root: Path = field(default_factory=state_root)
    proc: Path = PROC
    tmux: Run = run_command

    def git(self, folder: Path, *args: str) -> str:
        """What git prints. Anything but success is Unreadable."""
        done = run_command(["git", "-C", str(folder), *args])
        if done.returncode != 0:
            raise Unreadable(f"git {args[0]} failed: {done.stderr.strip()}")

        return done.stdout

    def ask_tmux(self, *args: str) -> str:
        done = self.tmux(["tmux", *args])
        if done.returncode != 0:
            raise Unreadable(f"tmux {args[0]} failed: {done.stderr.strip()}")

        return done.stdout


# Reservations


def _reservation_path(machine: Machine, worktree: Path) -> Path:
    name = hashlib.sha256(str(worktree.resolve()).encode()).hexdigest()[:16]

    return machine.root / "reservations" / f"{name}.json"


def _read_reservation(path: Path) -> Reservation | None:
    try:
        return Reservation(**json.loads(path.read_text(encoding="utf-8")))
    except FileNotFoundError:
        return None
    except (OSError, ValueError, TypeError) as error:
        raise Unreadable(f"the reservation {path.name} could not be read: {error}") from None


def reservation_of(machine: Machine, worktree: Path) -> Reservation | None:
    return _read_reservation(_reservation_path(machine, worktree))


def reservations(machine: Machine) -> list[Reservation]:
    found = [_read_reservation(p) for p in (machine.root / "reservations").glob("*.json")]

    return sorted((r for r in found if r is not None), key=lambda r: r.worktree)


def reserve(machine: Machine, worktree: Path) -> Reservation | None:
    """Reserve a worktree, or None when somebody else already has."""
    path = _reservation_path(machine, worktree)
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    now = datetime.now(UTC).isoformat(timespec="seconds")
    made = Reservation(secrets.token_hex(8), str(worktree.resolve()), now)

    # Written whole under another name, then linked: a link fails if the
    # name is taken, so one caller wins and nobody reads half a file.
    handle, part = tempfile.mkstemp(dir=path.parent, suffix=".new")
    try:
        with open(handle, "w", encoding="utf-8") as file:
            json.dump(made.__dict__, file)
        os.link(part, path)
    except FileExistsError:
        return None
    finally:
        os.unlink(part)

    return made


def made_path(machine: Machine, id: str) -> Path:
    """Where new_worktree.py records what it made for a reservation."""
    return machine.root / "made" / f"{id}.json"


def release(machine: Machine, id: str) -> Reservation:
    """Give back the one reservation with this id."""
    for path in (machine.root / "reservations").glob("*.json"):
        held = _read_reservation(path)
        if held is not None and held.id == id:
            path.unlink()
            made_path(machine, id).unlink(missing_ok=True)
            return held

    raise WorktreeError(f"There is no reservation {id}.")


# Whether a worktree is in use


def _work_inside(machine: Machine, worktree: Path) -> str | None:
    changed = machine.git(
        worktree, "status", "--porcelain", "--untracked-files=all", "--ignore-submodules=none"
    )
    if changed:
        count = len(changed.splitlines())
        return f"it has {count} changed or untracked file{'' if count == 1 else 's'}"

    for name in OPERATIONS:
        path = Path(machine.git(worktree, "rev-parse", "--git-path", name).strip())
        if os.path.lexists(worktree / path):
            return f"a git operation is under way ({name})"

    ahead = machine.git(worktree, "rev-list", "--count", "refs/remotes/origin/main..HEAD").strip()
    if ahead != "0":
        return f"it has {ahead} commit{'' if ahead == '1' else 's'} not in origin/main"

    return None


def session_name(worktree: Path) -> str | None:
    """The name of the worktree's own tmux session, or None when it has none."""
    script = 'source "$1" && checkout_names "$2" && printf "%s" "$CLAUDE_SESSION"'
    command = ["bash", "-c", script, "bash", str(CHECKOUT_NAMES), worktree.name]
    done = run_command(command)

    return done.stdout if done.returncode == 0 and done.stdout else None


def own_pane(machine: Machine, session: str) -> tuple[str, int]:
    """The session's one pane, and the process that leads it."""
    panes = machine.ask_tmux(
        "list-panes", "-s", "-t", f"={session}", "-F", "#{pane_id} #{pane_pid}"
    ).splitlines()
    if len(panes) != 1:
        raise Unreadable(f"the {session} session has {len(panes)} panes")

    pane, pid = panes[0].split()

    return pane, int(pid)


def prompt_lines(machine: Machine, pane: str) -> tuple[str, str, str] | None:
    """The line the cursor is on, between its neighbours, or None when it has none."""
    shown = machine.ask_tmux("display-message", "-p", "-t", pane, "#{cursor_y} #{pane_in_mode}")
    row, scrolled = (int(part) for part in shown.split())
    if scrolled or row < 1:
        return None

    lines = machine.ask_tmux(
        "capture-pane", "-p", "-e", "-S", str(row - 1), "-E", str(row + 1), "-t", pane
    ).split("\n")

    return (lines[0], lines[1], lines[2]) if len(lines) >= 3 else None


def prompt_is_empty(machine: Machine, pane: str) -> bool:
    """Whether nothing is typed at the prompt of the Claude in a pane."""
    lines = prompt_lines(machine, pane)

    return lines is not None and is_empty_prompt(*lines)


def _somebody_inside(machine: Machine, worktree: Path) -> str | None:
    claudes: list[Process] = claudes_inside(worktree.resolve(), machine.proc)
    if not claudes:
        return None

    if len(claudes) > 1:
        return f"{len(claudes)} Claudes are running in it"

    session = session_name(worktree)
    if session is None:
        return "Claude is running in it, and it has no tmux session of its own"

    claude = claudes[0]
    try:
        pane, leader = own_pane(machine, session)
    except Unreadable:
        return f"Claude is running in it, but not in one pane of the {session} session"

    if claude.session != leader:
        return f"Claude is running in it, outside the {session} session"

    if not is_empty(claude, machine.root):
        return "its Claude chat is in use"

    if not prompt_is_empty(machine, pane):
        return "its Claude's prompt is not empty"

    return None


def why_in_use(machine: Machine, worktree: Path, own: str | None = None) -> str | None:
    """Why a worktree cannot be used, or None when it is free.

    own is the caller's own reservation, which must be the one that holds
    it. Without one, any reservation means it is in use.
    """
    try:
        held = reservation_of(machine, worktree)
        if own is None and held is not None:
            return f"it has been reserved by {held.id} since {held.at}"
        if own is not None and (held is None or held.id != own):
            return f"it is not reserved by {own}"

        return _work_inside(machine, worktree) or _somebody_inside(machine, worktree)
    except (Unreadable, OSError, ValueError) as error:
        return f"it could not be checked: {error}"


def numbered_worktrees(machine: Machine, checkout: Path) -> list[Path]:
    """The checkout's numbered worktrees beside its main one, lowest first."""
    listed = machine.git(checkout, "worktree", "list", "--porcelain").strip().split("\n\n")
    main = Path(listed[0].splitlines()[0].removeprefix("worktree "))
    found: dict[int, Path] = {}

    for entry in listed[1:]:
        lines = entry.splitlines()
        path = Path(lines[0].removeprefix("worktree "))
        number = re.fullmatch(rf"{re.escape(main.name)}-([1-9][0-9]*)", path.name)
        skipped = any(line.split()[0] in ("locked", "prunable") for line in lines[1:] if line)

        if number and int(number[1]) >= 2 and path.parent == main.parent and not skipped:
            found[int(number[1])] = path

    return [found[number] for number in sorted(found)]


def find_free(machine: Machine, checkout: Path, say: Callable[[str], None]) -> Reservation | None:
    """Fetch, then reserve the first free numbered worktree, or None when none is."""
    try:
        machine.git(checkout, "fetch", "--quiet", "origin")
        worktrees = numbered_worktrees(machine, checkout)
    except Unreadable as error:
        raise WorktreeError(f"{checkout} could not be brought up to date: {error}") from None

    for worktree in worktrees:
        reason = why_in_use(machine, worktree)
        if reason is None:
            made = reserve(machine, worktree)
            if made is None:
                reason = "somebody else has just reserved it"
            else:
                # Looked at again now that nobody else can reserve it.
                reason = why_in_use(machine, worktree, made.id)
                if reason is None:
                    return made
                release(machine, made.id)

        say(f"{worktree.name} is in use: {reason}.")

    return None


def main(argv: Sequence[str] | None = None, machine: Machine | None = None) -> int:
    parser = argparse.ArgumentParser(description="Find a free numbered worktree, and reserve it.")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("free").add_argument("checkout", type=Path)
    check = commands.add_parser("check")
    check.add_argument("worktree", type=Path)
    check.add_argument("--own", metavar="ID")
    commands.add_parser("release").add_argument("id")
    commands.add_parser("list")

    args = parser.parse_args(argv)
    looked_at = machine if machine is not None else Machine()

    try:
        if args.command == "free":
            made = find_free(looked_at, args.checkout, lambda text: print(text, file=sys.stderr))
            if made is None:
                return NONE_FREE
            print(json.dumps({"worktree": made.worktree, "reservation": made.id}))
        elif args.command == "check":
            reason = why_in_use(looked_at, args.worktree, args.own)
            if reason is not None:
                print(f"{args.worktree.name} is in use: {reason}.")
                return NONE_FREE
            print(f"{args.worktree.name} is free.")
        elif args.command == "release":
            print(f"Released {release(looked_at, args.id).worktree}.")
        else:
            for held in reservations(looked_at):
                print(f"{held.worktree}  {held.id}  since {held.at}")
    except (WorktreeError, Unreadable) as error:
        print(f"✗ {error}", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
