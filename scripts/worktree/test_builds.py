"""Tests for making a worktree, and for starting a build in one.

Run with: python3 -m unittest discover -s scripts/worktree

The repositories are made up. tmux, Claude, the process list and every
set-up command are stand-ins, so no real session is ever typed into.
"""

from __future__ import annotations

import io
import json
import os
import shutil
import subprocess
from collections.abc import Callable, Sequence
from contextlib import redirect_stderr, redirect_stdout
from dataclasses import replace
from pathlib import Path
from unittest import mock

import new_worktree as making
import start_build as starting
from chat_state import record
from new_worktree import new_worktree, run_step
from processes import Process
from prompt import TrustQuestion, trust_question
from start_build import Hands, main
from test_worktrees import DRAFT, EMPTY, RULE, WorktreeCase, git
from worktrees import (
    Machine,
    Reservation,
    WorktreeError,
    made_path,
    release,
    reservation_of,
    reservations,
    reserve,
)

# Claude Code 2.1.332's trust question, as tmux showed it.
TRUST = """
──────────────────────────────────────────────────────────────────────
 Accessing workspace:

 {folder}

 Quick safety check: Is this a project you created or one you trust?
 (Like your own code, a well-known open source project, or work from
 your team). If not, take a moment to review what's in this folder
 first.

 Claude Code'll be able to read, edit, and execute files here.

 Security guide

 {no}
 {yes}

 Enter to confirm · Esc to cancel

"""


def trust_screen(folder: object, yes_chosen: bool = False) -> str:
    no, yes = "❯ No, exit", "  Yes, I trust this folder"
    if yes_chosen:
        no, yes = "  No, exit", "❯ Yes, I trust this folder"

    return TRUST.format(folder=folder, no=no, yes=yes)


class MakingAWorktree(WorktreeCase):
    def setUp(self) -> None:
        super().setUp()
        self.steps: list[tuple[list[str], Path]] = []
        self.failing = ""
        (self.main / ".gitignore").write_text(".env\n/.claude\n")
        (self.main / "app").mkdir()
        (self.main / "app" / "urls.txt").write_text("app\n")
        git(self.main, "add", "-A")
        git(self.main, "commit", "-q", "-m", "Ignore")
        git(self.main, "push", "-q")

    def step(self, command: Sequence[str], folder: Path) -> int:
        """Make worktrees for real, and only note any other command."""
        self.steps.append((list(command), folder))
        if self.failing and self.failing in " ".join(command):
            return 1

        return run_step(command, folder) if command[0] in ("git", str(self.own)) else 0

    @property
    def own(self) -> Path:
        return self.main / "scripts" / "worktree.sh"

    def make(self) -> Reservation:
        with redirect_stderr(io.StringIO()):
            return new_worktree(self.machine, self.main, self.step)

    def failure(self) -> str:
        with self.assertRaises(WorktreeError) as caught:
            self.make()

        return str(caught.exception)

    def own_script(self, number: int = 4) -> None:
        self.own.parent.mkdir(exist_ok=True)
        add = f'git worktree add -q -b "$1" "{self.home}/turva-{number}" origin/main'
        self.own.write_text(f"#!/usr/bin/env bash\n{add}\n")
        self.own.chmod(0o755)

    def test_the_shared_way_takes_the_lowest_free_number_at_main(self) -> None:
        made = self.make()

        worktree = Path(made.worktree)
        self.assertEqual(worktree, self.home / "turva-4")
        self.assertEqual(reservation_of(self.machine, worktree), made)
        head = git(worktree, "rev-parse", "HEAD")
        self.assertEqual(head, git(self.main, "rev-parse", "origin/main"))
        self.assertEqual(git(worktree, "branch", "--show-current"), "")

    def test_a_gap_is_used_and_there_is_no_limit(self) -> None:
        git(self.main, "worktree", "remove", str(self.two))
        names = [Path(self.make().worktree).name for _ in range(5)]

        self.assertEqual(names, [f"turva-{n}" for n in (2, 4, 5, 6, 7)])

    def test_a_folder_a_reservation_or_a_missing_worktree_takes_its_number(self) -> None:
        (self.home / "turva-4").mkdir()
        reserve(self.machine, self.home / "turva-5")
        shutil.rmtree(self.worktree("turva-6"))

        self.assertEqual(Path(self.make().worktree).name, "turva-7")

    def test_turva_is_linked_and_its_packages_are_installed(self) -> None:
        worktree = Path(self.make().worktree)

        self.assertEqual(
            self.steps[1:],
            [
                ([str(making.TURVA_LINK)], worktree),
                (["./s/frontend", "install"], worktree),
            ],
        )
        self.assertTrue(os.access(making.TURVA_LINK, os.X_OK))

    def test_ignored_files_are_copied_and_never_printed(self) -> None:
        for name in making.COPIED:
            (self.main / name).parent.mkdir(exist_ok=True)
            (self.main / name).write_text("made-up-secret\n")
            (self.main / name).chmod(0o600)
        said = io.StringIO()

        with redirect_stderr(said), redirect_stdout(said):
            worktree = Path(new_worktree(self.machine, self.main, self.step).worktree)

        for name in making.COPIED:
            self.assertEqual((worktree / name).read_text(), "made-up-secret\n")
            self.assertEqual((worktree / name).stat().st_mode & 0o777, 0o600)
        self.assertNotIn("made-up-secret", said.getvalue())

    def test_nothing_is_copied_when_git_does_not_ignore_one_of_them(self) -> None:
        (self.main / ".env").write_text("one\n")
        (self.main / ".claude").mkdir()
        (self.main / ".claude" / "settings.json").write_text("{}\n")
        (self.main / ".gitignore").write_text(".env\n")
        git(self.main, "commit", "-qam", "Stop ignoring it")
        git(self.main, "push", "-q")

        reason = self.failure()

        self.assertIn("does not ignore .claude/settings.json", reason)
        self.assertIn("turva-4 was left behind", reason)
        self.assertFalse((self.home / "turva-4" / ".env").exists())

    def test_a_linked_file_is_not_copied(self) -> None:
        (self.home / "elsewhere").write_text("one\n")
        (self.main / ".env").symlink_to(self.home / "elsewhere")

        self.assertFalse((Path(self.make().worktree) / ".env").exists())

    def test_a_failed_set_up_deletes_nothing_and_stays_reserved(self) -> None:
        self.failing = "./s/frontend"

        reason = self.failure()

        self.assertIn("frontend failed in turva-4", reason)
        self.assertTrue((self.home / "turva-4" / "file.txt").exists())
        held = reservation_of(self.machine, self.home / "turva-4")
        assert held is not None
        self.assertIn(f"worktrees.py release {held.id}", reason)
        self.failing = ""
        self.assertEqual(Path(self.make().worktree).name, "turva-5")

    def test_one_that_was_never_made_is_not_left_reserved_or_recorded(self) -> None:
        self.failing = "worktree add"

        self.assertIn("No folder was left behind", self.failure())
        self.assertEqual(reservations(self.machine), [])
        self.assertFalse((self.machine.root / "made").exists())

    def test_a_repositorys_own_script_is_used_with_a_branch_that_says_nothing(self) -> None:
        self.own_script()

        made = self.make()

        branch = f"feature/build-{made.id}"
        self.assertEqual(self.steps, [([str(self.own), branch], self.main)])
        self.assertEqual(git(Path(made.worktree), "branch", "--show-current").strip(), branch)

    def test_a_repositorys_own_recipe_is_used_and_is_found_only_in_its_justfile(self) -> None:
        def listing(text: str) -> Callable[..., subprocess.CompletedProcess[str]]:
            return lambda command: subprocess.CompletedProcess(command, 0, text, "")

        with mock.patch.object(making, "run_command", listing("worktree-create test")):
            self.assertIsNone(making.own_command(self.main))
            (self.main / "Justfile").write_text("")
            found = making.own_command(self.main)
            assert found is not None
            self.assertEqual((found[0], found[-1]), ("just", "worktree-create"))
            self.assertIn(str(self.main / "Justfile"), found)

        with mock.patch.object(making, "run_command", listing("worktree-created test")):
            self.assertIsNone(making.own_command(self.main))

    def test_an_own_command_that_makes_another_number_is_an_error(self) -> None:
        self.own_script(number=9)

        self.assertIn("did not make turva-4", self.failure())
        self.assertTrue((self.home / "turva-9").exists())

    def test_an_own_command_is_not_run_when_its_number_is_reserved(self) -> None:
        self.own_script()
        reserve(self.machine, self.home / "turva-4")

        self.assertIn("turva-4 is reserved already", self.failure())
        self.assertEqual(self.steps, [])

    def test_only_the_main_checkout_and_a_working_fetch_will_do(self) -> None:
        with self.assertRaisesRegex(WorktreeError, "not its repository's main checkout"):
            new_worktree(self.machine, self.two, self.step)

        git(self.main, "remote", "set-url", "origin", str(self.home / "gone"))
        self.failure()
        self.assertEqual((self.steps, reservations(self.machine)), ([], []))

    def test_what_was_made_is_recorded_until_it_is_released(self) -> None:
        made = self.make()
        path = made_path(self.machine, made.id)

        self.assertEqual(
            json.loads(path.read_text()),
            {"worktree": made.worktree, "checkout": str(self.main)},
        )
        release(self.machine, made.id)
        self.assertFalse(path.exists())


class Screen:
    """turva-2's tmux session, with Claude, its trust question or a shell in it."""

    def __init__(self, case: StartingABuild) -> None:
        self.case = case
        self.exists = False
        self.keys: list[str] = []
        self.prompt = EMPTY
        self.trust: str | None = None
        self.shell: str | None = None
        self.folder: object = case.two
        self.after_typing: Callable[[], None] = lambda: None
        self.takes_it = True

    def __call__(self, command: Sequence[str]) -> subprocess.CompletedProcess[str]:
        code, text = 0, ""
        if not self.exists or "=turva-2" not in command and "%1" not in command:
            code = 1
        elif command[1] == "list-panes":
            text = "%1 100\n"
        elif command[1] == "display-message":
            text = "8 0\n"
        elif command[1] == "capture-pane":
            text = self.shown("-S" in command)
        elif command[1] == "send-keys":
            self.key(command[-1])

        return subprocess.CompletedProcess(command, code, text, "no session" if code else "")

    def shown(self, some: bool) -> str:
        if self.shell is not None:
            return self.shell + "\n"
        if self.trust is not None:
            return self.trust if not some else "\n\n\n"

        return "\n".join([RULE, self.prompt, RULE]) + "\n"

    def key(self, key: str) -> None:
        self.keys.append(key)
        if self.trust is not None:
            if key == "Down":
                self.trust = trust_screen(self.folder, yes_chosen=True)
            elif key == "Enter":
                self.trust = None
                self.case.chat("SessionStart")
        elif self.shell is not None:
            if key == "Enter":
                self.shell = None
                self.case.claude_starts()
        elif key.startswith("/"):
            self.prompt += key
            self.after_typing()
        elif key == "Enter" and self.takes_it:
            self.case.chat("UserPromptSubmit")


class StartingABuild(WorktreeCase):
    def setUp(self) -> None:
        super().setUp()
        self.screen = Screen(self)
        self.machine = replace(self.machine, tmux=self.screen)
        self.steps: list[list[str]] = []
        self.banners: list[tuple[Path, str]] = []
        self.moves = True
        self.while_moving: Callable[[], None] = lambda: None
        self.claude: Process | None = None
        self.began = 0
        skills = self.home / "skills"
        (skills / starting.SKILL).mkdir(parents=True)
        (skills / starting.SKILL / "SKILL.md").write_text("made up\n")
        self.hands = Hands(
            step=self.step,
            banner=lambda worktree, message: self.banners.append((worktree, message)),
            pause=lambda seconds: None,
            skills=skills,
        )
        held = reserve(self.machine, self.two)
        assert held is not None
        self.held = held

    def step(self, command: Sequence[str], folder: Path) -> int:
        self.steps.append(list(command))
        self.assertEqual(folder, self.two)

        if command[0] == "just":
            if self.moves:
                git(self.two, "switch", "-q", "--detach", "origin/main")
            self.while_moving()
            return 0

        self.screen.exists = True
        self.claude_starts()

        return 0

    def chat(self, event: str) -> None:
        """Record what Claude's own hook would for this event."""
        assert self.claude is not None
        self.began += 1
        seen = {"hook_event_name": event, "source": "startup", "session_id": "a"}
        record(seen, self.claude, self.began, self.machine.root, self.proc)

    def claude_starts(self) -> None:
        self.claude = self.process(200, cwd=self.two)
        if self.screen.trust is None:
            self.chat("SessionStart")

    def running(self) -> None:
        self.screen.exists = True
        self.claude_starts()

    def made_by_kaiku(self, worktree: Path | None = None, checkout: Path | None = None) -> None:
        made = Reservation(self.held.id, str(worktree or self.two), "")
        making.record_made(self.machine, made, checkout or self.main)

    def start(
        self, id: str = "abc-123", worktree: Path | None = None, held: str | None = None
    ) -> tuple[str, str]:
        said = io.StringIO()
        args = [str(self.main), str(worktree or self.two), held or self.held.id, id]
        with redirect_stdout(said):
            code = main(args, self.machine, self.hands)

        found = json.loads(said.getvalue())
        self.assertEqual(code, starting.EXIT_CODES[found["state"]])
        self.assertEqual(len(self.banners), int(found["state"] in ("waiting", "unsure")))

        return found["state"], found["reason"]

    def assert_not_sent(self) -> None:
        self.assertNotIn("Enter", self.screen.keys)

    def test_a_new_chat_is_started_without_continue(self) -> None:
        self.assertEqual(self.start(), ("started", ""))

        self.assertEqual(self.steps[0], ["just", "-g", "stack-fresh"])
        new = self.steps[1]
        self.assertIn(str(starting.START_TMUX), new)
        self.assertEqual(new[new.index("-s") + 1], "turva-2")
        self.assertEqual(new[-1], "bash -lc 'claude --remote-control turva-2; exec bash'")
        self.assertNotIn("--continue", " ".join(new))
        self.assertEqual(self.screen.keys, ["/build-user-story abc-123", "Enter"])

    def test_an_empty_chat_is_used_once_it_is_moved_to_main(self) -> None:
        (self.main / "file.txt").write_text("two\n")
        git(self.main, "commit", "-qam", "Two")
        git(self.main, "push", "-q")
        self.running()

        self.assertEqual(self.start(), ("started", ""))
        self.assertEqual(len(self.steps), 1)
        self.assertEqual((self.two / "file.txt").read_text(), "two\n")

    def test_claude_is_started_again_from_an_idle_shell(self) -> None:
        self.screen.exists = True
        self.screen.shell = "somebody:~/turva-2$"
        self.process(100, name="bash", command="bash")

        self.assertEqual(self.start(), ("started", ""))
        command = f"cd {self.two} && claude --remote-control turva-2"
        self.assertEqual(self.screen.keys[:2], [command, "Enter"])

    def test_a_shell_in_use_is_never_typed_into(self) -> None:
        self.screen.exists = True
        self.process(100, name="bash", command="bash")
        self.screen.shell = "somebody:~/turva-2$ half typed"
        self.assertEqual(self.start()[0], "waiting")

        self.banners.clear()
        self.screen.shell = "somebody:~/turva-2$"
        self.process(101, name="vim", command="vim")
        self.assertEqual(self.start()[0], "waiting")
        self.assertEqual(self.screen.keys, [])

    def test_one_that_stopped_being_free_is_left_alone(self) -> None:
        (self.two / "new.txt").write_text("somebody's work\n")

        self.assertEqual(self.start()[0], "in-use")
        self.assertEqual((self.steps, self.screen.keys), ([], []))

    def test_it_is_checked_again_after_the_move(self) -> None:
        self.while_moving = lambda: (self.two / "new.txt").touch()

        self.assertEqual(self.start()[0], "in-use")
        self.assertEqual(self.screen.keys, [])

    def test_a_move_that_did_not_reach_main_fails(self) -> None:
        (self.main / "file.txt").write_text("two\n")
        git(self.main, "commit", "-qam", "Two")
        git(self.main, "push", "-q")
        self.moves = False

        state, reason = self.start()

        self.assertEqual((state, "not at origin/main" in reason), ("failed", True))

    def test_text_at_the_prompt_stops_it(self) -> None:
        self.screen.prompt = DRAFT

        state, reason = self.start()

        self.assertEqual((state, "prompt is not empty" in reason), ("waiting", True))
        self.assertEqual(self.screen.keys, [])

    def test_text_typed_at_the_same_moment_is_never_sent(self) -> None:
        def somebody_types() -> None:
            self.screen.prompt += " and mine"

        self.running()
        self.screen.after_typing = somebody_types

        self.assertEqual(self.start()[0], "waiting")
        self.assert_not_sent()

    def test_a_screen_that_cannot_be_read_after_typing_is_never_sent(self) -> None:
        def session_goes() -> None:
            self.screen.exists = False

        self.running()
        self.screen.after_typing = session_goes

        self.assertEqual(self.start()[0], "waiting")
        self.assert_not_sent()

    def test_one_sent_but_not_seen_to_start_is_unsure(self) -> None:
        self.screen.takes_it = False

        self.assertEqual(self.start()[0], "unsure")

    def test_a_claude_that_ends_after_it_was_sent_is_unsure(self) -> None:
        self.running()
        self.screen.takes_it = False
        self.screen.after_typing = lambda: (
            self.machine.root / "chat-state" / "200.json"
        ).unlink()

        self.assertEqual(self.start()[0], "unsure")

    def test_a_new_claude_with_nothing_recorded_waits(self) -> None:
        with mock.patch.object(self, "chat"):
            state, reason = self.start()

        self.assertEqual((state, "chat is in use" in reason), ("waiting", True))
        self.assertEqual(self.screen.keys, [])

    def test_the_trust_question_is_accepted_in_a_worktree_just_made(self) -> None:
        self.made_by_kaiku()
        self.screen.trust = trust_screen(self.two)

        self.assertEqual(self.start(), ("started", ""))
        self.assertEqual(
            self.screen.keys, ["Down", "Enter", "/build-user-story abc-123", "Enter"]
        )

    def test_the_trust_question_is_left_in_an_older_worktree(self) -> None:
        self.screen.trust = trust_screen(self.two)

        state, reason = self.start()

        self.assertEqual((state, "trust the folder" in reason), ("waiting", True))
        self.assertEqual(self.screen.keys, [])

    def test_the_trust_question_is_left_when_what_was_made_does_not_match(self) -> None:
        self.screen.trust = trust_screen(self.two)
        self.made_by_kaiku(worktree=self.three)

        self.assertEqual(self.start()[0], "waiting")
        self.assertEqual(self.screen.keys, [])

    def test_another_checkout_is_refused_for_the_trust_question(self) -> None:
        self.screen.trust = trust_screen(self.two)
        self.made_by_kaiku(checkout=self.home / "another")

        self.assertEqual(self.start()[0], "waiting")
        self.assertEqual(self.screen.keys, [])

    def test_the_trust_question_for_another_folder_is_left(self) -> None:
        self.made_by_kaiku()

        for folder in (self.three, f"{self.two}/app", self.home):
            with self.subTest(folder=folder):
                self.banners.clear()
                self.screen.exists = False
                self.screen.trust = trust_screen(folder)
                if self.claude is not None:
                    shutil.rmtree(self.proc / "200")
                self.assertEqual(self.start()[0], "waiting")
                self.assertEqual(self.screen.keys, [])

    def test_enter_is_not_pressed_unless_yes_is_chosen(self) -> None:
        self.made_by_kaiku()
        self.screen.trust = trust_screen(self.two)

        with mock.patch.object(self.screen, "key", self.screen.keys.append):
            self.assertEqual(self.start()[0], "waiting")
        self.assertEqual(self.screen.keys, ["Down"])

    def test_a_different_question_is_left(self) -> None:
        self.made_by_kaiku()
        self.screen.trust = "Choose a theme\n\n ❯ Dark\n   Light\n\n Enter to confirm\n"

        self.assertEqual(self.start()[0], "waiting")
        self.assertEqual(self.screen.keys, [])

    def test_an_id_that_is_not_allowed_does_nothing(self) -> None:
        for id in ("", "a b", "a;b", "a\n", "-a", "é", "../a", "a" * 33):
            with self.subTest(id=id), redirect_stderr(io.StringIO()):
                try:
                    self.assertEqual(self.start(id)[0], "failed")
                except SystemExit as refused:  # argparse takes "-a" as an option
                    self.assertEqual((id, refused.code), ("-a", 2))
        self.assertEqual((self.steps, self.screen.keys), ([], []))

    def test_a_skill_that_is_not_installed_does_nothing(self) -> None:
        self.hands = replace(self.hands, skills=self.home / "none")

        state, reason = self.start()

        self.assertEqual((state, "install.sh" in reason), ("failed", True))
        self.assertEqual(self.steps, [])

    def test_only_a_numbered_worktree_with_its_own_reservation_will_do(self) -> None:
        other = self.worktree("elsewhere")
        for worktree in (self.main, other):
            held = reserve(self.machine, worktree)
            assert held is not None
            self.assertEqual(self.start(worktree=worktree, held=held.id)[0], "failed")

        self.assertEqual(self.start(held="0123456789abcdef")[0], "in-use")
        self.assertEqual(self.start(worktree=self.three)[0], "in-use")
        self.assertEqual((self.steps, self.screen.keys), ([], []))


class TrustScreens(WorktreeCase):
    def test_only_the_known_question_is_recognised(self) -> None:
        screen = trust_screen("/made/up/turva-4")

        self.assertEqual(trust_question(screen), TrustQuestion("/made/up/turva-4", False))
        self.assertEqual(
            trust_question(trust_screen("/made/up", True)), TrustQuestion("/made/up", True)
        )
        for changed in (
            "",
            "somebody:~$ claude\n" + screen,
            screen + "more\n",
            screen.replace("/made/up/turva-4", "/made/up\n/turva-4"),
            screen.replace("Is this a project", "Is this the project"),
            screen.replace("❯ No, exit", "  No, exit"),
            screen.replace("  Yes, I trust", "❯ Yes, I trust"),
            screen.replace("Yes, I trust this folder", "Yes, I trust every folder"),
        ):
            with self.subTest(changed=changed):
                self.assertIsNone(trust_question(changed))


class RealHands(WorktreeCase):
    def test_a_step_runs_in_its_folder_without_what_could_mislead_it(self) -> None:
        told = {"STACK_REPO": "/elsewhere", "GIT_DIR": "/elsewhere", "VIRTUAL_ENV": "/elsewhere"}
        check = 'test -z "$STACK_REPO$GIT_DIR$VIRTUAL_ENV" && pwd > here'

        with mock.patch.dict(os.environ, told):
            self.assertEqual(run_step(["bash", "-c", check], self.home), 0)

        self.assertEqual((self.home / "here").read_text().strip(), str(self.home))

    def test_a_command_that_is_missing_fails(self) -> None:
        with redirect_stderr(io.StringIO()):
            self.assertEqual(run_step([str(self.home / "missing")], self.home), 127)

    def test_the_banner_names_the_worktree_and_says_why(self) -> None:
        queue = self.home / "banners.jsonl"

        with mock.patch.dict(os.environ, {"TURVA_NOTIFY_QUEUE": str(queue)}):
            starting.send_banner(self.two, "A build needs you: it was not ready")

        if os.uname().sysname == "Linux":
            banner = json.loads(queue.read_text())
            self.assertEqual(banner["title"], "Turva 2")
            self.assertIn("A build needs you", banner["body"])

    def test_the_machine_is_the_real_one_by_default(self) -> None:
        self.assertEqual(Hands().skills, Path.home() / ".claude" / "skills")
        self.assertEqual(Machine().proc, Path("/proc"))
