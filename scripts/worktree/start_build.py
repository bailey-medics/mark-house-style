#!/usr/bin/env python3
"""Start a build in a worktree that is reserved for it.

Usage: start_build.py <main checkout> <worktree> <reservation> <build id>

The worktree must be one of the checkout's numbered ones, held by that
reservation and otherwise free. It is moved to origin/main. An empty Claude
chat already there is used. With no Claude running, one is started in the
worktree's own tmux session, never with --continue, which would reopen an
old chat.

Only "/build-user-story <build id>" is ever typed, and only once everything
has been checked again. Enter follows only if the prompt then holds exactly
that, so anything a person types at the same moment is never sent.

Claude may ask whether to trust the folder. That is accepted only for a
worktree new_worktree.py made for this reservation, from this checkout, and
only when the question names this exact folder. Claude's own settings are
never edited. Any other question is left for a person, with a banner.

Prints {"state", "reason"} as JSON. The state is one of:

  started  Claude has taken the message (exit code 0)
  failed   nothing was sent (1)
  in-use   the worktree stopped being free, and nothing was sent (3)
  waiting  a person is needed, and nothing was sent (4)
  unsure   it was sent, but was not seen to start, so never send it again (5)
"""

from __future__ import annotations

import argparse
import json
import re
import shlex
import subprocess
import sys
import time
from collections.abc import Callable, Sequence
from dataclasses import dataclass, field
from pathlib import Path
from typing import Literal

sys.path.insert(0, str(Path(__file__).resolve().parent))

from chat_state import state_of  # noqa: E402
from new_worktree import Step, clean_environment, main_checkout, run_step  # noqa: E402
from processes import Process, Unreadable, claudes_inside, is_claude, read_process  # noqa: E402
from prompt import ESCAPE, prompt_text, trust_question  # noqa: E402
from worktrees import (  # noqa: E402
    CHECKOUT_NAMES,
    Machine,
    WorktreeError,
    made_path,
    numbered_worktrees,
    own_pane,
    prompt_lines,
    run_command,
    why_in_use,
)

START_TMUX = CHECKOUT_NAMES.parent / "start-tmux.sh"
NOTIFICATION = CHECKOUT_NAMES.parent.parent / "notification" / "notification.sh"
SKILL = "build-user-story"

# No spaces, quotes or newlines, so nothing else can be typed with it, and
# short enough for the whole message to stay on one line.
BUILD_ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9-]{0,31}")

SHELLS = ("bash", "zsh", "sh")

State = Literal["started", "failed", "in-use", "waiting", "unsure"]
EXIT_CODES: dict[State, int] = {"started": 0, "failed": 1, "in-use": 3, "waiting": 4, "unsure": 5}

# How many times to look, a second apart.
READY_LOOKS = 60
TYPED_LOOKS = 5
STARTED_LOOKS = 30


def send_banner(worktree: Path, message: str) -> None:
    """Say on a banner that this worktree needs a person. One that fails is let go."""
    try:
        subprocess.run(
            [str(NOTIFICATION), "needs-input"],
            input=json.dumps({"cwd": str(worktree), "message": message}),
            text=True,
            cwd=worktree,
            capture_output=True,
            check=False,
            env=clean_environment(),
        )
    except OSError as error:
        print(f"The banner was not sent: {error}", file=sys.stderr)


@dataclass(frozen=True)
class Hands:
    """What changes anything or takes time: the real ones, or the tests' stand-in."""

    step: Step = run_step
    banner: Callable[[Path, str], None] = send_banner
    pause: Callable[[float], None] = time.sleep
    skills: Path = field(default_factory=lambda: Path.home() / ".claude" / "skills")


@dataclass(frozen=True)
class Build:
    checkout: Path
    worktree: Path
    reservation: str
    id: str


class Ended(Exception):
    """The build got no further. Says which state it is in, and why."""

    def __init__(self, state: State, reason: str) -> None:
        super().__init__(reason)
        self.state: State = state


def _names(worktree: Path) -> tuple[str, str]:
    """The worktree's tmux session, and the name its remote control shows."""
    script = 'source "$1" && checkout_names "$2" && echo "$CLAUDE_SESSION $REMOTE_NAME"'
    done = run_command(["bash", "-c", script, "bash", str(CHECKOUT_NAMES), worktree.name])
    names = done.stdout.split()
    if done.returncode != 0 or len(names) != 2:
        raise Ended("failed", f"{worktree.name} has no tmux session name in checkout-names.sh")

    return names[0], names[1]


def _check_free(machine: Machine, build: Build) -> None:
    reason = why_in_use(machine, build.worktree, build.reservation)
    if reason is not None:
        raise Ended("in-use", reason)


def _move_to_main(machine: Machine, build: Build, hands: Hands) -> None:
    if hands.step(["just", "-g", "stack-fresh"], build.worktree) != 0:
        raise Ended("failed", "it could not be moved to origin/main")

    head = machine.git(build.worktree, "rev-parse", "HEAD")
    if head != machine.git(build.worktree, "rev-parse", "refs/remotes/origin/main"):
        raise Ended("failed", "it is not at origin/main after being moved there")

    _check_free(machine, build)


def _idle_shell(machine: Machine, pane: str, leader: int) -> bool:
    """Whether a pane holds only a shell, at a prompt with nothing typed."""
    in_session = 0
    for entry in machine.proc.iterdir():
        if entry.name.isdecimal():
            process = read_process(int(entry.name), machine.proc)
            in_session += process is not None and process.session == leader

    name = (machine.proc / str(leader) / "comm").read_text(encoding="utf-8").strip()
    if in_session != 1 or name not in SHELLS or is_claude(leader, machine.proc):
        return False

    shown = machine.ask_tmux("display-message", "-p", "-t", pane, "#{cursor_y} #{pane_in_mode}")
    row, scrolled = shown.split()
    line = machine.ask_tmux("capture-pane", "-p", "-S", row, "-E", row, "-t", pane)

    return scrolled == "0" and ESCAPE.sub("", line).rstrip().endswith(("$", "%"))


def _start_claude(machine: Machine, build: Build, hands: Hands) -> None:
    """Start a new chat in the worktree's own tmux session."""
    session, remote = _names(build.worktree)
    claude = f"claude --remote-control {shlex.quote(remote)}"

    if machine.tmux(["tmux", "has-session", "-t", f"={session}"]).returncode != 0:
        script = 'source "$1" && shift && start_tmux "$@"'
        new = ["new-session", "-d", "-s", session, "-c", str(build.worktree)]
        start = ["bash", "-c", script, "bash", str(START_TMUX), *new]
        if hands.step([*start, f"bash -lc '{claude}; exec bash'"], build.worktree) != 0:
            raise Ended("failed", f"the {session} session could not be started")
        return

    # Claude has exited and left its shell. Anything else there is a person's.
    pane, leader = own_pane(machine, session)
    if not _idle_shell(machine, pane, leader):
        raise Ended("waiting", f"the {session} session is in use, and has no Claude")

    command = f"cd {shlex.quote(str(build.worktree))} && {claude}"
    machine.ask_tmux("send-keys", "-t", pane, "-l", command)
    machine.ask_tmux("send-keys", "-t", pane, "Enter")


def _made_for(machine: Machine, build: Build) -> bool:
    """Whether new_worktree.py made this worktree for this reservation and checkout."""
    try:
        found = json.loads(made_path(machine, build.reservation).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return False

    return bool(found == {"worktree": str(build.worktree), "checkout": str(build.checkout)})


def _answer_trust(machine: Machine, build: Build, pane: str, hands: Hands) -> bool:
    """Accept the trust question when that is allowed. False when it is not asked."""

    def asked() -> bool | None:
        """Whether yes is chosen, or None when there is no such question."""
        question = trust_question(machine.ask_tmux("capture-pane", "-p", "-t", pane))
        if question is None:
            return None
        if question.folder != str(build.worktree) or not _made_for(machine, build):
            raise Ended("waiting", "Claude is asking whether to trust the folder")

        return question.yes_chosen

    yes_chosen = asked()
    if yes_chosen is None:
        return False

    if not yes_chosen:
        machine.ask_tmux("send-keys", "-t", pane, "Down")
        hands.pause(1)

    # Enter refuses unless yes is chosen, so look again before pressing it.
    if asked() is not True:
        raise Ended("waiting", "Claude is asking whether to trust the folder")

    machine.ask_tmux("send-keys", "-t", pane, "Enter")

    return True


def _claude_in_pane(machine: Machine, build: Build) -> tuple[Process, str] | None:
    """The one Claude in the worktree and its pane, or None when not yet there."""
    claudes = claudes_inside(build.worktree, machine.proc)
    if len(claudes) != 1:
        return None

    try:
        pane, leader = own_pane(machine, _names(build.worktree)[0])
    except Unreadable:
        return None

    return (claudes[0], pane) if claudes[0].session == leader else None


def _wait_until_ready(machine: Machine, build: Build, hands: Hands) -> tuple[Process, str]:
    """Wait for an empty chat at an empty prompt, answering only the trust question."""
    reason = "Claude did not start"
    answered = False

    for _ in range(READY_LOOKS):
        found = _claude_in_pane(machine, build)
        if found is not None:
            in_use = why_in_use(machine, build.worktree, build.reservation)
            if in_use is None:
                return found

            reason = in_use
            if not answered:
                answered = _answer_trust(machine, build, found[1], hands)
        hands.pause(1)

    raise Ended("waiting", f"it was not ready: {reason}")


def _shows_only(machine: Machine, pane: str, command: str, hands: Hands) -> bool:
    """Whether the prompt comes to hold the command and nothing else."""
    for _ in range(TYPED_LOOKS):
        hands.pause(1)
        lines = prompt_lines(machine, pane)
        if lines is not None and prompt_text(*lines) == command:
            return True

    return False


def _send(machine: Machine, build: Build, hands: Hands) -> None:
    claude, pane = _wait_until_ready(machine, build, hands)
    command = f"/{SKILL} {build.id}"

    # _wait_until_ready looked at everything, the prompt last, a moment ago.
    machine.ask_tmux("send-keys", "-t", pane, "-l", command)

    try:
        if not _shows_only(machine, pane, command, hands):
            raise Ended("waiting", "its prompt holds more than the build, so it was not sent")
    except (Unreadable, ValueError) as error:
        raise Ended("waiting", f"it was typed but not sent: {error}") from None

    # From here it may have started, so any doubt is "unsure".
    try:
        machine.ask_tmux("send-keys", "-t", pane, "Enter")

        for _ in range(STARTED_LOOKS):
            if state_of(claude, machine.root) == "used":
                return
            hands.pause(1)
    except (Unreadable, OSError) as error:
        raise Ended("unsure", f"it was sent, but then could not be checked: {error}") from None

    raise Ended("unsure", "it was sent, but Claude was not seen to start it")


def start_build(machine: Machine, build: Build, hands: Hands) -> None:
    """Start the build, or raise Ended."""
    if not BUILD_ID.fullmatch(build.id):
        raise Ended("failed", "a build id may hold only letters, digits and hyphens")
    if not (hands.skills / SKILL / "SKILL.md").is_file():
        raise Ended("failed", f"the {SKILL} skill is not installed, so run install.sh")

    try:
        main = main_checkout(machine, build.checkout)
        build = Build(main, build.worktree.resolve(), build.reservation, build.id)
        if build.worktree not in numbered_worktrees(machine, main):
            raise Ended("failed", f"{build.worktree} is not a numbered worktree of {main.name}")

        _check_free(machine, build)
        _move_to_main(machine, build, hands)
        if not claudes_inside(build.worktree, machine.proc):
            _start_claude(machine, build, hands)

        _send(machine, build, hands)
    except (Unreadable, WorktreeError, OSError, ValueError) as error:
        raise Ended("failed", str(error)) from None


def main(
    argv: Sequence[str] | None = None, machine: Machine | None = None, hands: Hands | None = None
) -> int:
    parser = argparse.ArgumentParser(description="Start a build in its reserved worktree.")
    parser.add_argument("checkout", type=Path)
    parser.add_argument("worktree", type=Path)
    parser.add_argument("reservation")
    parser.add_argument("build")
    args = parser.parse_args(argv)

    used = hands if hands is not None else Hands()
    build = Build(args.checkout, args.worktree, args.reservation, args.build)
    state: State = "started"
    reason = ""

    try:
        start_build(machine if machine is not None else Machine(), build, used)
    except Ended as ended:
        state, reason = ended.state, str(ended)

    if state in ("waiting", "unsure"):
        used.banner(args.worktree, f"A build needs you: {reason}")
    print(json.dumps({"state": state, "reason": reason}))

    return EXIT_CODES[state]


if __name__ == "__main__":
    sys.exit(main())
