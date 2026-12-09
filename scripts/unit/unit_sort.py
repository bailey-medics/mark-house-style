#!/usr/bin/env python3
"""Sort uncommitted work into the units of a branch it belongs to.

`unit.sh sort` calls this; `/srpd` drives it through `just unit-sort`.

A change belongs to the unit that last wrote the lines it touches, as
`git blame` says at the branch's tip. A change to lines the branch did not
write, a new file, or a change whose lines several units wrote, has no one
home: it is shown as new work or as unsure, and the sort stops there, so a
person decides. Nothing is ever made into a new unit here.

Steps, each run by `unit.sh sort <step>`:

    plan <plan file> <saved commit or -> <unit hash>...
        Map every change to a unit and print the table. Write the plan
        only when every change has a home, and print `result=ready`;
        otherwise print `result=stop` and write nothing.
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
from dataclasses import asdict, dataclass
from pathlib import Path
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


def owner_of(commits: list[str], units: dict[str, int]) -> tuple[Owner, str]:
    """Where lines belong, from the commits that wrote them."""
    owners = {units.get(commit) for commit in commits}

    if owners == {None}:
        return "new", "lines written before this branch"
    if None in owners:
        return "unsure", "lines from this branch and from before it"
    if len(owners) > 1:
        numbers = sorted(owner for owner in owners if owner is not None)
        return "unsure", "lines from units " + " and ".join(str(number) for number in numbers)

    (number,) = owners
    assert number is not None

    return number, f"lines unit {number} wrote"


def nearest_written(old: list[bytes], line: int, step: int) -> int | None:
    """The nearest line from this one, going by step, that is not blank, as a line number."""
    while 1 <= line <= len(old):
        if old[line - 1].strip():
            return line
        line += step

    return None


def classify(start: str, path: str, old: list[bytes], ranges: tuple[int, int, int, int], units: dict[str, int]) -> tuple[Owner, str]:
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
        return "unsure", "added where no line says whose it is"

    owner, reason = owner_of(commits, units)

    return owner, reason.replace("lines", "added between lines", 1)


def untracked() -> list[str]:
    """Files git does not track yet and does not ignore."""
    listed = git("ls-files", "--others", "--exclude-standard", "-z").split(b"\0")

    return [path.decode() for path in listed if path]


def describe(hunk: Hunk) -> str:
    """Where a change sits, such as `lines 4-9`, by the starting tip's numbering."""
    if hunk.old_count == 0:
        return f"after line {hunk.old_start}"
    if hunk.old_count == 1:
        return f"line {hunk.old_start}"

    return f"lines {hunk.old_start}-{hunk.old_start + hunk.old_count - 1}"


def plan(plan_file: Path, saved: str, unit_hashes: list[str]) -> int:
    """Map every change to a unit, print the table, and write the plan when all have a home."""
    start = git("rev-parse", "HEAD").decode().strip()
    units = {commit: number for number, commit in enumerate(unit_hashes, start=1)}
    hunks: list[Hunk] = []

    for path in untracked():
        hunks.append(Hunk(path, 0, 0, 0, 0, "new", "a new file"))

    if saved != "-":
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

            these = [
                Hunk(path, *each, *classify(start, path, old, each, units)) for each in ranges
            ]
            if apply(old, new, these) != new:
                hunks.append(Hunk(path, 0, 0, 0, 0, "unsure", "its changes do not add back up"))
                continue

            hunks += these

    if not hunks:
        raise Stop("There is nothing uncommitted to sort.")

    width = max(len(hunk.path) for hunk in hunks)
    print(f"Sorted {len(hunks)} change(s) in {len({hunk.path for hunk in hunks})} file(s):")
    for hunk in sorted(hunks, key=lambda each: (str(each.owner), each.path, each.old_start)):
        owner = f"unit {hunk.owner}" if isinstance(hunk.owner, int) else hunk.owner
        print(f"  {owner:<8}  {hunk.path:<{width}}  {describe(hunk):<16}  {hunk.reason}")

    if any(not isinstance(hunk.owner, int) for hunk in hunks):
        print("result=stop")
        return 0

    plan_file.write_text(
        json.dumps(
            {
                "start": start,
                "saved": saved,
                "units": sorted({hunk.owner for hunk in hunks if isinstance(hunk.owner, int)}),
                "written": [],
                "hunks": [asdict(hunk) for hunk in hunks],
            },
            indent=2,
        )
    )
    print("result=ready")

    return 0


def read_plan(plan_file: Path) -> dict:
    """The plan a sort set out with."""
    if not plan_file.exists():
        raise Stop("No sort is under way here. Start one with: just unit-sort")

    return json.loads(plan_file.read_text())


def hunks_of(recorded: dict) -> list[Hunk]:
    return [Hunk(**each) for each in recorded["hunks"]]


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
        old = content(start, path) or []
        new = content(saved, path) or []
        mine = [hunk for hunk in hunks if hunk.path == path]
        before = apply(old, new, [hunk for hunk in mine if isinstance(hunk.owner, int) and hunk.owner < unit])
        after = apply(old, new, [hunk for hunk in mine if isinstance(hunk.owner, int) and hunk.owner <= unit])
        tip = content("HEAD", path)

        if (tip or []) != before:
            raise Stop(
                f"{path} at the tip is not what the units below {unit} should have left.",
            )

        target = Path(path)
        finished = all(isinstance(hunk.owner, int) and hunk.owner <= unit for hunk in mine)
        if finished and content(saved, path) is None:
            target.unlink(missing_ok=True)
        else:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(b"".join(after))

    recorded["written"] = [*written, unit]
    plan_file.write_text(json.dumps(recorded, indent=2))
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

    print("The work the sort set out with is back in the tree, uncommitted.")

    return 0


def main(arguments: list[str]) -> int:
    if len(arguments) < 2:
        print(__doc__, file=sys.stderr)
        return 2

    step, plan_file = arguments[0], Path(arguments[1]).resolve()
    try:
        # Paths in git's output are from the top of the checkout, so work from there.
        os.chdir(git("rev-parse", "--show-toplevel").decode().strip())
        if step == "plan" and len(arguments) >= 3:
            return plan(plan_file, arguments[2], arguments[3:])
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
