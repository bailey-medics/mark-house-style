#!/usr/bin/env python3
"""Check that a build was handed to this worktree, and print where its parts are.

Usage: read_build.py <build id>

/build-user-story runs this first, in its worktree. Kaiku writes the record,
~/.local/state/kaiku/builds/<id>/build.json, before it starts the build. All
of this must be true, and anything that cannot be read is a refusal:

- the record is a file of its own, not a link, and has this id;
- the folder this is run from is in the worktree it names, which is a
  numbered one of the main checkout it names;
- the worktree is held by the reservation it names;
- the story is <meeting>/stories/<number>.md, and is not a link;
- there is a guide named after the repository, beside the skill.

Prints {"id", "repository", "worktree", "reservation", "story", "frames",
"guide"} as JSON, and nothing from the story. Exit codes: 0 accepted,
1 refused, with the reason on standard error.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from collections.abc import Sequence
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from new_worktree import main_checkout  # noqa: E402
from processes import Unreadable  # noqa: E402
from start_build import BUILD_ID, SKILL  # noqa: E402
from worktrees import Machine, WorktreeError, numbered_worktrees, reservation_of  # noqa: E402

GUIDES = Path(__file__).resolve().parent.parent.parent / "claude" / "skills" / SKILL

# Every one is text, and each but the date is checked below.
FIELDS = ("id", "date", "repository", "checkout", "worktree", "reservation", "meeting", "story")

REPOSITORY = re.compile(r"[a-z0-9][a-z0-9-]*")
STORY = re.compile(r"[1-9][0-9]*\.md")


class Refused(Exception):
    """This build must not be built here. The message says why."""


def builds_folder() -> Path:
    """Where Kaiku keeps its builds, outside every repository."""
    base = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local" / "state")

    return base / "kaiku" / "builds"


def _record(id: str, builds: Path) -> dict[str, str]:
    if not BUILD_ID.fullmatch(id):
        raise Refused("that is not a build id")

    path = builds / id / "build.json"
    if path.is_symlink() or path.parent.is_symlink():
        raise Refused("its record is a link")

    try:
        found = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        raise Refused("its record could not be read") from None

    if not isinstance(found, dict) or not all(isinstance(found.get(f), str) for f in FIELDS):
        raise Refused("its record is not complete")
    if found["id"] != id:
        raise Refused("its record is for another build")

    return {name: found[name] for name in FIELDS}


def read_build(
    id: str, here: Path, machine: Machine, builds: Path, guides: Path = GUIDES
) -> dict[str, str]:
    """Where the build's parts are, or Refused."""
    build = _record(id, builds)
    worktree = Path(build["worktree"])

    try:
        top = Path(machine.git(here, "rev-parse", "--show-toplevel").strip())
        if top != worktree:
            raise Refused("it was handed to another worktree")

        main = main_checkout(machine, Path(build["checkout"]))
        if worktree not in numbered_worktrees(machine, main):
            raise Refused("its worktree is not a numbered one of its repository")

        held = reservation_of(machine, worktree)
    except (Unreadable, WorktreeError, OSError) as error:
        raise Refused(f"its worktree could not be checked: {error}") from None

    if held is None or held.id != build["reservation"]:
        raise Refused("its worktree is not held by its reservation")

    story = Path(build["story"])
    stories = Path(build["meeting"]) / "stories"
    if not story.is_absolute() or story.parent != stories or not STORY.fullmatch(story.name):
        raise Refused("its story is not one of its meeting's stories")
    if story.resolve() != story or not story.is_file():
        raise Refused("its story is missing, or is a link")

    guide = guides / f"{build['repository']}.md"
    if not REPOSITORY.fullmatch(build["repository"]) or not guide.is_file():
        raise Refused("there is no guide to building in its repository")

    return {
        "id": id,
        "repository": build["repository"],
        "worktree": str(worktree),
        "reservation": build["reservation"],
        "story": str(story),
        "frames": str(stories.parent / "story-frames"),
        "guide": str(guide),
    }


def main(argv: Sequence[str] | None = None, machine: Machine | None = None) -> int:
    parser = argparse.ArgumentParser(description="Check a build was handed to this worktree.")
    parser.add_argument("id")
    args = parser.parse_args(argv)
    looked_at = machine if machine is not None else Machine()

    try:
        found = read_build(args.id, Path.cwd(), looked_at, builds_folder())
    except Refused as error:
        print(f"✗ This build was refused: {error}.", file=sys.stderr)
        return 1

    print(json.dumps(found, indent=2))

    return 0


if __name__ == "__main__":
    sys.exit(main())
