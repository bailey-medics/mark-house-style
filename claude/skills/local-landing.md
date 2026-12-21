# Landing work that stays local until it is published

`/crpd`, `/arpd` and `/srpd` read this file when
`~/github/mark-house-style/scripts/landing-mode.sh` prints `local` for the
repository, after `landing.md` and `branch-landing.md`, beside it. A
piece of work is still one `feature/<topic>` branch with one commit per
unit, built with the same `just unit-*` recipes. The difference is when
anyone else sees it: **nothing reaches GitHub until `/publish` runs.**
Until then the notes a run would have posted as the pull request's
description are written into the plan instead, as its `## Debrief`.

Everything in `branch-landing.md` holds unless this file says otherwise.

## Which kind of branch it is

Find out first, with `just unit-log` and
`gh pr list --head "$(git branch --show-current)" --state open --json number,body`.

- **Unpublished**: no open pull request. `just unit-log` says "Local: not
  on GitHub yet." This file's steps hold.
- **Published, with a reviewers' description**: an open pull request
  whose body carries `<!-- crp:pr-condensed -->`, as `/publish` and
  `/pr-condense` leave it. It lands as branch mode does, with two
  changes: the description changes only as "After /pr-condense" in
  `landing.md` sets out, and the Debrief, or the notes file for work
  with no plan, takes the place of the author's notes.
- **Published before this mode**: an open pull request whose body still
  carries `<!-- crp:pr-summary -->`. It lands exactly as branch mode
  does, described in full and with no Debrief, until `/pr-condense` is
  run on it. Two records of the same notes would drift apart.

## On an unpublished branch

- **Never push.** In place of "Push" in `branch-landing.md`, run
  `just unit-sync`, so the units stay on the latest `main`. `unit-submit`
  refuses here anyway, and that refusal is the rule working.
- **There is no pull request**, so there is no title or description to
  post and no CI to watch. CI sees the work only at `/publish`.
- **`ready` is refused**: there is nothing to mark. Say to run
  `/publish` when the work is ready. `draft` is accepted and changes
  nothing, as in branch mode.
- **Write the Debrief** instead, as below.
- **`just unit-publish` is never run by a landing skill.** Only
  `/publish` opens the pull request.

## Force-pushing

The rule in `branch-landing.md` holds only on a published branch, and
only through `unit-submit`. An unpublished branch has nothing on GitHub
to overwrite.

## The Debrief

**The Debrief is the description `branch-landing.md` sets out under "The
description", moved into the plan as its last section**, after
`## Decisions`, with a tick box on every item, in the style of
`## Open questions`. Mark reads it in VS Code's preview, screenshots and
all, and `/g` settles every item once the plan is built,
asking him only about the ones he has not already weighed.

**The plan is the one the work follows**, the one the description would
link under `landing.md`'s rules: the plan `/f` is building, the one the
person named, or the one this branch's units add or tick, found with
`git diff --name-only origin/main...HEAD -- plans/`. When none is, or
more than one could be meant and the conversation does not settle it,
the work has no plan, as "Work with no plan" below sets out. Never guess
between two.

```markdown
## Debrief

Built on `feature/supplier-upload-read-and-review`, units 1 to 4.

### Your call

- [ ] **A returned document keeps its old file name.** - The plan was
      silent. A new name would break the link in the reviewer's email.
      My reading. (Unit 2.)

### Worth a second look

### Open risks

- [ ] **The review page was not rendered at 200% zoom.** - Storybook
      was down. (Unit 3.)

### Settled

- [ ] **Upload accepts `.pdf` and `.docx` only.** (Unit 1.)

### Screenshots

1. The upload page, with a document chosen.

   ![The upload page](screenshots/2026-12-04-supplier-ingestion-plan-upload-page.png)
```

- **The opening line names the branch and its units.** The opening
  sentences of the description, and the plan link, are left out: the
  Debrief is inside the plan, and `/publish` writes the opener.
- **The headings, and what goes under each, are the description's**:
  `### Your call`, `### Worth a second look`, `### Open risks` and
  `### Settled`, each item ending with its unit, as `branch-landing.md`
  sets out. "What happened to the other sections" there says where a
  review finding, a CI fix and the rest go.
- **Every item opens with an unticked box**, `- [ ]`, and a bold lead,
  then a spaced hyphen and the detail, as an open question does. A box
  is ticked only by `/g`, with Mark's answer beside it.
- **A change Mark asks for becomes a new phase of the plan**, which
  `/g` writes, never a list in the Debrief. `/f` builds it like any
  other phase: with `/arpd <n>` when the phase says it changes unit `n`,
  otherwise with `/crpd` as a new unit. That run ticks the phase's
  steps and writes its own items into the Debrief.
- **Every run rewrites the whole Debrief**, as "Every run rewrites the
  whole description" sets out. Keep each item that is still true, with
  its tick and answer exactly as they are, add this run's, and take out
  only those the run made untrue. Never remove an answered item because
  it is answered: it is the record of what Mark checked.
- **A heading with nothing under it is left out**, as in the
  description.
- **The Debrief is published with the plan**, so it is written to the
  same rules as a description: no home details, nothing from a private
  folder such as `.private/`, and nothing the repository's rules keep
  out of what it publishes.

## Screenshots

- **Committed beside the plans**, as
  `plans/screenshots/<plan slug>-<description>.png`. The plan slug is
  the plan's file name without `.md`; the description is a few
  kebab-case words, such as `upload-page`.
- **Linked from the Debrief by a relative path**,
  `screenshots/<file>`, so the plan previews the same in VS Code and on
  GitHub.
- **PNG, never JPEG.** They are pictures of text and flat colour, which
  JPEG blurs.
- **Pages in light mode only, and new Storybook components in light and
  dark**, numbered from 1, each with one line above it saying what it
  shows, as `landing.md` sets out. Take them with the repository's render
  command, as there.
- **A retaken screenshot overwrites its file**, and one that no longer
  matches the work is deleted, so the folder holds only what the Debrief
  shows.

## Committing the Debrief

The Debrief records the run's tests and review, so it is written last.

- **`/crpd` and `/srpd`** write it, and its screenshots, after their
  unit has landed and its tests have run. Then they fold it into the unit
  just landed, the last one, with `just unit-amend <last>`, which replays
  nothing.
- **`/arpd <n>`** writes it before its own amend, so the edit goes into
  unit `n` with the rest of its work.
- **Edits left uncommitted**, such as `/g`'s answers and the phases it
  adds, go in with whichever run lands next: `/crpd` into its new unit,
  `/arpd <n>` into unit `n`, or `/publish` into the last unit.

This is how a plan's ticks already travel with the unit that made them.
Folding every edit into the plan's own unit instead would replay every
unit above it over the same file, on every run.

## Work with no plan

A hand-run `/crpd` on a quick fix may have no plan to write into. Never
write a plan for it. The Debrief goes in the author's notes file instead,
in the same shape, keyed by the branch:

```bash
main="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"
branch="$(git branch --show-current)"
notes="${main}/local/author-pr-descriptions/${branch#feature/}.md"
git -C "${main}" check-ignore -q "${notes}"
```

- **If `check-ignore` fails, stop and report it**, as "After
  /pr-condense" in `landing.md` does: a path that is not git-ignored
  could be committed and published.
- **Its screenshots go in a folder beside it**,
  `local/author-pr-descriptions/<branch name without feature/>/`, linked
  as `./<that folder>/<file>`. Nothing in it is committed.
- **`/g` and `/publish` read it there.**

## The final reply

A run on an unpublished branch that worked still replies `Done.`, as
"The final reply" in `landing.md` sets out. Nothing was pushed, so
nothing is reported about GitHub.
