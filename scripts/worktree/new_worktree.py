#!/usr/bin/env python3
"""Make a new numbered worktree, reserve it and get it ready for a build.

Usage: new_worktree.py <main checkout>

The repository's own command makes it where there is one: an executable
scripts/worktree.sh, or a worktree-create recipe. Each is given a new
branch, named after the reservation. Any other repository gets the lowest
free number from 2, detached at origin/main. There is no limit on how many
are made.

The number is reserved before anything is made, so two callers never make
the same one. Then the main checkout's git-ignored files that a build
needs are copied in. Nothing in them is printed, and none is copied unless
git ignores every one of them in the new worktree. Last come the
repository's links and its packages.

Nothing is ever deleted. When a step fails, this says what was left
behind, and keeps it reserved so nobody is handed half a worktree.

Prints {"worktree", "reservation"} as JSON, and everything else on
standard error. Exit codes: 0 done, 1 something went wrong.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from collections.abc import Callable, Sequence
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from processes import Unreadable  # noqa: E402
from worktrees import (  # noqa: E402
    Machine,
    Reservation,
    WorktreeError,
    made_path,
    release,
    reservation_of,
    reserve,
    run_command,
)

TURVA_LINK = Path(__file__).resolve().parent.parent / "turva-link.sh"

# What git ignores and a build needs. Turva's documented set-up has
# app/.env, and its .claude/settings.json holds its permissions and hooks.
COPIED = (".env", "app/.env", ".claude/settings.json")

# How each repository without a command of its own is set up after that,
# by its main checkout's folder name.
SET_UP: dict[str, tuple[tuple[str, ...], ...]] = {
    "turva": ((str(TURVA_LINK),), ("./s/frontend", "install")),
}

# Runs a command in a folder, and gives its exit code.
Step = Callable[[Sequence[str], Path], int]


def clean_environment() -> dict[str, str]:
    """This environment without what would point a command somewhere else."""
    left_out = ("VIRTUAL_ENV", "STACK_REPO", "CLAUDE_PROJECT_DIR")

    return {k: v for k, v in os.environ.items() if k not in left_out and not k.startswith("GIT_")}


def run_step(command: Sequence[str], folder: Path) -> int:
    """Run a command whose output is for a person, so standard output stays JSON."""
    try:
        return subprocess.run(
            command,
            cwd=folder,
            stdin=subprocess.DEVNULL,
            stdout=2,  # standard error
            check=False,
            env=clean_environment(),
        ).returncode
    except OSError as error:
        print(error, file=sys.stderr)
        return 127


def main_checkout(machine: Machine, checkout: Path) -> Path:
    """The checkout given, which must be the repository's main one."""
    listed = machine.git(checkout, "worktree", "list", "--porcelain")
    main = Path(listed.splitlines()[0].removeprefix("worktree "))

    if checkout.resolve() != main.resolve():
        raise WorktreeError(f"{checkout} is not its repository's main checkout, {main}.")

    return main.resolve()


def worktree_paths(machine: Machine, main: Path) -> list[Path]:
    """Every worktree git lists, even one whose folder has gone."""
    listed = machine.git(main, "worktree", "list", "--porcelain").splitlines()

    return [Path(x.removeprefix("worktree ")) for x in listed if x.startswith("worktree ")]


def own_command(main: Path) -> tuple[str, ...] | None:
    """The repository's own command for making a worktree, without its branch."""
    script = main / "scripts" / "worktree.sh"
    if script.is_file() and os.access(script, os.X_OK):
        return (str(script),)

    # Only a justfile here counts. Left to itself, just looks in the folders
    # above too, so it is told which file to read.
    found = [p for p in main.iterdir() if re.fullmatch(r"\.?justfile", p.name, re.IGNORECASE)]
    if not found:
        return None

    just = ["just", "--justfile", str(found[0]), "--working-directory", str(main)]
    listed = run_command([*just, "--summary"])
    if listed.returncode != 0:
        raise WorktreeError(f"{found[0]} could not be read: {listed.stderr.strip()}")

    return (*just, "worktree-create") if "worktree-create" in listed.stdout.split() else None


def reserve_next(machine: Machine, main: Path, own: bool) -> Reservation:
    """Reserve the lowest free number from 2.

    A repository's own command picks the lowest number with no folder, so
    with one, that is the only number that will do."""
    listed = worktree_paths(machine, main)
    number = 2

    while True:
        path = main.parent / f"{main.name}-{number}"
        number += 1
        if os.path.lexists(path) or (not own and path in listed):
            continue

        made = reserve(machine, path)
        if made is not None:
            return made
        if own:
            raise WorktreeError(f"{path.name} is reserved already, so it was not made.")


def record_made(machine: Machine, made: Reservation, main: Path) -> None:
    """Record that this script made the worktree, for this reservation.

    start_build.py accepts the trust question for nothing else."""
    path = made_path(machine, made.id)
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    part = path.with_suffix(".new")
    part.write_text(
        json.dumps({"worktree": made.worktree, "checkout": str(main)}), encoding="utf-8"
    )
    part.replace(path)


def copy_ignored(machine: Machine, main: Path, worktree: Path) -> None:
    """Copy the files git ignores, once git is known to ignore all of them."""
    wanted: list[str] = []

    for name in COPIED:
        source = main / name
        if os.path.lexists(worktree / name) or not source.is_file() or source.is_symlink():
            continue

        ignored = run_command(["git", "-C", str(worktree), "check-ignore", "--quiet", name])
        if ignored.returncode != 0:
            raise WorktreeError(
                f"git does not ignore {name} in {worktree.name}, so no files were copied."
            )
        wanted.append(name)

    for name in wanted:
        (worktree / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(main / name, worktree / name)


def _add(
    machine: Machine, main: Path, made: Reservation, own: tuple[str, ...] | None, step: Step
) -> None:
    worktree = Path(made.worktree)

    if own is not None:
        done = step([*own, f"feature/build-{made.id}"], main)
    else:
        add = ["git", "worktree", "add", "--quiet", "--detach", str(worktree), "origin/main"]
        done = step(add, main)

    if done != 0:
        raise WorktreeError(f"The command that makes {worktree.name} failed.")
    if worktree not in worktree_paths(machine, main) or not worktree.is_dir():
        raise WorktreeError(f"The command worked, but did not make {worktree.name}.")


def new_worktree(machine: Machine, checkout: Path, step: Step = run_step) -> Reservation:
    """Make, reserve and get ready the next numbered worktree."""
    try:
        main = main_checkout(machine, checkout)
        machine.git(main, "fetch", "--quiet", "origin")
        own = own_command(main)
        made = reserve_next(machine, main, own is not None)
    except (Unreadable, OSError) as error:
        raise WorktreeError(f"{checkout} could not be used: {error}") from None

    worktree = Path(made.worktree)

    try:
        _add(machine, main, made, own, step)
        record_made(machine, made, main)
        copy_ignored(machine, main, worktree)

        commands = SET_UP.get(main.name, ()) if own is None else ()
        if own is None and not commands:
            print(
                f"No set-up is known for {main.name}, so no packages were installed.",
                file=sys.stderr,
            )

        for command in commands:
            if step(command, worktree) != 0:
                raise WorktreeError(f"{Path(command[0]).name} failed in {worktree.name}.")
    except (WorktreeError, Unreadable, OSError) as error:
        raise WorktreeError(f"{error} {_left_behind(machine, made)}") from None

    return made


def _left_behind(machine: Machine, made: Reservation) -> str:
    """What a failure left. With no folder there is nothing to keep reserved."""
    worktree = Path(made.worktree)

    if os.path.lexists(worktree):
        return (
            f"{worktree} was left behind, reserved by {made.id}. Look at it, then remove it or "
            f"finish its set-up, and run: worktrees.py release {made.id}"
        )

    if reservation_of(machine, worktree) == made:
        release(machine, made.id)

    return "No folder was left behind, though git may still list it or its branch."


def main(argv: Sequence[str] | None = None, machine: Machine | None = None) -> int:
    parser = argparse.ArgumentParser(description="Make, reserve and get ready a new worktree.")
    parser.add_argument("checkout", type=Path)
    args = parser.parse_args(argv)

    try:
        made = new_worktree(machine if machine is not None else Machine(), args.checkout)
    except WorktreeError as error:
        print(f"✗ {error}", file=sys.stderr)
        return 1

    print(json.dumps({"worktree": made.worktree, "reservation": made.id}))

    return 0


if __name__ == "__main__":
    sys.exit(main())
