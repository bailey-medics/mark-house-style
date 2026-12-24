---
name: close-issues
description: "Close out the issues a merged pull request finished: tick the checklist boxes it can confirm, add a line to the end of each issue's description linking the pull request, move each issue to Done on its boards, and close it if it is still open. Items it finished on the repository's local to-do list are ticked and moved to Done there too"
argument-hint: "[pull request number]"
allowed-tools: Bash(~/github/mark-house-style/scripts/close-issues/close-issues.sh:*), Bash(readlink:*), Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git show:*), Bash(git grep:*), Bash(git fetch:*), Bash(git rev-parse:*), Bash(git -C *), Bash(gh pr view:*), Bash(gh pr checks:*), Bash(gh pr diff:*), Bash(gh issue view:*), Bash(gh run view:*), Bash(gh run list:*)
disallowed-tools: Bash(gh issue comment:*), Bash(gh pr comment:*), Bash(gh issue edit:*), Bash(gh issue close:*), Bash(gh issue reopen:*), Bash(gh project:*), Bash(gh api:*), Bash(gh pr merge:*), Bash(gh pr edit:*), Bash(gh pr ready:*), Bash(gh stack merge:*), Bash(git commit:*), Bash(git push:*), Bash(git rebase:*), Bash(git reset:*), mcp__github__merge_pull_request, mcp__github__enable_pr_auto_merge, mcp__github__add_issue_comment
disable-model-invocation: true
---

# Close out the issues a merged pull request finished

When a pull request merges, the issue it was for is still open, its
checklist unticked, and its card on the project board in a working
column. This skill closes it out, so the board and the issue both say
the work is done, and say where it was done.

For each issue the pull request finished, it:

1. **ticks the checklist boxes it can confirm** were done, and asks the
   person about the rest;
2. **adds a line to the end of the issue's description**, such as "Done
   in PR #326, merged on 15 December 2026 as `71c3ceb…`", under a `## Done`
   heading;
3. **moves the issue to Done** on every project board it sits on;
4. **closes it as completed**, unless it is closed already.

**An issue already closed still gets steps 1 to 3.** GitHub closes an
issue itself when a pull request with a closing link to it merges, and
leaves its checklist unticked and its card where it was. So a closed
issue is closed out like an open one: only the closing is skipped.

**It closes out to-do items too**, when the repository keeps a local
to-do list and the pull request fixed something on it. The item is
ticked, gets the same line linking the pull request, and moves to the
top of the list's `## Done` section. Nothing links a pull request to an
item, since the list stays out of commits and pull requests, so **every
item is confirmed with the person** before it is closed.

**It never comments on an issue.** The outcome goes at the end of the
description, where the next reader looks first. **It never merges
anything**, and never edits the pull request.

`scripts/close-issues/close-issues.sh` does the GitHub work. It checks
everything before it changes anything, and refuses what this skill must
not do: an unmerged pull request, an issue with open sub-issues, a board
with no Done column. **Use it for every change, never `gh issue edit`,
`gh project` or `gh issue close` by hand**: the script is what keeps a
refusal from leaving an issue half closed. A second run changes nothing
already done, so a run that stopped partway can be run again.

```bash
script=~/github/mark-house-style/scripts/close-issues/close-issues.sh
```

The landing skills, `/crpd`, `/arpd` and `/srpd`, do nothing with
issues: no "Closes #N" in a description, and no closing. Closing out an
issue is this skill's alone.

## Arguments

One, optional: the **pull request number**. Without it, the pull request
of the branch checked out. Run it from a checkout of the pull request's
repository. Anything else is an error: stop and ask what was meant.

## Steps

1. **Find the pull request and its state.**

   ```bash
   "$script" pr [<number>]
   ```

   - **`state=MERGED`** - carry on.
   - **`state=OPEN`** - wait for it to merge, in the background, and say
     so in one line: "Waiting for PR #326 to merge, then I'll close out its
     issues." Run `"$script" wait <number>` with `run_in_background`, and
     carry on from step 2 when it reports. Do not poll it.
   - **`state=CLOSED`**, after the wait or before it - it closed without
     merging. Stop, change nothing, and say so: the issue's work did not
     land.
   - **A wait that gives up**, after a day, ends the run with nothing
     changed. Say so; the person can run it again.

2. **Find the issues it finished.**

   ```bash
   "$script" candidates <number>
   ```

   Each line is an issue the pull request closes, through GitHub's own
   closing link, or mentions in its description.

   - **The pull request's issue is usually plain** from its description,
     its branch name or the plan it links: "the work for issue #291". An issue
     it mentions only in passing, such as one that overlaps, is not
     finished by it.
   - **Ask when it is not plain**, with the question dialog: more than
     one issue could be meant, or none is named. List the candidates,
     with your recommendation first, and allow more than one.
   - **No issue at all is fine** when the work was for a to-do item
     instead: carry on to step 5, and skip steps 3 and 4.
   - **An issue already closed is not skipped.** Whether an issue was
     finished by the pull request is decided as for an open one, by the
     rules above. Its state does not change that: GitHub closes the
     issue a closing link names as soon as the pull request merges, so
     the issue the work was for is often closed already. Steps 3 and 4
     still run for it, and the script leaves it closed.

3. **Confirm each box of the checklist.**

   ```bash
   "$script" checklist <issue>
   ```

   For each unticked box, look for **evidence that it was done**: the
   pull request's diff (`gh pr diff`), the code on `main` after the merge
   (`git fetch` then `git grep` or `git show origin/main:<path>`), its CI
   (`gh pr checks`), and its description's record of what was tested.

   - **Tick a box only with evidence.** A box that says "no file imports
     `Alert`" is confirmed by a search of `main` that finds none, not by
     the pull request saying so.
   - **Ask about every box you cannot confirm**, with the question
     dialog: one question a box, up to four a round. Say what the box
     asks, what you found, and why it does not settle it. Offer "Tick
     it" and "Leave it unticked", your recommendation first.
   - **A box that was done differently from how it is written**, such as
     "sixteen messages" when the work found fifteen, is ticked only when
     the person agrees, and the difference goes in a note in step 4.
   - **Never tick a box to finish the run.** An unticked box on a closed
     issue is an honest record. A ticked box that was not done is a false
     one, and in a safety-critical repository that matters.

4. **Close each issue out.**

   ```bash
   "$script" close <issue> <number> --tick <n> --tick <n> [--note "<text>"]
   ```

   - **`--tick`** each box confirmed or agreed, by its number from
     `checklist`.
   - **`--note`** for anything a later reader needs and the boxes do not
     say: a difference between the issue and what was done, or a box left
     unticked and why. One or two plain sentences, in the writing rules
     below. Leave it out when there is nothing to add.
   - **`--done-column <name>`** when the repository's "For the shared
     skills" section names its Done column something else.

   What the script refuses, it refuses before changing anything, with
   exit code 2:

   - **Open sub-issues** - ask the person whether to close the parent
     anyway. Pass `--with-open-sub-issues` only if they say yes.
     Otherwise leave it open and say which sub-issues are still open.
   - **No Done column on a board** - stop for that issue, and name the
     board. Never move it to another column instead.
   - **A pull request that has not merged** - this means step 1 was
     wrong. Stop.

   **A failure after it has started**, such as GitHub refusing the board
   move, is reported as it is. Run it again once the cause is fixed; it
   picks up where it stopped.

5. **Close out the to-do items it fixed.** Only when the repository's
   "For the shared skills" section names a to-do list; otherwise skip
   this step.

   ```bash
   "$script" todo <to-do list>
   ```

   Each line is an item under `## To do` or `## In progress`: its
   statement, then its whole text, split by a tab. An item in progress
   is listed without the worktree its line opens with, and goes to
   `## Done` without it.

   - **Look for the items the pull request fixed.** Compare each item's
     statement, and the code it names, with the pull request's diff, its
     description and the plan it links.
   - **Always ask**, with the question dialog, even when the match looks
     plain: no link proves it. List the likely items, your best guess
     first, and allow more than one. Say why each one matches. When none
     looks likely, ask once whether any item was fixed, naming the two or
     three closest, and accept "None".
   - **Agree only with evidence on `main`**, as for a box in step 3: the
     item says what goes wrong and where, so check that code. When the
     fix did only part of what the item asks, say so in the question.
     Offer to close it with a note, or to leave it under `## To do`.
   - **Close each one the person agrees**, naming it by its statement
     exactly as `todo` printed it:

     ```bash
     "$script" todo-close <to-do list> <number> "<statement>" [--note "<text>"]
     ```

     `--note` follows the same rules as in step 4. The script refuses,
     with exit code 2 and nothing changed, a pull request that has not
     merged, a statement no item or more than one item has, and an item
     already under `## Done` for another pull request. Report a refusal
     as it is. A second run on the same item prints `todo=already` and
     changes nothing.
   - **Nothing from the list goes on GitHub.** Leave the item's text out
     of any issue note in step 4.

## Writing

Anything this skill writes, the notes above, follows the
person's writing rules: British English, short sentences, no em or en
dashes, and no mention of AI authorship.

## When it is done

Reply with each issue closed out: its number, the boxes ticked and any
left unticked, the boards it moved on, and that it is closed, or that
it was closed already (`closed=already`). Name any
issue left open, and why. Then each to-do item moved to `## Done`, by
its statement, and any the person chose to leave under `## To do`. Finish with the `## TL;DR` the person's working
instructions ask for.

**The authorisation ends with the run.** Running `/close-issues` covers
the issues and to-do items of that one pull request, once.
