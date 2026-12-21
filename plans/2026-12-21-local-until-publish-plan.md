# Local until publish plan

Turva's reviewers see Mark's work too early. Every `/crpd`, `/arpd` and `/srpd` run pushes its unit and rewrites a long draft description on GitHub, so Marcus is shown half-built work and a description written for its author, not for him. He would rather see nothing until the work is ready, and then a short description he can take in at a glance.

So Turva gains a fourth landing mode, `local`. The landing skills commit, review, test and sync onto `main` exactly as branch mode does, but never push. The long notes they write today become the plan's last section, `## Debrief`, with tick boxes and committed screenshots that Mark previews in VS Code, and `/g` checks every item with him once the plan is built. A new skill, `/publish` (`/pub` for short), then runs the full gates, pushes, opens the pull request ready for review and posts a short description: an opener, the plan's link and a screenshot on show, with the reviewer summary folded beneath, after Simon Willison's ["details-summary" post](https://simonwillison.net/2026/Nov/9/details-summary/). Nothing changes for any repository until the last phase declares Turva's mode.

## Open questions

- [x] **Where does the Debrief go for work with no plan?** - In the git-ignored `local/author-pr-descriptions/<branch>.md` in the main checkout, which `/pr-condense` already uses, in the Debrief's shape, with its screenshots in a folder beside it, `local/author-pr-descriptions/<branch>/`. `/g` and `/publish` read it there, and `/publish` uploads the opener's screenshot with `--attach`, since nothing is committed. Writing a short plan instead was turned down: it would put a plan in the repository that nobody discussed. Answered in `/g`, 21 December 2026.
- [x] **Does the new `/pr-condense` shape apply in every repository, or only Turva?** - Every repository. `/pr-condense` has only ever been run on Turva pull requests, and two shapes would be two things to keep up to date. Answered in `/g`, 21 December 2026.
- [x] **Which unit does a Debrief edit go into?** - The unit the run has just landed, which is the last one, so `just unit-amend <last>` replays nothing. `/arpd <n>` folds its Debrief edits into unit `n` with the rest of its work. Folding every edit into the plan's own unit, usually unit 1, was the first draft, but `/f` ticks the plan's boxes in every unit, so each fold would replay every unit above it over the same file. This is how plan edits already travel with the unit that made them. Settled in `/g` from the code, 21 December 2026.
- [x] **Do the branches opened before local mode get a Debrief?** - No. A published branch whose body still carries `<!-- crp:pr-summary -->`, such as #361, #325 and #321, lands exactly as branch mode does, with its notes in the description and no Debrief, until `/pr-condense` is run on it. Two records of the same notes would drift. Settled in `/g` from the code, 21 December 2026.
- [x] **Do overnight runs change?** - No. `specifications/nightly.md` and `specifications/nightly-triage.md` in Turva define their own pull-request workflow and call none of the landing skills or unit recipes. Settled in `/g` from the code, 21 December 2026.

## Before running /f

- [x] **Raise Turva's large-file limit for plan screenshots.** Turva's `check-added-large-files` hook stops any file over 500 KB, and one of Mark's existing page screenshots is 608 KB. In a Turva worktree, add `^plans/screenshots/.*\.png$` beside the `frontend/public/user-stories/` pattern in `.pre-commit-config.yaml`: in the default hook's `exclude`, and in the local 2048 KB hook's `files`. Land it as an ordinary Turva pull request, and tick this once it has merged. Phase 9 checks it is on Turva's `main` before turning the mode on. Moved into Phase 9 on 21 December 2026, at Mark's choice: the change is turva-uk/turva#372, which renames the size hook to `check-screenshot-size` and covers both folders with it, and Phase 9's first step waits for it to merge.

## Phase 1: A fourth landing mode

- [x] Teach `scripts/landing-mode.sh` to print `local`, and keep `main`, `pr` and `branch` exactly as they are. It is declared in the same file as `branch`, `projects/<name>/rules/<name>.md` here, read from this repository's GitHub `main`, with the words "keeps each piece of work local until it is published". A sentence saying the repository never, or no longer, does so does not declare it, as for the other words. `local` needs `branch` declared too, because a local piece of work is a unit branch that has not been pushed: the words without `branch` are an error, and so are both beside a repository whose own files say it takes direct commits. Update the header comment to name the fourth answer and why it lives here. Built on 21 December 2026, checked after the `branch` words, so the error for `local` without `branch` comes only once `branch` is settled. Run against today's checkouts it still prints `branch` for Turva and `main` for mark-house-style.

- [x] Add tests to `scripts/tests/landing-mode.bats`: the words with `branch` print `local`; the words alone are an error; a negated sentence prints `branch`; the words wrapped across two lines still match; an unpushed rules file changes nothing. Run `bats scripts/tests/landing-mode.bats` and record the count. Done: six new tests, 29 in all, passing. Each was seen to fail with the script printing `branch` in place of `local`.

- [x] Make every caller of `landing-mode.sh` stop on an answer it does not know, rather than fall through to another mode's steps: `/crpd`, `/arpd`, `/srpd`, `/f`, `/cp`, `/pr-condense`, `/repo-join`, and the mentions in `landing.md`, `branch-landing.md`, `stack-landing.md`, `claude/CLAUDE.md` and `README.md`. Each says "stop and report it" for anything other than the answers it handles. Phases 4 to 6 teach them `local`. Nothing declares it yet, so no repository changes how it lands. Done in `/crpd`, `/arpd`, `/srpd`, `/f` and `/repo-join`, which now name `branch` and `local` as recorded here, and in `landing.md` and `README.md`. `/cp` already carries on only on `main`, and `/pr-condense` reads no answer, so neither needed a change. `claude/CLAUDE.md` describes the modes rather than acting on them, and Phase 9 rewrites that paragraph.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 21 December 2026, after `6869efc`. Nothing to fix. The new words are matched case-insensitively and across wrapped lines, as the others are, and a negated sentence falls back to `branch`, which the tests cover. Every skill that reads the answer now names what it does with each one, and stops on the rest.

## Phase 2: The unit recipes in local mode

- [x] In `scripts/unit/unit.sh`, make `unit-submit` refuse on an unpublished branch in `local` mode: when `landing-mode.sh` prints `local` and the branch has no open pull request, it stops with "This piece of work is not published yet. Run /publish when it is ready." It is how a stray push is stopped at the one place every push goes through. On a published branch, one with an open pull request, it pushes as today, so review fixes after `/publish` still reach GitHub. Built on 21 December 2026. The mode is read on a line of its own, so a mode that cannot be told stops the push rather than reading as "not local". The push and the closed pull request check moved into `push_branch` and `require_not_closed`, shared with `unit-publish`.

- [x] Add `unit-publish` to `just/unit.just` and `unit.sh`: only in `local` mode, only on an unpublished unit branch, and only with a clean tree. It syncs, pushes with the same lease as `unit-submit`, opens the pull request **ready for review**, not a draft, and prints the same `pull_request=` and `head=` lines. It refuses where `unit-submit` refuses, including a pull request a person closed without merging. Built as `just unit-publish "<title>" <body-file>`, alias `unpu`, so the pull request opens with its final title and description in one step, and reviewers are never told about a placeholder. It does not sync: it refuses unless the units sit on their base's latest tip, so the head commit `/publish` pinned the plan link to is the one pushed.

- [x] Make `unit-log` say "Local: not on GitHub yet" for an unpublished branch in `local` mode, in place of the pull request line, so Mark can see at a glance which work is still his alone. Built without asking `landing-mode.sh`, which fetches twice: `unit-log` says "Local: not on GitHub yet." for any branch with no copy on GitHub, in every mode, which in `local` mode is exactly an unpublished one.

- [x] Add tests to `scripts/unit/tests/unit.bats`, with a stand-in mark-house-style through `LANDING_MODE_HOUSE` as `landing-mode.bats` does: `unit-submit` refused before publishing and allowed after; `unit-publish` opening a ready pull request; `unit-publish` refused in `branch` mode, on a dirty tree and on a published branch; `unit-log`'s local line. Run `just unit-test` and record the count. Done: 13 new tests, 89 in all, passing, with a stand-in mark-house-style in every test's setup, so none reaches GitHub. The refusal and the ready pull request were each seen to fail with the guard taken out and `--draft` put back.

- [x] Add `unit-publish` to `unit-help`'s list and to `README.md`'s section on the unit recipes. `unit-help` reads its list from `just --list`, so it shows the new recipe without a change. `README.md` lists no unit recipes one by one, so the recipe went into `branch-landing.md`'s list instead, beside `unit-submit`.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 21 December 2026, after `bbf68c6`. One fix, with a failing test first: on a branch built on another piece of work whose branch GitHub no longer has, `unit-publish` said only that the base could not be fetched. Its base has usually merged, so it now says to run `just unit-sync`, proved by "publish on a base GitHub no longer has points to unit-sync". A `gh` that fails while `unit-submit` asks for the open pull request reads as none, so in `local` mode it refuses, which is the safe way round.

## Phase 3: The local landing rules and the Debrief

- [x] Write `claude/skills/local-landing.md`, beside `branch-landing.md`, holding only what `local` changes. Everything in `branch-landing.md` holds unless this file says otherwise. Written on 21 December 2026, with a first section saying how to tell the three kinds of branch apart, and `landing.md` now names `local` beside the other answers.

  - **An unpublished branch is never pushed.** In place of "Push", a run runs `just unit-sync`, so the units stay on the latest `main`. There is no pull request to find, no title or description to post and no CI to watch.
  - **A published branch**, one with an open pull request, lands as branch mode does. When its body carries `<!-- crp:pr-condensed -->`, the description changes only as "After /pr-condense" in `landing.md` sets out, and the Debrief takes the place of the author's notes. A body still carrying `<!-- crp:pr-summary -->` is a branch opened before this mode, such as #361, #325 and #321: it lands exactly as branch mode does, described in full and with no Debrief, until `/pr-condense` is run on it.
  - **Force-pushing**, under `branch-landing.md`'s rule, applies only to a published branch, and only through `unit-submit`.

- [x] Write the Debrief's shape in `local-landing.md`. It is the description `branch-landing.md` sets out under "The description", moved into the plan as its last section, after `## Decisions`, with a tick box on every item in the style of `## Open questions`:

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

  ### Changes to make

  ### Screenshots

  1. The upload page, with a document chosen.

     ![The upload page](screenshots/2026-12-04-supplier-ingestion-plan-upload-page.png)
  ```

  - **Every run rewrites the whole Debrief**, as "Every run rewrites the whole description" sets out, keeping each item still true with its tick and answer as they are, and taking out only those the run made untrue.
  - **`### Changes to make`** is written by `/g`, not by a landing run: one unticked box for each answer where Mark wanted something changed, naming the unit and the `/arpd <n>` to run. An `/arpd` run that makes one of those changes ticks its box, with the date.
  - **A heading with nothing under it is left out**, as in the description.
  - **The Debrief is published with the plan**, so it is written to the same rules as a description: no home details, nothing from `.private/`, and in Turva nothing that names Quill Medical.

  Done. The Debrief's opening line names the branch and its units only: the opener and the plan link belong to the posted description, which `/publish` writes.

- [x] Write the screenshot rules in `local-landing.md`. Screenshots are committed as `plans/screenshots/<plan slug>-<description>.png`, where the plan slug is the plan's file name without `.md` and the description is a few kebab-case words, and linked from the Debrief by the relative path `screenshots/<file>`, so the plan previews in VS Code and on GitHub alike. PNG, never JPEG: these are pictures of text and flat colour, which JPEG blurs. Pages in light mode only and new Storybook components in light and dark, numbered from 1, as `landing.md` sets out. A screenshot the run retakes overwrites its file, and one that no longer matches is deleted.

- [x] Write how a Debrief change is committed. A run writes the Debrief and its screenshots after its unit has landed and its tests have run, because the Debrief records their results. It then folds them into the unit it has just landed, the last one, with `just unit-amend <last>`, which replays nothing. `/arpd <n>` writes the Debrief before its own amend, so the edits go into unit `n` with the rest of its work. This is how plan edits already travel with the unit that made them, and it keeps every fold from replaying the units above it over the same file. On a published branch, `unit-submit` pushes the fold.

- [x] Write the rule for work with no plan, as the first open question settles: the Debrief goes in the git-ignored `local/author-pr-descriptions/<branch>.md` in the main checkout, found as "After /pr-condense" in `landing.md` finds the author's notes, with the same check that the path is git-ignored. Its screenshots go in `local/author-pr-descriptions/<branch>/`, linked as `./<branch>/<file>`. Nothing in it is committed. The file is named for the branch without `feature/`, as `local/author-pr-descriptions/<topic>.md`, so its screenshot folder needs no slash in its name.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 21 December 2026, after `88fbea3`. One fix, to wording, so it has no test: `local-landing.md` never said which plan the Debrief goes in. It now names the plan the description would link, found from the run or from the plans the branch's units touch, and sends anything unclear to "Work with no plan" rather than a guess.

## Phase 4: `/crpd`, `/arpd` and `/srpd` in local mode

- [x] In `claude/skills/crpd/SKILL.md`, add `local` to "Find out how this repository lands work": it reads `branch-landing.md` then `local-landing.md`, and runs the "In branch mode" steps with these changes. On an unpublished branch, step 5 is `just unit-sync`, steps 6 to 9 are replaced by writing the Debrief, and `ready` and `draft` are refused, since there is no pull request: say to run `/publish`. On a published branch the steps run as branch mode does, with the Debrief written as well. Built on 21 December 2026 as an "In local mode" section after "In branch mode", which it changes rather than repeats. On a published branch the Debrief is written before the push, so `unit-submit` carries it.

- [x] Make the same change to `/arpd`'s "In branch mode": on an unpublished branch, no push, no description and no CI watch, then rewrite the Debrief, ticking any `### Changes to make` box this run's change made. On a published branch, as branch mode, with the Debrief written as well. The Debrief is rewritten before the amend, so it goes into unit `n` with the rest of the work, and a ticked change reads "Changed in `/arpd`, <date>.".

- [x] Make the same change to `/srpd`. Its local section changes its own steps, since `/srpd` has no separate branch section: the Debrief is rewritten after the review, for every unit the run touched, and folded into the last of them.

- [x] In all three, add `local-landing.md` to what they read, `just unit-sync` and `just unit-amend` to `allowed-tools` where they are missing, and leave `unit-publish` out of their `allowed-tools`, so only `/publish` can open a pull request in local mode. Done. `unit-publish` is blocked in all three by name, under `STACK_REPO` too, because their `STACK_REPO=* just unit-*` permission would otherwise let it through.

- [x] In `landing.md`'s "The final reply", say that an unpublished run that worked still replies `Done.`.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 21 December 2026, after `ba49566`. One fix, to wording, so it has no test: refusing `draft` on an unpublished branch, as the first step said, would have stopped every `/crpd draft` typed from habit, and `/f` passed `draft` on every unit until Phase 5. `draft` is now accepted and changes nothing, as in branch mode, and only `ready` is refused. Departed from the step above on purpose.

## Phase 5: `/f` in local mode

- [x] Add `local` to `/f`'s "find out how the work lands" step, announced as "Turva keeps work local: landing each unit with `/crpd` as a commit, with nothing pushed". Its "before building" checks are the one pull request run's, with an unpublished unit branch counted as "a unit branch with no pull request yet". Built on 21 December 2026 as a fourth kind of run, a local run, with its own "Kept local" section beside "One pull request", which it changes rather than repeats. A published branch carries on as a one pull request run would, since its work is already public.

- [x] In a local run, finish each unit with `/crpd`, with no `draft`. Skip the CI checks after each unit and the wait for checks at the end: CI sees the work only at `/publish`. Tests stay targeted per unit, as the repository's "For the shared skills" section sets out.

- [x] The report lists the units, says the work is local and not on GitHub, gives the plan's path for the Debrief, and names the next steps: `/g` on the plan, the `/arpd` runs it lists, then `/publish`.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 21 December 2026, before landing, since the phase is wording only. Nothing to fix. Every place `/f` lists the kinds of run, or the answers `landing-mode.sh` gives, now names the local one, and each step it changes points to "Kept local".

## Phase 6: `/g` checks the Debrief

- [x] Give `claude/skills/g/SKILL.md` a second mode, chosen when the plan's phases are all ticked and its `## Debrief` has unticked boxes. Say which mode in the opening line. The first mode, before `/f`, is unchanged. Built on 21 December 2026, with a "Which interview" step after the plan is picked, and "The Debrief interview" at the end of the file. A path to a notes file under `local/author-pr-descriptions/` runs the Debrief interview on work with no plan.

- [x] In the Debrief mode, ask about every unticked item, through the question dialog as today:

  - **One question for each item** under `### Your call`, `### Worth a second look` and `### Open risks`, with options such as keeping it as built or changing it, the recommendation first.
  - **`### Settled` items in batches**, four to a multi-select question, asking which, if any, Mark disagrees with.
  - **Tick each item answered**, with the answer beside it and "Answered in `/g`" and the date, as for an open question. Never delete an item or an answer.
  - **A disagreement is ticked with "Change:" and what to change**, and gets an unticked box under `### Changes to make`, naming the unit and the `/arpd <n>` to run.
  - **Change no file but the plan**, or the local notes file for work with no plan, as today. The plan edit is left uncommitted: the next `/arpd <n>` folds it into unit `n`, or `/publish` folds it into the last unit.

  Done. Boxes under `### Changes to make` are never asked about: they are work to do, ticked by the `/arpd` run that does it.

- [x] Its finish reports what was changed in the Debrief, lists each change to make as a numbered list with its `/arpd <n>`, and says whether `/publish` can start: yes only when every box in the Debrief is ticked.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 21 December 2026, before landing, since the phase is wording only. Nothing to fix. The interview before `/f` reads exactly as it did, and the Debrief interview shares only its question dialog rules.

## Phase 7: The details-summary shape for `/pr-condense`

- [x] Change the summary `/pr-condense` writes, in step 5 of `claude/skills/pr-condense/SKILL.md`, to the details-summary shape, in this order:

  1. **The opener**, on show: one or two sentences on what the work does now, the shortest text that gets a reviewer up to speed.
  2. **The plan's link**, on show, pinned to the head commit as `landing.md` sets out.
  3. **One screenshot**, on show, when the work changes a page: the one that best shows it, light mode.
  4. **The reviewer summary, folded**, as `<details>` with `<summary>Summary for reviewers</summary>`: today's sections from `## Why` to `## Not in this pull request`, with the test script and the other screenshots. A blank line after `</summary>` and before `</details>`, or GitHub shows the Markdown inside as plain text.
  5. **`<!-- crp:pr-condensed -->`**, on its own line, last.

  The summary label never names the model: the general rule on AI authorship is stricter than the post, which labels it with the model's name. Built on 21 December 2026, with a worked example in the skill. The length rule, one or two A4 pages, still covers the whole summary, folded part included.

- [x] Let `/pr-condense` read its notes from either place: the author's notes file, for a pull request opened before local mode, or the plan's Debrief, for one `/publish` opened. Never link either from the summary except through the plan's link. Done as a third case in step 3, "Published from local work", where nothing is saved because the notes are already where they belong.

- [x] Screenshots: an image committed under `plans/screenshots/` is linked from the summary at the head commit, `https://github.com/<owner>/<name>/blob/<head>/plans/screenshots/<file>?raw=true`, with no upload. An image the notes hold only as a local file is uploaded with `--attach`, as today. Done, with step 6 now attaching only the images the notes hold as local files.

- [x] Apply the shape in every repository, as the second open question settles, and say so in the skill's opening. Done: the skill's opening now says the summary has the same shape everywhere.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 21 December 2026, before landing, since the phase is wording only. Nothing to fix. The example's opener, plan line and screenshot sit outside the `<details>` block, with the blank lines GitHub needs inside it, and no part of the summary links the author's notes.

## Phase 8: `/publish`, or `/pub`

- [x] Write `claude/skills/publish/SKILL.md`. Running it is the request to push the branch, force-pushing through `unit-publish` only, open its pull request ready for review, post its description, and fix red CI by amending the unit each failure belongs to. Nothing else, and never a merge. Its steps:

  1. **Check it may start**: `landing-mode.sh` prints `local`, the branch is an unpublished unit branch, nothing but the plan is uncommitted, and the plan's Debrief, or the local notes file for work with no plan, has no unticked box. Stop and say which check failed, listing any unticked boxes.
  2. **Fold the plan's uncommitted edits**, such as `/g`'s answers, into the last unit with `just unit-amend <last>`.
  3. **Run the full gates the repository names** in its "For the shared skills" section, after `just unit-sync`. For Turva, `./s/lint`, `./s/test` with the stack started by `./s/up -d`, and `./s/frontend`. A failure is fixed in the unit it belongs to, with `just unit-amend <n>`, two attempts each, then the run stops and reports it, with nothing pushed.
  4. **Publish**: `just unit-publish`, noting `pull_request=` and `head=`.
  5. **Set the title**, as "The title" in `branch-landing.md` sets out.
  6. **Write and post the description** in the details-summary shape Phase 7 sets out, from the plan, its Debrief and the diff, without asking first, in one `gh pr edit`. For work with no plan, it is written from the local notes file, with no plan link, and its screenshot is uploaded with `--attach`.
  7. **Watch CI** with `gh pr checks <number> --watch`, and fix a real failure in its unit, as `/arpd`'s step 10 sets out. Built on 21 December 2026. The description is written before the push and handed to `unit-publish`, so the pull request opens with it, and its links are pinned to the head `unit-publish` pushes unchanged. A gate or CI fix becomes a ticked `### Settled` item in the Debrief.

- [x] Its front matter sets `disable-model-invocation: true`, `allowed-tools` with `landing-mode.sh`, the unit recipes including `unit-publish`, the repository's gate commands, `gh pr edit`, `gh pr view`, `gh pr list` and `gh pr checks`, and blocks merging, `git push`, `git commit`, `git rebase` and `gh pr create`, as the landing skills do. Done. `gh pr ready` is blocked too, since the pull request opens ready and is never put into draft.

- [x] Add `pub` as its short name: a `claude/skills/pub/` folder whose `SKILL.md` is a link to `../publish/SKILL.md`, so the two cannot drift. Check both appear in the skill list after `scripts/install.sh`. If the front matter's `name` clashes, make `pub/SKILL.md` a short file with the same front matter that says to read and follow `../publish/SKILL.md`. A linked `SKILL.md` would give both folders the name `publish`, so `pub/SKILL.md` is the short file, named `pub`, with the same front matter. `scripts/tests/skill-aliases.bats` checks the two front matters match, in four tests, passing, and was seen to fail with one tool taken out. After `scripts/install.sh`, both are linked in `~/.claude/skills`.

- [x] Its reply is the pull request's link, then a `## TL;DR`. It is not a landing run's `Done.`: publishing is the moment Mark hands the work over, so the link is the point of the reply. If anything failed, say what, and what state the branch is in.

- [x] Add `/publish` to the skills named in `claude/CLAUDE.md` as the instruction to land work, beside `/crpd`, and to `README.md`. Done, with `README.md`'s account of `/pr-condense` brought up to date for its new shape too.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 21 December 2026, after `643a734`. Two fixes, to wording, so neither has a test. A gate or CI fix's Debrief item was folded into the unit it fixed, which would replay every unit above it over the plan, the conflict Phase 3 set out to avoid: it is now written after the fix's own amend and folded into the last unit. And a repository whose section names no gates for `/publish` now stops the run, rather than leaving CI's run on a ready pull request to be the first full one.

## Phase 9: Turn local mode on for Turva

- [x] Before anything else, check turva-uk/turva#372, the large-file limit from "Before running /f", has merged: `gh pr view 372 -R turva-uk/turva --json state` reports `MERGED`, and `git -C ~/github/turva fetch origin main` then `git -C ~/github/turva show origin/main:.pre-commit-config.yaml | grep -n 'plans/screenshots'` finds it in both `check-added-large-files` and `check-screenshot-size`. If not, stop and ask. Checked on 21 December 2026: #372 has merged, and Turva's `main` has `plans/screenshots` in both hooks.

- [x] Declare `local` in `projects/turva/rules/turva.md`, with the words Phase 1 reads, beside the branch-mode bullet in "For the shared skills". Add to the same section: the Debrief is the plan's last section and the posted description is the details-summary one; screenshots go under `plans/screenshots/`; tests stay targeted per unit, and the full gates run at `/publish`, because CI sees the work only then; and the force-push exception applies to a published branch only. Change the exception in "Git and pull requests" to say so. Done, as three bullets after the branch-mode one: the local mode itself, the Debrief and the posted description, and the full gates `/publish` runs, which `/publish` reads. The targeted-tests bullet and the force-push exception now say how each holds while work is local.

- [x] Rewrite the paragraph on landing modes in `claude/CLAUDE.md` and `README.md` to name `local`: work stays in the worktree until `/publish`, and there is no backup until then.

- [x] Check the change-over: `landing-mode.sh` prints `local` for Turva, `pr` for Quill Medical and `main` for mark-house-style. In a Turva worktree on a published branch such as #361's, `just unit-log` shows its pull request and `just unit-submit` is not refused. This phase changes how Turva lands work from the next run on, in every Turva checkout at once. Checked on 21 December 2026, after `075cdba`: `landing-mode.sh` prints `local` for Turva, `pr` for Quill Medical and `main` for mark-house-style. In `turva-2`, on #361's branch, `just unit-log` shows "Pull request #361 (draft)", and GitHub lists #361 as its open pull request, which is what lets `unit-submit` through. `unit-submit` itself was not run there: that worktree holds another session's uncommitted work, and the push it allows is covered by "submit pushes in local mode once the branch is published" in `unit.bats`.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 21 December 2026, after `075cdba`. Nothing to fix. Every Turva rule that assumed a push on each run, the plan link, the targeted tests and the force-push exception, now says how it holds while work is local, and the full gates `/publish` looks for are named.

## Human walk through

In a fresh Turva worktree on `main`, with the stack up and the demo data seeded, after Phase 9 has landed. About 15 minutes, using a small fictional change to one page's wording.

1. [ ] Write a two-step plan for the change with `/p`, then build it with `/f`. The report says the work is local, gives the plan's path and names `/g` and `/publish` as next.
2. [ ] Run `just unit-log`. It lists the units and says "Local: not on GitHub yet". On GitHub, the branch does not appear.
3. [ ] Open the plan in VS Code's Markdown preview. It ends with `## Debrief`, every item has an empty tick box, and the screenshot of the changed page shows.
4. [ ] Run `just unit-submit`. It refuses, and says to run `/publish`.
5. [ ] Run `/g` on the plan. It says it is checking the Debrief, asks about each item, and ticks each one with your answer. Answer one with a change: it appears under `### Changes to make` with its `/arpd <n>`.
6. [ ] Run `/publish` before making that change. It refuses and names the unticked box. Run the `/arpd <n>` it named, then `/publish` again.
7. [ ] Open the pull request it links. It is ready for review, not a draft. The description shows one or two sentences, the plan link and one screenshot, with "Summary for reviewers" folded below. The plan link opens the plan at the pull request's latest commit, with the ticked Debrief.

## Decisions

- **Work stays local until it is published.** Mark decided on 21 December 2026, because Marcus does not want to see work before it is ready, nor the long descriptions written while it is built, even on a draft. The cost is that unpublished work lives in one worktree on one disk.

- **No backup of unpublished work.** Mark decided on 21 December 2026. A private repository under his own account was considered and dropped. A fork of Turva would not do, because a fork of a public repository is public.

- **The skills keep their names, and the mode decides.** As with branch mode, `/crpd`, `/arpd`, `/srpd` and `/f` read `landing-mode.sh`, so Mark types the same commands in every repository. Only publishing is new, so only it is a new skill.

- **`unit-submit` refuses, rather than each skill remembering not to push.** Every push goes through it, so one tested guard stops a stray push from any skill, or from a recipe run by hand.

- **The long notes become the plan's Debrief.** Mark decided on 21 December 2026, so he can read them with their screenshots in VS Code's preview, and `/g` can check each one with him. They are published with the plan, and kept as the record of what he checked, as answered open questions are.

- **Screenshots are committed, as PNG.** Mark chose `plans/screenshots/<plan slug>-<description>.png` on 21 December 2026, so the plan previews the same locally and on GitHub. PNG keeps text sharp, where JPEG blurs it.

- **A disagreement in `/g` is a change to make, not a new phase.** Mark decided on 21 December 2026. `/g` changes no code, so it records the change and the `/arpd <n>` that makes it, and `/publish` waits until each is ticked.

- **`/publish` posts without asking first.** Mark decided on 21 December 2026. Simon Willison writes or approves his opener himself; here the opener is written from a Debrief Mark has already checked, and he can edit it on GitHub afterwards.

- **The description follows Simon Willison's details-summary pattern, without naming the model.** Mark asked for the pattern on 21 December 2026. The post labels the folded block with the model's name, and the rule against recording AI authorship on GitHub is stricter, so the label is "Summary for reviewers".

- **The open drafts finish as they are.** #361, #325 and #321 were opened before local mode, so they keep branch mode's long description until Mark runs `/pr-condense` on each, which then gives them the new shape.

- **The full gates run at `/publish`, not per unit.** Turva's rule keeps tests targeted per unit because CI runs the full suites on every push. In local mode CI sees nothing until `/publish`, so `/publish` runs the full gates first, to keep CI's first sight of the work from being a wall of red.

- **Every phase gets an edge-case review before the next starts**, as in the single pull request landing plan: after `/cp` lands a phase, review its commit as `/r fix` does, fix each confirmed finding with a failing test first, and land the fixes, with the tick on the phase's review box, through `/cp`.
