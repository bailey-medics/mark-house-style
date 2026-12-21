---
name: publish
description: "Publish a piece of work kept local: run the full gates, push its branch, open its pull request ready for review with a short reviewer description, and fix red CI"
argument-hint: ""
allowed-tools: Bash(readlink:*), Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git fetch:*), Bash(git ls-files:*), Bash(git add:*), Bash(git -C *), Bash(git check-ignore:*), Bash(mkdir:*), Bash(cp:*), Bash(wc:*), Bash(~/github/mark-house-style/scripts/landing-mode.sh:*), Bash(just unit-log:*), Bash(just unit-files:*), Bash(just unit-check), Bash(just unit-sync), Bash(just unit-amend:*), Bash(just unit-continue), Bash(just unit-abort), Bash(just unit-publish:*), Bash(just unit-submit:*), Bash(just -g unit-log:*), Bash(just -g unit-files:*), Bash(just -g unit-check), Bash(just -g unit-sync), Bash(just -g unit-amend:*), Bash(just -g unit-continue), Bash(just -g unit-abort), Bash(just -g unit-publish:*), Bash(just -g unit-submit:*), Bash(gh pr list:*), Bash(gh pr view:*), Bash(gh pr edit:*), Bash(gh pr checks:*), Bash(gh run view:*), Bash(gh run rerun:*), Bash(gh issue view:*), Bash(./s/lint:*), Bash(./s/test:*), Bash(./s/frontend:*), Bash(./s/up:*), Bash(npx vitest run:*)
disallowed-tools: Bash(gh pr merge:*), Bash(gh stack merge:*), Bash(gh pr create:*), Bash(gh pr ready:*), Bash(git commit:*), Bash(git push:*), Bash(git rebase:*), Bash(git reset:*), Bash(git cherry-pick:*), Bash(git stash:*), Bash(git branch -m:*), Bash(git branch -M:*), mcp__github__merge_pull_request, mcp__github__enable_pr_auto_merge
disable-model-invocation: true
---

# Publish a piece of work kept local

In a repository that keeps its work local, `/crpd`, `/arpd` and `/srpd`
commit, review and test each unit on this machine, and push nothing. The
notes they would have posted on a pull request go into the plan's
`## Debrief`, which `/g` goes through with the person. **This skill is
the moment the work is handed over**: it checks everything is settled,
runs the full gates, pushes the branch for the first time, opens its pull
request ready for review with a short description, and fixes any red CI.

`/pub` is the same skill under a short name.

**Read the shared rules first**, beside `/crpd`:

```bash
readlink -f ~/.claude/skills/crpd/../landing.md
readlink -f ~/.claude/skills/crpd/../branch-landing.md
readlink -f ~/.claude/skills/crpd/../local-landing.md
readlink -f ~/.claude/skills/pr-condense/SKILL.md
```

From `landing.md` read "The authorisation ends with the run", "Never",
"Run the tests", the writing rules from "### Sentences" to "### Writing
for a dyslexic reader", and "Stopping". From `branch-landing.md` read
"Never, on a unit branch", "Force-pushing" and "The title". Read
`local-landing.md` whole. From `/pr-condense` read step 5, which sets out
the description's shape. Where they seem to disagree with this file,
this file wins.

## What this run may do

Running `/publish` is the request to:

- **fold the plan's uncommitted edits**, such as `/g`'s answers, into the
  last unit;
- **fix a failing gate or a red CI check** in the unit it belongs to,
  with `just unit-amend <n>`;
- **push the branch for the first time**, through `just unit-publish`,
  and later fixes through `just unit-submit`, both with a lease;
- **open its pull request ready for review**, with its title and
  description, and **edit them** after a fix.

Nothing else. Never merge it, never put it into draft, and never change
its labels, reviewers or base. "The authorisation ends with the run"
holds in full.

## Steps

1. **Check it may start.** Stop at the first check that fails, say which
   and why, and change nothing.

   - **The repository keeps its work local**:
     `~/github/mark-house-style/scripts/landing-mode.sh .` prints
     `local`. Anything else: "This repository does not keep its work
     local, so there is nothing to publish."
   - **On an unpublished unit branch**: `just unit-check` exits 0, and
     `gh pr list --head "$(git branch --show-current)" --state open`
     finds nothing. A branch already published lands with `/arpd`.
   - **Nothing but the plan is uncommitted**: `git status --short` lists
     no file outside the plan and `plans/screenshots/`. Other work
     belongs to a unit first, through `/crpd` or `/arpd`.
   - **The notes are settled.** Find the plan as `local-landing.md` sets
     out, and read its `## Debrief`, or the notes file for work with no
     plan. Every box in it must be ticked, and every step of every
     phase, including the phases `/g` added from the Debrief. List any
     unticked ones, and say to run `/g` for a Debrief item, or `/f` for
     a phase.

2. **Fold the plan's uncommitted edits** into the last unit, when there
   are any: `just unit-amend <last>`. Then `just unit-sync`, so the units
   sit on the latest `main`. A conflict is settled as `/arpd` settles
   one, or stops the run.

3. **Run the full gates the repository names** in its "For the shared
   skills" section for `/publish`, starting what they need. CI has not
   seen any of this work yet, so this is the one full run before it does.
   **When the section names none, stop and say so**, with nothing pushed:
   the first full run would otherwise be CI's, on a pull request already
   in front of the reviewers.

   - **A failure is fixed in the unit it belongs to**: find the unit
     with `just unit-files <n> p`, fix the code, run the targeted tests,
     then `just unit-amend <n>`, and run the gate again. Fix the code,
     never the test, as `/f`'s "A failing test" sets out.
   - **Two attempts at each failure, then stop and report it**, with
     nothing pushed.
   - **Each fix becomes a Debrief item** under `### Settled`, ticked, as
     "Fixed in `/publish`, <date>.". Write it only after the fix's own
     amend, then fold it into the last unit with `just unit-amend <last>`,
     as "Committing the Debrief" in `local-landing.md` sets out, so
     nothing above the fixed unit is replayed over the plan.
   - **A gate that could not run** stops the run, with what it said.
     Never publish past it.

4. **Write the title and the description**, to a folder of their own in
   the scratchpad.

   - **The title** takes the form "The title" in `branch-landing.md` sets
     out, from the branch's name.
   - **The description** takes the shape step 5 of `/pr-condense` sets
     out, written from the plan, its Debrief and the diff: the opener,
     the plan's link and one screenshot on show, then the reviewer
     summary folded beneath `Summary for reviewers`, then
     `<!-- crp:pr-condensed -->`. Pin the plan link and every committed
     screenshot's link to `git rev-parse HEAD`, which `unit-publish`
     pushes unchanged.
   - **The test script** in the folded part comes from the plan's
     `## Human walk through`, shortened as `/pr-condense` says.
   - **For work with no plan**, write it from the notes file, with no
     plan link, and note its screenshots to attach in step 6.
   - **Do not ask before posting.** The person has already checked every
     Debrief item, and can edit the description on GitHub afterwards.

5. **Publish.**

   ```bash
   just unit-publish "<title>" <scratchpad folder>/summary.md
   ```

   Note the `pull_request=` and `head=` lines it prints last. Check
   `head=` matches the commit the links were pinned to. If it refuses
   because `main` moved, run `just unit-sync`, rewrite the links for the
   new head, and run it again, once.

6. **Attach any local screenshots**, for work with no plan only, in one
   `gh pr edit <number> --body-file <folder>/summary.md --attach <file>`
   for each, so the description's image links resolve.

7. **Watch CI**, with `gh pr checks <number> --watch`, and fix anything
   red, as `/arpd`'s step 10 sets out for branch mode:

   - **A failure in GitHub's own tooling gets one re-run**, with
     `gh run rerun <run id> --failed`.
   - **A real failure is fixed in the unit it belongs to**, with
     `just unit-amend <n>` and `just unit-submit`.
   - **Then add the fix as a ticked `### Settled` item in the Debrief**,
     folded into the last unit after the fix's own amend, as in step 3,
     push with `just unit-submit`, and refresh the description's links to
     the new head. Leave every other word of the description alone.
   - **Two attempts at each failure, then stop and report it.**

## When it is done

**Reply with the pull request's link, then a `## TL;DR`.** Publishing is
the moment the work is handed over, so the link is the point of the
reply, unlike a landing run's `Done.`. Give the gates run and their
result, and CI's state.

**If anything failed**, say what, and what state the branch is in:
whether anything reached GitHub, and what the person needs to do.

Then read "Stopping" in `landing.md`: writing the final reply ends what
the run authorised.
