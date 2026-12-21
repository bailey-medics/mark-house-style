---
name: srpd
description: "Sort, rebase, push and describe: fold each uncommitted change into the unit of a piece of work's one pull request that wrote the lines it touches, then push, describe and fix any red CI. Asks where any new or unsure change goes, and adds a new unit only when the person chooses one"
argument-hint: "[repo] [ready]"
allowed-tools: Bash(readlink:*), Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git fetch:*), Bash(git ls-files:*), Bash(git add:*), Bash(git -C *), Bash(gh pr list:*), Bash(gh pr view:*), Bash(gh pr edit:*), Bash(git check-ignore:*), Bash(mkdir:*), Bash(cp:*), Bash(gh pr ready:*), Bash(gh pr checks:*), Bash(gh run view:*), Bash(gh run rerun:*), Bash(./s/lint:*), Bash(./s/test:*), Bash(./s/frontend:*), Bash(~/github/mark-house-style/scripts/landing-mode.sh:*), Bash(just unit-sort:*), Bash(just unit-amend:*), Bash(just unit-add:*), Bash(just unit-continue), Bash(just unit-abort), Bash(just unit-log:*), Bash(just unit-files:*), Bash(just unit-sync), Bash(just -g unit-sync), Bash(just unit-submit:*), Bash(just unit-check), Bash(just unit-help:*), Bash(just -g unit-sort:*), Bash(just -g unit-amend:*), Bash(just -g unit-add:*), Bash(just -g unit-continue), Bash(just -g unit-abort), Bash(just -g unit-log:*), Bash(just -g unit-files:*), Bash(just -g unit-submit:*), Bash(just -g unit-check), Bash(just -g unit-help:*), Bash(STACK_REPO=* just -g unit-*), Bash(just stack-check:*), Bash(just render:*), Bash(just -g render:*), Bash(docker compose port:*), Bash(./s/up:*), Bash(./s/seed-demo:*), Bash(npx vitest run:*)
disallowed-tools: Bash(gh pr merge:*), Bash(gh stack merge:*), Bash(git rebase:*), Bash(git commit:*), Bash(git reset:*), Bash(git cherry-pick:*), Bash(git stash:*), Bash(git push:*), Bash(git branch -m:*), Bash(git branch -M:*), Bash(gh pr create:*), Bash(just unit-new:*), Bash(just -g unit-new:*), mcp__github__merge_pull_request, mcp__github__enable_pr_auto_merge, Bash(just unit-publish:*), Bash(just -g unit-publish:*), Bash(STACK_REPO=* just unit-publish:*), Bash(STACK_REPO=* just -g unit-publish:*)
disable-model-invocation: true
---

# Sort, rebase, push and describe

The third of the landing skills. `/crpd` makes uncommitted work a **new**
unit. `/arpd` folds **all** of it into **one** unit, the one named. This
skill **sorts** it: each change goes into the unit that wrote the lines it
touches, as `git blame` says, so a run of fixes across several units lands
in each of them without being named one by one.

**The person decides where new work goes.** A change that no unit on the
branch wrote, such as an edit to lines from before the branch, or a new
file, is new work. A change the blame cannot settle is unsure. Either one
pauses the run **before anything is changed**, and the run asks where it
goes, with the question dialog, then carries on with the answer.

**It makes a new unit only when the person chooses one.** "A new unit at
the end" is one of the answers each question offers. Choosing it, in that
run's dialog, is the only thing that lets this skill run `just unit-add`.
With no question asked, or any other answer, it makes no unit.

**Read the shared rules first, in full**, then the branch-mode file, both
beside this skill in mark-house-style:

```bash
readlink -f ~/.claude/skills/srpd/../landing.md
readlink -f ~/.claude/skills/srpd/../branch-landing.md
```

Where they speak of `/arpd`, this skill does the same, unit by unit. Where
they seem to disagree with this file, this file wins.

## What this run may do

Running `/srpd` is the request to:

- **fold each uncommitted change into its unit**, with `just unit-sort`
  and `just unit-amend`, replaying the units above each one and settling
  conflicts as `/arpd` does;
- **add one new unit at the end**, with `just unit-add`, holding only the
  changes the person sent there by choosing "A new unit at the end" in
  this run's dialog;
- **push**, only through `just unit-submit`, which is the request to
  force-push to this branch alone, as "Force-pushing" in
  `branch-landing.md` sets out for `/arpd`;
- **rewrite the description sections of the units it touched**, and the
  opening;
- **fix red CI**, in the unit each failure belongs to.

Nothing else. It runs `just unit-add` only as above, at most once a run,
and never `just unit-new`. "The authorisation ends with the run", in
`landing.md`, holds in full.

## Arguments

Up to two, both optional, in either order: a **repository**, as "Target
repository" in `landing.md` sets out, and **`ready`**, to take the pull
request out of draft once it is described. Without `ready`, its draft
state stays as it was. Any other token, a unit number included, is an
error: stop and ask what was meant. To fold everything into one named
unit, the skill is `/arpd <n>`.

## Find out how this repository lands work

```bash
~/github/mark-house-style/scripts/landing-mode.sh <checkout>
```

- **`branch`** - carry on.
- **`pr`** - stop: "This repository stacks pull requests, and `/srpd`
  sorts only into the units of one pull request for now. Fold each part
  with `/arpd` on its branch."
- **`local`** - one pull request per piece of work, kept on this machine
  until `/publish` pushes it. Read `branch-landing.md` and then
  `local-landing.md`, beside the shared rules, with
  `readlink -f ~/.claude/skills/srpd/../local-landing.md`, then run the
  steps below with the changes "In local mode", at the end of this file,
  sets out.
- **`main`** - stop: "This repository takes direct commits, so use `/cp`."
- **An error** - stop and report it. Never guess the mode.
- **Any other answer** - stop and report it: this skill does not know that
  way of landing work yet. Never fall back to another mode's steps.

## Steps

1. **Check the branch is safe to change**, as `branch-landing.md` sets
   out. On `main`, or on a branch whose pull request has merged, stop.
   Write down the pull request's CI state from `gh pr checks <number>`,
   so step 9 can tell a check this run broke from one already red.

2. **Stop if there is nothing to sort**: `git status --short`. A clean
   tree whose branch differs from GitHub's, as `just unit-log` warns, was
   folded and never pushed: carry on from step 6.

3. **Sort.**

   ```bash
   just unit-sort
   ```

   It prints a table, one row a change: the unit it goes to, or `new` or
   `unsure`, the file, the lines by the tip's numbering, and why. Its last
   line is `result=ready` or `result=stop`.

   **Show the person the table**, as a Markdown table grouped by unit,
   with the reasons in plain words.

   - **`result=stop`: ask where each `new` and `unsure` change goes.**
     Nothing has been saved or changed. See "Ask where new work goes"
     below, then sort again with the answers.
   - **`result=ready`: carry on without asking.** The work is saved under
     a private ref, so nothing can be lost from here. A line
     `new_unit=<n>` above it means the person chose a new unit, which is
     unit `n`.

   **Ask where new work goes**, with the question dialog, one question
   for each file that has a `new` or `unsure` row, up to four a round.
   Each question names the file, says in a sentence what the change is
   and why the sort could not place it, and offers:

   - **the unit you recommend, first, marked "(Recommended)"**: for an
     `unsure` row, the highest unit its reason names, and for a `new` row,
     the unit most of the same work sorts to;
   - **any other unit it could plainly go in**;
   - **"A new unit at the end"**, whose description gives the commit
     message you would use and the files it would hold, such as
     "test(frontend): the integrity test waits for the risk number,
     holding `AheadOfApi.integrity.test.tsx`". The message is a
     conventional commit, as `/crpd` chooses one.

   Then sort again with the answers, one `--place` for each file:

   ```bash
   just unit-sort --place <path>=<n> --place <path>=new
   ```

   - **The sort refuses a unit below one that wrote some of the change's
     lines**, because the fold would conflict. Show the refusal and ask
     that question again, once.
   - **An answer typed in "Other"** is followed when it names a unit or
     says plainly to make a new one. Anything else ends the run with the
     table and what was asked, and nothing changed.
   - **No other answer makes a new unit.** Pass `new` only for a file
     whose question was answered "A new unit at the end".

   **Read the table against the diff before folding.** Blame places a
   change by the lines it touches, so a line shared by two pieces of
   work, such as an import list, goes to whichever unit wrote it last.
   That is usually right. When a row plainly belongs with another unit's
   change in the same tree, say so in that unit's `### Decisions to
   check` rather than stopping.

4. **Fold each unit's share, lowest unit first.** For each unit in the
   table, in rising order, but the new unit:

   ```bash
   just unit-sort write <n>
   just unit-amend <n>
   ```

   `write` puts unit n's share in the tree, and refuses if the tip is not
   what the units below n should have left. `unit-amend` folds it in and
   replays the units above.

   - **A replay that stops on a conflict** is settled as `/arpd` settles
     one, in its step 6: keep both sides when both plainly stand, then
     `git add` and `just unit-continue`, which may stop again at a later
     unit. Stop when the two sides change the same thing differently.
   - **A pre-commit hook that stops an amend** is handled as `/arpd`
     handles it. Never finish the job with `git commit`.
   - **The new unit comes last**, once every other share is folded, with
     the message the person saw in the dialog:

     ```bash
     just unit-sort write <new unit>
     just unit-add "<message>"
     ```

   - **When anything stops the run partway**, put the rest of the work
     back uncommitted and report what is folded and what is not:

     ```bash
     just unit-sort restore
     just unit-sort finish
     ```

5. **Prove nothing was lost.**

   ```bash
   just unit-sort check
   ```

   It passes only when the tip holds exactly the work the sort set out
   with and the tree is clean. **If it fails, stop before pushing**: run
   `just unit-sort restore`, leave the saved ref in place, and report the
   files that differ. Never push a sort that does not add back up. When
   it passes, clear it with `just unit-sort finish`.

6. **Run the tests and review each unit the run touched**, as "Run the
   tests" and "Review the unit" in `landing.md` set out, each from
   `just unit-files <n> p`, because a fold can break the parts of a unit
   it did not touch. Fold any review fix into the same unit with
   `just unit-amend <n>`. A failure stops the run before the push, with
   the folds in place locally.

7. **Push**, with `just unit-submit`, as "Push" in `branch-landing.md`
   sets out. A refused push stops the run.

8. **Bring the description up to date**, as `/arpd` does in its step 8,
   for **every unit the run touched**: rewrite the whole description as
   "The description" in `branch-landing.md` sets out, keeping the live
   body's bullets that are still true, adding the review's findings for
   each touched unit, and keeping, retaking or removing screenshots. A new
   unit gets one line in `## Settled` saying the person chose a new unit
   for it. Pin the plan link to the `head=` commit `unit-submit` printed,
   and post it in one `gh pr edit`. When the body
   carries `<!-- crp:pr-condensed -->`, follow "After /pr-condense" in
   `landing.md` instead. Take the pull request out of draft only if
   `ready` was given.

9. **Watch CI and fix anything red**, as `/arpd` does in its step 10:
   each failure in the unit it belongs to, two attempts each, fixing the
   code and never weakening a test.

## In local mode

Only when `landing-mode.sh` printed `local`. Find which kind of branch it
is first, as "Which kind of branch it is" in `local-landing.md` sets out.

- **On a published branch**, run the steps above as they stand, with the
  description changed as `local-landing.md` says for that kind of
  branch, and the Debrief written as below before the push.
- **On an unpublished unit branch**, run the steps above with these
  changes:
  - **`ready` is refused** before anything is sorted. Say to run
    `/publish` when the work is ready.
  - **Step 1 writes down no CI state**: there is none.
  - **After step 6, rewrite the Debrief** for every unit the run
    touched, as "The Debrief", "Screenshots" and "Committing the Debrief"
    in `local-landing.md` set out, and fold it into the last unit the
    run touched with `just unit-amend <n>`. For work with no plan, write
    the notes file instead.
  - **Step 7 is `just unit-sync`**, never `just unit-submit`.
  - **Steps 8 and 9 are skipped**: there is no description to post and no
    CI to watch.

`just unit-publish` is never run here: only `/publish` opens the pull
request.

## When it is done

**Reply `Done.` and nothing else, unless something failed**, as for
`/arpd`. A run that ended because an answer could not be followed is not
a failure: its reply is the table and what was asked, and it ends there.
