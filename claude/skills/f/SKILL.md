---
name: f
description: Follow the plan document last mentioned in the chat, landing each reviewable unit as a stacked pull request, as a commit on one pull request, or straight to main, as the repository takes work
argument-hint: "[path/to/plan.md, or nothing to use the last plan mentioned]"
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git add:*), Bash(git commit:*), Bash(git fetch:*), Bash(git push:*), Bash(git switch:*), Bash(just stack-log:*), Bash(just stack-log-long:*), Bash(just stack-files:*), Bash(just stack-update:*), Bash(just stack-sync:*), Bash(just stack-fresh:*), Bash(just stack-rebase:*), Bash(just stack-submit:*), Bash(just stack-move:*), Bash(just stack-help:*), Bash(gh stack view:*), Bash(gh pr list:*), Bash(gh pr view:*), Bash(gh pr edit:*), Bash(gh pr ready:*), Bash(just stack-check), Bash(./s/lint:*), Bash(./s/test:*), Bash(./s/frontend:*), Bash(./s/up:*), Bash(just -g stack-log:*), Bash(just -g stack-log-long:*), Bash(just -g stack-files:*), Bash(just -g stack-update:*), Bash(just -g stack-sync:*), Bash(just -g stack-fresh:*), Bash(just -g stack-rebase:*), Bash(just -g stack-submit:*), Bash(just -g stack-move:*), Bash(just -g stack-help:*), Bash(python3 ~/github/mark-house-style/scripts/stack/stack-status.py:*), Bash(~/github/mark-house-style/scripts/landing-mode.sh:*), Bash(just unit-log:*), Bash(just unit-files:*), Bash(just unit-amend:*), Bash(just unit-continue), Bash(just unit-submit:*), Bash(just unit-check), Bash(just unit-help:*), Bash(just -g unit-log:*), Bash(just -g unit-files:*), Bash(just -g unit-amend:*), Bash(just -g unit-continue), Bash(just -g unit-submit:*), Bash(just -g unit-check), Bash(just -g unit-help:*), Bash(gh pr checks:*), Bash(gh run view:*), Bash(gh run rerun:*), Bash(~/github/mark-house-style/scripts/close-issues/close-issues.sh start:*), Bash(~/github/mark-house-style/scripts/close-issues/close-issues.sh todo:*), Bash(~/github/mark-house-style/scripts/close-issues/close-issues.sh todo-start:*)
disallowed-tools: Bash(gh pr merge:*), Bash(gh stack merge:*), Bash(git rebase:*), mcp__github__merge_pull_request, mcp__github__enable_pr_auto_merge
disable-model-invocation: true
---

# Build a plan, one unit at a time

**Where this skill needs to know something about the repository**, such as
its plans folder or its test commands, read the repository's "For the
shared skills" section, in its `CLAUDE.md` or `AGENTS.md` or in a rule
Claude Code has loaded. The stack recipes are `just stack-*`, from Mark's
mark-house-style repository: run them as written where the repository's
justfile imports the global one, and as `just -g stack-*` anywhere else.

Works a plan document from top to bottom, landing each unit (unit quantity is
discussed below) in the way its repository takes work. Built to run
unattended for a long stretch. There are four kinds of run, and **the
repository decides which, not the person typing `/f`**:

- **A pull request run** lands each unit on its own stacked branch, with
  its own draft pull request, through `/crpd`. The next morning there is
  a chain of small pull requests for a human to read rather than one
  large one.
- **A one pull request run** lands each unit as one commit on the piece
  of work's one branch, with one draft pull request for the whole plan,
  through `/crpd`. The next morning there is one pull request for a human
  to test, with a commit and a section of its description for each unit.
  See "One pull request" below: where it differs from the rest of this
  file, it wins for that run.
- **A local run** lands each unit as one commit on the piece of work's
  one branch, as a one pull request run does, but pushes nothing and
  opens no pull request. The next morning the work is on this machine,
  with the plan's `## Debrief` for the human to check with `/g` and then
  `/publish`. See "Kept local" below: where it differs from "One pull
  request", it wins for that run.
- **A main run** lands each unit as one commit straight to `main`,
  through `/cp`, with no branch and no pull request. It happens only
  where every repository the plan lands in takes direct commits to
  `main`. See "Straight to `main`" below: where it differs from the rest
  of this file, it wins for that run.

"Then: find out how the work lands" below settles which, before anything
is built.

## First: pick the plan document, and say which

**This comes before everything else in this file**, and before any tool
call. The human starts `/f` and walks away, so a run on the wrong plan is a
night spent building the wrong thing. They need to see which document was
picked while they are still at the keyboard.

The argument given to `/f` was: `$ARGUMENTS`

**`main` is not needed.** If it is the argument's first word, take it
off, and read what is left as the argument below. It never turns a pull
request run into a main run. It matters only for a new repository, as
the next section says.

Pick the plan from the conversation alone, without searching the
repository:

1. **A path in the argument wins.** If the line above holds a path, that is
   the plan.
2. **Otherwise, the plan document most recently mentioned in the chat.**
   A mention is a path or an `@`-mention of a file in the repository's
   plans folder, written by the human or by you, or a plan you
   created or edited in this conversation. The most recent one wins over
   any earlier one.

**Then announce it, as the first thing written to the chat**, before reading
the file or running anything:

```markdown
**Plan document:** [2026-09-30-ci-job-times-plan.md](<plans folder>/2026-09-30-ci-job-times-plan.md) -
the last plan mentioned in this chat. Starting at Phase 3.
```

One short message: the file as a link, why it was picked (given as the
argument, or last mentioned), and where work will start if that is already
known from the conversation. Nothing else goes in front of it. Only then
carry on: find out how the work lands, then follow "Before building" in a
pull request run, or the checks in "Straight to `main`" in a main run. In
a pull request run, read the plan again once the stack is up to date, so
the copy built from is the one on current `main`.

### When it is not obvious, stop and ask

Ask straight away, in the first message, and do nothing else until the
human answers. Do not read files, check the stack or search for candidates
first: the point is that the human is still there to answer. It is not
obvious when:

- **No plan document has been mentioned**, and no argument was given. A
  file that is merely open in the editor is not a mention. If it is a plan,
  offer it as the suggestion, but still ask.
- **More than one plan was mentioned in the most recent message that
  mentions any**, so "the last one" does not single one out.
- **The argument or the mention is not a plan**: not under
  the plans folder, or a name that could match more than one file.
- **The conversation has moved on** to different work since the plan was
  last mentioned, so the last-mentioned plan may not be the one meant.

Ask in plain words, as a short numbered list of the candidates with the
recommended one first. Do not guess, and do not pick the newest file in
the plans folder as a fallback.

Two things can only be found after the announcement, once the file is
read. Both are also a reason to stop and ask at once, before building
anything:

- **The file does not exist** at that path. Judge this only after "Before
  building" has run: on a branch whose stack has merged, a plan written
  since is missing simply because the branch is behind `main`.
- **Every checkbox in it is already ticked**, so there is nothing left to
  follow. Leave out the boxes under `## Human walk through`: they are
  the person's, ticked after the build, never a sign of work left.
- **A box is unticked under `## Open questions` or `## Before running
  /f`.** The first is a decision nobody has made, the second a job only
  the human can do, and either would stop the run halfway. List the
  unticked boxes, suggest `/g` to settle them, and wait. Ticked boxes in
  either section are the record of what was settled: read them as part
  of the plan, and never delete them.

## Then: find out how the work lands

Once per run, straight after the announcement, while the human is still
at the keyboard. Nothing is built, synced or switched before it.

1. **Ask about the plan's own repository:**

   ```bash
   ~/github/mark-house-style/scripts/landing-mode.sh <checkout>
   ```

   It fetches, reads the repository's `CLAUDE.md` and `AGENTS.md` on
   GitHub's `main`, and prints `main` or `pr`. With nothing there about
   direct commits it prints `pr`. It prints `branch` when mark-house-style's
   `projects/<name>/rules/<name>.md` says the repository takes one pull
   request per piece of work, and `local` when that file also says it
   keeps each piece of work local until it is published.
2. **Find every repository the plan's unticked steps land in**, and ask
   about each one the same way. Read the plan only for that here. If it
   is not in the checkout, which may be behind, read it with
   `git show origin/main:<path>`. A step lands in another repository when
   it says so, such as "Lands in mark-house-style". A repository a step
   only reads does not count.
3. **Decide, and say so in one line** before carrying on:
   - **All `main`** - a main run: "Kaiku takes direct commits: landing
     each unit with `/cp`, no pull requests."
   - **All `pr`** - a pull request run: "Quill Medical takes stacked pull
     requests: landing each unit with `/crpd draft`."
   - **All `branch`** - a one pull request run: "Turva takes one pull
     request: landing each unit with `/crpd draft` as a commit."
   - **All `local`** - a local run: "Turva keeps work local: landing each
     unit with `/crpd` as a commit, with nothing pushed."
   - **A mixture** - stop and ask. Name each repository and its answer,
     and suggest a plan for each kind. One run lands work one way.
   - **An error** - stop and report it. Never guess a kind. The one
     exception is a repository the plan itself creates, as below.
   - **Any other answer** - stop and report it: this skill does not know
     that way of landing work yet. Never fall back to another kind of run.

**A new repository is the one use of `main` as an argument.** When the
human typed it, the plan's own step writes a `CLAUDE.md` or `AGENTS.md`
saying the repository takes direct commits to `main`, and GitHub's `main`
has neither file yet, or the plan itself creates the repository, count it
as `main`. Skip the checks on its checkout until there is one. `/cp`
still checks the real file before it commits. If `main` was typed and any
other repository answers `pr`, stop and say so: the repository's rule
wins.

**The answer holds for the whole run.** Never change a repository's
instructions to change it, and never work it out from a repository's
name, from memory, or from the files in the checkout. If a unit changes
how a repository lands work, stop after that unit lands and report it.

## Then: mark the work as started

**Only when the repository's "For the shared skills" section asks for
it**; otherwise skip this section. Once per run, after the way the work
lands is decided and before anything is built, while the human is still
at the keyboard. It says who is doing what, so two sessions do not pick
up the same work.

```bash
script=~/github/mark-house-style/scripts/close-issues/close-issues.sh
worktree="$(basename "$(git rev-parse --show-toplevel)")"
```

- **The issues the plan fixes.** Read the plan's overview for the issues
  it says it fixes, such as "Issue #383 records the problem". An issue
  mentioned only in passing, such as one an earlier plan settled, is not
  one. Move each:

  ```bash
  "$script" start <issue>
  ```

  It moves the issue to In progress on every board it sits on, and
  leaves it where it is already In progress or further on, such as In
  review.

- **The to-do item the plan was written from**, when the section names a
  to-do list. List the items with `"$script" todo <to-do list>`, and
  compare their statements with the plan's overview. When exactly one
  plainly matches, move it:

  ```bash
  "$script" todo-start <to-do list> "<statement>" "$worktree"
  ```

  It moves the item under `## In progress`, its line opening with the
  worktree's name, such as `turva-5: `. When none plainly matches, or
  more than one could, ask with the question dialog, naming the two or
  three closest, and accept "None".

- **Say in one line what was marked**, such as "Marked issue #383 in progress
  on Turva MBPCC delivery, and the to-do item as turva-5's."
- **A refusal stops the run.** The script exits 2, with nothing changed,
  for an item already in progress in another worktree, or a closed
  issue: another session may be doing the same work. Report it as it is
  and wait for the human.
- **Nothing from the to-do list goes on GitHub.** Its items are named
  only in the list and in the chat.

## Why the review comes before merging, not before committing

This section is about a pull request run. A main run has no such review,
which is why only the repository's own instructions can choose one. The
exception for irreversible work, below, holds in both. In a main run,
decisions are logged in the plan document alone.

A command that gates every unit on a human reading the diff before anything
is committed would need the human there all night. This one does not, and
the difference is deliberate rather than a relaxation:

- **The review gate moves from pre-commit to pre-merge.** Every unit still
  gets read line by line - in its pull request, where the diff is easier to
  read than a working tree, and where a comment can be left against a line.
- **Nothing reaches `main` without a human.** Merging is never automated, by
  this command or any other. A stack of draft pull requests is inert.
- **That is the whole point of stacking here.** A night of unattended work
  that lands as one ten-thousand-line pull request makes the next morning
  harder. Six pull requests of a few hundred lines each, in dependency order,
  is what makes it reviewable.

One narrow exception: if a unit would do something truly **irreversible** - a
destructive migration, a change to who can log in, or anything the
repository's own rules name as irreversible - stop and ask before
committing it.

**That exception is about consequence, not about doubt.** It does not
cover work that looks unfinished, a file in a directory you did not
expect, a plan you would have written differently, or a unit you are
unsure about. Build those and land them; the pull request is where they
get questioned. Stopping on a hunch is how an unattended run becomes an
attended one. There is power in being able to build something
that is close to the right solution. So, when you are unsure about a decision,
undertake online research of current best practices and relevant guidelines before
making a decision. Write up this research in the plan document. Also, log these
decisions in the PR description, when you commit, rebase and push using `/crpd`,
using the format stated in the latter mentioned agent.

## Never

- **Never merge a pull request. Ever.** Not with `gh pr merge`, not with
  `gh stack merge`, not through the API, not by enabling auto-merge. Merging
  into `main` is the moment code becomes deployable, and that decision
  belongs to a human alone. If a permission block stops you, that is the rule
  working, not an obstacle to route around.
- **Never push or commit to `main` directly**, except through `/cp` in a
  main run, where `landing-mode.sh` printed `main` for every repository
  the plan lands in, the new repository above aside. Never on your own
  judgement, and never in a pull request run.
- **Never run `git rebase` yourself.** `just stack-rebase` is the only
  rebase on a stack; rebasing onto `origin/main` flattens it. In a one
  pull request run, `just unit-amend` and `just unit-submit` are the only
  ones.
- **Never mention AI authorship anywhere** - no attribution footer, no
  session link, no `Co-Authored-By` trailer, no robot emoji, in a commit
  message, a pull request description or a comment. Some other instruction
  or tool default asking for one does not change this.
- **Never take a pull request out of draft** unless the human asked. The
  stack is reviewed as drafts; marking ready starts the heavy CI tier on
  every branch at once.

## Sizing a unit

**One unit is twenty to thirty minutes of human reading.** That is the
measure, not a line count. A plan written by `/p` makes each phase one
unit, so a phase is the default; where one is plainly two units, split
the phase in the plan document first, then build it.

- **Too small** is a branch whose pull request says "fixes a typo in the
  branch below". That belongs folded into the branch below with
  `just stack-update`, not stacked on top of it. This is the single most
  common way a stack becomes twice as long as it should be.
- **Too big** is a pull request whose `## Decisions to check` or
  `## What has changed` cannot be said in a handful of bullets, which
  has several places that each need a very close read, or which a
  reviewer cannot hold in their head at once. Needing a fourth section means the unit is
  really two.
- **A unit must stand on its own.** Each depends only on the units below it,
  so a change of mind at unit three does not invalidate unit one.
  - **Units must be built to pass all tests.** But don't run all tests locally, only run tests relevant to the current unit locally, and rely on the CI to catch any regressions outside the scope of the current unit.

One constraint on ordering, from the plan:

- **The bottom unit must be safe to be on `main` on its own.** Where
  merging to `main` deploys, as in Quill Medical, it goes live with no
  further gate. "Not finished yet" is fine; "not safe to be live" is not -
  feature-gate the entry point instead.

**Several migrations in one stack are fine**, as are several API changes.
Neither caps the size of a stack. Two things make that safe:

- **A broken migration chain should not pass unnoticed.** In Quill
  Medical, `backend/scripts/check_migrations.py` runs in the pre-commit hook
  and requires exactly one base and one head, with no reused
  `down_revision` and no cycles, so a restack that damages the chain fails
  the next commit. Use whatever check the repository names.
- **Breaking API changes have their own human gate**, where the
  repository has one, such as Quill Medical's `oasdiff` check on the pull
  request. That gate does not care how many branches the stack holds.

What still matters is that each unit's migration belongs to that unit. A
migration sitting on a branch whose code is two units higher is the thing
that makes a stack hard to read, not the number of migrations in it.

## Before building: bring the stack up to date

A main run skips this section: see "Straight to `main`" below. So does a
one pull request run: see "One pull request" below.

Once per run, after finding out how the work lands, and before the plan
is read to build from or anything is built. The human is still at the keyboard here, which is why
it happens now: the same problem found after a unit is built ends the run
with nothing landed.

```bash
git status --short
just stack-log
```

**Read the marks, not the shape.** A stack whose pull requests have all
merged is still drawn; every branch simply carries `merged`. That branch
is spent. It sits where `main` was when it merged, and `main` has moved
since, so a unit built there is built and tested against old code, and
the plan document may be out of date or missing altogether.

What `stack-log` shows decides what happens next:

- **A stack with nothing merged** - the ordinary case. Carry on.
- **A stack with any branch merged**, some or all. Note the stack key
  first (the word its branch names open with), then:

  ```bash
  just stack-sync
  ```

  It drops the merged branches and rebases whatever is left onto current
  `main`. What is left decides the rest:

  - **Branches still open** - the stack continues. `just stack-move top`,
    and the next unit stacks on it as usual.
  - **Nothing left** - the stack is finished and the next unit starts a
    new one from `main`. Run `just stack-fresh`, which moves the checkout
    to the tip of `origin/main` whether or not `main` is checked out in
    another worktree. Then check `git rev-list --left-right --count
    HEAD...origin/main` reports `0 0`. `/crpd` will find no stack there
    and start one with `just stack-new`.

- **A branch whose pull request GitHub closed without merging it.**
  GitHub closes the pull request above a merge when it cannot move it to
  `main`: its base branch was deleted, and that branch had merged into
  another branch rather than `main`. The branch and its commits are still
  there. Treat it as "any branch merged": `just stack-sync`, then
  `just stack-submit` opens a fresh pull request for it. Never reopen the
  closed one by hand, and never open a replacement with `gh pr create`.
- **A branch whose pull request merged, but not into `main`.** Check
  before syncing: `git merge-base --is-ancestor <its merge commit>
  origin/main`. If the merge commit is not on `main`, the work is
  stranded on the branch it merged into, and `stack-sync` would drop it
  from the stack as done. Stop and report it: the work needs one pull
  request from that branch into `main`, and that is the human's to open.

- **"No stack on this branch", on `main`** - a first unit. `git fetch
  origin main` and make the same `0 0` check; if `main` is behind, stop
  and say so.
- **"No stack on this branch", on a branch level with `origin/main`** -
  a first unit too. `main` can be checked out in one worktree only, so
  the others park on a temporary branch at its tip, and `/crpd` starts a
  stack from one exactly as it does from `main`. `git fetch origin main`
  and make the same `0 0` check; if the branch is behind, stop and say so.
- **"No stack on this branch", on any other branch** - stop and ask.
  `/crpd` refuses to land a unit there, and it is better found now than
  after the unit is built.

**Starting a new stack does not abandon the old topic.** Once every
branch has merged, its code is in `main`, so a branch off `main` sits on
exactly what a branch "on top of" the old stack would. What carries a
topic on is the stack key:

- **The plan is the same area of work as the merged stack** - reuse its
  key, so the new pull requests read as the same series. A key is free
  again once its stack has finished.
- **The plan is a different area** - choose a new key, as `/crpd` sets
  out under "The stack key".

**If the working tree is dirty**, deal with that first. When the only
changes are the plan document itself (and its entry in the plans index),
they belong to the first unit and travel with the checkout: use
`just stack-fresh`, not `just stack-sync`, which will not rebase with
uncommitted changes in the tree. Anything else either belongs to the current unit or was left
by the human, and you should ask.

**If the sync fails, or the move to `main` is refused, stop and report
it at once.** A rebase conflict, uncommitted changes that `main` has
also touched, `main` checked out in another worktree: none is yours to
work around, and the human is still there to sort it out.

## The loop

The plan document has been picked and announced, the way its work lands
is known, and the checkout is ready (see the sections above). Now read
the plan file.

Then, for each unit in the plan:

1. **Build the unit**, re-reading that section of the plan first. Ship it
   with matching tests that actually exercise the new behaviour - the
   repository requires this, and a unit without them is not finished.

   Do not create a branch first. `/crpd` makes the branch from the work
   in step 3, so the unit is built on whatever branch is checked out -
   which "Before building" has already made current - and lifted onto
   its own branch when it is finished.

   **Take the screenshots now, when the unit changes what a person sees
   or the plan asks for them.** Save them as PNGs in the scratchpad, never
   in the repository. `/crpd` puts them in the description under
   `## Screenshots` and uploads them with `gh pr edit --attach`.

2. **Tick the plan.** Mark every checkbox the unit completed `- [x]`,
   which for a whole phase is all of them, before finishing, so
   the tick is committed with the unit it describes rather than trailing a
   unit behind.

   **Then bring the plan's `## Human walk through` up to date** with what
   the unit really built, so it is right when the person runs it:

   - **Correct any step the build proved wrong**: a page, a label, a
     route, a button's words or what appears.
   - **Add a step** for anything the unit added that a person should
     see work, and remove the step for anything it took away.
   - **Keep the setup line true**: the branch, what to start, the seed
     or set-up command, and the account.
   - **Renumber** so the steps stay in the order they are done.

   Never tick its boxes: they are the person's. If the plan has no such
   section, as an older plan may not, add one just before
   `## Decisions`. The change goes in with the unit, like the ticks.
   Where the repository asks for a live-test script in the pull request,
   `/crpd` can take it from this section.

3. **Finish the unit** with `/crpd draft`. It commits the work onto a
   **new** stacked branch, cascade-rebases, pushes, and writes that
   branch's pull request description. One unit, one branch, one pull
   request. Always pass `draft`: without it `/crpd` marks the pull request
   ready.

   **`/crpd` reviews the unit first**, as `/r fix` does, and renders what
   a person sees, before it commits anything. So `/f` runs no review of
   its own. Where an older plan still has a step such as "review this
   phase as `/r fix` does", tick it once `/crpd` has landed the phase,
   noting beside it that the landing's review covered it, so no unit is
   reviewed twice. A fix to an earlier unit goes through `/arpd`, which
   reviews the amended unit the same way.

4. **Check the stack's CI, and fix anything red before the next unit.**
   Run `gh pr checks` on every open pull request in the stack;
   `just stack-log-long` lists them.

   - **Do not wait for the pull request just opened.** Its checks have
     only just started. It is checked after the next unit, or at the end
     of the run.
   - **A failure in GitHub's own tooling gets one re-run**, with
     `gh run rerun <run id> --failed`: an API or GraphQL error, a runner
     that died, a network fetch that timed out. Read the job's log to
     tell. If it fails again, treat it as real.
   - **A real failure is fixed on the branch it belongs to.** Switch to
     that branch, fix the code, then `just stu`, which amends that
     branch's one commit and rebases every branch above it. Then
     `just stack-submit`, and switch back to the top of the stack. "A
     failing test" below applies: fix the code, not the test, and stop
     after two attempts.
   - **Say what was fixed in that pull request's description**, under
     `## Decisions to check`.

5. **Next unit**, back to step 1. The top of the stack is checked out,
   so the next unit builds on it.

**At the end of the plan, wait for every check on the stack to finish**,
with a Monitor or a background until-loop rather than polling by hand.
Fix anything red the same way, then write the report.

## One pull request

In a one pull request run, these replace the stack steps. Everything else
in this file holds: the plan is picked and announced the same way, units
are sized the same way, tests are fixed the same way, and the run stops
for the same reasons. `branch-landing.md`, beside `/crpd`, holds the rules
the recipes and the description follow.

- **Before building, check the branch instead of the stack.**

  ```bash
  git status --short
  just unit-log
  ```

  - **A unit branch whose pull request is open** - the plan carries on
    there. Carry on.
  - **A unit branch with no pull request yet**, such as one a run left
    after committing and before its first push - carry on there too. The
    next `/crpd` pushes it and opens the pull request. If a person closed
    its pull request without merging, `/crpd` stops and says so.
  - **A unit branch whose pull request has merged** - ask GitHub with
    `gh pr list --head <branch> --state merged`. Then `just stack-fresh`,
    which only moves the checkout to the tip of `origin/main` and carries
    any uncommitted work, and check `git rev-list --left-right --count
    HEAD...origin/main` reports `0 0`. The first `/crpd` cuts a new
    branch.
  - **`main`, or a branch level with `origin/main`** - a first unit.
    `git fetch origin main` and make the same `0 0` check; if it is
    behind, stop and say so. The first `/crpd` cuts the branch.
  - **Level with `origin/<base>`, where the plan says it builds on that
    branch** - a first unit on top of another piece of work. `git fetch
    origin <base>` and make the same `0 0` check against `origin/<base>`.
    The first `/crpd` cuts the branch with the base, as
    `branch-landing.md` sets out under "Building on another piece of
    work".
  - **A stacked branch, or any other branch** - stop and ask. The plan
    lands as one pull request here, and neither is one.

  The working tree's plan document belongs to the first unit, as on a
  stack. Ask about anything else that is uncommitted.

- **Finish each unit with `/crpd draft`.** It commits the unit onto the
  branch, the first one cutting it, pushes, and writes the unit's section
  of the one description. Always pass `draft`, although it is the default
  here: a person marks the pull request ready once the whole plan is read.

- **Check CI on the one pull request after each unit, and fix anything
  red before the next**, with `gh pr checks <number>`. Do not wait for
  checks the last push has only just started. A failure in GitHub's own
  tooling gets one re-run, as on a stack.
  - **A real failure is fixed in the unit it belongs to.** Find it with
    `just unit-files <n> p`, fix the code, run the targeted tests, then
    `just unit-amend <n>` and `just unit-submit`. Fix the code, not the
    test, and stop after two attempts.
  - **Say what was fixed** as one line in the description's
    `## Settled`, naming the unit, as `branch-landing.md` sets out.

- **`/crpd` reviews each unit before committing it**, as in a pull
  request run, so a plan's own review step is ticked with a note rather
  than run again.

- **At the end of the plan, wait for every check on the pull request to
  finish**, with a Monitor or a background until-loop, fix anything red
  the same way, then write the report.

- **The report lists the units** that `just unit-log` prints, with the
  pull request's number, in place of the stack, and says it is a draft
  ready to review, with nothing merged.

## Kept local

In a local run, "One pull request" above holds, with these changes. Its
rules are in `local-landing.md`, beside `/crpd`.

- **Before building, an unpublished unit branch counts as "a unit branch
  with no pull request yet"**: carry on there. A published one, with an
  open pull request, carries on there too, and its units are pushed as
  in a one pull request run, since its work is already public.
- **Finish each unit with `/crpd`**, with no `draft`, since there is no
  pull request to keep in draft.
- **A phase that says "Changes unit `n`"**, as a phase `/g` adds from
  the Debrief can, is finished with `/arpd <n>` instead, which folds it
  into that unit and replays the units above it. A unit is one commit,
  so a change to it never lands as a new one.
- **Screenshots go where `/crpd` puts them**: take them into the
  scratchpad as usual, and `/crpd` copies the ones the Debrief shows into
  `plans/screenshots/`.
- **Skip the CI checks after each unit and the wait at the end.** CI sees
  the work only at `/publish`. Tests stay targeted to each unit, as the
  repository's "For the shared skills" section sets out.
- **A plan's own "review this phase" step** is ticked with a note, as in
  a one pull request run: `/crpd` reviewed the unit.
- **The report lists the units** that `just unit-log` prints, says
  plainly that the work is on this machine only, with nothing pushed and
  nothing merged, gives the plan's path for its `## Debrief`, and names
  the next steps in order: `/g` on the plan, then `/f` again if `/g`
  added phases, and `/g` once more on their Debrief items, then
  `/publish`.

## Straight to `main`

In a main run, these replace the stack steps. Everything
else in this file holds: the plan is picked and announced the same way,
units are sized the same way, tests are fixed the same way, and the run
stops for the same reasons.

- **Before building, skip the stack.** No `stack-log`, `stack-sync` or
  `stack-fresh`. Instead, for each repository the plan lands in, check
  it is on `main`, and level with `origin/main` after a `git fetch`.
  Run `git status --short` there too. The plan document, and its entry
  in a plans index, may be uncommitted: they go in with the first unit
  that lands there. Ask about anything else, since `/cp` commits
  everything in the checkout. If a check fails, stop and say so while
  the human is still there.
- **Each unit names its repository.** A phase saying it lands in another
  repository, such as "Lands in mark-house-style", is built in that
  checkout under `~/github`. Otherwise the unit is in the plan's own
  repository.
- **Finish the unit with `/cp <repository>`**, in place of
  `/crpd draft`. `/cp` runs its checks, the tests among them, then
  commits and pushes. If it refuses, stop and report what it said:
  never commit by hand around it.
- **Tick the plan in the plan's own repository.** When the unit landed
  there, the ticks are in its commit. When it landed somewhere else,
  the ticks wait in the plan's checkout and go in with the next
  commit there; any left at the end of the run are reported, not
  committed.
- **CI is checked on `main`.** Where the repository runs CI on `main`,
  check the run for the commit just pushed, after the next unit as for a
  stack. A real failure is fixed with a new unit through `/cp`, never by
  amending or force pushing.
- **`/cp` does not review.** A plan's own review step, such as "review
  this phase as `/r fix` does", is still followed as written in a main
  run, and its fixes land through `/cp`.
- **The report lists each commit**, its repository, short hash and
  subject, in place of the stack.

## Stopping

Stop and report - do not carry on to the next unit - when:

- A test still fails after a genuine attempt to fix it, or a unit cannot be
  built as the plan describes. **A failing test is not itself a reason to
  stop** - see below.
- The plan is unclear, or your approach has diverged from it. Reconcile with
  the human rather than improvising.
- A migration check fails - such as Quill Medical's `check_migrations.py` reporting a broken chain, a
  destructive operation without its marker, or an empty `downgrade()`. A
  second migration in the same stack is not itself a reason to stop.
- The stack spans worktrees (`just stack-log` says so). A stack lives in one
  worktree.
- `just stack-sync` fails at the start of the run, or the checkout cannot
  be moved to `main` - see "Before building".
- A CI check is still red after two attempts to fix it, or GitHub's
  tooling fails the same job twice.
- **`/crpd` or `/arpd` could not render the unit for its review.** The
  unit is left uncommitted, or an amend unpushed, and nothing unseen
  reaches GitHub. Fail loudly: the report opens with what would not
  render and what it said, above the units that did land. A finding the
  review made is never a reason to stop: it is fixed or written down.
- You reach the end of the plan, and every check on the stack, or on
  `main` in a main run, has finished.

**A unit that must wait to merge is not a reason to stop.** When it can
only merge after a lower pull request has merged, deployed to App
production, or had Terraform applied, build it and land it anyway, on
top of the one it waits for. `/crpd` writes the wait at the top of its
description as a numbered "Merge only after" list, so the human merges
the lower one, does what is needed, then merges this one. A plan step
such as "check X is running in production before this merges" is
one of these waits, never a stopping point. The human does the merging
and the deploying; the run's job is to have every unit ready for them.

If you discover something important while building, add it to the plan
document. A plan is a living record.

### A failing test

Fix it. A test that fails because the unit changed the behaviour underneath
it is ordinary work, not a reason to end the run - stopping on the first red
test wastes the night this command exists to use.

Two attempts, then stop and report. If the same test is still red after two
real attempts, something is wrong that reading the plan again will not solve,
and a third guess is less useful than a human reading the failure.

**Fix the code, not the test.** This is the line that matters, because the
easy way to make a test pass is to weaken it. The change is there in the
diff, and a reviewer may well catch it - but it is the easiest thing to skim
past on a pull request where everything is green. So:

- **Change the test only when the unit deliberately changed what is
  correct.** Then the test is out of date and updating it *is* the fix. Say
  so in the pull request description, under `## Decisions to check`, naming the
  old behaviour and the new one.
- **Never weaken a test to get green.** No widening an assertion to a range,
  no swapping an exact match for "contains", no deleting a case, no marking
  a red test skipped or `xfail` so the suite goes quiet. If that is the only
  way to pass, stop - it is a genuine disagreement between the plan and the
  test suite, and a human's to settle.

  **That is not a ban on `xfail` and `skip`**, which this repository uses
  appropriately. Quill Medical's `backend/tests/org_scoped_access_criteria_test.py` is the pattern:
  twelve cases written from a plan, marked `xfail(strict=True)` because the
  design they describe is not built yet. They run on every suite, and the
  moment one passes, pytest reports it as unexpectedly passing and fails the
  build. Cases that cannot even be set up with today's tables are `skip`
  with a reason naming what is missing.

  The difference is direction. Marking a test `xfail` to silence a failure
  hides it. Writing a test `xfail(strict=True)` for behaviour not yet built
  asserts the gap and makes CI tell you when it closes. The first is
  forbidden; the second is welcome, and belongs in the pull request
  description.
- **Never touch a test in another unit's territory.** A red test in code this
  unit did not change is a regression, not a stale test. Stop and report it.

## Report

At the end of a run, one block:

- The plan document, and which units were completed.
- Which kind of run it was, and why.
- The stack, bottom to top, with each pull request number - `just
  stack-log-long` prints exactly this. A main run lists its commits
  instead.
- Anything that stopped the run, or anything left for a human to decide.
- The plan's `## Human walk through`, as the person's next step: its
  setup line and how many steps it has.
- Which tests were run, by name. Never claim a suite that was not run.
- The CI state of every pull request in the stack, or of `main` in a main
  run, and what was re-run or fixed.

Then, in a pull request run, say plainly that the stack is ready to review,
and that nothing has been merged. In a local run, say plainly that
nothing has been pushed, and give the next steps "Kept local" names. In a main run, say plainly that the
commits are already on `main`.
