---
name: pr-condense
description: "Rewrite a pull request's description for its reviewers: a short summary of why, what and how to test, in one or two A4 pages, with the author's detailed notes kept in comments on the pull request"
argument-hint: "[pull request number] [ready]"
allowed-tools: Bash(readlink:*), Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git show:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git fetch:*), Bash(git -C *), Bash(gh pr list:*), Bash(gh pr view:*), Bash(gh pr edit:*), Bash(gh pr ready:*), Bash(gh pr comment:*), Bash(gh issue view:*), Bash(just pr-notes:*), Bash(just -g pr-notes:*), Bash(STACK_REPO=* just pr-notes:*), Bash(STACK_REPO=* just -g pr-notes:*), Bash(~/github/mark-house-style/scripts/landing-mode.sh:*), Bash(wc:*), Bash(diff:*)
disallowed-tools: Bash(gh pr merge:*), Bash(gh stack merge:*), Bash(git commit:*), Bash(git push:*), Bash(git rebase:*), Bash(git reset:*), Bash(git cherry-pick:*), Bash(git stash:*), Bash(gh pr create:*), Bash(just unit-*), Bash(just -g unit-*), Bash(just stack-*), Bash(just -g stack-*), Bash(just stu:*), mcp__github__merge_pull_request, mcp__github__enable_pr_auto_merge
disable-model-invocation: true
---

# Condense a pull request's description for its reviewers

The landing skills, `/crpd`, `/arpd` and `/srpd`, write a description for
the **author**: unit by unit, in detail, so the person who ran them can
check what was built, why, and what is risky. That suits the author. It is
far too long for the **reviewers**, such as Marcus and Grant, who test and
merge the work and did not build it.

This skill runs **after the author has read that description** and made
any changes it led to. It rewrites the description for the reviewers: a
short summary, organised by topic, that lets them understand why the work
exists, what it does, and how to check it, so they can sign it off with
confidence.

**Nothing is lost.** The author's description moves into comments on the
pull request, the **author's notes**, marked `<!-- crp:author-notes k/n -->`,
and the summary links to them. The landing skills keep them up to date
there afterwards, as "After /pr-condense" in `landing.md` sets out.

**Read the shared rules first**, for how a description is written:

```bash
readlink -f ~/.claude/skills/pr-condense/../landing.md
```

Read "Check you are not overwriting a human", "Write the title and the
body", from "### Sentences" to "### Punctuation and spelling", "### Writing
for a dyslexic reader", "### Score it, and rewrite up to twice", and
"After /pr-condense". Where they seem to disagree with this file, this file
wins.

## What this run may do

Running `/pr-condense` is the request to:

- **save the description as the author's notes**, by posting, editing and
  deleting its own `<!-- crp:author-notes -->` comments with
  `just pr-notes`;
- **replace the description** with the reviewer's summary;
- **take the pull request out of draft**, only when `ready` was given.

Nothing else: no commit, no push, no change to the title, labels,
reviewers or base. "The authorisation ends with the run", in `landing.md`,
holds in full.

## Arguments

Up to two, both optional, in either order:

- **A pull request number**, such as `274`. Omitted, the open pull request
  of the branch checked out.
- **`ready`**, to take the pull request out of draft once the summary is
  posted. Without it, the draft state stays as it was.

Any other token is an error: stop and ask what was meant.

## Steps

1. **Find the pull request.**

   ```bash
   gh pr view <number> --json number,title,url,isDraft,body,headRefName,closingIssuesReferences
   ```

   Without a number, `gh pr view --json ...` on the branch checked out. If
   there is none, stop and say so.

2. **Check the description is one written here.** It must carry
   `<!-- crp:pr-summary -->`, an author's description, or
   `<!-- crp:pr-condensed -->`, a summary this skill wrote. Anything else
   is someone's own writing: show it, and ask before replacing it.

3. **Make sure the author's notes are saved before the description is
   touched.** Write everything to a folder of its own in the scratchpad.

   - **Not yet condensed** (`crp:pr-summary`): the description is the
     author's notes. Save it, then load it back and compare, so the
     description is never replaced while the notes are not safely on
     GitHub:

     ```bash
     gh pr view <number> --json body -q .body > <folder>/notes.md
     just pr-notes save <number> <folder>/notes.md
     just pr-notes load <number> <folder>/check.md
     diff -B <folder>/notes.md <folder>/check.md
     ```

     The save prints the address of part 1. `-B` lets through only blank
     lines, which joining the parts may tidy between units. If the save
     fails, or the diff shows anything, stop and report it: the
     description is still the author's, untouched.
   - **Already condensed** (`crp:pr-condensed`): the notes are in the
     comments. Load them with `just pr-notes load <number> <folder>/notes.md`,
     and get the address with `just pr-notes url <number>`. If there are
     none, stop and report it: the summary would have nothing to be
     written from.

4. **Read what the summary is written from.**

   - **The author's notes**, in full: the opening, the live-test script,
     and every unit's decisions, risks and changes.
   - **The plan**, when the notes link one.
   - **The change itself**: `git log --oneline origin/main..HEAD` and
     `git diff --stat origin/main...HEAD` on the pull request's branch,
     after a `git fetch`. Read the diff where the notes leave a question.
   - **Safety**, where the repository's "For the shared skills" section or
     its rules ask for it, such as Turva's `SAFETY.md`:
     `git diff origin/main...HEAD -- SAFETY.md`.
   - **The issues it closes or links**, with `gh issue view <n>`, for the
     why.
   - **The repository's pull request template**, such as
     `.github/pull_request_template.md`, for the heading and fields of its
     test script.

5. **Write the summary**, to `<folder>/summary.md`. The reader is a
   reviewer who did not build the work, reading it once before testing
   it. They need to know why it exists, what it does now, what has been
   decided already, and how to check it. They do not need the story of
   each unit: the author's notes and the Commits tab hold that.

   **Length: one or two A4 pages**, about 600 to 900 words, the test
   script included. Count with `wc -w`, leaving out image links. Cut
   detail rather than go over: the notes are one link away.

   **Organise it by topic, never by unit.** No unit numbers, except in
   the line a later landing run adds. In this order, leaving out a section
   with nothing to say:

   - **An opening paragraph that stands on its own**, at most about 250
     words: what the work does now, why it was needed, and what a
     reviewer most needs to know before merging. A reader who stops here
     should still be able to decide whether to read on. Then the plan
     link, when there is one, pinned to the head commit as `landing.md`
     sets out, and then one line linking the notes:
     `The author's notes, unit by unit: [part 1](<address of part 1>).`
   - **`## Why`**: the problem, and the issues it closes, linked, in two or
     three sentences.
   - **`## What it does now`**: the result, as a person using the product
     sees it. Short paragraphs or bullets.
   - **`## What changed`**: one bullet for each area, such as storage,
     reading documents, the pages, or safety. Say what each area does now,
     not which files changed.
   - **`## Decisions already taken`**: each decision a reviewer might
     otherwise reopen, with who took it and where it is recorded: a
     Clinical Safety Officer's approval, an ADR, an accepted spec, a plan's
     answered question. Link each one. This tells the reviewers what is
     settled, so they spend their time on what is not.
   - **`## Safety`**, when the repository's rules ask for it, as Turva's
     do: whether `SAFETY.md` changed, which hazards, and who approved the
     wording. Or say in one line why nothing needed changing.
   - **The test script**, under the heading and with the fields of the
     repository's template, such as Turva's `## Human live-test script`
     with its time, version and scope, set-up and human result. Shorten
     the notes' script to the main workflow and its most important
     failure case, normally 3 to 7 steps. **Keep any human result a
     person has already reported**, word for word; otherwise record it as
     not run.
   - **`## Not in this pull request`**: the follow-ups a reviewer might
     expect here, each linked to its issue, such as further testing.
   - **`## Screenshots`**: three or four that best show the work, reusing
     the uploaded links from the notes, each with a one-line description
     above it. Pages only, light mode, as the notes already chose.

   Then `<!-- crp:pr-condensed -->` on its own line, with nothing after
   it.

   **Every writing rule in `landing.md` holds**: the sentences, the bold
   leads, the names, the punctuation and spelling, and writing for a
   dyslexic reader. Score it where the repository names a readability
   command, as "Score it, and rewrite up to twice" sets out. **No
   attribution footer**, no session link and no robot emoji.

6. **Post it**, in one edit, keeping the title:

   ```bash
   gh pr edit <number> --body-file <folder>/summary.md
   ```

   A run on a pull request already condensed rewrites the whole summary
   from the notes as they now are, and leaves out any
   `**Changed since this summary:**` line a landing run added: the new
   summary covers those units.

7. **Take it out of draft only if `ready` was given**, and only if it is a
   draft: `gh pr ready <number>`.

## When it is done

Reply with the pull request's link, the summary's word count, and the
address of the author's notes, then a `## TL;DR`. This is not a landing
run, so the reply is not `Done.`. If anything failed, say what, and what
state the description and the notes are in.
