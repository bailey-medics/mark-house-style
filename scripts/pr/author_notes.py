#!/usr/bin/env python3
"""Split a pull request's author's notes into comments, and join them back.

`/pr-condense` replaces a pull request's description with a short summary
for its reviewers. The description it replaces, the author's notes, goes
into comments on the pull request instead, so nothing is lost, and the
landing skills keep it up to date there. `author-notes.sh` drives this
file; `just pr-notes` drives that.

GitHub refuses a comment over 65,536 characters, and a description of a
large piece of work can be longer. So the notes are split into parts, only
ever between one unit's `<details>` block and the next, so no unit's
section is cut in two. Each part opens with a header naming it:

    <!-- crp:author-notes 1/2 -->
    **Author's notes, part 1 of 2.** ...

    <the notes>

Joining the parts strips the headers and gives back the notes as they
were split, with one blank line between parts and one newline at the end.

Steps:

    split [--limit <characters>] <notes file> <out dir>
        Write part-1.md, part-2.md and so on to the out dir, and print
        their paths. Exit 2 when one unit's section alone is too long.
        The limit is for the tests; it defaults to LIMIT.
    join <out file> <part file>...
        Join the parts, in any order, back into the notes.
    number <part file>
        Print the part's number and the count of parts, as `k n`.
"""

import re
import sys
from pathlib import Path

LIMIT = 60_000
"""The most characters a part may hold, header included.

GitHub's limit for a comment is 65,536. The gap leaves room for the
longer links an uploaded image gets in place of its local path.
"""

HEADER_ROOM = 400
"""Characters kept back in each part for its header."""

HEADER = re.compile(r"^<!-- crp:author-notes (\d+)/(\d+) -->\n")
DETAILS = re.compile(r"^<details>", re.MULTILINE)


class NotesError(Exception):
    """The notes cannot be split or joined as asked."""


def header(number: int, count: int) -> str:
    """The lines a part opens with, ending in a blank line."""
    return (
        f"<!-- crp:author-notes {number}/{count} -->\n"
        f"**Author's notes, part {number} of {count}.** The description as "
        "it was written while building, unit by unit. The pull request's "
        "description is the summary for reviewers.\n"
        "\n"
    )


def pieces(notes: str) -> list[str]:
    """Cut the notes before each `<details>` block, keeping every character."""
    starts = [match.start() for match in DETAILS.finditer(notes)]
    bounds = [0, *[start for start in starts if start > 0], len(notes)]

    return [notes[begin:end] for begin, end in zip(bounds, bounds[1:]) if end > begin]


def split_notes(notes: str, limit: int = LIMIT) -> list[str]:
    """Split the notes into parts of at most `limit` characters each."""
    room = limit - HEADER_ROOM
    bodies: list[str] = []
    current = ""

    for piece in pieces(notes):
        if len(piece) > room:
            first_line = piece.splitlines()[0] if piece.strip() else ""
            raise NotesError(
                f"One section is {len(piece)} characters, over the {room} a "
                f"part can hold: {first_line[:120]}"
            )

        if current and len(current) + len(piece) > room:
            bodies.append(current)
            current = ""
        current += piece

    if current or not bodies:
        bodies.append(current)

    count = len(bodies)

    # GitHub and `gh` may add or drop newlines at a comment's end, so each
    # part ends in exactly one, and joining puts the gaps back.
    return [
        header(number, count) + body.rstrip("\n") + "\n"
        for number, body in enumerate(bodies, start=1)
    ]


def number_of(part: str) -> tuple[int, int]:
    """The part's number and the count of parts, from its header."""
    match = HEADER.match(part)
    if match is None:
        raise NotesError("This is not a part of the author's notes: it has no header.")

    return int(match.group(1)), int(match.group(2))


def join_parts(parts: list[str]) -> str:
    """Join the parts back into the notes, whatever order they come in."""
    if not parts:
        raise NotesError("There are no parts to join.")

    numbered: dict[int, str] = {}
    counts: set[int] = set()

    for part in parts:
        number, count = number_of(part)
        if number in numbered:
            raise NotesError(f"Part {number} is there twice.")
        numbered[number] = part
        counts.add(count)

    if len(counts) != 1:
        raise NotesError("The parts disagree on how many there are.")

    count = counts.pop()
    if sorted(numbered) != list(range(1, count + 1)):
        missing = sorted(set(range(1, count + 1)) - set(numbered))
        raise NotesError(f"Parts are missing: {', '.join(map(str, missing)) or 'none'}.")

    bodies: list[str] = []
    for number in range(1, count + 1):
        part = numbered[number]
        opening = header(number, count)
        if not part.startswith(opening):
            raise NotesError(f"Part {number}'s header has been changed.")
        bodies.append(part[len(opening):].rstrip("\n"))

    return "\n\n".join(bodies) + "\n"


def main(arguments: list[str]) -> int:
    """Run one step, as the module's docstring sets out."""
    if not arguments:
        print(__doc__, file=sys.stderr)
        return 1

    step, rest = arguments[0], arguments[1:]

    try:
        limit = LIMIT
        if step == "split" and len(rest) == 4 and rest[0] == "--limit":
            limit = int(rest[1])
            rest = rest[2:]

        if step == "split" and len(rest) == 2:
            notes = Path(rest[0]).read_text(encoding="utf-8")
            out = Path(rest[1])
            out.mkdir(parents=True, exist_ok=True)

            for number, part in enumerate(split_notes(notes, limit), start=1):
                path = out / f"part-{number}.md"
                path.write_text(part, encoding="utf-8")
                print(path)

            return 0

        if step == "join" and len(rest) >= 2:
            parts = [Path(path).read_text(encoding="utf-8") for path in rest[1:]]
            Path(rest[0]).write_text(join_parts(parts), encoding="utf-8")
            return 0

        if step == "number" and len(rest) == 1:
            number, count = number_of(Path(rest[0]).read_text(encoding="utf-8"))
            print(number, count)
            return 0
    except NotesError as error:
        print(f"author_notes: {error}", file=sys.stderr)
        return 2

    print(__doc__, file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
