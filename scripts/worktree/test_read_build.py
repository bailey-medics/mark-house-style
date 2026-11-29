"""Tests for checking that a build was handed to a worktree.

Run with: python3 -m unittest discover -s scripts/worktree

The repositories, the meeting and the story are all made up.
"""

from __future__ import annotations

import io
import json
import os
from contextlib import chdir, redirect_stderr, redirect_stdout
from pathlib import Path
from unittest import mock

from read_build import GUIDES, Refused, main, read_build
from test_worktrees import WorktreeCase
from worktrees import release, reserve

ID = "abc-123"


class ReadingABuild(WorktreeCase):
    def setUp(self) -> None:
        super().setUp()
        self.state = self.home / "xdg"
        self.builds = self.state / "kaiku" / "builds"
        self.meeting = self.home / "recordings" / "2026-01-02-0900"
        self.story = self.meeting / "stories" / "1.md"
        self.story.parent.mkdir(parents=True)
        self.story.write_text("a made-up story\n")
        held = reserve(self.machine, self.two)
        assert held is not None
        self.held = held
        self.build: dict[str, object] = {
            "id": ID,
            "date": "2026-01-02T09:30:00+00:00",
            "repository": "turva",
            "checkout": str(self.main),
            "worktree": str(self.two),
            "reservation": held.id,
            "meeting": str(self.meeting),
            "story": str(self.story),
        }

    def read(
        self, here: Path | None = None, changed: dict[str, object] | None = None
    ) -> dict[str, str]:
        folder = self.builds / ID
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "build.json").write_text(json.dumps({**self.build, **(changed or {})}))

        return read_build(ID, here or self.two, self.machine, self.builds)

    def assert_refused(self, why: str, here: Path | None = None, **changed: object) -> None:
        with self.assertRaisesRegex(Refused, why):
            self.read(here, changed)

    def test_a_build_that_matches_is_accepted_from_any_folder_in_its_worktree(self) -> None:
        below = self.two / "below"
        below.mkdir()

        for here in (self.two, below):
            found = self.read(here)
            self.assertEqual(found["story"], str(self.story))
            self.assertEqual(found["frames"], str(self.meeting / "story-frames"))
            self.assertEqual(found["guide"], str(GUIDES / "turva.md"))
            self.assertEqual(found["reservation"], self.held.id)

    def test_every_field_must_be_there_and_be_text(self) -> None:
        for field in self.build:
            for value in (None, 1):
                refused = self.assertRaisesRegex(Refused, "not complete")
                with self.subTest(field=field, value=value), refused:
                    self.read(changed={field: value})

    def test_an_id_that_is_not_allowed_missing_or_another_builds(self) -> None:
        for id in ("", "..", "../abc-123", "a b", "unknown"):
            with self.subTest(id=id), self.assertRaises(Refused):
                read_build(id, self.two, self.machine, self.builds)

        self.build["id"] = "def-456"
        self.assert_refused("another build")

    def test_a_record_that_is_a_link(self) -> None:
        self.read()
        (self.builds / ID).rename(self.builds / "real")
        (self.builds / ID).symlink_to(self.builds / "real")

        with self.assertRaisesRegex(Refused, "a link"):
            read_build(ID, self.two, self.machine, self.builds)

    def test_another_worktree_the_main_checkout_or_somewhere_else(self) -> None:
        self.assert_refused("another worktree", here=self.three)
        self.assert_refused("another worktree", here=self.main)
        self.assert_refused("could not be checked", here=self.home)
        self.assert_refused("not a numbered one", here=self.main, worktree=str(self.main))

    def test_another_repository(self) -> None:
        self.assert_refused("could not be checked", checkout=str(self.three))
        self.assert_refused("could not be checked", checkout=str(self.home))

    def test_a_reservation_that_is_anothers_or_has_gone(self) -> None:
        self.assert_refused("not held", reservation="0123456789abcdef")
        release(self.machine, self.held.id)
        self.assert_refused("not held")

    def test_only_the_meetings_own_numbered_story(self) -> None:
        other = self.meeting / "transcript.md"
        other.write_text("made up\n")
        notes = self.story.with_name("notes.md")
        notes.write_text("made up\n")
        for path in (other, notes, self.story.parent / ".." / "stories" / "1.md", "stories/1.md"):
            with self.subTest(path=path):
                self.assert_refused("its story is", story=str(path))

    def test_a_story_that_is_missing_or_a_link(self) -> None:
        linked = self.story.with_name("2.md")
        linked.symlink_to(self.story)

        self.assert_refused("is a link", story=str(linked))
        self.assert_refused("missing", story=str(self.story.with_name("3.md")))

    def test_a_repository_with_no_guide(self) -> None:
        for name in ("juttu", "SKILL", "../build-user-story/turva", ""):
            with self.subTest(name=name):
                self.assert_refused("no guide", repository=name)

    def test_the_command_prints_where_things_are_and_nothing_from_the_story(self) -> None:
        self.read()
        out, errors = io.StringIO(), io.StringIO()

        with mock.patch.dict(os.environ, {"XDG_STATE_HOME": str(self.state)}):
            with chdir(self.two), redirect_stdout(out):
                self.assertEqual(main([ID], self.machine), 0)
            with chdir(self.three), redirect_stderr(errors):
                self.assertEqual(main([ID], self.machine), 1)

        self.assertEqual(json.loads(out.getvalue())["worktree"], str(self.two))
        self.assertNotIn("a made-up story", out.getvalue())
        self.assertIn("refused: it was handed to another worktree", errors.getvalue())
