# Working in Turva

This adds Mark's Turva-only rules to his general working instructions. Each
Turva worktree has a read-only copy in `.claude/rules/`, with no `paths:`,
so it always loads there. `just -g turva-link` makes the copy, and a
session-start hook refreshes it. Change this file, never the copy.

`AGENTS.md` is the authority on Turva: what it is, its safety invariants,
its layout, its commands and what needs approval. Where it and these rules
disagree, `AGENTS.md` wins, except where these rules are stricter, or
name an exception, as the test rule and the overnight rule do.

## For the shared skills

The shared skills, such as `/crpd` and `/f`, read this section for
what is particular to Turva.

- **Turva takes one pull request per piece of work**, not a stack. A
  piece of work, such as a plan, is one `feature/<topic>` branch and one
  pull request, and each unit of it is one commit on that branch, built
  with the `just unit-*` recipes. The reviewers test and merge the whole
  piece of work once. `landing-mode.sh` reads this bullet's words, so
  `/crpd`, `/arpd` and `/f` follow `branch-landing.md`. Quill Medical
  keeps its stacks.
- **Turva keeps each piece of work local until it is published**, so
  nobody sees it before Mark is ready. `/crpd`, `/arpd`, `/srpd` and `/f`
  commit, review and test each unit on this machine and push nothing,
  then `/publish` pushes the branch and opens its pull request ready for
  review. `landing-mode.sh` reads this bullet's words too, so they follow
  `local-landing.md` as well. There is no backup of unpublished work: it
  lives in its worktree until `/publish`.
- **The long notes are the plan's `## Debrief`**, its last section, with
  a tick box on every item, which `/g` goes through with Mark once the
  plan is built. Screenshots are committed as
  `plans/screenshots/<plan slug>-<description>.png`, which the
  `check-screenshot-size` hook allows up to 2048 KB. The posted
  description is the details-summary one `/pr-condense` sets out: an
  opener, the plan's link and one screenshot on show, with the reviewer
  summary folded beneath.
- **`/publish` runs the full gates first**: `./s/lint`, `./s/test` with
  the stack started by `./s/up -d`, and `./s/frontend`. CI sees the work
  only once it is published, so this is the one full run before it does.
- **The one description links the plan**, when there is one, pinned to
  the pull request's latest commit, never `blob/main`, and every run
  that pushes updates the link after it pushes.

- **Tests before a commit are targeted, not the whole gates.** Run the
  tests for what the unit changed and the code close to it: the test
  files beside each changed file, and the tests of what uses it. For
  example, `npx vitest run <paths>` for the frontend,
  `./s/test safety_file -k <name>` or `./s/test -k <name>` for Python.
  GitHub CI runs the full suites on every push and catches the rest, and
  the pre-commit hooks still run on each commit. While work is local,
  the full gates run once, at `/publish`. This overrides the full
  `./s/lint` and `./s/test` run that `AGENTS.md` lists under "Before
  Every Commit", for Mark's sessions: full local gates make building
  slow, and CI is the gate that must be green before merge. The Django
  tests still need the dev stack: start it with `./s/up -d` rather than
  skip them.
- **The commit message** adds a body when the why is not obvious from
  the subject.
- **`SAFETY.md` is mentioned only when it changed**, in the commit
  message and under the description's `### Your call`, naming the
  hazard. Mark assumes no change when none is mentioned. The one
  exception is the work `AGENTS.md` names, touching the risk matrix, the
  audit trail, permissions or AI-generated safety content: there it asks
  for the reason no change was needed, and that reason goes under
  `### Your call` too, because a Clinical Safety Officer judges it.
- **A gate that could not run** goes under the description's
  `### Open risks`.
- **No readability command**: the description is not scored.
- **No other repositories**: a repository argument is an error here.
- **The to-do list is `~/github/turva/local/todo.md`**, so
  `/close-issues` closes out the items a merged pull request fixed there
  as well as its issues, once Mark agrees each one.
- **`/f` marks the work as started**, before it builds anything, so
  Mark can see which session is doing what. Each issue the plan's
  overview says it fixes moves to **In progress** on its board, the
  delivery board or the public release board, unless it is there
  already or further on. The `todo.md` item the plan was written from
  moves under `## In progress`, between `## To do` and `## Done`, its
  line opening with the worktree's folder name, such as `turva-5: `.
- **A Clinical Safety Officer decides** any new or changed hazard in
  `SAFETY.md`, and any change to how risk level is derived from severity
  and likelihood. A plan records who decides them, not a value the run
  chooses.
- **Tests that need a service**: the Django tests need the dev stack
  running; the `safety_file` tests need only Git.
- **Showing Mark a worktree's app** is `just turva-open [path]`, run in
  that worktree. It opens Chrome on the remote desktop at
  `http://<worktree>.localhost:<port>`, never plain `localhost` or
  `127.0.0.1`: a browser keeps cookies per host name, not per port, so
  each worktree needs its own name to stay signed in beside the others.
  The first run in a worktree adds `.localhost` to its `app/.env` and
  recreates only its `web` container. **A page opens in a new tab of
  the Chrome window last used, never a new window**, whatever opens it.
  A Storybook story is `just turva-story <story id> [light|dark]`,
  which finds the worktree's own Storybook, whatever its port. To walk
  Mark through several stories one after another, use
  `just turva-story-here <story id> [light|dark]`, which opens each in
  the tab already showing rather than a new one.
- **Rendering a change** in a browser, for a review or a screenshot, is
  `just render`, run in the worktree, against that worktree's own
  stack. Each worktree publishes its own ports, so never assume 5173:
  - **Start it first**: `./s/up -d`, then `./s/seed-demo` if the demo
    safety file is missing.
  - **Pages**: the address is `http://localhost:<port>`, where
    `docker compose port frontend 5173` gives the port. Render with
    `just render --from frontend --out <a scratchpad folder>
    --scheme-storage mantine-color-scheme-value --setup
    ~/github/mark-house-style/projects/turva/render/sign-in.mjs
    --wait-for main <address>...`. The set-up signs in as the demo
    account, read from the worktree's own files. Pages render in light
    and dark: the app starts light, a person switches on the Settings
    page, and Mantine keeps the choice under that `localStorage` key.
  - **Components**: Storybook on `http://localhost:6006`, at
    `iframe.html?id=<story id>&viewMode=story`, rendered with
    `--scheme-global colorScheme`, which sets the theme global
    `frontend/.storybook/preview.tsx` reads. Storybook is not part of
    `./s/up`: when nothing answers on 6006, start it in the background
    with `npm run storybook` in `frontend/`, and leave it running.
    `index.json` there lists the story ids.
- **In-code documentation** covers `safety_file/`, `app/` and
  `frontend/src/`, and leaves Django migrations, the dependency locks and
  `specifications/archive/` alone. The docs site's Code Reference pages
  are built from the docstrings in `safety_file/`, in the Google style
  that `docs/mkdocs.yml` sets for mkdocstrings. Longer prose about a
  component goes in a sibling `.mdx` guide, as `.claude/rules/components.md`
  sets out.

## Plans

- **Plans live in `plans/` at the root**, with no index.
- **Irreversible, for the plans rule, also means** a change to who can
  edit a safety file, and a commit to a safety file's Git history. Name
  either in its step, so `/f` stops and asks before committing it.

## Git and pull requests

- **`AGENTS.md` asks agents to commit and push each finished parcel.** The
  general rule is stricter and wins: never commit or push unless asked.
- **`AGENTS.md` asks before any force-push. Running `/crpd`, `/arpd` or
  `/srpd` is that request**, named here as an exception: only to the run's
  own `feature/*` branch, and only through `just unit-submit`, which pushes
  with a lease and refuses to overwrite a push it has not seen. In one
  pull request per piece of work, every run after the first rewrites
  pushed commits, so without this every run would stop to ask. While work
  is local this applies only to a published branch, since an unpublished
  one has nothing on GitHub. Running `/publish` is the same request for
  its first push, through `just unit-publish`. Any other force-push still
  needs asking first.
- **`git stash` is allowed in Turva**, named here as an exception to the
  Never list in `branch-landing.md`. It is how uncommitted work that
  belongs to several units is set aside, so each part can be folded into
  its own unit with `just unit-amend`. The stash list is shared with every
  worktree and session, so never a bare `git stash`, `pop` or `drop`:
  - push with a unique message, `git stash push -u -m "<unique tag>"`,
    and note its SHA from `git stash list --format='%H %gs'`;
  - take files back from that SHA, with `git checkout <sha> -- <paths>`,
    and untracked ones from `<sha>^3`;
  - when every part is folded and the tree matches the stash, drop it by
    finding its `stash@{n}` from the tag again.
- **The one exception to "never record AI authorship" is an overnight run**,
  where `specifications/nightly-triage.md` asks for the model to be named in
  the pull request.

## Issues

- **Ask Mark where each thing found while working goes**: `todo.md` or
  a new issue. Never guess and never default to either, whether he means
  to do the work himself or it needs other developers' input. The list is
  `~/github/turva/local/todo.md`, in the main worktree's git-ignored
  `local/`, so every worktree reads and writes the same copy by that
  path. Give each item a tick box, a bold one-line statement, when and
  where it was found, what goes wrong and where in the code to look.
- **Nothing in `todo.md` goes into a commit, a pull request or an issue**
  unless Mark asks.
- **Every new issue goes on the turva-uk project board, in the `Triage`
  column.** A person decides priority, owner and timing there, so never put
  a new issue straight into a working column or set its priority.
- **Write an issue so someone who missed the conversation can pick it
  up**: the problem, why it matters, links to the code and specs, and a
  checklist of what done looks like. Link code with permalinks pinned to a
  commit, so the line numbers stay right.
- **Use sub-issues for the parts of a larger issue**, not just a mention
  in the text.
- **Assign an issue only to someone the person names**, and confirm their
  GitHub login rather than guessing it from a name.

## Tests

- **`./s/test` runs the Django suite in the `web` container**, so start the
  stack with `./s/up -d` and run it, without asking.
- **The `safety_file` suite runs on the host and needs `pytest`**, from
  `.venv` or the system Python. If it is missing, say so rather than
  installing it.

## Code

- **The frontend's TypeScript is `strict`.**
- **The code does not sell anything.** Whether Turva charges for something,
  and how, is a business matter that can change without the code changing.
  Code, comments, error messages and test names describe the mechanism, such
  as who may do what, never the commerce.

## Commands

- **Use the `./s/` scripts and the `just` recipes.** Each knows which
  container to run in and what it needs.

## Quill Medical stays out of what Turva publishes

- **Never name Quill Medical, or cite it as evidence, in anything that
  lands in Turva**: code, comments, config, scripts, tests, docs, plans,
  commit messages and pull request descriptions. Give the reason in
  Turva's own terms: "a config with no rules passes every commit", not
  "Quill's config passed every commit".
- **Describe ported work by what it does, not where it came from.** Not
  "ported from Quill's `check-home-details.sh`", and not "as Quill does".
- **Leave what Turva already says about Quill alone**:
  `specifications/quill-port.md`, the ADRs and `SAFETY.md` that link to
  it, and the attribution the port decisions require. They record the
  port itself, which is a different thing from citing Quill as proof.
- **Talking with Mark about Quill is fine.** The rule covers only what
  lands in the repository or on its pull requests.

## Local-only material

- **`.private/` is git-ignored and holds local-only work**: decks, reports,
  notes and private plans. Read it only when asked, and never copy its
  contents into a commit, a pull request, a docs page or a comment.
