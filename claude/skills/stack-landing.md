# Landing work on a stack

`/crpd` and `/arpd` read this file when
`~/github/mark-house-style/scripts/landing-mode.sh` prints `pr` for the
repository, after the shared rules in `landing.md`, beside it. Each unit
of work is its own stacked branch with its own pull request: `/crpd` lands
uncommitted work as a new stacked branch, and `/arpd` folds it into the
branch already checked out. This file holds what is particular to
stacks: the stack checks, the push, how a unit's change is read, the title
and the git commands that are never run by hand.

**The stack recipes are `just stack-*`.** In a repository whose justfile
imports the global one, run them as written; anywhere else, run them as
`just -g stack-*`.

## Never, on a stack

These hold on every run, beside the Never list in `landing.md`.

- **Never run `git rebase` yourself.** On a stack the correct base is the
  branch below, not `origin/main`, and rebasing onto `main` flattens the
  stack. `just stack-rebase` cascades onto parents, carries the worktree
  guard, and verifies afterwards that no branch was silently skipped
  (`gh stack rebase` exits 0 even when it does nothing). It is blocked at the
  permission layer for the same reason merging is.
- **Never commit with `git commit`, and never undo one with `git reset`.**
  The stack is managed by `gh stack` through the `just stack-*` recipes,
  which record what sits on what. `git commit` knows nothing about that, so
  a commit made by hand lands the code and leaves the branch unregistered:
  `just stack-log` says "No stack on this branch" and `just stack-submit`
  pushes nothing. It looks like success, which is what makes it dangerous.
  The temptation comes when a pre-commit hook stops a recipe partway.
  Each skill says how to recover; it is always to fix the cause and re-run
  the recipe. Blocked at the permission layer, along with
  `git reset`, `git cherry-pick` and `git stash`, for the same reason
  merging is.
## Check the stack is safe to change

Both skills make these checks in their "Before anything" step, after
`just stack-log` has drawn the stack.

**A merged stack is easy to miss**, because `stack-log` still draws the
stack - every branch simply carries `merged`. Read the marks, not the
shape: work landed on a merged branch sits on history that is already in
`main`, and its pull request then carries the old stack's merge commits.

**The marks are only as fresh as the last sync, so ask GitHub too.**
`stack-log` reads the stack's local record, which learns of a merge
only when something syncs. A pull request merged on GitHub since then
still reads as open, in `stack-log` and in `stack-log-long` alike
(which says only "no pull request"). That is the usual state when
the skill is run: the human merged, came back, and carried on
working. So before trusting an unmarked branch, ask about the one
checked out:

```bash
gh pr list --head "$(git branch --show-current)" --state merged \
  --json number,title
```

- **Empty** - the branch has not merged. Carry on with whichever case
  `stack-log` showed.
- **A pull request comes back** - the branch checked out has merged,
  whatever the marks say. A stack merges from the bottom, so every
  branch beneath it has too and the stack is spent. Treat it as "every
  branch is merged". Each skill says what to do then.

`just stack-add` makes the same check and refuses to stack on a branch
whose pull request has merged. That refusal means this check was
skipped. Do what it says, never work round it.

**Two ways a stack can look merged and not be.** Both happened in
Quill Medical on 15 October 2026.

- **A pull request GitHub closed without merging.** When the branch
  beneath it is deleted after a merge into another branch, GitHub
  closes the pull request above rather than moving it to `main`. Its
  branch is intact: `just stack-sync`, then `just stack-submit` opens
  a fresh pull request for it. Never reopen or replace it by hand.
- **A pull request merged into the branch below rather than `main`.**
  Its work is not on `main`. Check the merge commit with
  `git merge-base --is-ancestor <commit> origin/main` before syncing;
  if it is not on `main`, stop and report it, because `stack-sync`
  would drop the branch as done and the work needs a pull request
  into `main` that only the human should open.

**Stop if the stack spans worktrees.** `just stack-log` names any branch
checked out elsewhere. A stack lives in one worktree; `gh stack rebase`
would skip those branches and still report success. Report it and stop
rather than working around it.

## Push the whole stack

**Push the whole stack and open or update its pull requests.**

```bash
just stack-submit
```

This rebases onto the latest trunk first, then pushes every branch and
creates or updates a draft pull request for each. New pull requests open
as drafts, which is what this repository's heavy CI tier and its four gate
checks require.

It pushes the whole stack, not just this branch - that is unavoidable,
because rebasing onto the latest trunk rewrites every branch in it.

**Run it whether or not a pull request in the stack is queued to
merge.** `gh stack submit` skips a queued branch itself: it neither
rebases nor pushes it, so it stays in the queue, and it reports so
("Skipping feature/… (PR #2001 queued)"). Everything above it is
rebased and pushed as usual.

This section used to say the opposite: with a queued pull request below,
push the new branch alone and open its pull request with
`gh pr create`. That was written on 4 October 2026, when
`stack-submit` would force-push a queued branch and drop it from the
queue. It no longer does, and a pull request made with `gh pr create`
is one GitHub's stack feature does not track: when the stack beneath
it merges, GitHub cannot move it to `main`, and closes it. That
closed PR #2014 on 15 October. So every pull request is made here, by
`stack-submit`, and never by hand.

## Find the pull request and read its change

**Find this branch's pull request.**

```bash
gh pr list --head "$(git branch --show-current)" --state open \
  --json number,title,url,isDraft,body
```

If there is none, stop and say so. If more than one comes back, stop and
ask which to update.

**Read this branch's own change, not the whole stack.**

```bash
just stack-files
```

That lists what each branch changes **against its own parent** - the unit
being reviewed. Do not use `git diff origin/main...HEAD`: on a stacked
branch that replays every unit below it, and describing all of them on one
pull request is exactly what stacking exists to avoid.

For the full patch of this branch's unit:

```bash
just stack-files p
```

Read the patch, not just the file list: the decisions and risks the
description asks for are visible only in the change itself.

## The title

**The title takes the stack key form** - `Passport: what this branch
does`, as "The stack key" in `/crpd` sets out: the stack's one word, a
colon, then the branch name's words read back as a sentence.
