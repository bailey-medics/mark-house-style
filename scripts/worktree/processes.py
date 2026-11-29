"""Read what is running from /proc, so Claude can be found wherever it was started."""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

PROC = Path("/proc")


class Unreadable(Exception):
    """Something could not be read, so whatever depends on it counts as in use."""


@dataclass(frozen=True)
class Process:
    pid: int
    parent: int
    # The process session, which a tmux pane's first process leads.
    session: int
    # When it started, in the kernel's ticks since boot. With the pid, it
    # tells this process from a later one given the same pid.
    started: int


def read_process(pid: int, proc: Path = PROC) -> Process | None:
    """The process, or None when there is none with that pid."""
    try:
        text = (proc / str(pid) / "stat").read_text(encoding="utf-8", errors="replace")
    except (FileNotFoundError, ProcessLookupError):
        return None
    except OSError as error:
        raise Unreadable(f"process {pid} could not be read: {error}") from None

    # The name is in brackets, and may hold spaces and brackets of its own.
    fields = text.rpartition(")")[2].split()

    return Process(pid, int(fields[1]), int(fields[3]), int(fields[19]))


def is_claude(pid: int, proc: Path = PROC) -> bool:
    """Whether a process is Claude Code, from its name or its command line."""
    try:
        name = (proc / str(pid) / "comm").read_text(encoding="utf-8", errors="replace").strip()
        command = (proc / str(pid) / "cmdline").read_bytes().decode(errors="replace").split("\0")
    except (FileNotFoundError, ProcessLookupError):
        return False
    except OSError as error:
        raise Unreadable(f"process {pid} could not be read: {error}") from None

    return (
        name == "claude"
        or os.path.basename(command[0]) == "claude"
        or any("claude-code/cli" in part for part in command[1:2])
    )


def claudes_inside(folder: Path, proc: Path = PROC) -> list[Process]:
    """Every Claude working in the folder, in tmux, in VS Code or anywhere else."""
    inside: list[Process] = []

    for entry in sorted(proc.iterdir()):
        if not entry.name.isdecimal() or not is_claude(int(entry.name), proc):
            continue

        process = read_process(int(entry.name), proc)
        if process is None:
            continue

        try:
            cwd = Path(os.readlink(entry / "cwd").removesuffix(" (deleted)"))
        except (FileNotFoundError, ProcessLookupError):
            continue  # it has ended since it was listed
        except OSError as error:
            raise Unreadable(f"where Claude {process.pid} is working is not known") from error

        if cwd == folder or folder in cwd.parents:
            inside.append(process)

    return inside


def claude_above(pid: int, proc: Path = PROC) -> Process | None:
    """The nearest Claude that started a process, such as a hook's own Claude."""
    process = read_process(pid, proc)

    while process is not None and process.parent > 1:
        process = read_process(process.parent, proc)
        if process is not None and is_claude(process.pid, proc):
            return process

    return None
