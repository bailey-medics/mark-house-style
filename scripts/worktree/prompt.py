"""Whether Claude's prompt in a tmux pane is empty, so nothing typed is lost.

An empty prompt is a line holding only Claude's prompt mark, between two
ruled lines. Claude's own suggestions there are dim and were never typed,
so they are left out. The cursor alone says nothing: it is in the same
place with nothing typed and with a draft when moved to the start. A
screen that looks any other way, such as a question, is not empty.
"""

from __future__ import annotations

import re

MARK = "❯"
RULE = "─"

# A colour or style, such as "\x1b[2m" for dim, and any other escape.
STYLE = re.compile(r"\x1b\[([0-9;:]*)m")
ESCAPE = re.compile(r"\x1b\[[0-9;:?]*[A-Za-z]|\x1b[()][A-Z0-9]|[\x0e\x0f]")


def _dim_after(codes: str, dim: bool) -> bool:
    """Whether text is dim after a style, whose colour numbers are not styles."""
    parts = codes.split(";")
    i = 0

    while i < len(parts):
        code = parts[i]
        if code in ("38", "48", "58"):  # a colour: 5 and one number, or 2 and three
            i += {"5": 3, "2": 5}.get(parts[i + 1] if i + 1 < len(parts) else "", 1)
            continue
        if code in ("", "0", "22"):
            dim = False
        elif code == "2":
            dim = True
        i += 1

    return dim


def typed(line: str) -> str:
    """The line without its styles and without any dim text."""
    kept: list[str] = []
    dim = False
    end = 0

    for style in STYLE.finditer(line):
        if not dim:
            kept.append(line[end : style.start()])
        dim = _dim_after(style.group(1), dim)
        end = style.end()

    if not dim:
        kept.append(line[end:])

    return ESCAPE.sub("", "".join(kept))


def _is_rule(line: str) -> bool:
    text = ESCAPE.sub("", STYLE.sub("", line)).strip()

    return bool(text) and set(text) == {RULE}


def is_empty_prompt(above: str, at_cursor: str, below: str) -> bool:
    """Whether three lines, the cursor's in the middle, are an empty prompt."""
    return _is_rule(above) and _is_rule(below) and typed(at_cursor).strip() == MARK
