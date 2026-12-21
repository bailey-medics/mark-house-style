---
name: repo-join
description: Join a new repository to Mark's set-up - its tmux sessions, tab titles, banners and the name the banner speaks, the VS Code checkout name and an icon, drawn when none is given, and how it lands work
argument-hint: "<folder> [icon.png]"
---

# Join a repository to the set-up

Running `/repo-join` is the request to make the changes below, in
mark-house-style and in the new repository, for this run only. It does
the same as the commit that joined Kaiku, `6e82084` in mark-house-style:
read that commit's diff first, since it is the pattern for every step.

The argument was: `$ARGUMENTS`

## Work out the names

- **The folder** is the first argument, a folder under `~/github`, such as
  `owl-notes`. It must be a git checkout. If it is not, stop and say so.
- **The icon** is the second argument, a picture file, if one was given.
- **The label** is the folder with each word capitalised and hyphens as
  spaces, `owl-notes` as "Owl Notes": the same rule `notification.sh` uses
  for the banner's title. The tab titles, the VS Code name and the spoken
  name all use it.
- **The voice** is what macOS says when the banner shows: the label, as
  for Kaiku. If the label is not an English word and `say` would read it
  wrongly, as with Turva, Juttu and Digest, it needs a sound-alike in
  `speak()` in `scripts/notification/notification-show.sh`.

Say, in one short list, the folder, the label, what will be spoken and
whether an icon was given. Then carry on: nobody needs to confirm it.

**Refuse, and say why, when:**

- **The folder is already joined.** Its name is already in
  `scripts/tmux/checkout-names.sh`, or in `vscode/checkout-name/names.js`.
- **It has numbered worktrees**, such as `owl-notes-2`. This skill joins
  a repository with one checkout, as Arnie, Digest and Kaiku are. Turva
  and Juttu show what worktrees need, and that is a change to plan first.

**A repository with its own `scripts/<folder>-session` is joined as
usual.** That script starts its session at boot, as Arnie's and Digest's
do, and `claude-session.sh` already uses it when it is there. Leave the
folder out of `started_here()` in `scripts/tmux/start-sessions.sh`, as
Arnie and Digest are, since its own service starts it. Say so in the
comment there and in `scripts/tmux/README.md`.
- **Its label would clash** with a tmux session another project already
  uses, such as `q1`, `turva` or `owl`.

## Change mark-house-style

Work in `~/github/mark-house-style`, on `main`. Add the folder beside
`kaiku` in each of these places, in the same way and in the same order of
the lists:

1. **`scripts/tmux/checkout-names.sh`**: its line in the table at the
   top, the `arnie | digest | kaiku)` case, and `CHECKOUT_REFUSAL`.
2. **`scripts/tmux/claude-session.sh` and `scripts/tmux/tmux-window.sh`**:
   the comments that list the projects, and the "Run this from" messages.
3. **`scripts/tmux/titles.conf`**: the comments, then `CLAUDE_SESSION`,
   `LABEL` (one more nested `#{?#{==:...}}` before `Owl`, and one more
   closing brace), `SHELL_SESSION` and `SHELL_TITLE`.
4. **`just/session.just`**: the list of projects in the opening comment.
5. **`scripts/notification/notification.sh`**: the folder and
   `<folder>-[0-9]*` in the `spoken="$label"` case. If the voice needs a
   sound-alike, add it to `speak()` in `notification-show.sh` too.
6. **`vscode/checkout-name/names.js`**: `["<folder>", "<label>"]` in
   `SHORT_NAMES`.
7. **`vscode/checkout-name/terminals.js`**: `["<folder>", "<folder>.png"]`
   in `PROJECT_IMAGES`.
8. **`scripts/notification/README.md`**: the folder in the list of icons,
   with a few words on its picture, and in the list of files drawn at 1024
   by 1024.

## Make the icon

The banner icon is `scripts/notification/icons/<folder>.png`, 1024 by
1024, solid to the edges.

- **With an icon given:** look at it first. Bring it to 1024 by 1024 with
  the Pillow in `~/.venvs/notifier`, filling the square with its own
  background colour if it is not square. Never stretch it.
- **With none:** run `just -g notifier-icon <folder> <letters>`. The
  letters are the label's initials, one to three of them, such as `ON` for
  "Owl Notes", or the first letter alone for a one-word name. A colour is
  picked from the folder's name. Look at the result.

Then run `just -g checkout-name-icons` for the 64 pixel tab picture. It
makes every tab picture again: only the new one should show as changed.

## Update the tests

Add the folder beside `kaiku` in each test that lists Kaiku, as `6e82084`
did:

- **`scripts/tmux/tests/titles.bats`**: its tab with a topic, alone, and
  its shells.
- **`scripts/tmux/tests/claude-session.bats`**: the refusal message, and a
  test that its session carries on its conversation.
- **`scripts/tmux/tests/tmux-window.bats`**: the refusal messages, and its
  shells.
- **`scripts/notification/tests/notification.bats`**: its title and
  spoken name, and its icon.
- **`vscode/checkout-name/tests/install.bats`, `names.test.js` and
  `terminals.test.js`**: its icon and its name.

Then run, from mark-house-style, and report each command and its result:

```bash
just -g session-test
bats scripts/notification/tests
just -g checkout-name-test
```

## Connect the new repository

Write `.claude/settings.local.json` in the new repository, with the three
banner hooks: `Stop`, `PreToolUse` for `AskUserQuestion`, and
`Notification` for `permission_prompt`. Copy them from Kaiku's
`.claude/settings.local.json`. If the file is already there, add the hooks
to it and keep what it holds.

Check `git -C <repo> check-ignore .claude/settings.local.json` says it is
ignored, since the hooks hold a home folder path. If it is not, stop and
say so.

## Record how the new repository lands work

`/f` and `/cp` read this from the new repository's own `CLAUDE.md` or
`AGENTS.md`, on GitHub's `main`. Without it, `/f` uses pull requests.

1. **Run** `~/github/mark-house-style/scripts/landing-mode.sh --new <repo>`.
   If it fails, stop and report what it said. If it prints `main`, the
   choice is recorded: carry on.
   If it prints `branch` or `local`, the choice is already recorded in
   mark-house-style's `projects/` folder: carry on. Any other answer is
   one this skill does not know: stop and report it.
2. **If it prints `pr`, read both files**, in the checkout and on
   `origin/main`. If either already says how changes reach `main`, the
   choice is recorded, or is waiting to be pushed: say which, and carry on.
3. **Otherwise ask, with the question dialog:** pull requests
   (recommended), or direct commits to `main`. Never choose for the
   person.
4. **Add the answer** to the repository's `CLAUDE.md`, or to `AGENTS.md`
   when that is where its instructions are. If there is neither, write a
   `CLAUDE.md` with the repository's name as its heading. Use one of
   these lines, in these words, since the check looks for them:

   ```markdown
   - **This repository takes direct commits to `main`.** No branches or pull requests.
   - **Every change reaches `main` through a pull request.** Never commit or push directly to `main`.
   ```

The line counts once it is on GitHub's `main`. Until then `/cp` refuses a
repository whose instructions on GitHub lack it, so the person commits
that first change, or asks for it in their own words. Where GitHub's
`main` has neither file yet, `/cp` reads the new one and can land it.

## Finish

**Commit nothing.** Leave the changes for the person to read, and to land
with `/cp mark-house-style` when they are happy.

If a line on how work lands was added, say it still needs committing in
the new repository, and how, as above.

End with what is left to do by hand, on the Mac:

- **`just -g rfb`** builds the new banner's app with its icon, once the
  changes are pushed.
- **`just -g checkout-name-install`** puts the new name and tab picture in
  VS Code. Then reload the window.
- **`just -g cc`** in the new repository starts its Claude session, which
  is the first that reads the hooks.
