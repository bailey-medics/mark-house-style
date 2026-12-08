# Single pull request landing plan

Turva's reviewers find stacked pull requests hard work: each one is a separate thing to test and merge, even when the units are small. So Turva stops using stacks altogether, on GitHub and locally, while Quill Medical keeps them. In Turva a piece of work becomes one ordinary `feature/<topic>` branch with one commit per unit, and one pull request. The reviewers test and merge once, and the units stay visible as separate commits and as separate sections of the one description.

Most of the machinery stays the same either way, so the skills keep their names. `/crpd`, `/arpd` and `/f` ask `landing-mode.sh` how a repository takes work, as `/f` already does, and gain a third answer, `branch`, beside `main` and `pr`. The git work for the new mode goes through new `just unit-*` recipes, so the skills still never run a raw `git commit` or `git rebase`. Nothing changes for any repository until the last phase declares Turva's mode.

## Open questions

- [x] **Where does Turva declare that it lands in `branch` mode?** - In Mark's own rules file, `projects/turva/rules/turva.md` in this repository, not in Turva's `AGENTS.md`, so the other maintainers' instructions do not change. `landing-mode.sh` learns to read that one file, and only for the `branch` answer, as Phase 2 sets out. Answered in `/g`, 8 December 2026.
- [x] **In `branch` mode, does `/crpd` open the pull request as a draft, and when is it marked ready?** - Always a draft. It is marked ready only when Mark runs `/crpd ready` or `/arpd ready`, once the whole piece of work is done, so reviewers are never asked to test a half-built branch. Answered in `/g`, 8 December 2026.
- [x] **What happens to Turva stacks still open when `/f` reaches Phase 7?** - None will be. Mark closed his stacked unit pull requests on GitHub on 8 December 2026 and keeps their branches locally in case the change-over goes wrong. Two stacks were already re-opened by hand as combined pull requests, one commit per unit: #274 (Supplier: upload, read and review, 12 commits) and #275 (Documents: edit safety documents, 17 commits). They are already branch-shaped, so once Phase 7 is on, `/crpd` and `/arpd` carry on with them in `branch` mode. Phase 7 still checks for a stacked pull request, and stops if one has appeared since. Answered in `/g`, 8 December 2026.
- [x] **Does the plan link pinned to the head commit apply to Quill Medical's stacked pull requests too?** - Yes. The rule lives in the shared `landing.md`, so every pull request in both repositories links its plan as it stands on its own branch, refreshed on every push. Answered in `/g`, 8 December 2026.
- [x] **Should the plan turn the kept local stacks into branch-mode pull requests?** - No. The two that mattered are already #274 and #275, re-opened by hand. Any other kept stack is left untouched for Mark to ask about later. Answered in `/g`, 8 December 2026.

## Phase 1: The unit recipes

- [x] Add `just/unit.just`, imported by `just/justfile` beside `stack.just`, with its logic in `scripts/unit/` where it is more than a few lines, as `scripts/stack/` does. Each recipe takes the repository from `STACK_REPO`, as the stack recipes do, so a run against another checkout works the same way:

  - **`unit-new <topic> "<message>"`** - cut `feature/<topic>` from the latest `origin/main` and commit everything as the first unit. Refuse anywhere but `main` or a branch level with `origin/main`, the same check `stack-new` makes.
  - **`unit-add "<message>"`** - stage everything, untracked files included, and commit it as the next unit. Refuse on `main`, on a branch that is not `feature/*`, and on a branch whose pull request has merged.
  - **`unit-amend <n> ["<message>"]`** - fold the work into unit `n`, counted from 1 at the oldest commit since `origin/main`: commit it as a fixup of that commit, then run an autosquash rebase with no editor (`GIT_SEQUENCE_EDITOR=:`), so every unit above it is replayed. Stop and leave the rebase in place on a conflict, saying which unit and which files, so the skill can resolve it under `/arpd`'s rules. With a message, reword unit `n`.
  - **`unit-log`** - list the units, numbered, with each commit's subject and short hash, and the pull request's number and draft state when there is one. Say "Not a unit branch" off a `feature/*` branch.
  - **`unit-check`** - exit 0 on a unit branch and 1 off one, as `stack-check` does, for `/r` and the skills.
  - **`unit-files [n] [p]`** - what unit `n` changes, or its patch with `p`, against the unit below it, as `stack-files` does for a stacked branch.
  - **`unit-sync`** - rebase the branch onto the latest `origin/main`.
  - **`unit-submit`** - `unit-sync`, then push with `--force-with-lease` and never a plain `--force`, so it cannot overwrite a push it has not seen. Open the pull request as a draft with `gh pr create` when the branch has none. Print the pull request's number and head commit.

  Built on 8 December 2026, with all the logic in one script, `scripts/unit/unit.sh`, and each recipe a thin call to it. Four more recipes came with it. `unit-continue` and `unit-abort` carry on or give up an amend or sync that stopped on a conflict, because the skills may not run `git rebase` themselves; giving up an amend puts its work back uncommitted, exactly as it was. `unit-help` lists the recipes, and `unit-test` runs their tests. The push also passes `--force-if-includes`, which refuses a remote tip this checkout fetched but never built on, the case a bare lease misses. The recipes that take a message pass it with `[positional-arguments]`, because `"{{message}}"` pastes it into the script, and a backtick in it would run as a command.

- [x] Write a `bats` test for each recipe in `scripts/unit/tests/`, against a scratch repository with a bare remote, as `scripts/stack/tests/` does. Cover: each refusal, an amend of a middle unit that replays the units above it, an amend that conflicts and stops, and a push after the remote moved that `--force-with-lease` refuses. Done in `scripts/unit/tests/unit.bats`: 32 tests, all passing, including both conflicts of one amend settled in turn with `unit-continue`, and a message holding a backtick passed through the real recipe.

- [x] Add the recipes to `stack-help`'s list, or a `unit-help` beside it, and to the `README.md` section on the shared recipes. Nothing calls them yet, so no repository changes how it lands.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 8 December 2026, after `3466574`. Four fixes, each with a failing test first:

  - **An amend could land in the wrong unit.** `git commit --fixup` names a unit by its subject, and autosquash folds into the first unit with that subject, so with two units both called "Same words", work meant for unit 3 went into unit 1. Fixups and rewords now name the unit by its full hash.
  - **A unit's message could read as a fixup.** A message starting `fixup!`, `squash!` or `amend!` would be folded into another unit by the next amend. `unit-new`, `unit-add` and `unit-amend` now refuse one.
  - **A refused push always blamed someone else.** Any push failure said "Someone else pushed to it". Now only a lease refusal says that; anything else shows git's own reason.
  - **The stack recipes ran backticks in a message as commands.** `stack-new`, `stack-add` and `stack-update` pasted `"{{message}}"` into their scripts, the same fault Phase 1 avoided in the unit recipes, so a message such as ``fix: `x` y`` ran `x` as a command. They now take the message with `[positional-arguments]`, tested through `stack-update` in `scripts/stack/tests/stack-messages.bats`.

  Not fixed, and left as a known edge: a merge commit on a unit branch, such as one made by GitHub's "Update branch" button, counts as a unit in `unit-log`, and the next amend or sync flattens it. The push lease refuses to overwrite such a branch, so it fails safe and says so.

## Phase 2: A third landing mode

- [x] Teach `scripts/landing-mode.sh` to print `branch`, and keep `main` and `pr` exactly as they are. As the first open question settles, the declaration lives in this repository, not in the target's: the script takes the target's name from its `origin` remote (`turva-uk/turva` gives `turva`), and prints `branch` when `projects/<name>/rules/<name>.md` here contains the words "takes one pull request per piece of work". It reads only that one file, and only for this answer: `main` and `pr` are still decided from the target's own files on GitHub's `main`. Update the header comment, which says the script answers only `main` or `pr`, and says why no repository list lives here: this one file is the exception, because the other maintainers' instructions are not Mark's to change. A repository with no such file still gets `pr`, so Quill Medical and every other repository is unaffected. Built on 8 December 2026. It reads the rules file from mark-house-style's own GitHub `main`, after a fetch, so an unpushed line here cannot change how a repository lands, as for the repository's own files. `LANDING_MODE_HOUSE` points it at a stand-in mark-house-style, for the tests only. Run against today's checkouts it prints `pr` for Turva and Quill Medical and `main` for mark-house-style, as before.

- [x] Add tests for the new answer to `scripts/tests/landing-mode.bats`: a target with the words in its rules file, one without a rules file, and one whose own files say it takes direct commits while the rules file says `branch`, which is an error. Done: eight new tests, 22 in all, passing. They also cover the words wrapped across two lines, another repository's file not being read, an unpushed rules file changing nothing, the name taken from an origin without `.git`, and a mark-house-style that cannot be fetched being an error. The setup now gives every test a stand-in mark-house-style, so none of them reaches GitHub.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 8 December 2026, after `3cf3026`. One fix, with a failing test first: a rules file saying a repository "never takes" or "no longer takes" one pull request per piece of work was read as declaring `branch`, because the new words had no guard against a negated sentence, as the direct-commit words already did. They have one now, `NOT_ONE_PULL_REQUEST`.

## Phase 3: Split the shared landing rules

- [x] Split `claude/skills/stack-landing.md` into three files beside it, and point `/crpd` and `/arpd` at the shared one plus the one for their mode:

  - **`landing.md`, shared by both modes** - what a run may do, "The authorisation ends with the run", the Never list less its stack lines, other repositories, the tests, finding and reading the change, not overwriting a human, every rule on writing a description, screenshots and `--attach`, the final reply and stopping.
  - **`stack-landing.md`, the stack mode** - the stack checks, the stack key, `stack-submit`, and the Never lines that are about stacks, such as never running `git rebase` by hand.
  - **`branch-landing.md`, the branch mode** - the unit recipes, the force-push rule and the one description, as the next steps set out.

- [x] Change the rule for linking a plan, in `landing.md`, so it holds in both modes: the opening of every description links the plan the work follows, when there is one, pinned to the pull request's latest commit, `https://github.com/<owner>/<name>/blob/<head commit>/plans/<plan>.md`, never `blob/main`. Every push changes the head commit, so every run updates the link after it pushes. On a branch, `main` may not have the plan yet, or may hold an older copy.

- [x] Write the force-push rule in `branch-landing.md`: running `/crpd` or `/arpd` is the request to force-push, only to that run's own `feature/*` branch, and only through `unit-submit`, which uses `--force-with-lease`. A rebase onto `main` or an amend of an earlier unit rewrites commits already pushed, so without this every run after the first would stop to ask.

- [x] Write the shape of the one description in `branch-landing.md`:

  - **An opening for the reviewers**, about 250 words, saying what the whole branch does, with the plan link, and the short human test script that Turva's pull request template asks for.
  - **Then one collapsed section per unit**, in commit order, as `<details>` with the unit's number and commit subject as its summary. Each holds that unit's `### Decisions to check`, `### Risks`, `### What has changed`, and `### Screenshots` when it changes what a person sees, written to the same rules as a stacked pull request's sections today.
  - **Screenshots are numbered through the whole description**, from 1, across every unit's section, so "screenshot 7" still means one picture.
  - **`<!-- crp:pr-summary -->` closes it**, as today, so a later run knows it may rewrite the body.

- [x] Check every stack-mode rule survived the split word for word, by diffing the old file against the two new ones, so Quill Medical's runs behave exactly as before. Done on 8 December 2026, by checking every line of the old file is in one of the new two. The only lines missing are the ones changed on purpose: the old opening, the recipe lists in "The authorisation ends with the run" and "Target repository", which now name the unit recipes too, and the plan link rule. `/crpd` and `/arpd` now read `landing.md` and `stack-landing.md`; Phases 4 and 5 add `branch-landing.md` for branch mode.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 8 December 2026, after `bf4849f`. Two fixes to `branch-landing.md`, both wording, so neither has a test. The human test script used a heading of its own, `## How to test it`, while Turva's pull request template asks for `## Human live-test script` with its time, set-up and human result fields; it now follows the repository's own template where there is one, and records the result as not run. And it now says plainly that its body shape replaces the stacked one in `landing.md`, which a reader could otherwise have applied as well.

## Phase 4: `/crpd` in branch mode

- [x] Make `claude/skills/crpd/SKILL.md` ask `landing-mode.sh` first. `pr` runs today's steps unchanged. `branch` runs these instead:

  1. **Stop on a clean tree**, as today.
  2. **Commit the unit**: `just unit-new <topic> "<message>"` on `main` or a branch level with it, `just unit-add "<message>"` on a unit branch, and stop anywhere else. The topic is chosen as the stack key is today, one word for the area then what the work does, but it names the whole branch, so it is chosen once.
  3. **Run the targeted tests**, as `landing.md` sets out.
  4. **Push** with `just unit-submit`.
  5. **Write the description**: add this unit's section, rewrite the opening so it covers every unit, refresh the plan link to the new head commit, and post it in one `gh pr edit` with an `--attach` for each new image.
  6. **Leave it a draft**, unless `ready` was given, which runs `gh pr ready`. In `branch` mode a hand-run `/crpd` never marks it ready by default, unlike stack mode, as the second open question settles. `draft` is accepted and changes nothing.

- [x] Add the unit recipes to `/crpd`'s `allowed-tools`, and leave `git commit`, `git rebase` and `git push` blocked. Done on 8 December 2026, with `landing-mode.sh` added as well. `/crpd` now opens with "Find out how this repository lands work": `pr` runs the stack steps unchanged, `branch` reads `branch-landing.md` and runs a new "In branch mode" section at the end, and `main` refuses and points to `/cp`. Its description in the front matter is quoted now, because it holds a colon.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 8 December 2026, after `be9e941`. One fix, with a failing test first: where a person had closed the branch's pull request without merging it, the next `/crpd` would have had `unit-submit` quietly open a new one, undoing a decision somebody made on purpose. `unit-submit` now stops and says to reopen it on GitHub, and `branch-landing.md` says to report it. A pull request that merged long ago from a reused branch name does not count.

## Phase 5: `/arpd` in branch mode

- [x] Make `claude/skills/arpd/SKILL.md` ask `landing-mode.sh` first, as `/crpd` does. In `branch` mode it takes a unit number, `/arpd 3`, and with none it amends the last unit. A number is told apart from a repository name by being a number.

- [x] In `branch` mode: run the targeted tests, `just unit-amend <n>`, resolve a conflict under today's step 5 rules, `just unit-submit`, then rewrite unit `n`'s section and the opening, refresh the plan link, and retake the screenshots the amend changed.

- [x] Watch CI on the one pull request, as today's step 10 does for a stack, and fix a real failure on the unit it belongs to with `just unit-amend <n>`, noting the fix in that unit's `### Decisions to check`. Two attempts at each failure, then stop and report it.

- [x] Add the unit recipes to `/arpd`'s `allowed-tools`. Done on 8 December 2026, as an "In branch mode" section at the end of `/arpd`, reached from a new "Find out how this repository lands work" step at the top. A unit number given on a stack is an error. Giving up a conflicted amend with `just unit-abort` puts the work back uncommitted.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 8 December 2026, after `06ce073`. One fix, to wording, so it has no test: an amend replays each unit above `n` in turn, so `unit-continue` can stop again at the next one, which `bats` already proves in "continue carries an amend through each conflict once it is settled". `/arpd` now says to settle each in the same way until it finishes. Its references into the stack steps, 4 for a hook, 5 for a conflict and 10 for CI, were checked and point where they should.

## Phase 6: `/f` and `/r` in branch mode

- [x] Add `branch` to `/f`'s "find out how the work lands" step, announced as "Turva takes one pull request: landing each unit with `/crpd draft` as a commit". A mixture of modes across the plan's repositories still stops the run.

- [x] Give `/f` a "before building" for `branch` mode, in place of the stack checks: on a unit branch with an open pull request, carry on; on a unit branch whose pull request has merged, start again from `origin/main` with `just stack-fresh`, which only moves the checkout and carries the work; on `main` or level with it, the first `/crpd` cuts the branch.

- [x] In `branch` mode, `/f` checks CI on the one pull request after each unit and fixes red with `just unit-amend <n>`, and its per-phase review step folds fixes into that phase's commit the same way.

- [x] Teach `/r` the unit branch: with `just unit-check` exiting 0, it reviews one unit's own change with `just unit-files <n> p`, the last unit by default, never the whole branch against `main`. Done on 8 December 2026. `/f` has a third kind of run, a one pull request run, with its own "One pull request" section beside "Straight to `main`", which replaces the stack steps for it. `/r` takes a unit number, as `/r fix 3`, and its blocked list now includes `unit-amend` and `unit-submit`, so a review can never land anything.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 8 December 2026, after `6afb740`. One fix, to wording, so it has no test: `/f`'s check before building named a unit branch with an open pull request, but not one with none yet, such as a run leaves when it stops after committing and before its first push. That fell to "any other branch" and would have stopped the run. It now carries on there.

## Phase 7: Turn branch mode on for Turva

- [x] Before anything else, check no Turva pull request is still stacked: `gh pr list -R turva-uk/turva --state open --json number,baseRefName,headRefName`, where a stacked one has a base other than `main`, and `just stack-log` in each Turva worktree with an open pull request. Mark closed his stacked ones on 8 December 2026, so none should be left. If one has appeared since, stop and ask: turning the mode on underneath it would leave its next `/arpd` running the wrong steps. The local branches of the closed stacks are left alone. #274 and #275 are combined pull requests based on `main`, one commit per unit, and carry on in `branch` mode. #275's description has no `<!-- crp:pr-summary -->` marker, so the first `/crpd` or `/arpd` on it will ask before rewriting it, as "Check you are not overwriting a human" says. That is expected. Checked on 8 December 2026: all five open Turva pull requests, #265, #266, #267, #274 and #275, are based on `main`, so none is stacked. The `turva` worktree is on `feature/supplier-review-pages`, one of the kept local stacks, with no open pull request, and is left alone.

- [x] Declare `branch` mode for Turva in the place the first open question chose, and add to the "For the shared skills" section of `projects/turva/rules/turva.md`: one branch and one pull request per piece of work, one commit per unit, the force-push rule, and the plan link pinned to the head commit. Done: the bullet opens the section, and Turva's `### Risks` rule now names each unit's section. The force-push exception sits in the file's "Git and pull requests" section, because the file's opening says an exception to `AGENTS.md` must be named.

- [x] Rewrite the "Git and pull requests" section of `claude/CLAUDE.md`, which says every unit is stacked with `gh stack` and every stacked branch holds one commit. It becomes: the repository's landing mode decides, with the stack rules kept for `pr` mode and one paragraph for `branch` mode, one commit per unit, folded with `just unit-amend` and never added as "fix: typo" on top.

- [x] Update `README.md`'s account of `/crpd` and `/arpd`, which describes only stacks. This phase changes how Turva lands work from the next run on, in every Turva checkout at once, which is the change the plan exists for.

- [x] Review this phase as `/r fix` does, once `/cp` has landed it, and land any fixes with `/cp`, as the Decisions set out. Reviewed on 8 December 2026, after `c15dbb1`. Nothing to fix. `landing-mode.sh` now prints `branch` for Turva, `pr` for Quill Medical and `main` for mark-house-style. In the `turva-2` worktree, `just unit-check` exits 0 on #275's branch, and `just unit-log` lists its 17 units, the draft pull request, and that `main` has moved on by four commits. Each Turva worktree's read-only copy of `turva.md` refreshes at its next session start, but the mode does not wait for that, because `landing-mode.sh` reads this repository's GitHub `main`.

## Decisions

- **Turva drops stacks completely, and Quill Medical keeps them.** Mark decided on 8 December 2026. Turva's reviewers test and merge each pull request, and a stack of many asks them to do that many times. One pull request is tested once, while one commit per unit keeps the bite-sized history.

- **The same skill names in both modes.** `/crpd`, `/arpd` and `/f` read the mode and act on it, so Mark types the same commands in every repository. A separate skill for pushing the one pull request was considered and dropped: `/crpd` already commits, pushes and describes, so it opens the pull request on the first unit and updates it after.

- **No local unit pages.** A page per unit on the dev box was considered and dropped for the per-unit sections in the one description, which can be read anywhere and keep one place for the record.

- **The git work goes through `just unit-*` recipes.** The skills block raw `git commit`, `git rebase` and `git push` at the permission level, because a hand-run command is how a stack used to end up unregistered. The recipes keep that guard in the new mode, and give one tested place for the fixup and the force-push.

- **Running `/crpd` or `/arpd` is the request to force-push**, on the run's own branch only and with `--force-with-lease`. Mark agreed on 8 December 2026. Turva's instructions ask before a force-push, and in this mode every run after the first rewrites pushed commits, so asking each time would stop every run.

- **The plan link is pinned to the head commit, in both modes.** Mark asked on 8 December 2026 for every pull request to link its plan at the latest commit. `blob/main` shows a plan the branch may have changed, or not have yet.

- **Testing each commit is left out of this plan.** A background test of each commit on the dev box needs an isolated dev stack per run, and a per-commit job in Turva's CI is a change to Turva's `ci.yml` for its maintainers to agree. Either can follow once this mode is in use.

- **Every phase gets an edge-case review before the next starts.** `/r` reads each file a change touches in full and attacks it with a fixed list, which catches the guards and states a diff review misses. `/r` is started only by a person, so `/f` follows its instructions in `~/.claude/skills/r/SKILL.md` instead: after `/cp` lands a phase, review that phase's commit, fix each confirmed finding with a failing test first, and land the fixes, with the tick on the phase's review box, through `/cp`. A finding that needs a person's decision is not fixed: it is reported as a question. A review that finds nothing still ticks its box.
