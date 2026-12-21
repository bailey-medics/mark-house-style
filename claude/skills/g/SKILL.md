---
name: g
description: Grill me - interview the person who ran it on a finished plan document, through the question dialog, until nothing could stop /f running it unattended, or, once a local plan is built, on every item of its Debrief
argument-hint: "[path/to/plan.md, or nothing to use the last plan mentioned]"
disable-model-invocation: true
---

# Grill me on the plan

Run this when the plan has been talked through and the person who ran it
can think of nothing else. It comes after `/p` and the fine-tuning that follows
it, and before `/f`. Its job is to find everything you are not
completely sure about, and everything that could stop `/f` running the
plan to the end unattended, and to settle each one with them while they are
still at the keyboard.

It has a second job too. **Once a plan is built in a repository that
keeps its work local**, its last section, `## Debrief`, holds everything
the build wants the person to check, each item with a tick box. `/g` then
settles every item, asking the person only about the ones they have not
already weighed, before `/publish`. "Which interview"
below says which job this run does.

This is discussion, not implementation. Change no file except the plan
document itself, in `plans/`, or, for local work with no plan, the
author's notes file `local-landing.md` names.

## First: pick the plan

Pick it the same way `/f` does, from the conversation alone:

1. **A path in the argument wins.** The argument was: `$ARGUMENTS`
2. **Otherwise, the plan most recently mentioned in the chat**, or the
   one you wrote or edited in this conversation.

Do not announce it: no line naming the plan or the interview before the
first question. The report at the end names the plan. If no plan was
mentioned, or more than one could be meant, ask which with the question
dialog and do nothing else until they answer.

## Which interview

Decide which, without saying so:

- **The Debrief**, when every box in the plan's phases is ticked and its
  `## Debrief` has an unticked box. Follow "The Debrief interview" below,
  and nothing else in this file but "Ask through the question dialog".
- **The plan, before `/f`**, otherwise. Follow the rest of this file as
  it stands.

For local work with no plan, a path to its notes file under
`local/author-pr-descriptions/` in the argument is the Debrief interview
on that file.

## Find what needs asking

Read the whole plan, `.claude/rules/plans.md`, and the code each phase
touches. Then list everything that is not settled. Look for:

- **Every unticked box under `## Open questions`.**
- **A step you would have to guess at**: two reasonable readings, a
  value not given, a name not chosen, behaviour the plan does not
  describe for an edge case.
- **A choice the plan states without a reason** where the other choice
  is just as plausible.
- **Anything irreversible**: a destructive migration, a change to who
  can sign in, data deleted or moved, or anything the repository's own
  rules name as irreversible. `/f` would stop before committing
  it, so agree it now.
- **Anything the repository's "For the shared skills" section says a
  named person must decide**, so the plan records who decides it, not a
  value the run chooses.
- **Anything outside the repository**: an account, a secret, an API
  key, a permission, a paid service, a DNS record, a setting in a
  console. These are the human's jobs, and they go in the checklist.
- **Anything that needs a person partway through**: a manual check, a
  sign-off, a deploy, a migration or a setting applied by hand between
  phases.
- **A phase too big for one pull request**, or one too small to stand
  alone.
- **Tests that cannot run here**, for want of a service or a fixture.
  The repository's section says which tests need a running service.

**Answer from the code first.** Anything the repository can settle,
settle yourself and do not ask. Only a real decision reaches the person. If
you are unsure whether something is clear, it is not: ask.

## Ask through the question dialog

Use `AskUserQuestion`, so each answer is one selection, or typed when
none fits. **The interview is for answering quickly**, so every word in
it is one the person needs in order to choose. Anything they would skim
past is left out.

- **One thing a question.** Atomic: never two decisions in one.
- **Ask in the positive.** "Which of these do you agree with?", not
  "Which do you disagree with?", and "Keep it?", not "Is anything
  wrong with it?". A negative question makes the person work out what
  ticking means.
- **Just ask the question.** Open with what is being decided, not with
  a label for where it came from: no "Debrief, Worth a second look
  (unit 13):", no plan or section name, no unit number, no "1 of 5" or
  other count. Give only the background needed to choose, in a sentence
  or two of plain words, because the earlier chat may not be on screen.
  Leave out what the options already say.
- **The header is the topic in a word or two**, never a repeat of the
  question.
- **Two to four real options**, your recommendation first and marked
  "(Recommended)". Each description says in a few words what choosing it
  would do, and nothing the label already says.
- **Nothing in the chat between rounds.** Write the answers into the
  plan and ask the next round. No summary of what was just answered,
  and no note of what comes next: the report at the end says it once.
- **Up to four questions a round.** Ask the most consequential first.
  After each round, ask follow-ups the answers raised, and carry on
  until nothing is left. There is no limit on rounds.
- **Use the project's own words** for things, as the plan does.

## Write the answers into the plan

After each round, before asking the next:

- **Tick each question answered under `## Open questions`**, with the
  answer beside it and "Answered in `/g`" and the date. A question first
  raised in the interview is added there, ticked and answered, so the
  section records every decision made. Never delete the section, a
  question or an answer: it is the audit record.
- **Where an answer changes a step, change the step** as well, so the
  plan reads as instructions and the question records why.
- **Put each job only a person can do under `## Before running /f`**, one
  unticked checkbox each, saying exactly what to do and where. Tick one
  only when they say it is done. This section stays afterwards too.

Both sections take the shape `.claude/rules/plans.md` sets out.

## Finish

When nothing is left to ask, report:

- **The plan**, as a link.
- **What changed in the plan**: the steps an answer changed.
- **What is still unticked under `## Before running /f`**, as a
  numbered list of what the person needs to do.
- **Whether `/f` can start**: yes only when every box in both sections
  is ticked.

## The Debrief interview

`local-landing.md`, beside `/crpd`, sets out the Debrief's shape. Read it
first, with `readlink -f ~/.claude/skills/crpd/../local-landing.md`, then
read the whole Debrief and the units it names, with `just unit-log` and
`just unit-files <n> p`, so each question can say what the item means in
the code.

### What to ask

**Ask only what the person has not really thought about yet.** They
discussed the plan before `/f` and watched it built, so most of the
Debrief is already decided. Asking them to confirm it again wastes the
interview. Sort every unticked item first:

- **Ask about an item the person has not weighed**: a finding the build
  turned up that nobody discussed, a choice where their earlier answer
  was vague or did not reach this case, or something they could not have
  known before the build, such as what a render showed.
- **Settle the rest yourself, without asking**, and tick each with
  where it was settled:
  - **Already decided**, in the conversation, the plan's `## Open
    questions` or an earlier `/g`: "Settled in discussion before the
    build". This covers a `### Your call` item that only records a
    decision the person made, such as wording they asked for.
  - **A technical call the person would not want to make**, such as
    which test cell a sample uses, or a test that is slow under load and
    left for CI: "My call, technical".
  - **Every `### Settled` item**, unless one rests on something the
    person never discussed, which then gets a question of its own.
  - **An item the person has since closed in the conversation**, such as
    a walk through step that showed it working: say how it was closed.

**Usually that leaves one or two questions, and sometimes none.** With
none, tick everything and go straight to the report.

For each item that is asked about:

- **One question for each item.** Ask about what the item does, in plain
  words, as "Ask through the question dialog" sets out: its section and
  unit are not part of the question. Offer two to four real options, the
  recommendation first: keeping it as built, and each change that would
  plainly settle it.
- **Never ask about a phase's steps.** A phase an earlier round added
  is work to do, ticked by the run that builds it.

### Write the answers into the Debrief

After each round, before asking the next:

- **Tick each item answered**, with the answer beside it and "Answered in
  `/g`" and the date, as an open question is ticked:

  ```markdown
  - [x] **A returned document keeps its old file name.** - The plan was
        silent. A new name would break the link in the reviewer's email.
        My reading. (Unit 2.) Kept as built. Answered in `/g`, 21
        December 2026.
  ```

- **A disagreement is ticked too, with "Change:", what to change and
  the phase that makes it.** The change becomes a new phase of the
  plan, never a list in the Debrief, so `/f` can build it as it built
  the rest. Add it after the last phase, before `## Human walk through`,
  written as `/p` writes a phase: a heading saying what it changes, a
  line naming the Debrief item it comes from, unticked steps, its tests
  and its `SAFETY.md` step. Changes to the same unit share a phase.
- **The phase says where it lands.** A change to what a unit already
  does says "Changes unit `n`": a unit is one commit, folded into,
  never added to, so `/f` lands it with `/arpd <n>`. Anything else says
  "A new unit", and `/f` lands it with `/crpd`.

  ```markdown
  - [x] **A returned document keeps its old file name.** - The plan was
        silent. My reading. (Unit 2.) Change: give it a new name, in
        Phase 5. Answered in `/g`, 21 December 2026.

  ## Phase 5: a returned document gets a new file name

  From the Debrief, 21 December 2026: "A returned document keeps its
  old file name". Changes unit 2.

  - [ ] Give a returned document a new file name, ...
  ```

- **Never delete an item or an answer.** The Debrief is the record of
  what the person checked, and it is published with the plan.
- **Leave the edit uncommitted.** The run that builds the first new
  phase lands it with that phase, or `/publish` folds it into the last
  unit.

### Finish the Debrief interview

When nothing is left to ask, report:

- **The plan**, as a link.
- **What was answered**, in a line, what was settled without asking,
  and what was changed in the Debrief.
- **Each new phase**, as a numbered list, each with what it changes
  and whether it changes a unit or adds one.
- **What to run next**: `/f` when a phase was added, which builds it
  and writes its own Debrief items, then `/g` again. Otherwise
  `/publish`, which can start only when every box in the Debrief and in
  every phase is ticked.
