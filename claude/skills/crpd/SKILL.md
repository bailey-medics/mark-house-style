---
name: crpd
description: "Commit, rebase, push and describe one unit of work: a new stacked branch, or the next commit on a piece of work's one pull request, as the repository lands work"
argument-hint: "[repo] [draft|ready]"
allowed-tools: Bash(readlink:*), Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git fetch:*), Bash(just stack-log:*), Bash(just stack-log-long:*), Bash(just stack-files:*), Bash(git switch:*), Bash(just stack-add:*), Bash(just stack-new:*), Bash(just stack-fresh:*), Bash(just stack-sync:*), Bash(just stack-rebase:*), Bash(just stack-submit:*), Bash(just stack-move:*), Bash(gh stack view:*), Bash(gh pr list:*), Bash(gh pr view:*), Bash(gh pr edit:*), Bash(git check-ignore:*), Bash(mkdir:*), Bash(cp:*), Bash(gh pr ready:*), Bash(just stack-check), Bash(STACK_REPO=* just stack-*), Bash(git -C *), Bash(just validate-teaching:*), Bash(just -g stack-log:*), Bash(just -g stack-log-long:*), Bash(just -g stack-files:*), Bash(just -g stack-add:*), Bash(just -g stack-new:*), Bash(just -g stack-fresh:*), Bash(just -g stack-sync:*), Bash(just -g stack-rebase:*), Bash(just -g stack-submit:*), Bash(just -g stack-move:*), Bash(./s/lint:*), Bash(./s/test:*), Bash(./s/frontend:*), Bash(~/github/mark-house-style/scripts/landing-mode.sh:*), Bash(just unit-new:*), Bash(just unit-add:*), Bash(just unit-log:*), Bash(just unit-files:*), Bash(just unit-sync), Bash(just -g unit-sync), Bash(just unit-amend:*), Bash(just -g unit-amend:*), Bash(just unit-submit:*), Bash(just unit-check), Bash(just unit-help:*), Bash(just -g unit-new:*), Bash(just -g unit-add:*), Bash(just -g unit-log:*), Bash(just -g unit-files:*), Bash(just -g unit-submit:*), Bash(just -g unit-check), Bash(just -g unit-help:*), Bash(STACK_REPO=* just unit-*), Bash(STACK_REPO=* just -g unit-*), Bash(just stack-check:*), Bash(just render:*), Bash(just -g render:*), Bash(docker compose port:*), Bash(./s/test:*), Bash(./s/up:*), Bash(./s/seed-demo:*), Bash(npx vitest run:*), Bash(just ub:*), Bash(just uf:*), Bash(just ts:*)
disallowed-tools: Bash(gh pr merge:*), Bash(gh stack merge:*), Bash(git rebase:*), Bash(git commit:*), Bash(git reset:*), Bash(git cherry-pick:*), Bash(git stash:*), Bash(git push:*), Bash(gh pr create:*), Bash(gh stack unstack:*), mcp__github__merge_pull_request, mcp__github__enable_pr_auto_merge, Bash(just unit-publish:*), Bash(just -g unit-publish:*), Bash(STACK_REPO=* just unit-publish:*), Bash(STACK_REPO=* just -g unit-publish:*)
---

# Commit, rebase, push and describe one unit of work

The single act that finishes one unit of work. How depends on the way the
repository lands work, which "Find out how this repository lands work"
below settles first:

- **On a stack** (`pr`): the uncommitted work becomes a new branch with a
  single commit, stacked on the branch checked out, or starting a new
  stack from `main`, and that branch gets its own pull request. Most of
  this file is about that.
- **As one pull request per piece of work** (`branch`): the uncommitted
  work becomes the next commit on the piece of work's one branch, or its
  first, cutting the branch from `main`, and the one pull request is
  opened or brought up to date. "In branch mode", at the end, replaces
  the steps for it.

**Read the shared rules first, in full.** They are two files beside this
skill, in mark-house-style:

```bash
readlink -f ~/.claude/skills/crpd/../landing.md
readlink -f ~/.claude/skills/crpd/../stack-landing.md
```

That prints their paths; read both with the Read tool before anything
else. `landing.md` holds what this skill shares with `/arpd` in any
repository: what a run may do, the Never list, other repositories, the
tests, and how to write the pull request's body. `stack-landing.md` holds
what is particular to a stack: the stack checks, the push, how a branch's
change is read, and the title. This file says only what is particular to
making a new branch. Where they seem to disagree, this file is the more specific,
and wins, then `stack-landing.md`.

**One call, one branch, one pull request.** The uncommitted work becomes a
new branch stacked on the current one, with a single commit, and that branch
gets its own pull request. Call it again after the next piece of work and it
stacks another on top. To fold work into the branch already checked out
instead, the skill is `/arpd`.

It is deliberately one act rather than four, because on a stack the four are
not separable: a stack is pushed as a whole, rebased onto the latest trunk
first, so a branch committed and pushed on its own leaves the rest of the
stack behind it.

`/f` calls this once per unit. It is also useful on
its own, to finish a stacked branch by hand.

## Arguments

Up to two space-separated arguments, both optional, in either order:

- A **repository** name, from the list of other repositories in the
  repository's "For the shared skills" section, by its full or short
  name. Omitted, the run acts on the checkout it was run from. See
  "Target repository" below.
- **`draft`** - leave the pull request a draft. Omitted, the pull request
  is taken out of draft once it is described. Neither merges anything.
  **In branch mode the default is the other way round**: the one pull
  request stays a draft unless `ready` is given, because it is ready only
  once the whole piece of work is. `draft` is then accepted and changes
  nothing.
- **`ready`** is accepted and changes nothing on a stack, since ready is
  the default there. It is kept so that `/crpd ready`, typed from habit,
  still works. In branch mode it is what marks the pull request ready.

So `/crpd`, `/crpd draft`, `/crpd <repo>` and `/crpd <repo> draft`
are all valid. `draft` and `ready` together are an error, and so is any
other token: stop and ask what was meant rather than guessing.

Default to marking it ready. Run by hand, `/crpd` usually finishes a
small change the human means to review and merge soon, and marking it
ready starts any CI that waits for a ready pull request while they read
it. `/f` passes `draft`: in a long unattended run the whole stack is
reviewed the next morning, and a draft is the correct state until a
human has read it.

The arguments supplied to this command are: `$ARGUMENTS`

## Find out how this repository lands work

Before anything else:

```bash
~/github/mark-house-style/scripts/landing-mode.sh <checkout>
```

`<checkout>` is the repository named in the arguments, or the checkout
this was run from.

- **`pr`** - a stack. Carry on with "Before anything" and the steps below.
- **`branch`** - one pull request per piece of work. Read `branch-landing.md`
  too, beside the shared rules, with
  `readlink -f ~/.claude/skills/crpd/../branch-landing.md`, then go to "In
  branch mode" at the end of this file. Skip everything between.
- **`local`** - one pull request per piece of work, kept on this machine
  until `/publish` pushes it. Read `branch-landing.md` and then
  `local-landing.md`, beside the shared rules, with
  `readlink -f ~/.claude/skills/crpd/../local-landing.md`, then go to
  "In local mode" at the end of this file. Skip everything between.
- **`main`** - the repository takes direct commits. Stop: "This
  repository takes direct commits, so use `/cp`."
- **An error** - stop and report what it said. Never guess the mode.
- **Any other answer** - stop and report it: this skill does not know that
  way of landing work yet. Never fall back to another mode's steps.

## Before anything

1. **Find out whether there is a stack yet.**

   ```bash
   just stack-log
   ```

   - **In a stack with at least one unmerged branch** - the ordinary case.
     Step 2 uses `just stack-add`, which stacks the new branch on the one
     checked out.
   - **In a stack where every branch is merged** - the stack is spent, and
     the next unit belongs to a new one. See "Starting again after a stack
     has merged" below; the work is carried to `main` first, and step 2
     then uses `just stack-new`.
   - **"No stack on this branch", and on `main`** - this is the first unit.
     Step 2 uses `just stack-new` instead, which starts the stack. Everything
     else is the same.
   - **"No stack on this branch", on a branch level with `origin/main`** -
     also the first unit, and step 2 uses `just stack-new` just the same.
     `main` can be checked out in one worktree only, so the others park on
     a temporary branch at its tip. Check it rather than assume it:
     `git fetch origin main`, then `git rev-list --left-right --count
     HEAD...origin/main` must report `0 0`. The branch then holds nothing
     `main` does not, and `stack-new` cuts the new branch from it.
   - **"No stack on this branch", on any other branch** - stop and say so.
     Committing here would put the work on a branch that is not part of any
     stack, and landing that is not this command's job.

   Then make the checks in "Check the stack is safe to change", in the
   shared rules: whether GitHub says the branch has merged, the two ways
   a stack can look merged and not be, and a stack across worktrees.
   When the branch checked out has merged, the stack is spent: follow
   "Starting again after a stack has merged" below, and step 2 uses
   `just stack-new`.

## Starting again after a stack has merged

Only when step 1 found the stack spent: every branch marked `merged`, or
GitHub saying the branch checked out has merged. The checkout is then
behind `main` by at least the merge commits of the stack's own pull
requests, and the working tree holds the next unit.

```bash
just stack-fresh
```

It fetches, moves the checkout to the tip of `origin/main`, carries the
uncommitted work across, and tidies the spent stack's record. Then carry
on at step 1 of "Steps" and use `just stack-new`, exactly as for a first
unit.

**Do not use `just stack-sync` then `git switch main` here**, which is
what this section used to say. Neither survives the ordinary case:

- `stack-sync` will not rebase with uncommitted changes in the tree, and
  the tree is dirty by definition: that is the unit being landed.
- `main` is usually checked out in another worktree, so this one cannot
  switch to it. `stack-fresh` detaches at `origin/main` instead, which
  `stack-new` starts from just the same.
- A plain switch refuses whenever `main` has changed a file that is also
  changed locally, and it has if the unit carries on from what just
  merged. `stack-fresh` carries the work with a three-way merge.

**If `stack-fresh` reports files that overlap, stop and report them.**
The unit and something merged since have changed the same lines, git has
left both versions between conflict markers, and choosing between them
is a human's call. Nothing is lost.

`just stack-new` checks the same thing from the other side: it refuses
to start a stack anywhere but the tip of `origin/main`, and says to run
`just stack-fresh`. That refusal means this section was skipped.

## Steps

1. **Stop if there is nothing to commit.**

   ```bash
   git status --short
   ```

   A clean tree means there is no unit to land, and this command's whole
   purpose is to turn uncommitted work into one. Say so and stop. To
   re-describe a pull request whose work is already committed, edit it
   directly rather than running this.

   **Then review the unit, before anything is committed**, as "Review the
   unit" in the shared rules sets out. The scope is the uncommitted work
   alone: `git diff`, `git diff --cached` and every untracked file from
   `git status --short`, never the branches below it. Its fixes join the
   uncommitted work, so step 2 commits them with the unit. A render that
   fails stops the run here, with nothing committed.

2. **Put the work on its own new branch.**

   ```bash
   just stack-add <name> "<message>"
   ```

   …or, when step 1 said this is the first unit of a new stack - on `main`,
   or on `main` having just carried the work off a merged stack:

   ```bash
   just stack-new <name> "<message>"
   ```

   One call, one new branch, one commit, one pull request. That is the
   point: each unit of work gets a pull request of its own rather than
   accumulating commits on a branch someone has to disentangle later.

   Both stage everything and commit it. `stack-add` stacks the branch on
   top of the one currently checked out, so the new unit depends on the one
   below it exactly as the stack describes; `stack-new` starts a fresh
   stack from `main` instead. The name and message are chosen the same way
   either way.

   **Choose both the name and the message yourself**, from what actually
   changed - do not ask for them. This command is called unattended, and
   stopping to ask would defeat that.

   - **The name** describes the unit, not the session: `pr-description-join`,
     not `fixes` or `part-2`. Lower case, hyphenated, no `feature/` prefix -
     `stack-add` adds it. Keep it short enough to read in a stack diagram.
     Name it for what the change does, never for the files it touches - the
     pull request title is this same name read back as a sentence, so a
     name that describes the files produces a title that says nothing.
   - **The name opens with the stack key**, so every branch in the stack
     sorts and reads together: `passport-record-and-review`,
     `passport-sign-off-page`. See "The stack key" below. On a stack that
     already has branches, take the key from them rather than choosing
     again.
   - **The message** is conventional-commit style, matching the branch's own
     history: `fix(tooling): stack-log-long could not read pull requests`.
     Describe what the change does, not what you did. Where the "For the
     shared skills" section asks for more, such as a body saying whether a
     particular file needed changing, add it.
   - **Read the diff before naming either.** `git diff --stat` and the diff
     itself; the name and message should come from the code, not from what
     the conversation was about.

   ### The stack key

   Every branch in one stack opens its name with the same single word,
   so the pull requests read as a set rather than as unrelated work.
   `passport-record-and-review` and `passport-sign-off-page` sit
   together in a list; `make-the-passport-usable` and
   `stop-a-hook-failure` do not, even when they are the same stack.

   **One word, naming the area the stack is about**: `Passport`,
   `Teaching`, `Billing`. Not the change - the area. The rest of the name
   says what this unit does.

   **Capitalised in a title, lower case in a branch name.**
   `Passport: record and review` is what a reader sees;
   `passport-record-and-review` is what git holds, because branch names
   here are lower case throughout. Same word, written the way each
   place writes words.

   **Choose it once, when the stack is started** - the `stack-new` run,
   or the first `stack-add` onto a bare branch. Every later branch takes
   the key from the branches already in the stack, read from
   `just stack-log`. It does not change while the stack lives, even as
   the work drifts: a stack whose PRs share a word and then stop sharing
   it is worse than one that never had a key.

   **Check the key is free before adopting it.** Another open stack using
   the same word would leave two unrelated sets of pull requests looking
   like one:

   ```bash
   gh pr list --state open --json number,title,headRefName \
     --limit 100
   ```

   If any open pull request's branch already opens with the word, choose
   another. Prefer a narrower one - `passport-evidence` over `passport` -
   rather than a vaguer one. Closed and merged pull requests do not
   count: a key is reusable once its stack is finished.

   **The title reads `Passport: what this branch does`** - the key, a
   colon, then a plain description of the unit. The colon is what makes
   the key scannable: `Passport: record and review` reads as a set,
   `Passport record and review` reads as a sentence that happens to
   start with a word.

   **The title and the branch name say the same thing.** Not only the
   key - the words after it too. `passport-record-and-review` becomes
   `Passport: record and review`: hyphens to spaces, nothing added and
   nothing dropped. Write the branch name first, then read it back as a
   title; if that does not produce a title worth reading, the branch
   name was the problem and it is still cheap to change.

   The two are read side by side all the time - in `just stack-log`
   against the pull request list, in a notification naming a branch, in
   a review that mentions one and links the other. A reader should not
   have to work out that they are the same unit. When they drift, it is
   usually because the branch was named from the files touched and the
   title from what the change does: `stack-tidier-sync-and-help` beside
   `Stack: prune on sync, and line up the short names` shares a key and
   nothing else, and the branch name is the weaker half.

   **Set the title, because nothing else will get it right.**
   A repository's own automation may build a title, such as Quill
   Medical's `auto-pr.yml` making `Feature: <the branch words>`, and
   `gh stack submit` falls back to the commit subject, so whichever
   opens the pull request produces something close but not this. Set it
   alongside the description in step 8:

   ```bash
   gh pr edit <number> --title "Passport: what this branch does"
   ```

   Leave every other field alone - labels, reviewers, milestones and
   the base branch are still not this command's to change, and the base
   in particular belongs to `gh stack`.

   ### When `stack-add` fails on a hook

   A pre-commit hook will sooner or later stop the commit - a spelling
   word it does not know, a formatter that rewrote a file, a linter with
   a finding. The recipe then exits non-zero **having already created
   and checked out the branch**, because making the branch comes before
   committing onto it. The stack has no record of that branch: writing
   it into the stack is the last thing the recipe does, and it never got
   there.

   **Fix the cause, then run the recipe again. How depends on which.**

   - **`just stack-new` is safe to re-run as it is.** The branch already
     exists and is checked out, so the same command, with the same name
     and message, commits onto it and finishes. Do not switch branches
     first.
   - **`just stack-add` is not.** Its guard runs first, finds the
     half-made branch in no stack, and refuses with "No stack on this
     branch". Go back to the branch below, delete the empty one, and run
     it again:

     ```bash
     git switch <the branch below>
     git branch -d feature/<name>
     just stack-add <name> "<message>"
     ```

     The work is in the working tree throughout, staged, and travels
     with the switch. `-d`, never `-D`: the branch holds no commit of its
     own, so git deletes it without being forced, and if it will not, it
     is not empty and something else is wrong.
   - **Fix the cause.** A hook that rewrote
     files, or a spelling fix, is mechanical: apply it and re-run
     without pausing. A formatter that rewrote a file has already fixed
     it, so the re-run is the whole fix. Anything needing you to write or
     change code - mypy, a lint finding a formatter would not fix, bandit -
     is a change nobody has reviewed: stop, show the diff and the
     reason, and wait.

   **Never finish the job with `git commit`.** This is the failure this
   section exists for, and it looks exactly like success: the code is
   committed, the tree is clean, and the branch carries the right
   commit. What is missing is invisible - `git commit` knows nothing
   about stacks, so the branch is never registered, `just stack-log`
   reports "No stack on this branch", and `just stack-submit` pushes
   nothing and opens no pull request. The work looks landed and is not.

   `git commit`, `git rebase`, `git cherry-pick` and `git reset` are all
   outside this command for the same reason: the stack is managed by
   `gh stack` through the `just stack-*` recipes, and any git command
   that writes history behind its back leaves the two disagreeing. If a
   recipe cannot be made to work, stop and report it - that is a
   mechanical failure of the first kind, and repairing a stack by hand
   is not this command's job.

   **Check the registration, not just the commit.** After `stack-add` or
   `stack-new` returns, `just stack-log` must draw the new branch in the
   stack. A clean tree and a good commit prove only that git is happy.

   **Do not judge the work. Commit it.** Whatever is uncommitted becomes
   one branch and one pull request. Running this command *is* the decision
   that the work is ready, and it has already been taken by the person who
   ran it. Stopping to second-guess it turns a one-word command into a
   negotiation and breaks an unattended run at the moment it most needs to
   keep going.

   This covers every kind of second-guessing, not only whether the work is
   one unit:

   - **What the work is.** A plan document, a scratch file, notes, a
     half-built feature - all of it is the unit. It is not your business
     whether the file looks like an input rather than an output, or
     whether it seems unfinished.
   - **Where it lives.** A directory you did not expect, a path that
     disagrees with something else in the repository, a name that looks
     like a typo - commit it where it is. The person who put it there
     chose that.
   - **Whether it belongs on this stack.** It does, because it is here.
   - **Whether it is ready.** It is, because the command was run.

   So: no asking, no splitting, no suggesting a different branch or
   directory, no "I stopped because". You read the diff to name the
   branch, to write the description, and for the review in step 1.

   **The review is not judging the work.** It is a fixed list run on every
   unit, whoever wrote it, and it decides nothing about whether the unit
   lands: it fixes what it confirms and writes down the rest, and the unit
   lands either way. Only a render that fails stops it.

   **Read every file you are about to commit**, as you must for anything
   you distribute - but read it to describe it, never to decide whether it
   deserves committing. Noticing something odd is fine: put it in the
   description, under `## Risks` or `## Decisions to check`, and land the
   work.

3. **Do not rebase here.** The new branch is always the top of the
   stack: a stack is one line, and `stack-add` puts the new branch on its
   end. Nothing sits above it, so nothing has been left on an older
   parent. The only rebase a run needs is the one onto the latest trunk,
   and `stack-submit` does that itself in step 5.

   If `just stack-log` ever warns that a branch needs rebasing, that is
   the trunk having moved, and step 5 deals with it.

4. **Run the tests**, as "Run the tests" in the shared rules sets out.

5. **Push the whole stack**, as "Push the whole stack" sets out.

6. **Find this branch's pull request, and read its own change**, as
   "Find the pull request and read its change" sets out.

7. **Check you are not overwriting a human**, as the shared rules set
   out.

8. **Write the title and the body, and post them**, as "Write the title
   and the body" sets out, with the title in the form "The stack key"
   above gives.

9. **Mark it ready unless `draft` was given**, and only if step 6 reported
   `isDraft: true`:

   ```bash
   gh pr ready <number>
   ```

   Marking ready starts the heavy CI tier. If it is already out of draft,
   leave it. With `draft`, leave it a draft,
   and never put back into draft a pull request that is already out of it.
   This is the last step; do not merge it.

## In branch mode

Only when `landing-mode.sh` printed `branch`. These steps replace
"Before anything", "Starting again after a stack has merged" and "Steps"
above. Everything in the shared rules holds, with `branch-landing.md` in
place of `stack-landing.md`. "Do not judge the work. Commit it." and "Read
every file you are about to commit", in step 2 above, hold here exactly
as they do on a stack.

1. **Check the branch is safe to change**, as `branch-landing.md` sets
   out, and stop where it says to stop.

2. **Stop if there is nothing to commit**: `git status --short`. A clean
   tree means there is no unit to land.

   **Then review the unit, before committing it**, as step 1 of the stack
   steps says: the uncommitted work alone, never the units below it, with
   its fixes joining the work that step 3 commits.

3. **Commit the unit.**

   - **On `main`, or a branch level with `origin/main`**, start the piece
     of work: `just unit-new <topic> "<message>"`. The topic names the
     whole piece of work, as "The title" in `branch-landing.md` sets out,
     so read the plan, when there is one, as well as the diff before
     choosing it, and check its key word is free.
   - **Level with `origin/<base>`, where the plan or the person says the
     work builds on that branch**: `just unit-new <topic> "<message>"
     <base>`, as "Building on another piece of work" in
     `branch-landing.md` sets out. The topic is chosen the same way.
   - **On a unit branch**: `just unit-add "<message>"`.
   - **When a branch's pull request has merged**, `just stack-fresh`
     first, then `just unit-new`, as `branch-landing.md` sets out.

   The message is chosen as on a stack: conventional-commit style, from
   the diff, matching the branch's own history and the "For the shared
   skills" section. It names this unit, not the whole piece of work.

   **When a pre-commit hook stops the recipe**, nothing is committed and
   the work is still in the tree. Fix the cause as on a stack: a hook
   that rewrote files, or a spelling word, is mechanical, so apply it and
   run the same recipe again; anything that needs code written or changed
   is a change nobody has reviewed, so stop, show it, and wait. Never
   finish the job with `git commit`.

   **Check the unit landed**: `just unit-log` must list it as the last
   unit.

4. **Run the tests**, as "Run the tests" in the shared rules sets out,
   for what this unit touched.

5. **Push**, with `just unit-submit`, as "Push" in `branch-landing.md`
   sets out. A conflict while it moves onto `main` stops the run: report
   it, as `stack-fresh` does on a stack. A refused push stops the run too.

6. **Find the pull request and read the unit**, as `branch-landing.md`
   sets out. `n` is the last unit's number in `just unit-log`.

7. **Check you are not overwriting a human**, as the shared rules set
   out.

8. **Write the title and the description, and post them**, as "The
   title" and "The description" in `branch-landing.md` set out. Rewrite
   the whole description, keeping the live body's bullets that are still
   true and adding this unit's, and pin the plan link to the `head=`
   commit that `unit-submit` printed. Post it all in one `gh pr edit`, with an
   `--attach` for each new image. When the body carries
   `<!-- crp:pr-condensed -->`, follow "After /pr-condense" in
   `landing.md` instead.

9. **Leave it a draft unless `ready` was given**, then
   `gh pr ready <number>`. Never put it back into draft. This is the last
   step; do not merge it.

## In local mode

Only when `landing-mode.sh` printed `local`. Find which kind of branch it
is first, as "Which kind of branch it is" in `local-landing.md` sets out.

- **On a published branch**, run "In branch mode" above as it stands,
  with the description changed as `local-landing.md` says for that kind
  of branch, then write the Debrief as below, before the push in step 5,
  so `unit-submit` pushes it.
- **On `main`, a branch level with `origin/main`, or an unpublished
  unit branch**, run "In branch mode" above with these changes:
  - **`ready` is refused** before anything is committed: there is no
    pull request to mark. Say to run `/publish` when the work is ready.
    **`draft` is accepted and changes nothing**, as in branch mode, so a
    `/crpd draft` typed from habit still lands the unit.
  - **Steps 1 to 4 run as written**: check the branch, review the unit,
    commit it, run the tests. On an unpublished branch, the check that
    asks GitHub whether the branch has merged finds nothing, which is
    expected.
  - **Step 5 is `just unit-sync`**, never `just unit-submit`.
  - **Steps 6 to 9 are replaced by writing the Debrief**, as
    "The Debrief", "Screenshots" and "Committing the Debrief" in
    `local-landing.md` set out: rewrite it from `just unit-files <n> p`
    and the rest of the branch, take this unit's screenshots into
    `plans/screenshots/`, then fold it all into the unit just landed with
    `just unit-amend <n>`. For work with no plan, write the notes file
    instead, as "Work with no plan" there sets out, and fold nothing.

`just unit-publish` is never run here: only `/publish` opens the pull
request.

## When it is done

**Reply `Done.` and nothing else, unless something failed.** Give details
only of a failure. "The final reply", in the shared rules, says what counts
as one and what to include.

Then read "Stopping" in the shared rules: it says when a run stops, and
that writing the final reply ends what the run authorised.
