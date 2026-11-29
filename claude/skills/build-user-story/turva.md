# Building a user story in Turva

`/build-user-story` follows this file for a build in Turva. A build shows
an idea in Storybook for people to react to. It never ships one: the app's
routes, its API and its existing views stay as they are.

Read these first. They apply to everything a build writes:

- **`AGENTS.md`** in the worktree, and what it says to read.
- **`.claude/rules/components.md` and `.claude/rules/pages.md`**. Follow
  the components rule in `frontend/src/stories/user-stories/` too, though
  it does not load there by itself.

## What you may change

Only files under `frontend/`:

- **`src/stories/user-stories/`** - the steps, their stories and any new
  view. The app never imports anything from here.
- **`src/components/`** - a new component, or an optional prop on an
  existing one. `icons/appIcons.ts` may gain an icon.
- **`.storybook/`, `package.json` and `package-lock.json`** - only for
  what "What Storybook needs first" lists.
- **`src/test/` and the tests beside what you change** - new sample data
  and new tests. Never change what an existing test expects.

If a step seems to need anything else, leave that part out and report it.

## Choosing what each step shows

Search before making anything: `src/pages/`, `src/components/`, and every
`*.stories.tsx` and `.mdx` guide. Then use the first of these that fits:

1. **An existing view, unchanged.** Render the page itself, with its data
   from `mockApi`.
2. **A new view made from existing components**, in
   `src/stories/user-stories/`.
3. **A new component made from the base ones**, in its own folder in
   `src/components/`, with its stories and tests beside it.

**Where an existing component nearly fits, choose between a new component
and an optional prop on that one**, and give the reason in the report.
Leaving the prop out must change nothing: the component's existing tests
must pass unchanged, and new tests cover the prop.

**Where the rules say to ask a human, do not build that part.** Nobody is
there to ask. That includes new typography, and a component with nothing
to compose it from. Leave it out, say so in the step's caption, and
report it.

Keep a list as you go: what was reused, what is new, and why.

## What Storybook needs first

Look at what `origin/main` already has, and use it. Add only what is
missing, with tests. **Until a build that adds these is merged, the next
one has to add them too**, since each starts from `main`. When a build
adds any, its report says so and names them, so Mark can land one build
and rebuild or adapt the other.

### The step screens

`UserStoryNavigation`, `UserStoryStep` and `stepStory.tsx` go in
`src/stories/user-stories/`, with their styles, and with stories and tests
for both components. The pattern is in Mark's local `turva-port-quill`
checkout. Read it from the commit, whatever is checked out there, and
change nothing in it:

```bash
git -C ~/github/turva-port-quill ls-tree -r --name-only 42cbb133 frontend/src/stories/user-stories
git -C ~/github/turva-port-quill show 42cbb133:frontend/src/stories/user-stories/stepStory.tsx
```

Commit `7f02623e` is where the panel began. **Never name that repository,
its commits or where the code came from in Turva**: describe it by what it
does.

- **Keep** the step number, title, caption, back and forward, and the
  panel's note that it is not part of the final app. Back is disabled on
  the first step, and forward on the last.
- **Show the view itself, working, in place of the step's `image`.** A
  step gives a function that returns the view, such as `view: () =>
  <ExamplePage />`. It also gives the `mockApi`, `mockUser`, `routerPath`
  and `routePattern` the view needs, if any. `stepStory` puts those in the
  story's parameters.
- **Keep the room at the foot of the step**, so the panel never hides the
  end of the view.
- **Leave out** the Playwright set-up, the pictures, and the tests that
  look for them.
- **Adapt imports to what Turva has.** Register the right arrow icon in
  `appIcons.ts` if it is missing, as the components rule says.
- **Add `@storybook/addon-links`**, and register it in
  `.storybook/main.ts`. Pin it exactly, to the version of
  `@storybook/react-vite` in `package.json`, with `npm install
  --save-dev --save-exact`. Check that nothing else in the lock file
  changed version.

### A story's own API data

`.storybook/preview.tsx` answers the session, and gives a 404 for anything
else under `/api/`. Add a typed `parameters.mockApi`, a list of `method`,
`path` and `response`. It is set for each story, as `mockUser` is.

- **Match the method and the whole path exactly**, query string included.
- **Anything not listed is still a 404**, never a real request.
- **One story's data never reaches another.** Clear it for every story,
  including one that sets none. Several stories on one docs page share a
  single `fetch`, so `stepStory` sets `parameters.docs.story.inline` to
  `false`, which gives each its own frame. A story with `mockApi` that
  does not use `stepStory` sets it too.
- **Put the matching in a file of its own**, so unit tests cover a match,
  a wrong method, a wrong path, a different query string, nothing listed,
  and one story's list followed by a story with none.

### A page's address

The preview's one route is `*`, so a page that takes a slug from its
address gets none. Add `parameters.routePattern`, beside `routerPath`. It
is `*` unless a story sets it. Test that a page gets its slug.

### Sample data

Use `src/test/safetyFile.ts` where it fits, and make up the rest. Each
made-up file, person and organisation is plainly fictional, and owes
nothing to the story beyond how the work is done. A risk level comes only
from `samplePreview` or the sample data's own copy of the matrix: never
write one by hand, and never work one out in a component.

## Anything new must be easy to see

Every step that uses a new component, or a new prop on an existing one,
names it in a footnote, in exactly these words:

- `New component, needs sign-off: <name>`
- `New prop, needs sign-off: <component>.<prop>`

- **A step lists them in a typed field**, such as `needsSignOff:
  readonly SignOff[]`. `SignOff` is either a new component, with its
  name, or a new prop, with its component and its name.
- **`UserStoryStep` shows them under the view as text**, through
  `StoryNote`, and never by colour alone. Test that both kinds show, and
  that a step with nothing new shows none.
- **The component's own stories say the same**, in a `StoryNote`. For a
  new prop, that goes in a new story that shows the prop.
- **A component used inside another counts.** If a step's view uses a
  component that itself uses something new, the step names that too.
- **The report lists them all.**

Only a person signs one off, and only then are its notes removed. **A
build never removes one**, including one left by an earlier build. A new
component or prop must be signed off before it is merged to `main`. That
is Mark's decision, and it may never happen.

The step screens, `mockApi` and `routePattern` are for Storybook only, so
they need no footnote. The report still lists any the build adds.

**A component for a feature Turva's API lacks** also takes the
`aheadOfTheApi` decorator, as the components rule says.

## Writing the story

- **One `UsersStories/` entry for each user story** in the private story,
  named for the role and what they do: "UsersStories/CSO adding a
  hazard". Use a role, never a name.
- **Its steps go in a file of their own**, such as `csoAddsAHazard.ts`,
  or `.tsx` when it holds views. The story file beside it has one export
  for each step, `Step01` to the last, each named for its step:
  "1. The safety file".
- **The steps are the ideal way of working, in order.** Each view works
  as far as Storybook allows: fields can be filled in and buttons
  respond. Moving to the next step is always the panel's job.
- **A step the app cannot do yet says so in its caption.**
- **A caption says what is happening, in plain words**, with no quotes.

Test each story: its exports run from `Step01` to the last with none
missing, each is named for its step, and back and forward link to the
steps either side.

## Safety

If a step touches the risk matrix, the audit trail, permissions or
AI-written safety content, follow the `SAFETY.md` rule in `AGENTS.md`.
`SAFETY.md` is outside what a build may change, and a Clinical Safety
Officer decides any new or changed hazard. So the report says either why
no change is needed, or what that person needs to decide. If the code
would be wrong without that change, leave that part out.

## Checks

A build is finished only when all of these pass, run from the worktree:

1. **`./s/frontend`** - types, lint, format, unit tests and both builds.
2. **`npm run test-storybook:ci`**, from `frontend/` - every story with
   its accessibility check, in light and dark.
3. **`./s/lint`** - the rest of what CI checks.

Then run `git status --short`, and check that every changed file is one
"What you may change" allows. `./s/frontend` and `./s/lint` may raise
numbers in `s/floors/minimums`, as there is more to check. That is the one
change outside `frontend/` to keep, and none of those numbers may go down.

Never weaken a test, or switch off an accessibility rule, to get a pass.
After two real attempts, report the failure as it is. If a check cannot
run, for want of a browser or anything else, say which and why: that is
not a pass. Install nothing on the machine itself to get round it.
