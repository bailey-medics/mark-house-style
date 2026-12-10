#!/usr/bin/env python3
"""Sort uncommitted work into the units of a branch it belongs to.

`unit.sh sort` calls this; `/srpd` drives it through `just unit-sort`.

A change belongs to the unit that last wrote the lines it touches, as
`git blame` says at the branch's tip. A change to lines the branch did not
write, a new file, or a change whose lines several units wrote, has no one
home: it is shown as new work or as unsure, and the sort stops there, so a
person decides.

The person's decision comes back as placements. `--place <path>=<n>` puts
that file's new and unsure changes in unit n, and `--rest <n>` puts every
other one there. A change that already has a unit keeps it. The target
`new` is a new unit after the last, which only the person can choose:
`/srpd` adds it with `unit-add` once every other unit is folded. A
placement below a unit that wrote some of the change's lines is refused,
because folding it there would conflict when that unit is replayed.

Steps, each run by `unit.sh sort <step>`:

    plan <plan file> <saved commit> [--place <path>=<n|new>]... [--rest <n|new>] <unit hash>...
        Map every change to a unit and print the table. Write the plan
        only when every change has a home, and print `result=ready`,
        after `new_unit=<n>` when a placement made one; otherwise print
        `result=stop` and write nothing.
    write <plan file> <n>
        Write into the working tree each changed file as the tip should
        hold it once unit n has its share: the starting tip with the
        changes of units up to n. First check the tip holds exactly the
        changes of the units below n, so a fold that went astray stops
        the sort rather than being folded over.
    check <plan file>
        Exit 0 when the tip and the working tree hold exactly the work the
        sort set out with, listing any file that differs otherwise.
    restore <plan file>
        Put the work the sort set out with back into the working tree.
        Whatever is already folded stays folded; the rest is uncommitted.

Exit codes: 0 done, 1 refused or stopped, 2 a usage error.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from dataclasses import asdict, dataclass, field
from pathlib import Path
from collections.abc import Callable
from typing import Literal

#: Where a change belongs: a unit's number, new work, or no one home.
Owner = int | Literal["new", "unsure"]

HUNK = re.compile(rb"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@")


@dataclass
class Hunk:
    """One change to a file: lines of the starting tip, and what replaces them."""

    path: str
    old_start: int
    old_count: int
    new_start: int
    new_count: int
    owner: Owner
    reason: str
    #: The units that wrote any of the lines it touches.
    touched: list[int] = field(default_factory=list)

    @property
    def whole_file(self) -> bool:
        """A change to the whole file, such as a new file, rather than to some of its lines."""
        return (self.old_start, self.old_count, self.new_start, self.new_count) == (0, 0, 0, 0)


class Stop(Exception):
    """A step refused, with what to tell the person."""


def git(*arguments: str) -> bytes:
    """Run git and give back what it printed, failing with its own message."""
    result = subprocess.run(["git", *arguments], capture_output=True, check=False)
    if result.returncode != 0:
        raise Stop(f"git {' '.join(arguments)} failed: {result.stderr.decode().strip()}")

    return result.stdout


def content(commit: str, path: str) -> list[bytes] | None:
    """A file's lines at a commit, each with its ending, or None when it is not there."""
    result = subprocess.run(
        ["git", "show", f"{commit}:{path}"], capture_output=True, check=False
    )
    if result.returncode != 0:
        return None

    return result.stdout.splitlines(keepends=True)


def changed_files(start: str, saved: str) -> list[tuple[str, str]]:
    """Each changed file's status letter and path, between the starting tip and the work."""
    fields = git("diff", "--name-status", "-z", "--no-renames", start, saved).split(b"\0")
    files: list[tuple[str, str]] = []

    for index in range(0, len(fields) - 1, 2):
        files.append((fields[index].decode(), fields[index + 1].decode()))

    return files


def hunk_ranges(start: str, saved: str, path: str) -> list[tuple[int, int, int, int]] | None:
    """The file's changes as line ranges, or None when git cannot show them as lines."""
    diff = git("diff", "-U0", "--no-color", "--no-ext-diff", start, saved, "--", path)
    if b"\nBinary files " in diff or diff.startswith(b"Binary files "):
        return None

    ranges: list[tuple[int, int, int, int]] = []
    for line in diff.splitlines():
        match = HUNK.match(line)
        if match:
            old_start, old_count, new_start, new_count = match.groups()
            ranges.append(
                (
                    int(old_start),
                    1 if old_count is None else int(old_count),
                    int(new_start),
                    1 if new_count is None else int(new_count),
                )
            )

    return ranges


def blame(start: str, path: str, first: int, last: int) -> list[str]:
    """The commit that last wrote each line from first to last, at the starting tip."""
    porcelain = git("blame", "--porcelain", "-L", f"{first},{last}", start, "--", path)
    commits: list[str] = []

    for line in porcelain.splitlines():
        fields = line.split(b" ")
        if len(fields) >= 3 and re.fullmatch(rb"[0-9a-f]{40}", fields[0]):
            commits.append(fields[0].decode())

    return commits


def apply(old: list[bytes], new: list[bytes], hunks: list[Hunk]) -> list[bytes]:
    """The starting lines with these changes made, and no others."""
    result: list[bytes] = []
    position = 0

    for hunk in sorted(hunks, key=lambda each: each.old_start):
        replacement = new[hunk.new_start - 1 : hunk.new_start - 1 + hunk.new_count]
        # Git numbers an insertion by the line it follows, and a change by its first line.
        begin = hunk.old_start if hunk.old_count == 0 else hunk.old_start - 1
        result += old[position:begin]
        result += replacement
        position = begin + hunk.old_count

    result += old[position:]

    return result


def owner_of(commits: list[str], units: dict[str, int]) -> tuple[Owner, str, list[int]]:
    """Where lines belong, from the commits that wrote them, and the units among those."""
    owners = {units.get(commit) for commit in commits}
    touched = sorted(owner for owner in owners if owner is not None)

    if owners == {None}:
        return "new", "lines written before this branch", touched
    if None in owners:
        return "unsure", "lines from this branch and from before it", touched
    if len(owners) > 1:
        return "unsure", "lines from units " + " and ".join(str(number) for number in touched), touched

    (number,) = touched

    return number, f"lines unit {number} wrote", touched


def nearest_written(old: list[bytes], line: int, step: int) -> int | None:
    """The nearest line from this one, going by step, that is not blank, as a line number."""
    while 1 <= line <= len(old):
        if old[line - 1].strip():
            return line
        line += step

    return None


def classify(
    start: str, path: str, old: list[bytes], ranges: tuple[int, int, int, int], units: dict[str, int]
) -> tuple[Owner, str, list[int]]:
    """Where one change belongs."""
    old_start, old_count, _, _ = ranges

    if old_count > 0:
        lines = range(old_start, old_start + old_count)
        written = [line for line in lines if old[line - 1].strip()] or list(lines)
        commits = [commit for line in written for commit in blame(start, path, line, line)]
        return owner_of(commits, units)

    # An insertion takes the unit of the written lines on either side of it.
    neighbours = [
        nearest_written(old, old_start, -1),
        nearest_written(old, old_start + 1, 1),
    ]
    commits = [
        commit
        for line in neighbours
        if line is not None
        for commit in blame(start, path, line, line)
    ]
    if not commits:
        return "unsure", "added where no line says whose it is", []

    owner, reason, touched = owner_of(commits, units)

    return owner, reason.replace("lines", "added between lines", 1), touched


def describe(hunk: Hunk) -> str:
    """Where a change sits, such as `lines 4-9`, by the starting tip's numbering."""
    if hunk.whole_file:
        return "the whole file"
    if hunk.old_count == 0:
        return f"after line {hunk.old_start}"
    if hunk.old_count == 1:
        return f"line {hunk.old_start}"

    return f"lines {hunk.old_start}-{hunk.old_start + hunk.old_count - 1}"


def target_of(text: str, last: int) -> int:
    """A placement's unit: a unit's number, or `new` for the unit after the last."""
    if text == "new":
        return last + 1
    if text.isdigit() and 1 <= int(text) <= last:
        return int(text)

    raise Stop(f'"{text}" is not a unit here. Name one from 1 to {last}, or new.')


def place(hunks: list[Hunk], places: dict[str, str], rest: str | None, last: int) -> None:
    """Give each new or unsure change the unit the person chose for it, refusing a conflicting one."""
    homeless = {hunk.path for hunk in hunks if not isinstance(hunk.owner, int)}
    for path in places:
        if path not in homeless:
            raise Stop(f"{path} has no new or unsure change to place.")

    for hunk in hunks:
        if isinstance(hunk.owner, int):
            continue

        chosen = places.get(hunk.path, rest)
        if chosen is None:
            continue

        unit = target_of(chosen, last)
        if hunk.touched and max(hunk.touched) > unit:
            raise Stop(
                f"{hunk.path}, {describe(hunk)}, cannot go in unit {unit}: "
                f"unit {max(hunk.touched)} wrote some of its lines, so the fold would "
                f"conflict when unit {max(hunk.touched)} is replayed. "
                f"Place it in unit {max(hunk.touched)} or later, or in new."
            )

        where = "a new unit" if unit > last else f"unit {unit}"
        hunk.reason = f"placed in {where}: {hunk.reason}"
        hunk.owner = unit


def plan(
    plan_file: Path,
    saved: str,
    unit_hashes: list[str],
    places: dict[str, str] | None = None,
    rest: str | None = None,
) -> int:
    """Map every change to a unit, print the table, and write the plan when all have a home."""
    start = git("rev-parse", "HEAD").decode().strip()
    units = {commit: number for number, commit in enumerate(unit_hashes, start=1)}
    last = len(unit_hashes)
    hunks: list[Hunk] = []

    for status, path in changed_files(start, saved):
        old = content(start, path)
        new = content(saved, path) or []
        ranges = hunk_ranges(start, saved, path)

        if status.startswith("A") or old is None:
            hunks.append(Hunk(path, 0, 0, 0, 0, "new", "a new file"))
            continue
        if status.startswith("T") or ranges is None:
            hunks.append(Hunk(path, 0, 0, 0, 0, "unsure", "not a change git can show as lines"))
            continue

        these = [Hunk(path, *each, *classify(start, path, old, each, units)) for each in ranges]
        if apply(old, new, these) != new:
            touched = sorted({unit for hunk in these for unit in hunk.touched})
            hunks.append(Hunk(path, 0, 0, 0, 0, "unsure", "its changes do not add back up", touched))
            continue

        hunks += these

    if not hunks:
        raise Stop("There is nothing uncommitted to sort.")

    place(hunks, places or {}, rest, last)

    width = max(len(hunk.path) for hunk in hunks)
    print(f"Sorted {len(hunks)} change(s) in {len({hunk.path for hunk in hunks})} file(s):")
    for hunk in sorted(hunks, key=lambda each: (str(each.owner), each.path, each.old_start)):
        owner = f"unit {hunk.owner}" if isinstance(hunk.owner, int) else hunk.owner
        print(f"  {owner:<8}  {hunk.path:<{width}}  {describe(hunk):<16}  {hunk.reason}")

    if any(not isinstance(hunk.owner, int) for hunk in hunks):
        print("result=stop")
        return 0

    new_unit = last + 1 if any(hunk.owner == last + 1 for hunk in hunks) else None
    plan_file.write_text(
        json.dumps(
            {
                "start": start,
                "saved": saved,
                "units": sorted({hunk.owner for hunk in hunks if isinstance(hunk.owner, int)}),
                "new_unit": new_unit,
                "written": [],
                "hunks": [asdict(hunk) for hunk in hunks],
            },
            indent=2,
        )
    )
    if new_unit is not None:
        print(f"new_unit={new_unit}")
    print("result=ready")

    return 0


def read_plan(plan_file: Path) -> dict:
    """The plan a sort set out with."""
    if not plan_file.exists():
        raise Stop("No sort is under way here. Start one with: just unit-sort")

    return json.loads(plan_file.read_text())


def hunks_of(recorded: dict) -> list[Hunk]:
    return [Hunk(**each) for each in recorded["hunks"]]


def state(
    start: str, saved: str, path: str, mine: list[Hunk], included: Callable[[int], bool]
) -> list[bytes] | None:
    """A file with only the included units' changes made, or None when it should not exist."""
    old = content(start, path)
    new = content(saved, path)
    chosen = [hunk for hunk in mine if isinstance(hunk.owner, int) and included(hunk.owner)]

    if any(hunk.whole_file for hunk in mine):
        return new if chosen else old
    if old is None:
        return None
    if new is None and len(chosen) == len(mine):
        return None

    return apply(old, new or [], chosen)


def write(plan_file: Path, unit: int) -> int:
    """Write each changed file as the tip should hold it once unit n has its share."""
    recorded = read_plan(plan_file)
    start: str = recorded["start"]
    saved: str = recorded["saved"]
    written: list[int] = recorded["written"]
    hunks = hunks_of(recorded)

    if unit not in recorded["units"]:
        raise Stop(f"The sort has nothing for unit {unit}. Its units are {recorded['units']}.")
    if written and unit <= written[-1]:
        raise Stop(f"Unit {unit} comes before unit {written[-1]}, which is already written. Units go lowest first.")

    for path in sorted({hunk.path for hunk in hunks}):
        mine = [hunk for hunk in hunks if hunk.path == path]
        before = state(start, saved, path, mine, lambda owner: owner < unit)
        after = state(start, saved, path, mine, lambda owner: owner <= unit)

        if content("HEAD", path) != before:
            raise Stop(
                f"{path} at the tip is not what the units below {unit} should have left.",
            )

        target = Path(path)
        if after is None:
            target.unlink(missing_ok=True)
        else:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(b"".join(after))

    recorded["written"] = [*written, unit]
    plan_file.write_text(json.dumps(recorded, indent=2))
    if unit == recorded.get("new_unit"):
        print(f'Wrote the new unit {unit}\'s share. Add it with: just unit-add "<message>"')
    else:
        print(f"Wrote unit {unit}'s share. Fold it in with: just unit-amend {unit}")

    return 0


def check(plan_file: Path) -> int:
    """Whether the tip and the working tree hold exactly the work the sort set out with."""
    recorded = read_plan(plan_file)
    differs = git("diff", "--name-only", recorded["saved"], "HEAD").decode().split()
    loose = git("status", "--porcelain").decode().strip()

    if differs or loose:
        print("✗ The tip does not hold the work the sort set out with.", file=sys.stderr)
        for path in differs:
            print(f"  differs: {path}", file=sys.stderr)
        if loose:
            print("  and there is uncommitted work in the tree", file=sys.stderr)
        return 1

    print("The tip holds exactly the work the sort set out with.")

    return 0


def restore(plan_file: Path) -> int:
    """Put the work the sort set out with back into the working tree."""
    recorded = read_plan(plan_file)

    for hunk_path in sorted({hunk.path for hunk in hunks_of(recorded)}):
        saved_lines = content(recorded["saved"], hunk_path)
        target = Path(hunk_path)
        if saved_lines is None:
            target.unlink(missing_ok=True)
        else:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(b"".join(saved_lines))
            if content("HEAD", hunk_path) is None:
                # Marked as wanted, so `finish` can see the file is back.
                git("add", "--intent-to-add", "--", hunk_path)

    print("The work the sort set out with is back in the tree, uncommitted.")

    return 0


def plan_command(plan_file: Path, saved: str, rest_of: list[str]) -> int:
    """Read the placements out of the plan step's arguments, then plan."""
    places: dict[str, str] = {}
    rest: str | None = None
    unit_hashes: list[str] = []
    remaining = list(rest_of)

    while remaining:
        argument = remaining.pop(0)
        if argument in ("--place", "--rest"):
            if not remaining:
                raise Stop(f"{argument} needs a value.")
            value = remaining.pop(0)
            if argument == "--rest":
                rest = value
                continue
            path, equals, target = value.rpartition("=")
            if not equals or not path or not target:
                raise Stop(f'--place takes <path>=<unit or new>, not "{value}".')
            places[path] = target
        else:
            unit_hashes.append(argument)

    return plan(plan_file, saved, unit_hashes, places, rest)


def main(arguments: list[str]) -> int:
    if len(arguments) < 2:
        print(__doc__, file=sys.stderr)
        return 2

    step, plan_file = arguments[0], Path(arguments[1]).resolve()
    try:
        # Paths in git's output are from the top of the checkout, so work from there.
        os.chdir(git("rev-parse", "--show-toplevel").decode().strip())
        if step == "plan" and len(arguments) >= 3:
            return plan_command(plan_file, arguments[2], arguments[3:])
        if step == "write" and len(arguments) == 3 and arguments[2].isdigit():
            return write(plan_file, int(arguments[2]))
        if step == "check" and len(arguments) == 2:
            return check(plan_file)
        if step == "restore" and len(arguments) == 2:
            return restore(plan_file)
    except Stop as stop:
        print(f"✗ {stop}", file=sys.stderr)
        return 1

    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
