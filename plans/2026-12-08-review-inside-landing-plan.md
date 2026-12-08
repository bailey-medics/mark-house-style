# Review inside landing plan

`/r` finds the edge-case bugs a diff review misses, but only when a person
remembers to run it, or when a plan carries a review step for each phase.
Most units land through `/crpd` and `/arpd` without it. The checks Mark
values most, looking at the change in a real browser at a phone's width,
in both colour schemes and with the keyboard alone, are the ones most
often skipped. A throwaway worktree with a second Claude session was
considered and turned down: a second checkout of the same branch, a
second dev stack and a hand-over between sessions are too many places to
fail.

So `/crpd` and `/arpd`, in every repository and in both landing modes,
review the unit themselves as `/r fix` does, in the same worktree, before
anything is pushed. Confirmed findings are fixed with a failing test
first and become part of the unit. Anything a person must decide, and
anything still unfixed after two attempts, goes in the unit's
`### Decisions to check` and never stops the run. The browser check uses
one shared render tool, so it is the same every time, and a unit that
changes what a person sees but could not be rendered stops the run
before anything is pushed, and is reported as a failure, never as
`Done.`.

## Open questions

- [x] **Where does Quill Medical's render line go?** Quill's "For the
      shared skills" section is in Quill's own `CLAUDE.md`, which lands
      through a stacked pull request, so this plan cannot change it: `/f`
      stops on a plan that lands in two repositories two ways. Until Quill
      has the line, every Quill unit that changes what a person sees would
      be reported as a failure, because nothing names how to render it.
      Recommended: one Quill unit by `/crpd`, straight after this plan,
      adding the line and how its teaching repositories render, and this
      plan's Phase 3 says the failure rule holds only where the section
      names a render command, until then reporting "Not checked: no
      render command yet". The other choice is to fail Quill units from
      the start, which makes that Quill unit urgent. - "Not checked"
      until Quill names its command: the description says "Not checked:
      no render command yet" and the run can still finish with `Done.`.
      One Quill `/crpd` after this plan adds the command, for the app and
      its teaching repositories, and from then a failed render is a
      failure there too. Answered in `/g`, 8 December 2026.
- [x] **In an `/f` run, what happens when the browser check cannot run?**
      The review starts the dev stack first, as the tests rule already
      says, so this is the case where it still fails: the stack will not
      start, sign-in fails, or the page errors before it draws.
      Recommended: the unit still lands, with the failure at the top of
      its section, and `/f` stops there, as it does for a test that could
      not run, so the night does not stack more units on a change nobody
      has seen. The other choice is to land, note it, and carry on,
      leaving a list of unseen units for the morning. - Fail loudly, and
      leave the unit uncommitted: nothing unseen reaches GitHub. `/f`
      stops, and the failure opens its reply. Because the review runs
      before the commit, the same holds when a person runs `/crpd`; in
      `/arpd`, which reviews after its local amend, the run stops before
      the push. Answered in `/g`, 8 December 2026.
- [x] **Does the review fix what it confirms, or only report it?** - It
      fixes it: a failing test first, then the fix, landing in the same
      unit and listed under `### Decisions to check` with the test that
      proves it. Anything that needs Mark's decision is only reported.
      Answered in `/g`, 8 December 2026.
- [x] **When a story must be rendered and Storybook is not running, what
      happens?** - The review starts it in the background and leaves it
      running, so the next unit in an `/f` run renders at once. Mark stops
      it when he likes. Answered in `/g`, 8 December 2026.

## Phase 1: A shared render tool

- [x] Add `scripts/render/render.mjs`, a Playwright script that renders
      pages and stories for review and for screenshots. It loads
      Playwright from the target repository's own install, with
      `createRequire` from a folder it is given (`--from frontend`), so
      mark-house-style adds no dependency and each repository renders with
      the Playwright version its own tests use. It fails, saying so, when
      Playwright cannot be found there; it never falls back to another
      copy. Turva has `playwright` 1.64.1 in `frontend/`, and Chromium is
      in `~/.cache/ms-playwright`.
- [x] Give it the views `/r` asks for, each a flag with these defaults:
      widths 320, 390, 768 and 1440; `--schemes light,dark`; 200% zoom,
      drawn as 1280 pixels at 200%, that is 640 wide at twice the pixel
      density, the way a browser zooms; and reduced motion through Playwright's
      `reducedMotion`. A colour scheme is set the way the repository's
      section names: the browser's preference, or a value written to
      `localStorage` before the page loads, as Mantine keeps it.
- [x] Grow the window to the page's own height before each screenshot,
      never `fullPage`, so a footer pinned to the bottom of the window
      sits at the bottom of the picture. This replaces the one-off
      cropping scripts that screenshots have needed so far.
- [x] Check each view for what can be measured rather than looked at, and
      write it to a `report.md` beside the pictures: sideways overflow
      (`scrollWidth` wider than the window), console errors and failed
      requests, and a keyboard pass that presses Tab up to a limit and
      lists each stop's role, accessible name and whether its focus can
      be seen. A stop on `body` before the end, or two stops on the same
      element, is flagged. These are findings for the review to read, not
      a verdict: the pictures are still looked at.
- [x] Sign in through a set-up module the repository's section names
      (`--setup <file>`), exporting `async (page, baseUrl) => {}`, so the
      script knows nothing about any one app's sign-in.
- [x] Add `just/render.just`, imported by `just/justfile`, with
      `render` (`rn`) passing its arguments through positionally, as the
      unit recipes do, and `render-test`. Output goes to the folder given
      with `--out`, which is required: the caller names a folder outside
      the repository, such as its scratchpad, and the tool refuses one
      inside the repository it renders.
- [x] Test it with `node --test` in `scripts/render/tests/`, against small
      HTML pages served from a temporary folder: one that overflows at
      320, one with a focus outline removed, one that logs an error, and
      one with a pinned footer, each proving its check fails on it.
      `render-test` takes the Playwright folder from
      `RENDER_PLAYWRIGHT_FROM` and fails, rather than skipping, when it is
      not set, so a missing browser never reports green. In this run,
      point it at the main Turva checkout's `frontend/`, which has
      Playwright installed. Done on 8 December 2026: 23 tests, all passing against `~/github/turva/frontend`. The keyboard pass runs after each picture, so no picture shows a focused control, and the report is written as `report.json` as well, which the tests read.
- [x] Add the tool to `README.md`. Nothing calls it yet, so this phase is
      safe on `main` alone.

## Phase 2: How Turva renders

- [x] Add a set-up module for Turva at
      `projects/turva/render/sign-in.mjs`, signing in as the demo account
      that `./s/seed-demo` creates, with the password from
      `TURVA_DEMO_PASSWORD` or the development default the seeding step
      uses. That default is `DEFAULT_PASSWORD` in
      `app/safetyfiles/management/commands/seed_demo.py`, and the account's
      email is the demo safety file's Clinical Safety Officer in the same
      command. Read both from there at run time rather than writing them
      down twice: if either cannot be found, the module fails with the
      reason.
- [x] Add a "Rendering a change" bullet to the "For the shared skills"
      section of `projects/turva/rules/turva.md`. It names the commands:
      `./s/up -d` and `./s/seed-demo` first, then `just render` against
      `http://localhost:5173` with `--from frontend` and the set-up module
      for pages, and against Storybook on `http://localhost:6006` for
      components, as `iframe.html?id=<story id>`. Storybook is not part
      of `./s/up`: when nothing answers on 6006, start it in the
      background with `frontend/package.json`'s `storybook` script and
      leave it running, as the open questions settled. It says how each
      takes a colour scheme. Pages render in both: the app starts light
      (`defaultColorScheme="light"` in `frontend/src/main.tsx`) and a
      person switches on the Settings page (`SettingsPage.tsx`), which
      Mantine keeps in `localStorage`, so the tool writes Mantine's value
      there before the page loads. Stories render in both through
      Storybook's own `colorScheme` global, given in the address as
      `&globals=colorScheme:dark`, as `frontend/.storybook/preview.tsx`
      reads it. Mantine's default storage key for the pages is
      `mantine-color-scheme-value`, since `main.tsx` sets no
      `colorSchemeManager`. Screenshots in a description stay light only for pages,
      as now: that is a choice about what reviewers read, not a limit on
      what the review checks.
- [x] Try the line for real in a Turva worktree: render one page from the
      demo safety file in both schemes and one story, and keep the pictures and
      `report.md` out of the repository. Fix the tool, not the line, if
      either fails. Write in the step what was rendered. Done on 8 December 2026, in the `turva` worktree, whose stack publishes 5173; `turva-2` and `turva-4` publish 5193 and 5213, so the rules line looks the port up rather than naming it. Rendered `/safety-files/demo-bp-at-home` and `/safety-files` in light and dark at every width, signed in as the demo account, and the `button-action-card-button--default` story in both schemes. The first run reported every view's first API request as failed with `ERR_ABORTED`: the app cancels its first fetch and asks again, as React's strict mode does. The tool now reports a cancelled request only when that address is never answered, with a failing test first for each case. The second run had no findings. The pictures showed one thing no measurement caught: at 390 wide, the label of "Download draft safety file (PDF)" is cut off inside its button, a Turva bug reported in the run's report rather than fixed here.
- [x] Update the screenshot advice in `claude/skills/branch-landing.md`
      and `claude/skills/landing.md` to take pictures with the
      repository's render command where it has one.

## Phase 3: `/crpd` reviews the unit before committing it

- [x] Add "Review the unit" to `claude/skills/landing.md`, shared by both
      skills and both modes. It says to read `/r`'s instructions with
      `readlink -f ~/.claude/skills/r/SKILL.md` and follow steps 2 to 7
      as `/r fix` does, on the scope the calling skill gives, with these
      differences:

      - **Rendering is compulsory where the unit changes what a person
        sees.** Use the render command the repository's section names,
        after starting what it needs. If it still cannot render, the run
        stops before anything is pushed, and its reply opens with the
        failure: what would not render and what it said. In `/crpd` that
        is before the commit, so the unit stays uncommitted in the
        worktree. Where the section names no render command yet, write
        "Not checked: no render command yet" in the unit's `### Risks`
        instead, and carry on, as the open questions settled.
      - **Findings never stop the run.** A fixed one becomes a bullet
        under `### Decisions to check`, naming the test that proves it.
        A Question becomes a question there. A Likely or Confirmed one
        still failing after two attempts is put back as it was and
        recorded as "Not fixed", with what would show it.
      - **The report is the description**, not a reply in the chat: the
        findings go in the unit's section, and what could not be checked
        goes in its `### Risks`.
      - **A fix is part of the unit.** It is made before the unit's
        commit and lands with it.
- [x] Reconcile "Run the tests" and "Stopping" in `landing.md` with it: a
      test that fails before the review starts still stops the run, as
      now, while a test the review writes to prove a finding is expected
      to fail first and is the review working.
- [x] Reconcile "Do not judge the work. Commit it." in
      `claude/skills/crpd/SKILL.md`: the review is a fixed list run on
      every unit, not a judgement on whether the unit should land, and a
      finding never decides that.
- [x] Add the review to `/crpd` as a step before the commit, in both the
      stack steps and "In branch mode", with the scope "the uncommitted
      work alone": `git diff`, `git diff --cached` and every untracked
      file, not the branch below it. Then the targeted tests run as now,
      over the unit with its fixes in.
- [x] Teach `/r` that scope, in its step 1: when a landing skill calls it,
      the unit is whatever that skill names, and its report goes where
      that skill says.
- [x] Add to `/crpd`'s `allowed-tools` what the review needs: `just
      render`, `just -g render`, and the targeted test commands the
      repository sections name. Done on 8 December 2026. The review sits at the end of `/crpd`'s step 1 on a stack and step 2 in branch mode, not as a step of its own, so the step numbers that `/arpd` and the branch steps point to stay the same. Besides the findings, one bullet in the unit's risks says what was rendered, so a reviewer knows the pages were looked at. `/r`'s rule that it never commits now says a landing skill's own rules hold when it follows these steps. `allowed-tools` gains `docker compose port`, `./s/up`, `./s/seed-demo` and the targeted test commands of Turva and Quill Medical.

## Phase 4: `/arpd` reviews the amended unit before pushing

- [x] Add the review to `/arpd` after the amend and before the push, in
      both modes, with the whole unit as its scope, because an amend can
      break the parts of the unit it did not touch: on a stack, the home
      branch's own patch from `just stack-files p`; in branch mode, `just
      unit-files <n> p`.
- [x] Fold the review's fixes into the same unit before pushing: `just stu`
      on a stack, which also rebases the branches above, and `just
      unit-amend <n>` in branch mode, which replays the units above. A
      conflict in that replay is settled as the amend's own conflicts are.
- [x] Rewrite only that unit's `### Decisions to check`, keeping its
      earlier findings that still hold and removing those the amend made
      untrue.
- [x] Stop before the push when the render fails, as "Review the unit"
      says, and say in the reply that the amend is in place locally and
      nothing was pushed, so the person can fix the cause and run `/arpd`
      again, or undo the amend.
- [x] Add `just render` and `just -g render` to `/arpd`'s
      `allowed-tools`. Done on 8 December 2026. A rerun after a failed render would have found a clean tree and stopped, so `/arpd`'s first step now carries on from the review when the tree is clean but the branch differs from its copy on GitHub, and `just unit-log` warns in that case, with three `bats` tests, one failing first. That replaces "undo the amend": running `/arpd` again, once the cause is fixed, reviews and pushes it.

## Phase 5: `/f`, `/r` and the plans rely on it

- [x] Say in `claude/skills/f/SKILL.md` that `/crpd` and `/arpd` review
      every unit, so `/f` runs no review of its own. A plan that still has
      a "review this phase as `/r fix` does" step is ticked by `/f` once
      `/crpd` has landed the phase, with a note that the landing's review
      covered it, so older plans run without reviewing each unit twice.
- [x] Write the second open question's answer into `/f`'s "Stopping": a
      browser check that could not run stops the run with the unit left
      uncommitted, and the report opens with it, above the units that
      did land.
- [x] Say in `/r`'s opening that `/crpd` and `/arpd` now run it on every
      unit, so a person runs it by hand to look again, or on a branch that
      landed another way.
- [x] Update `README.md`'s account of `/crpd`, `/arpd` and `/r`. Done on 8 December 2026. `/cp` does not review, so in a main run, like this plan's own, a plan's review step is still followed as written; only `/crpd` and `/arpd` replace it.

## Decisions

- **One worktree, not a throwaway one.** A second session reviewing in its
  own worktree would need the branch checked out twice, which Git will not
  do, a second dev stack, and a way to bring the main checkout level with
  what the reviewer pushed. Each is a place for the run to fail. In one
  worktree the review is just more steps before the push.
- **`/crpd` reviews before committing, `/arpd` after amending.** Before
  the commit, the uncommitted work is exactly the unit, so its fixes are
  simply part of it, with no amend. In `/arpd` the work is being folded
  into a unit already landed, so only the amended unit as a whole shows
  what the amend broke.
- **Every repository and both modes**, at Mark's choice: the review is
  about the unit, not about how it lands.
- **A finding never stops the run.** An unattended `/f` would otherwise
  wait all night on a question. Questions and unfixed findings go where
  the reviewer reads, in the unit's section, and the person decides there.
- **A browser check that could not run stops the run before the push**,
  because Mark ranks it the most important check, and a review that
  quietly skipped it would read as one that passed. Stopping before the
  push keeps anything unseen off GitHub, at the cost of an `/f` run
  ending early.
- **Plans stop carrying a review step per phase.** It came from a saved
  note asking for it on two Turva plans. With the review inside the
  landing, a plan step would only repeat it.
