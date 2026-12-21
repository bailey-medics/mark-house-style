---
name: arpd
description: "Amend, rebase, push and describe a unit already landed: the stacked branch checked out, or a numbered unit on a piece of work's one pull request, then fix any red CI"
argument-hint: "[repo] [n] [ready]"
allowed-tools: Bash(readlink:*), Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git fetch:*), Bash(git ls-files:*), Bash(git add:*), Bash(git switch:*), Bash(git -C *), Bash(just stu:*), Bash(just stack-update:*), Bash(just stack-log:*), Bash(just stack-log-long:*), Bash(just stack-files:*), Bash(just stack-rebase:*), Bash(just stack-submit:*), Bash(just stack-check), Bash(STACK_REPO=* just *), Bash(just -g stu:*), Bash(just -g stack-update:*), Bash(just -g stack-log:*), Bash(just -g stack-log-long:*), Bash(just -g stack-files:*), Bash(just -g stack-rebase:*), Bash(just -g stack-submit:*), Bash(gh stack view:*), Bash(gh stack rebase --continue:*), Bash(gh pr list:*), Bash(gh pr view:*), Bash(gh pr edit:*), Bash(git check-ignore:*), Bash(mkdir:*), Bash(cp:*), Bash(gh pr ready:*), Bash(gh pr checks:*), Bash(gh run view:*), Bash(gh run rerun:*), Bash(just validate-teaching:*), Bash(./s/lint:*), Bash(./s/test:*), Bash(./s/frontend:*), Bash(~/github/mark-house-style/scripts/landing-mode.sh:*), Bash(just unit-amend:*), Bash(just unit-continue), Bash(just unit-abort), Bash(just unit-log:*), Bash(just unit-files:*), Bash(just unit-sync), Bash(just -g unit-sync), Bash(just unit-submit:*), Bash(just unit-check), Bash(just unit-help:*), Bash(just -g unit-amend:*), Bash(just -g unit-continue), Bash(just -g unit-abort), Bash(just -g unit-log:*), Bash(just -g unit-files:*), Bash(just -g unit-submit:*), Bash(just -g unit-check), Bash(just -g unit-help:*), Bash(STACK_REPO=* just -g unit-*), Bash(just stack-check:*), Bash(just render:*), Bash(just -g render:*), Bash(docker compose port:*), Bash(./s/up:*), Bash(./s/seed-demo:*), Bash(npx vitest run:*), Bash(just ub:*), Bash(just uf:*), Bash(just ts:*)
disallowed-tools: Bash(gh pr merge:*), Bash(gh stack merge:*), Bash(git rebase:*), Bash(git commit:*), Bash(git reset:*), Bash(git cherry-pick:*), Bash(git stash:*), Bash(git push:*), Bash(git branch -m:*), Bash(git branch -M:*), Bash(gh pr create:*), Bash(gh pr merge:*), Bash(gh stack unstack:*), mcp__github__merge_pull_request, mcp__github__enable_pr_auto_merge, Bash(just unit-publish:*), Bash(just -g unit-publish:*), Bash(STACK_REPO=* just unit-publish:*), Bash(STACK_REPO=* just -g unit-publish:*)
disable-model-invocation: true
---

# Amend, rebase, push and describe a unit already landed

`/crpd`'s sibling. `/crpd` lands uncommitted work as a **new** branch with
its own pull request. This skill folds it into the branch **already checked
out**: it amends that branch's one commit, rebases every branch above it,
pushes the stack, and brings the branch's pull request description up to
date. Then it watches CI across the whole stack and fixes anything red,
because amending a lower branch can break the branches built on it.

That is the stack mode, and most of this file. Where the repository lands
one pull request per piece of work instead, the same act folds the work
into a numbered unit, one commit on the piece of work's one branch, and
"In branch mode", at the end, replaces the steps for it. "Find out how
this repository lands work" below settles which.

**Read the shared rules first, in full.** They are two files beside this
skill, in mark-house-style:

```bash
readlink -f ~/.claude/skills/arpd/../landing.md
readlink -f ~/.claude/skills/arpd/../stack-landing.md
```

That prints their paths; read both with the Read tool before anything
else. `landing.md` holds what this skill shares with `/crpd` in any
repository: what a run may do, the Never list, other repositories, the
tests, and how to write the pull request's body. `stack-landing.md` holds
what is particular to a stack: the stack checks, the push, how a branch's
change is read, and the title. This file says only what is particular to
amending. Where they seem to disagree, this file is the more specific,
and wins, then `stack-landing.md`.

## What this run may do

Running `/arpd` is the request to:

- **amend the branch checked out**, which this file calls the home
  branch, with the uncommitted work;
- **rebase the branches above it**, resolving conflicts as step 5 sets
  out;
- **push the stack** and **rewrite the home branch's description**;
- **fix red CI on any branch in the stack**, amending that branch, and
  noting the fix in its description.

Nothing else. "The authorisation ends with the run", in the shared rules,
holds in full: once the final reply is written, none of this is allowed again
until the user runs `/arpd` or `/crpd`, or asks in their own words.

**Never rename a branch.** Renaming a stacked branch on GitHub closes its
pull request and the ones above it. If the title no longer fits the branch
name, change the title only.

## Arguments

Up to two space-separated arguments, both optional, in either order:

- A **repository** name, as "Target repository" in the shared rules sets
  out.
- **`ready`** - take the home branch's pull request out of draft once it
  is described. Omitted, its draft state is left exactly as it was.

- **A unit number**, such as `3`, in branch mode only: the unit to fold
  the work into, as `just unit-log` numbers them. Omitted, the last unit.
  A number is told apart from a repository name by being a number. On a
  stack it is an error, since the branch checked out is the unit.

So `/arpd`, `/arpd ready`, `/arpd <repo>` and `/arpd <repo> ready` are all
valid, and in branch mode `/arpd 3` and `/arpd <repo> 3 ready` too. `draft` is accepted and changes nothing, since a draft is left a
draft. Any other token is an error: stop and ask what was meant rather
than guessing.

This differs from `/crpd` on purpose. A new pull request is usually
finished when `/crpd` opens it. A pull request being amended has already
been put in one state or the other by a person, and an amend is no reason
to change their decision.

The arguments supplied to this command are: `$ARGUMENTS`

## Find out how this repository lands work

Before anything else:

```bash
~/github/mark-house-style/scripts/landing-mode.sh <checkout>
```

`<checkout>` is the repository named in the arguments, or the checkout
this was run from.

- **`pr`** - a stack. Carry on with "Before anything" and the steps below.
  A unit number in the arguments is an error here: stop and say so.
- **`branch`** - one pull request per piece of work. Read `branch-landing.md`
  too, beside the shared rules, with
  `readlink -f ~/.claude/skills/arpd/../branch-landing.md`, then go to "In
  branch mode" at the end of this file. Skip everything between.
- **`local`** - one pull request per piece of work, kept on this machine
  until `/publish` pushes it. Read `branch-landing.md` and then
  `local-landing.md`, beside the shared rules, with
  `readlink -f ~/.claude/skills/arpd/../local-landing.md`, then go to
  "In local mode" at the end of this file. Skip everything between.
- **`main`** - the repository takes direct commits, and nothing is
  amended there. Stop: "This repository takes direct commits, so use
  `/cp`."
- **An error** - stop and report what it said. Never guess the mode.
- **Any other answer** - stop and report it: this skill does not know that
  way of landing work yet. Never fall back to another mode's steps.

## Before anything

1. **Check the home branch is a stacked branch that has not merged.**

   ```bash
   just stack-log
   git branch --show-current
   ```

   Stop, and point to `/crpd`, when any of these is true:

   - **"No stack on this branch".** There is no stacked branch to amend.
     On `main`, or a branch level with `origin/main`, the work belongs on
     a new branch, which is `/crpd`'s job.
   - **The branch checked out has merged**, by the marks or by GitHub, as
     "Check the stack is safe to change" sets out. Amending it would
     rewrite work that is already on `main`. `/crpd` starts a new stack
     for it.

   Make the rest of the checks in "Check the stack is safe to change"
   too: the two ways a stack can look merged and not be, and a stack
   across worktrees. Each one stops this run the same way it stops
   `/crpd`.

2. **Write down where the run starts**: the home branch's name, and
   the state of CI on every open pull request in the stack, from
   `just stack-log-long` and `gh pr checks <number>` for each. Step 10
   uses it to tell a check the run broke from one already red.

## Steps

1. **Stop if there is nothing to commit.**

   ```bash
   git status --short
   ```

   A clean tree means there is nothing to fold in. Say so and stop. To
   re-describe a pull request whose work is already committed, edit it
   directly rather than running this.

   **The one exception is an amend that was never pushed.** A run whose
   review could not render stops after the amend and before the push. If
   the tree is clean but the home branch differs from its copy on GitHub,
   `git rev-parse HEAD` against `git rev-parse origin/<branch>` after a
   `git fetch`, carry on from the review at the end of step 5, with
   nothing new to amend.

2. **Read everything about to be folded in**: `git diff`, then every
   untracked file. Read it to describe it, never to decide whether it
   deserves committing. As for `/crpd`, running this skill is the
   decision that the work is ready, and it belongs on the home branch
   because it is here.

3. **Run the tests**, as "Run the tests" in the shared rules sets out, for
   what the home branch touches with this work folded in. A failure stops
   the run, before anything is amended.

4. **Amend the home branch.**

   ```bash
   just stu
   ```

   That stages everything, untracked files included, amends the branch's
   one commit with its message kept, then rebases every branch above it.

   **Reword the message only when it is no longer true.** If the work
   widens what the branch does, so the old subject now leaves something
   out, give the new one: `just stu "feat(frontend): …"`. Match the
   branch's own style and the "For the shared skills" section, as `/crpd`
   sets out for a new message.

   **When a pre-commit hook stops it**, nothing has been amended: the
   commit failed, and the work is still in the tree, staged. Fix the
   cause, then run `just stu` again. A hook that rewrote files, or a
   spelling word for the config, is mechanical: apply it and re-run.
   Anything that needs code written or changed, such as a type error or a
   lint finding, is a change nobody has reviewed: stop, show it, and wait.
   Never finish the job with `git commit --amend`.

5. **Resolve a rebase conflict when both sides plainly stand.** The
   amend rewrote the commit every branch above sits on, so a branch above
   that changed the same lines stops the rebase.

   - **Resolve it when each side's intent is plain and both can stand**:
     two branches adding different imports to one list, different entries
     to one table, or different tests to one file. Keep both, in the order
     the file already uses. Then `git add` the files and continue:

     ```bash
     gh stack rebase --continue
     ```

   - **Stop when the two sides change the same thing differently**, such
     as one logic block edited two ways. Choosing between them is a
     judgement about another unit, and a human's call. Report the branch
     and the files, and leave the rebase where it is.
   - **Then check the rebase finished**: `just stack-log` must show no
     branch needing a rebase, and `git branch --show-current` must be the
     home branch. If it is not, `git switch` back to it.

   **Then review the home branch's whole unit, before pushing**, as
   "Review the unit" in the shared rules sets out. The scope is the home
   branch's own patch from `just stack-files p`, not only what this run
   added, because an amend can break the parts it did not touch. Fold the
   review's fixes into the same branch with `just stu`, which rebases the
   branches above again; settle any conflict as above. **A render that
   fails stops the run here, before the push**: say in the reply that the
   amend is in place locally and nothing was pushed, so running `/arpd`
   again, once the cause is fixed, reviews and pushes it.

6. **Push the whole stack**, as "Push the whole stack" in the shared
   rules sets out.

7. **Find the home branch's pull request, and read its own change**, as
   "Find the pull request and read its change" sets out. Read the patch
   of the whole unit as it now is, not only the part this run added.

8. **Bring the description up to date.** First read the live body:

   ```bash
   gh pr view <number> --json title,body -q .body
   ```

   "Check you are not overwriting a human", in the shared rules, decides
   whether it may be rewritten. Then write it as "Write the title and the
   body" sets out, with three differences:

   - **Describe the unit as it now is, not the story of its edits.** No
     "Updated:" line and no list of what this run added. A reviewer reads
     the description against today's diff. Keep what is still true, and
     rewrite what the amend made untrue: the opening and every section.
   - **Keep each screenshot that still shows the branch as it is**, with
     its uploaded link and its description line. Retake the ones the
     amend changed, take new ones for anything new a person would see,
     and take out the ones that no longer match. Then number them all
     again, in order. The screenshot rules in
     the shared file hold as they are.
   - **Keep the title** unless it no longer says what the branch does.
     Then change the title alone, never the branch name.
   - **Rewrite `## Decisions to check` from the review as well**: keep
     the earlier findings that still hold, add this review's, and take
     out those the amend made untrue.

   Post it in one edit, with an `--attach` for each new image.

9. **Take it out of draft only if `ready` was given**, and only if step 7
   found it a draft:

   ```bash
   gh pr ready <number>
   ```

   Without `ready`, leave the draft state exactly as it was.

10. **Watch CI across the stack, and fix anything red.**

    Wait for every check on every open pull request in the stack to
    finish, with a Monitor or a background loop rather than polling by
    hand, for example:

    ```bash
    for n in <each open pull request in the stack>; do
      gh pr checks "$n" --watch >/dev/null 2>&1
    done
    ```

    Then read each one with `gh pr checks <number>`. For every check that
    failed:

    - **A failure in GitHub's own tooling gets one re-run**, with
      `gh run rerun <run id> --failed`: an API or GraphQL error, a runner
      that died, a network fetch that timed out. Read the job's log with
      `gh run view <run id> --log-failed` to tell. If it fails again,
      treat it as real.
    - **A real failure is fixed on the branch it belongs to.** That is
      usually a branch above the home branch, which still uses something
      the amend changed or removed. Read the log, find the branch whose
      own change fails, `git switch` to it, fix the code, run the
      targeted tests for it, then `just stu` there. That amends its one
      commit and rebases the branches above it, with step 5's rules for
      any conflict.
    - **Fix the code, not the test.** Change a test only when the amend
      deliberately changed what is correct, so the test is out of date.
      Never weaken one to get green: no wider assertion, no deleted case,
      no new `skip` or `xfail`. If weakening is the only way, stop and
      report it.
    - **Two attempts at each failure, then stop and report it.** A third
      guess is less use than a person reading the log.
    - **Note each fix in that pull request's description**, under
      `## Decisions to check`, in one bullet: what failed, why, and what
      was changed. Name the home branch's pull request by its number, as
      the cause. "Check you are not overwriting a human" decides whether
      that body may be edited.

    **Fix a check that was already red before the run as well**, on the
    branch it belongs to, under the same rules.

    When the fixes are made, `git switch` back to the home branch, run
    `just stack-submit` once, and wait for the checks again. Carry on
    until every check is green, or a failure has had its two attempts.

## In branch mode

Only when `landing-mode.sh` printed `branch`. These steps replace "What
this run may do" as far as it names stacked branches, "Before anything"
and "Steps" above. Everything in the shared rules holds, with
`branch-landing.md` in place of `stack-landing.md`.

Running `/arpd` here is the request to fold the work into unit `n`, replay
the units above it, push, rewrite unit `n`'s section and the opening, and
fix red CI on the pull request by amending the unit each failure belongs
to. Nothing else.

1. **Check the branch is safe to change**, as `branch-landing.md` sets
   out. On `main`, or on a branch whose pull request has merged, stop and
   point to `/crpd`: there is no unit to amend.

2. **Write down where the run starts**: the branch, the unit number `n`
   (the one given, or the last in `just unit-log`), and the state of CI
   on the pull request from `gh pr checks <number>`, so step 9 can tell a
   check the run broke from one already red.

3. **Stop if there is nothing to fold in**: `git status --short`. A clean
   tree means there is nothing to amend, unless the unit's message alone
   needs rewording, which step 6 covers, or an amend was never pushed, as
   step 1 of the stack steps says: `just unit-log` warns that the branch
   differs from GitHub's. Then carry on from the review at the end of
   step 6, with nothing new to amend.

4. **Read everything about to be folded in**: `git diff`, then every
   untracked file, to describe it, never to decide whether it deserves
   committing.

5. **Run the tests**, as "Run the tests" in the shared rules sets out,
   for what unit `n` touches with this work folded in. A failure stops
   the run, before anything is amended.

6. **Amend the unit.**

   ```bash
   just unit-amend <n>
   ```

   That commits the work as a fixup of unit `n`, by its hash, and replays
   every unit above it. **Reword the message only when it is no longer
   true**: `just unit-amend <n> "feat(frontend): …"`.

   **When a pre-commit hook stops it**, nothing is amended and the work is
   still in the tree. Fix the cause as step 4 of the stack steps says,
   then run it again. Never finish the job with `git commit`.

   **When the replay stops on a conflict**, settle it as step 5 of the
   stack steps says: resolve it when both sides plainly stand, `git add`
   the files, then `just unit-continue`; stop when the two sides change
   the same thing differently, and report the unit and the files. Each
   unit above `n` is replayed in turn, so `unit-continue` can stop again
   at the next one: settle each the same way until it finishes. To give
   up instead, `just unit-abort` puts the work back uncommitted, and the
   branch as it was.

   **Then review unit `n` whole, before pushing**, as "Review the unit" in
   the shared rules sets out, from `just unit-files <n> p`, because an
   amend can break the parts of the unit it did not touch. Fold the
   review's fixes into the same unit with `just unit-amend <n>`, which
   replays the units above it again; settle any conflict as above. **A
   render that fails stops the run here, before the push**, as on a
   stack: the amend stays local, and nothing is pushed.

7. **Push**, with `just unit-submit`, as "Push" in `branch-landing.md`
   sets out. A refused push stops the run.

8. **Bring the description up to date.** Read the live body first, with
   `gh pr view <number> --json title,body -q .body`, and let "Check you
   are not overwriting a human" decide whether it may be rewritten. Then:

   - **Rewrite the whole description**, as "The description" in
     `branch-landing.md` sets out, from `just unit-files <n> p` as the
     unit now is, not the story of its edits.
   - **Keep the live body's bullets that are still true**, for every
     unit, add this review's findings for unit `n`, and take out those
     the amend made untrue or the person answered.
   - **Keep each screenshot that still shows the work**, retake the ones
     the amend changed, take out the ones that no longer match, and
     number them again.
   - **Rewrite the opening** so it is true of every unit, and pin the plan
     link to the `head=` commit that `unit-submit` printed.
   - **Keep the title** unless it no longer says what the branch does.

   Post it in one `gh pr edit`, with an `--attach` for each new image.
   When the body carries `<!-- crp:pr-condensed -->`, follow "After
   /pr-condense" in `landing.md` instead.

9. **Take it out of draft only if `ready` was given**, and only if it is
   a draft: `gh pr ready <number>`.

10. **Watch CI on the pull request, and fix anything red**, as step 10 of
    the stack steps sets out, with three differences:

    - **Wait on the one pull request**: `gh pr checks <number> --watch`.
    - **Fix a real failure in the unit it belongs to**: find the unit
      whose own change fails, with `just unit-files <m> p`, fix the code,
      run the targeted tests, then `just unit-amend <m>` and
      `just unit-submit`.
    - **Note each fix as one line in `## Settled`**, naming the unit it
      was fixed in and unit `n` as the cause, and rewrite the description
      the same way as step 8.

    Two attempts at each failure, then stop and report it. Fix the code,
    not the test.

## In local mode

Only when `landing-mode.sh` printed `local`. Find which kind of branch it
is first, as "Which kind of branch it is" in `local-landing.md` sets out.

- **On a published branch**, run "In branch mode" above as it stands,
  with the description changed as `local-landing.md` says for that kind
  of branch, and the Debrief written as below, before the amend in
  step 6, so the edit goes into unit `n` and `unit-submit` pushes it.
- **On an unpublished unit branch**, run "In branch mode" above with
  these changes:
  - **`ready` is refused** before anything is amended: there is no pull
    request to mark. Say to run `/publish` when the work is ready.
  - **Step 2 writes down no CI state**: there is none.
  - **Before the amend in step 6, rewrite the Debrief**, as "The
    Debrief", "Screenshots" and "Committing the Debrief" in
    `local-landing.md` set out, so the amend folds it into unit `n` with
    the rest of the work. **When the run builds a plan phase that
    changes unit `n`**, as `/f` does with a phase `/g` added from the
    Debrief, tick its steps as `/f` would. For work with no plan, write
    the notes file instead.
  - **Step 7 is `just unit-sync`**, never `just unit-submit`.
  - **Steps 8 to 10 are skipped**: there is no description to post, no
    draft to change and no CI to watch.

`just unit-publish` is never run here: only `/publish` opens the pull
request.

## When it is done

**Reply `Done.` and nothing else, unless something failed.** Give details
only of a failure. "The final reply", in the shared rules, says what counts
as one and what to include.

Then read "Stopping" in the shared rules: it says when a run stops, and
that writing the final reply ends what the run authorised.
