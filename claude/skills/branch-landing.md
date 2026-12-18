# Landing work as one pull request

`/crpd`, `/arpd` and `/srpd` read this file when
`~/github/mark-house-style/scripts/landing-mode.sh` prints `branch` for the
repository, after the shared rules in `landing.md`, beside it. A piece of
work is one `feature/<topic>` branch and one pull request, and each unit of
it is one commit on that branch. `/crpd` adds a unit, opening the pull
request with the first one. `/arpd` folds work into a unit already there.
`/srpd` sorts work into the units that wrote its lines, and adds a unit
only when the person chooses "A new unit at the end" in its dialog. The
reviewers then test and merge the whole piece of work once, while each
unit stays visible as its own commit.

This file holds what is particular to that: the recipes, force-pushing,
the checks, the push, how a unit is read, the title and the shape of the
one description.

## The recipes

**The unit recipes are `just unit-*`.** In a repository whose justfile
imports the global one, run them as written; anywhere else, run them as
`just -g unit-*`. `just unit-help` lists them.

- **`just unit-new <topic> "<message>"`** cuts `feature/<topic>` from the
  latest `origin/main` and commits everything as unit 1. With a third
  argument, `just unit-new <topic> "<message>" <base>`, it cuts from
  `origin/<base>` instead: see "Building on another piece of work".
- **`just unit-add "<message>"`** commits everything as the next unit.
- **`just unit-sort [--place <path>=<n|new>] [--rest <n|new>]`** maps each
  uncommitted change to the unit that wrote its lines, or to the unit a
  placement names, for `/srpd`. `write <n>`, `check`, `restore` and
  `finish` carry the sort through.
- **`just unit-amend <n> ["<message>"]`** folds everything into unit `n`,
  counted from 1 at the oldest, and replays the units above it. With a
  message, it rewords unit `n` too.
- **`just unit-continue`** and **`just unit-abort`** carry on, or give up,
  an amend or a sync that stopped on a conflict. Giving up an amend puts
  its work back uncommitted, exactly as it was.
- **`just unit-log`** lists the units, numbered, and the pull request.
- **`just unit-files [n] [p]`** shows what unit `n` changes against the
  unit below it, the last by default, or its whole patch with `p`.
- **`just unit-sync`** moves the units onto the latest `origin/main`, or
  the base's latest tip on a branch built on another piece of work.
- **`just unit-submit`** syncs, pushes, and opens the pull request as a
  draft when there is none, against the base when there is one. Its last two lines are
  `pull_request=<number>` and `head=<commit>`.

## Never, on a unit branch

These hold on every run, beside the Never list in `landing.md`.

- **Never run `git commit`, `git rebase`, `git push`, `git reset`,
  `git cherry-pick` or `git stash` yourself.** The recipes do each of
  those safely: they refuse on the wrong branch, name a unit by its hash
  rather than its subject, and push only with a lease. A hand-run command
  skips every one of those checks, and looks exactly like success. They
  are blocked at the permission layer, for the same reason merging is.
  A repository's "For the shared skills" section, or its own rules, may
  name `git stash` as an exception; then follow how they say to use it.
- **Never rename the branch.** The pull request belongs to the branch's
  name, so a renamed branch gets a second pull request. If the title no
  longer fits, change the title only.
- **Never put a unit on a stacked branch, or a stack on a unit branch.**
  `just unit-check` exits 1 on a stacked branch, and the recipes refuse
  one. A repository lands one way, and `landing-mode.sh` says which.

## Force-pushing

**Running `/crpd`, `/arpd` or `/srpd` is the request to force-push**, only
to that run's own `feature/*` branch, and only through `just unit-submit`.
Each run after the first rewrites commits already pushed: `unit-submit` moves
the units onto the latest `main`, and an amend rewrites the unit it folds
into and every unit above. Without this, every run would stop to ask.

`unit-submit` pushes with `--force-with-lease` and `--force-if-includes`,
never a plain `--force`. It refuses when the branch on GitHub holds
commits this checkout has not seen, such as a reviewer's fix or GitHub's
"Update branch" button. **That refusal stops the run.** Report it, and
never push round it: somebody else's work is on the branch, and a person
decides what happens to it.

## Check the branch is safe to change

Both skills make these checks in their "Before anything" step:

```bash
just unit-log
git branch --show-current
```

- **On `main`, or a branch level with `origin/main`** - there is no unit
  branch yet. `/crpd` starts one with `just unit-new`, and `/arpd` stops
  and points to `/crpd`. `git fetch origin main`, then
  `git rev-list --left-right --count HEAD...origin/main` must report
  `0 0`; `main` can be checked out in one worktree only, so the others
  park on a temporary branch at its tip.
- **Level with `origin/<base>`, where the plan or the person says the
  work builds on that branch** - there is no unit branch yet. `/crpd`
  starts one with `just unit-new <topic> "<message>" <base>`. Move there
  first with `git switch --detach origin/<base>`, which carries the
  uncommitted work.
- **On a unit branch whose pull request has not merged** - the ordinary
  case. Carry on.
- **On a unit branch whose pull request has merged** - the branch is
  spent. Ask GitHub, because nothing local knows:

  ```bash
  gh pr list --head "$(git branch --show-current)" --state merged \
    --json number,title
  ```

  If one comes back and none is open, the recipes refuse to add to it.
  `/crpd` starts the next piece of work from `main`: `just stack-fresh`,
  which only moves the checkout to `origin/main` and carries the work,
  then `just unit-new`. `/arpd` stops and points to `/crpd`.
- **On a stacked branch** - stop and say so. `just stack-check` exits 0
  there. The stack was made before the repository moved to this mode, and
  mixing the two is not this skill's job.
- **On any other branch** - stop and say so.
- **A rebase stopped on a conflict** - stop and report it, naming the
  conflicted files from `git status --short`, unless the skill's own file
  says how to settle it. The recipes refuse to start anything else while
  one is stopped.

## Building on another piece of work

**A piece of work can build on another whose pull request has not
merged yet**, when the person or the plan asks for it. Its branch is cut
from the other one's tip, and its pull request targets that branch, so it
shows only its own units. Without a base, everything is as above.

- **Two git settings record the base**: `branch.<name>.unitBase`, its
  name, and `branch.<name>.unitBaseCommit`, the commit the units sit on.
  The recipes keep them; never set them by hand.
- **The units are counted from the recorded commit**, not from where the
  branch left `main`, so `just unit-log` numbers only this piece of work.
- **The base rewrites itself**, as every unit branch does when it syncs or
  amends. `just unit-sync` moves only this branch's own units onto its new
  tip, and records the new commit.
- **Once the base has merged**, `just unit-sync` moves the units onto
  `origin/main` and forgets the base, and `just unit-submit` retargets the
  pull request to `main`. The branch is then an ordinary unit branch.
- **The description says so**, in a "Merge only after" list naming the
  base's pull request, as `landing.md` sets out.

## Push

```bash
just unit-submit
```

It moves the units onto the latest `origin/main` first, then pushes, then
opens the pull request as a draft if the branch has none, with the body
`<!-- crp:pr-summary -->`, so the next step may write it. Note the
`pull_request=` and `head=` lines it prints last: the description needs
both.

**If a person closed the branch's pull request without merging it**,
`unit-submit` refuses to open another, because the closing was on
purpose. Stop and report it: reopening it, or not, is theirs to decide.

**If the move onto `main` stops on a conflict**, the units and something
merged since have changed the same lines. Settle it as the skill's own
file says for a conflict, then `just unit-continue`, then run
`just unit-submit` again. Where the skill's file says to stop instead,
stop and report it.

## Find the pull request and read the units

**Find the pull request.**

```bash
gh pr list --head "$(git branch --show-current)" --state open \
  --json number,title,url,isDraft,body
```

If there is none after `unit-submit`, stop and say so.

**Read the unit being landed, against the unit below it.**

```bash
just unit-files <n> p
```

Read the patch, not just the file list: the decisions and risks the
description asks for are visible only in the change itself.

**Then read the rest of the branch, and the live description.**
`just unit-log` lists every unit and its commit subject. The live body's
bullets say what is already decided and what is still open, and the
run keeps the ones that are still true, as "Every run rewrites the whole
description" below sets out.

## The title

**The title says what the whole piece of work does**, in the stack key's
form: one word naming the area, a colon, then the rest of the branch name
read back as a sentence. `feature/supplier-upload-read-and-review` becomes
`Supplier: upload, read and review`.

- **Choose the topic once, when `just unit-new` cuts the branch**: the
  key word first, then what the whole piece of work will do. Name it for
  the work, never for the first unit's files.
- **Check the key is free first**, as `/crpd` sets out under "The stack
  key": no open pull request's branch may open with the same word.
- **Set it with the description**, in the same `gh pr edit`, because
  `unit-submit` opens the pull request with the first unit's commit
  subject as a stand-in.
- **Keep it** while it still says what the branch does. If the work has
  grown past it, change the title alone, never the branch name.

## The description

**After `/pr-condense`, the description is the reviewers' summary**,
marked `<!-- crp:pr-condensed -->`, and this shape lives in the author's
notes instead, a git-ignored file in the main checkout. "After
/pr-condense" in `landing.md` says how a run finds and changes them.

**One description covers the whole branch, and it is written to be
triaged, not read through.** The person who ran the work reads it to find
what needs them: a choice they would make differently, a risk still open,
a quick decision of theirs with a cost they may not have weighed. So it
leads with those, and everything they already know shrinks to a line.
This shape replaces the one `landing.md` gives for a stacked pull
request, and its `## Decisions to check`, `## Risks` and `## What has
changed`. Every other writing rule in `landing.md` holds: the sentences,
the bullets, the names, the punctuation, writing for a dyslexic reader,
and the scoring.

```markdown
Suppliers can now upload a safety document, read it back, and send it for
review. A reviewer accepts or returns it from the review page.

Plan: [2026-12-04-supplier-ingestion-plan.md](https://github.com/turva-uk/turva/blob/<head commit>/plans/2026-12-04-supplier-ingestion-plan.md)

Walk through: the plan's [Human walk through](https://github.com/turva-uk/turva/blob/<head commit>/plans/2026-12-04-supplier-ingestion-plan.md#human-walk-through), about 5 minutes. **Human result:** not run.

## Needs you

### Your call

- **A returned document keeps its old file name.** The plan was silent. A
  new name would break the link in the reviewer's email. My reading. (Unit 2.)

### Worth a second look

- **You chose a 10 MB upload limit.** Two of the sample DCB0129s are over
  it. 25 MB would take them. (Unit 1.)

### Open risks

- **The review page was not rendered at 200% zoom.** Storybook was down.
  (Unit 3.)

## Settled

- **Upload accepts `.pdf` and `.docx` only.** (Unit 1.)
- **`test_returns_a_document_once` changed on purpose**, for the new
  status. (Unit 2.)

<!-- crp:pr-summary -->
```

There are no `<details>` blocks and no section per unit. A heading with
nothing under it is left out, so a quiet pull request is the opening and
`## Settled` alone.

### The opening

- **Two or three sentences on what is true now**, in the terms
  `landing.md` sets out for an opening, then the plan link, when there is
  a plan, pinned to the head commit as `landing.md` says.
- **The walk through is one line**, linking the plan's `## Human walk
  through` at the same commit, with its time and the human result: not
  run, or what the person reported. The steps live in the plan alone.
  Where there is no plan, write the steps here, numbered, with what to
  expect, and the human result. Leave the line out when nothing a person
  sees or does changes.
- **A "Merge only after" list**, when there is a wait, goes straight
  after the opening, as `landing.md` sets out.
- **Rewrite the opening on every run**, so it covers every unit.

### Needs you

Three headings, in this order. Each bullet ends with the unit it belongs
to, such as "(Unit 2.)", so the person can fix it with `/arpd 2`.

- **`### Your call`**: everything the person has not yet decided.
  - every choice made where the plan or the person was silent, with the
    other choice and why, marked `my reading` or `a guess`;
  - every departure from the plan, opening "Departed from the plan:";
  - every open question, and every review finding that is a Question;
  - any change to `SAFETY.md`, naming the hazard, because a Clinical
    Safety Officer decides it.
- **`### Worth a second look`**: decisions the person made, often
  quickly, where you can see a cost they may not have weighed. One
  bullet each: what they chose, the cost, and the other choice. **Only
  where you would push back**: this is not a recap of their decisions,
  and it is usually empty.
- **`### Open risks`**: only what is not closed.
  - a state not tested, or not seen in a browser, and why;
  - a gate or test that could not run;
  - a review finding not fixed after two attempts, marked "Not fixed";
  - a security, data or patient-safety concern;
  - a known gap the work leaves for later, with its issue when there is
    one.

  Never a risk that a test or a render closed, and never a line saying
  a file did not need to change, such as `SAFETY.md`: the person assumes
  no change when none is mentioned.

### Settled

- **One line for each thing already decided**: what the person chose
  when the work was discussed or in the walk through, what the plan
  records, a review fix proved by a test, and a test changed on purpose
  because what is correct changed. A bold lead and the unit, with no
  reason: the plan's `## Decisions` holds the reasons.
- **A review fix names the test that failed before it.**
- **When the person answers a "Your call" or "Worth a second look"
  bullet, move it here as one line.** When a fix closes an open risk,
  take the risk out.

### What happened to the other sections

Where `landing.md`, `/crpd`, `/arpd`, `/srpd` or `/f` say to write into
a section this shape no longer has, put it here instead:

- **`Decisions to check`**: under `### Your call`, or `## Settled` when
  the person already decided it.
- **`Risks`**: under `### Open risks`, only while it is still open.
- **`What has changed`**: nowhere. The opening, the commits and the diff
  carry it.
- **What the review rendered**: nowhere, unless something could not be
  rendered. Then it is an open risk.
- **A CI fix**: one line in `## Settled`, naming the unit it was fixed in.
- **"A new unit at the end"**, chosen in `/srpd`: one line in
  `## Settled`.

### Every run rewrites the whole description

There is no section that belongs to one unit, so `/crpd`, `/arpd` and
`/srpd` each rewrite the whole description from the branch as it now is.
Keep every bullet from the live body that is still true, add this run's,
and take out the ones it made untrue or answered.

### Screenshots

- **Last, under `## Screenshots`**, when the work changes what a person
  sees: pages in light mode only, numbered from 1, each with one line
  above it saying what it shows. New Storybook components follow under
  `## New Storybook components`, in light and dark, as `landing.md` sets
  out, carrying on the numbering.
- **Show only what someone should look at**: one picture of each changed
  page or state, not every width.
- **Attach only the new images** with `--attach`, as `landing.md` sets
  out. An image already uploaded keeps its link.
- **Taken with the repository's render command**, where it names one, as
  `landing.md` sets out.

## Draft and ready

`unit-submit` opens the pull request as a draft, and a draft it stays
until the whole piece of work is done. **Mark it ready only when the run
was given `ready`**, with `gh pr ready <number>`, and never put a pull
request back into draft.
