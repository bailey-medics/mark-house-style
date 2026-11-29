"""Tests for finding and reserving a worktree, and for what it relies on.

Run with: python3 -m unittest discover -s scripts/worktree

The repositories are made up, in a temporary folder. The process list and
tmux are stand-ins, so no real Claude or worktree is looked at.
"""

from __future__ import annotations

import io
import json
import os
import subprocess
import sys
import tempfile
import threading
import unittest
from collections.abc import Sequence
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from typing import Any
from unittest import mock

import worktrees
from chat_state import is_empty, record
from processes import Process, Unreadable, claude_above, claudes_inside, read_process
from prompt import is_empty_prompt
from worktrees import Machine, Reservation, find_free, main, release, reserve, why_in_use

HOOK = Path(__file__).resolve().parent.parent.parent / "claude" / "hooks" / "chat-state.py"

# Lines as tmux gives them for a real prompt, seen in Claude Code 2.1.332.
RULE = "\x1b[38;5;244m" + "─" * 40
EMPTY = "\x1b[39m❯\xa0"
SUGGESTION = '❯\xa0\x1b[2mTry\x1b[0m \x1b[2m"write\x1b[0m \x1b[2ma\x1b[0m \x1b[2mtest"\x1b[0m'
DRAFT = "\x1b[39m❯\xa0draft text"


def git(folder: Path, *args: str) -> str:
    identity = ["-c", "user.name=Test", "-c", "user.email=test@example.com"]
    safe = ["-c", "core.hooksPath=/dev/null", "-c", "commit.gpgsign=false"]
    command = ["git", "-C", str(folder), *identity, *safe, *args]

    return subprocess.run(command, check=True, capture_output=True, text=True).stdout


class FakeTmux:
    """One session for the worktree, whose pane shows the three lines given."""

    def __init__(self, session: str = "turva-2", leader: int = 100) -> None:
        self.session = session
        self.panes = [f"%1 {leader}"]
        self.lines = [RULE, EMPTY, RULE]
        self.cursor = "8 0"

    def __call__(self, command: Sequence[str]) -> subprocess.CompletedProcess[str]:
        def answer(text: str) -> subprocess.CompletedProcess[str]:
            return subprocess.CompletedProcess(command, 0, text, "")

        if command[1] == "list-panes" and f"={self.session}" in command:
            return answer("\n".join(self.panes) + "\n")
        if command[1] == "display-message":
            return answer(self.cursor + "\n")
        if command[1] == "capture-pane":
            return answer("\n".join(self.lines) + "\n")

        return subprocess.CompletedProcess(command, 1, "", "can't find session")


class Case(unittest.TestCase):
    def setUp(self) -> None:
        holder = tempfile.TemporaryDirectory()
        self.addCleanup(holder.cleanup)
        self.home = Path(holder.name).resolve()
        self.proc = self.home / "proc"
        self.proc.mkdir()
        self.tmux = FakeTmux()
        self.machine = Machine(root=self.home / "state", proc=self.proc, tmux=self.tmux)

    def process(
        self,
        pid: int,
        *,
        cwd: Path | None = None,
        name: str = "claude",
        command: str = "claude",
        parent: int = 1,
        session: int = 100,
        started: int = 5000,
    ) -> Process:
        folder = self.proc / str(pid)
        folder.mkdir()
        rest = ["S", str(parent), "1", str(session), *["0"] * 15, str(started), "0"]
        # A name may hold spaces and brackets, which must not shift the fields.
        (folder / "stat").write_text(f"{pid} (a (b) c) {' '.join(rest)}\n")
        (folder / "comm").write_text(f"{name}\n")
        (folder / "cmdline").write_bytes(command.replace(" ", "\0").encode() + b"\0")
        if cwd is not None:
            (folder / "cwd").symlink_to(cwd)

        return Process(pid, parent, session, started)


class WorktreeCase(Case):
    """A made-up Turva, with turva-2 and turva-3 level with GitHub's main."""

    def setUp(self) -> None:
        super().setUp()
        self.github = self.home / "github.git"
        self.main = self.home / "turva"
        subprocess.run(["git", "init", "-q", "--bare", "-b", "main", self.github], check=True)
        subprocess.run(["git", "init", "-q", "-b", "main", self.main], check=True)
        git(self.main, "remote", "add", "origin", str(self.github))
        (self.main / "file.txt").write_text("one\n")
        git(self.main, "add", "-A")
        git(self.main, "commit", "-q", "-m", "One")
        git(self.main, "push", "-q", "-u", "origin", "main")
        self.two = self.worktree("turva-2")
        self.three = self.worktree("turva-3")
        self.said: list[str] = []

    def worktree(self, name: str) -> Path:
        path = self.home / name
        git(self.main, "worktree", "add", "-q", "--detach", str(path), "origin/main")

        return path

    def empty_chat(self, claude: Process) -> None:
        event = {"hook_event_name": "SessionStart", "source": "clear", "session_id": "a"}
        record(event, claude, 1, self.machine.root, self.proc)

    def reason(self) -> str:
        return why_in_use(self.machine, self.two) or "free"

    def free(self) -> str | None:
        made = find_free(self.machine, self.main, self.said.append)

        return Path(made.worktree).name if made is not None else None


class FindingAWorktree(WorktreeCase):
    def test_the_first_clean_worktree_with_no_claude_is_reserved(self) -> None:
        self.assertEqual(self.free(), "turva-2")
        self.assertEqual(self.free(), "turva-3")
        self.said.clear()
        self.assertIsNone(self.free())
        self.assertIn("turva-2 is in use: it has been reserved by", self.said[0])

    def test_only_numbered_worktrees_beside_the_main_checkout_count(self) -> None:
        for name in ("turva-1", "turva-02", "turva-port", "turva-2-old", "other/turva-9"):
            self.worktree(name)
        self.worktree("turva-10")

        found = worktrees.numbered_worktrees(self.machine, self.three)

        self.assertEqual([path.name for path in found], ["turva-2", "turva-3", "turva-10"])

    def test_locked_and_missing_worktrees_are_left_out(self) -> None:
        git(self.main, "worktree", "lock", str(self.two))
        subprocess.run(["rm", "-r", str(self.three)], check=True)

        self.assertEqual(worktrees.numbered_worktrees(self.machine, self.main), [])

    def test_being_behind_main_is_fine(self) -> None:
        (self.main / "file.txt").write_text("two\n")
        git(self.main, "commit", "-q", "-am", "Two")
        git(self.main, "push", "-q")

        self.assertEqual(self.free(), "turva-2")

    def test_a_failed_fetch_is_an_error_and_reserves_nothing(self) -> None:
        git(self.main, "remote", "set-url", "origin", str(self.home / "gone"))

        with self.assertRaises(worktrees.WorktreeError):
            self.free()

        self.assertEqual(worktrees.reservations(self.machine), [])


class WorkInAWorktree(WorktreeCase):
    def test_a_clean_worktree_is_free(self) -> None:
        self.assertEqual(self.reason(), "free")

    def test_a_changed_file(self) -> None:
        (self.two / "file.txt").write_text("changed\n")
        self.assertEqual(self.reason(), "it has 1 changed or untracked file")

    def test_untracked_files_inside_a_new_folder_are_each_counted(self) -> None:
        (self.two / "new").mkdir()
        (self.two / "new" / "a").touch()
        (self.two / "new" / "b").touch()
        self.assertEqual(self.reason(), "it has 2 changed or untracked files")

    def test_a_commit_that_is_not_in_main(self) -> None:
        git(self.two, "commit", "-q", "--allow-empty", "-m", "Mine")
        self.assertEqual(self.reason(), "it has 1 commit not in origin/main")

    def test_a_squash_merged_branch_counts_as_in_use(self) -> None:
        for folder in (self.two, self.main):
            (folder / "new.txt").write_text("same\n")
            git(folder, "add", "-A")
            git(folder, "commit", "-q", "-m", f"From {folder.name}")
        git(self.main, "push", "-q")
        self.assertEqual(self.reason(), "it has 1 commit not in origin/main")

    def test_each_git_operation_under_way(self) -> None:
        for name in worktrees.OPERATIONS:
            with self.subTest(name):
                path = self.two / git(self.two, "rev-parse", "--git-path", name).strip()
                path.touch()
                self.assertEqual(self.reason(), f"a git operation is under way ({name})")
                path.unlink()

    def test_a_folder_git_cannot_read(self) -> None:
        reason = why_in_use(self.machine, self.home / "nowhere") or "free"
        self.assertIn("it could not be checked", reason)


class ClaudeInAWorktree(WorktreeCase):
    def test_its_own_claude_with_an_empty_chat_and_prompt_is_free(self) -> None:
        self.empty_chat(self.process(101, cwd=self.two))
        self.assertEqual(self.reason(), "free")

    def test_a_suggestion_nobody_typed_does_not_count(self) -> None:
        self.empty_chat(self.process(101, cwd=self.two))
        self.tmux.lines[1] = SUGGESTION
        self.assertEqual(self.reason(), "free")

    def test_a_claude_in_another_worktree_does_not_count(self) -> None:
        self.process(101, cwd=self.three)
        self.process(102, cwd=self.home / "turva-22")
        self.assertEqual(self.reason(), "free")

    def test_a_cleared_chat_with_changed_files_is_in_use(self) -> None:
        self.empty_chat(self.process(101, cwd=self.two))
        (self.two / "file.txt").write_text("changed\n")
        self.assertEqual(self.reason(), "it has 1 changed or untracked file")

    def test_a_claude_with_nothing_recorded_is_in_use(self) -> None:
        self.process(101, cwd=self.two)
        self.assertEqual(self.reason(), "its Claude chat is in use")

    def test_a_resumed_chat_is_in_use(self) -> None:
        claude = self.process(101, cwd=self.two)
        event = {"hook_event_name": "SessionStart", "source": "resume", "session_id": "a"}
        record(event, claude, 1, self.machine.root, self.proc)
        self.assertEqual(self.reason(), "its Claude chat is in use")

    def test_text_at_the_prompt_is_in_use(self) -> None:
        self.empty_chat(self.process(101, cwd=self.two))
        self.tmux.lines[1] = DRAFT
        self.assertEqual(self.reason(), "its Claude's prompt is not empty")

    def test_a_pane_that_is_scrolled_back_is_in_use(self) -> None:
        self.empty_chat(self.process(101, cwd=self.two))
        self.tmux.cursor = "8 1"
        self.assertEqual(self.reason(), "its Claude's prompt is not empty")

    def test_a_claude_outside_tmux_is_in_use_even_in_a_folder_below(self) -> None:
        (self.two / "frontend").mkdir()
        self.empty_chat(self.process(101, cwd=self.two / "frontend", session=999))
        self.assertIn("outside the turva-2 session", self.reason())

    def test_a_claude_run_by_node_is_seen(self) -> None:
        command = "node /lib/node_modules/@anthropic-ai/claude-code/cli.js"
        self.process(101, cwd=self.two, name="node", command=command, session=999)
        self.assertIn("outside the turva-2 session", self.reason())

    def test_two_claudes_are_in_use(self) -> None:
        self.empty_chat(self.process(101, cwd=self.two))
        self.process(102, cwd=self.two)
        self.assertEqual(self.reason(), "2 Claudes are running in it")

    def test_a_session_with_two_panes_is_in_use(self) -> None:
        self.empty_chat(self.process(101, cwd=self.two))
        self.tmux.panes.append("%2 200")
        self.assertIn("not in one pane of the turva-2 session", self.reason())

    def test_a_claude_that_cannot_be_read_is_in_use(self) -> None:
        self.process(101, cwd=self.two)
        with mock.patch("processes.os.readlink", side_effect=PermissionError):
            self.assertIn("it could not be checked", self.reason())


class Reservations(WorktreeCase):
    def test_only_one_of_many_callers_wins(self) -> None:
        won: list[Reservation] = []
        barrier = threading.Barrier(8)

        def call() -> None:
            barrier.wait()
            made = reserve(self.machine, self.two)
            if made is not None:
                won.append(made)

        threads = [threading.Thread(target=call) for _ in range(8)]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join()

        self.assertEqual(len(won), 1)
        left = sorted(p.suffix for p in (self.machine.root / "reservations").iterdir())
        self.assertEqual(left, [".json"])

    def test_two_callers_at_once_get_different_worktrees(self) -> None:
        def beaten(machine: Machine, worktree: Path) -> Reservation | None:
            if worktree.name == "turva-2":
                reserve(machine, worktree)  # the other caller gets there first
            return reserve(machine, worktree)

        with mock.patch("worktrees.reserve", beaten):
            self.assertEqual(self.free(), "turva-3")
        self.assertIn("somebody else has just reserved it", self.said[0])

    def test_one_that_stops_being_free_as_it_is_reserved_is_given_back(self) -> None:
        def then_changed(machine: Machine, worktree: Path) -> Reservation | None:
            made = reserve(machine, worktree)
            if worktree.name == "turva-2":
                (worktree / "new.txt").touch()
            return made

        with mock.patch("worktrees.reserve", then_changed):
            self.assertEqual(self.free(), "turva-3")
        held = [Path(r.worktree).name for r in worktrees.reservations(self.machine)]
        self.assertEqual(held, ["turva-3"])

    def test_only_the_reservation_with_that_id_is_released(self) -> None:
        two, three = reserve(self.machine, self.two), reserve(self.machine, self.three)
        assert two is not None and three is not None

        release(self.machine, two.id)

        self.assertEqual(worktrees.reservations(self.machine), [three])
        with self.assertRaises(worktrees.WorktreeError):
            release(self.machine, two.id)

    def test_an_old_reservation_is_never_taken_over(self) -> None:
        made = reserve(self.machine, self.two)
        assert made is not None
        path = worktrees._reservation_path(self.machine, self.two)
        path.write_text(json.dumps({**made.__dict__, "at": "2020-01-01T00:00:00+00:00"}))

        self.assertEqual(self.free(), "turva-3")
        self.assertIn("since 2020-01-01", self.said[0])

    def test_a_reservation_that_cannot_be_read_is_in_use(self) -> None:
        reserve(self.machine, self.two)
        worktrees._reservation_path(self.machine, self.two).write_text("half a fi")

        self.assertIn("could not be checked", self.reason())
        self.assertIsNone(reserve(self.machine, self.two))

    def test_your_own_reservation_is_set_aside_and_no_other(self) -> None:
        made = reserve(self.machine, self.two)
        assert made is not None

        self.assertIsNone(why_in_use(self.machine, self.two, made.id))
        self.assertIn("not reserved by", why_in_use(self.machine, self.two, "other") or "")
        self.assertIn("not reserved by", why_in_use(self.machine, self.three, made.id) or "")


class Commands(WorktreeCase):
    def call(self, *args: str) -> tuple[int, str, str]:
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = main(args, self.machine)

        return code, out.getvalue(), err.getvalue()

    def test_free_then_list_then_release(self) -> None:
        code, out, _ = self.call("free", str(self.main))
        made = json.loads(out)
        self.assertEqual((code, made["worktree"]), (0, str(self.two)))

        self.assertIn(f"{self.two}  {made['reservation']}  since", self.call("list")[1])
        self.assertEqual(self.call("check", str(self.two))[0], 3)
        self.assertEqual(self.call("check", str(self.two), "--own", made["reservation"])[0], 0)
        self.assertEqual(self.call("release", made["reservation"])[0], 0)
        self.assertEqual(self.call("list")[1], "")

    def test_none_free_has_its_own_exit_code_and_says_why(self) -> None:
        for folder in (self.two, self.three):
            (folder / "new.txt").touch()

        code, out, err = self.call("free", str(self.main))

        self.assertEqual((code, out), (3, ""))
        self.assertEqual(err.count("is in use: it has 1 changed or untracked file."), 2)

    def test_a_release_that_matches_nothing_fails(self) -> None:
        code, _, err = self.call("release", "nothing")
        self.assertEqual((code, err), (1, "✗ There is no reservation nothing.\n"))


class ChatState(Case):
    def see(self, claude: Process, began: int, name: str, chat: str, source: str = "") -> bool:
        event: dict[str, Any] = {"hook_event_name": name, "session_id": chat, "source": source}
        record(event, claude, began, self.machine.root, self.proc)

        return is_empty(claude, self.machine.root)

    def test_a_fresh_start_and_a_clear_are_empty_and_every_other_start_is_used(self) -> None:
        sources = ("startup", "clear", "resume", "compact", "fork", "something-new", "")
        for i, source in enumerate(sources):
            with self.subTest(source):
                claude = self.process(200 + i)
                empty = self.see(claude, 10, "SessionStart", "a", source)
                self.assertEqual(empty, source in ("startup", "clear"))

    def test_a_message_makes_it_used_and_a_clear_makes_a_new_empty_chat(self) -> None:
        claude = self.process(101)
        self.assertTrue(self.see(claude, 10, "SessionStart", "a", "startup"))
        self.assertFalse(self.see(claude, 20, "UserPromptSubmit", "a"))
        self.assertTrue(self.see(claude, 30, "SessionStart", "b", "clear"))
        self.assertFalse(self.see(claude, 40, "UserPromptSubmit", "b"))

    def test_a_start_recorded_after_the_first_message_is_too_late(self) -> None:
        claude = self.process(101)
        self.assertFalse(self.see(claude, 20, "UserPromptSubmit", "a"))
        self.assertFalse(self.see(claude, 10, "SessionStart", "a", "startup"))

    def test_a_used_chat_never_goes_back_to_empty(self) -> None:
        claude = self.process(101)
        self.see(claude, 20, "UserPromptSubmit", "a")
        self.assertFalse(self.see(claude, 30, "SessionStart", "a", "startup"))

    def test_an_older_chats_start_cannot_make_a_newer_one_empty(self) -> None:
        claude = self.process(101)
        self.see(claude, 20, "SessionStart", "b", "clear")
        self.see(claude, 30, "UserPromptSubmit", "b")
        self.assertFalse(self.see(claude, 10, "SessionStart", "a", "startup"))
        # A late start must not hide which chat is the newest.
        self.assertFalse(self.see(claude, 40, "SessionStart", "b", "clear"))

    def test_two_hooks_that_began_together_cannot_be_put_in_order_so_it_is_used(self) -> None:
        claude = self.process(101)
        self.see(claude, 30, "UserPromptSubmit", "a")
        self.assertFalse(self.see(claude, 30, "SessionStart", "b", "clear"))

    def test_one_claude_cannot_make_another_empty(self) -> None:
        one, two = self.process(101), self.process(102)
        self.see(two, 10, "UserPromptSubmit", "b")
        self.assertTrue(self.see(one, 20, "SessionStart", "a", "clear"))
        self.assertFalse(is_empty(two, self.machine.root))

    def test_a_later_process_with_the_same_pid_does_not_count(self) -> None:
        claude = self.process(101)
        self.see(claude, 10, "SessionStart", "a", "startup")
        later = Process(claude.pid, claude.parent, claude.session, claude.started + 1)
        self.assertFalse(is_empty(later, self.machine.root))

    def test_an_event_that_cannot_be_understood_makes_it_used(self) -> None:
        claude = self.process(101)
        self.see(claude, 10, "SessionStart", "a", "startup")
        record({}, claude, 20, self.machine.root, self.proc)
        self.assertFalse(is_empty(claude, self.machine.root))

    def test_a_file_that_cannot_be_read_is_not_empty(self) -> None:
        claude = self.process(101)
        self.see(claude, 10, "SessionStart", "a", "startup")
        (self.machine.root / "chat-state" / "101.json").write_text("{")
        self.assertFalse(is_empty(claude, self.machine.root))

    def test_the_files_of_claudes_that_have_ended_are_removed(self) -> None:
        self.see(Process(999, 1, 1, 1), 10, "SessionStart", "a", "startup")
        self.see(self.process(101), 20, "SessionStart", "b", "startup")
        left = sorted(p.name for p in (self.machine.root / "chat-state").glob("*.json"))
        self.assertEqual(left, ["101.json"])


class TheHook(Case):
    def run_hook(self, text: str, pid: int = 300) -> subprocess.CompletedProcess[str]:
        env = {
            **os.environ,
            "XDG_STATE_HOME": str(self.home),
            "CHAT_STATE_PROC": str(self.proc),
            "CHAT_STATE_PID": str(pid),
        }
        command = [sys.executable, str(HOOK)]

        return subprocess.run(
            command, input=text, capture_output=True, text=True, env=env, check=False
        )

    def assert_silent(self, done: subprocess.CompletedProcess[str]) -> None:
        self.assertEqual((done.returncode, done.stdout, done.stderr), (0, "", ""))

    def test_it_records_for_the_claude_above_it_and_keeps_no_words(self) -> None:
        claude = self.process(101)
        self.process(200, name="sh", command="sh", parent=101)
        self.process(300, name="python3", command="python3", parent=200, started=6000)
        self.process(400, name="python3", command="python3", parent=200, started=6001)
        root = self.home / "mark-house-style"
        start = {"hook_event_name": "SessionStart", "source": "startup", "session_id": "a"}
        prompt = {"hook_event_name": "UserPromptSubmit", "session_id": "a", "prompt": "a secret"}

        self.assert_silent(self.run_hook(json.dumps(start)))
        self.assertTrue(is_empty(claude, root))

        self.assert_silent(self.run_hook(json.dumps(prompt), 400))
        self.assertFalse(is_empty(claude, root))
        self.assertNotIn("secret", (root / "chat-state" / "101.json").read_text())

    def test_whatever_happens_it_exits_0_and_prints_nothing(self) -> None:
        self.process(101)
        self.process(300, name="python3", command="python3", parent=101)
        for text, pid in (("", 300), ("not json", 300), ("[]", 300), ("{}", 999)):
            with self.subTest(text=text, pid=pid):
                self.assert_silent(self.run_hook(text, pid))


class Processes(Case):
    def test_a_name_with_brackets_and_spaces_does_not_shift_the_fields(self) -> None:
        made = self.process(101, parent=7, session=42, started=12345)
        self.assertEqual(read_process(101, self.proc), made)

    def test_there_may_be_no_process_or_no_claude_above_it(self) -> None:
        self.process(50, name="bash", command="bash")
        self.process(60, name="python3", command="python3", parent=50)
        self.assertIsNone(read_process(999, self.proc))
        self.assertIsNone(claude_above(60, self.proc))

    def test_a_claude_in_a_deleted_folder_is_still_found(self) -> None:
        self.process(101, cwd=Path(f"{self.home}/turva-2 (deleted)"))
        found = claudes_inside(self.home / "turva-2", self.proc)
        self.assertEqual([process.pid for process in found], [101])

    def test_a_process_that_cannot_be_read_is_an_error(self) -> None:
        (self.proc / "101" / "stat").mkdir(parents=True)
        with self.assertRaises(Unreadable):
            read_process(101, self.proc)


class Prompt(unittest.TestCase):
    def test_what_is_and_is_not_an_empty_prompt(self) -> None:
        coloured = "❯\xa0\x1b[38;5;2mtyped\x1b[0m"
        three_numbers = "❯\xa0\x1b[38;2;2;2;2mtyped\x1b[0m"
        question = "❯ No, exit"
        cases = {
            "empty": (RULE, EMPTY, RULE, True),
            "a suggestion": (RULE, SUGGESTION, RULE, True),
            "a draft": (RULE, DRAFT, RULE, False),
            "typing after a suggestion": (RULE, SUGGESTION + "x", RULE, False),
            "a draft in a colour numbered 2": (RULE, coloured, RULE, False),
            "a draft in a colour of three numbers": (RULE, three_numbers, RULE, False),
            "the first line of a longer draft": (RULE, EMPTY, "  more", False),
            "the last line of a longer draft": ("❯ first", "  ", RULE, False),
            "a question": ("", question, "  Yes, I trust this folder", False),
            "a shell": ("", "me@box:~$ ", "", False),
        }
        for name, (above, line, below, expected) in cases.items():
            with self.subTest(name):
                self.assertEqual(is_empty_prompt(above, line, below), expected)


if __name__ == "__main__":
    unittest.main()
