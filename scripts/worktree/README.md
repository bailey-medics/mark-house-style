# Worktrees for builds

Scripts that find a worktree nobody is using, or make one, then start a
build in it without getting in anybody's way.

## Finding a free worktree

```bash
scripts/worktree/worktrees.py free ~/github/turva
```

This fetches, reserves the first free numbered worktree, such as `turva-3`,
and prints it with its reservation. It says why each other one it looked at
is in use. The main checkout never counts.

A worktree is free only when all of these are true:

- **Nothing in it is changed or untracked.** Files git ignores do not count.
- **`HEAD` is already in `origin/main`.** A squash-merged branch counts as
  in use.
- **No git operation is under way**, such as a rebase.
- **Nobody has reserved it.**
- **Nobody is using Claude in it.** Either no Claude is running anywhere
  inside it, VS Code included, or there is only the one in its own tmux
  session, its chat is empty and nothing is typed at its prompt.

Anything that cannot be read counts as in use.

## Making a new one

```bash
just -g worktree-new ~/github/turva
```

This makes the next numbered worktree from the main checkout, reserves it,
and prints both as `free` does.

- **A repository's own command is used where it has one**: an executable
  `scripts/worktree.sh`, as in Juttu, or a `worktree-create` recipe, as in
  Quill Medical. It is given a branch named `feature/build-<reservation>`.
- **Any other repository gets the lowest free number from 2**, detached at
  `origin/main`. `SET_UP` in `new_worktree.py` says what is run there next.
  Turva gets its links and its frontend packages.
- **`.env`, `app/.env` and `.claude/settings.json` are copied** from the
  main checkout where it has them and the new one does not. Nothing in them
  is printed, and none is copied unless git ignores them all.
- **Nothing limits how many are made, and nothing is ever deleted.** If a
  step fails, it says what was left behind and keeps it reserved.

## Starting a build

```bash
scripts/worktree/start_build.py <main checkout> <worktree> <reservation> <build id>
```

This checks the worktree again, moves it to `origin/main`, and types
`/build-user-story <build id>` into an empty Claude chat there. With no
Claude running it starts one, always with a new chat. It presses Enter only
if the prompt then holds exactly that.

It prints what happened as JSON:

- **`started`** - Claude has taken the message.
- **`failed`** or **`in-use`** - nothing was sent.
- **`waiting`** - nothing was sent, and a banner says a person is needed.
  Its text may still be at the prompt.
- **`unsure`** - it was sent, but not seen to start. There is a banner too.
  Look before sending it again.

**Claude may ask whether to trust the folder.** That is accepted only when
`new_worktree.py` made the worktree for this reservation and checkout, and
the question names that exact folder. "Yes" must be seen to be chosen
before Enter is pressed. Any other question is left for a person, and
Claude's own settings are never edited. Both screens were read in Claude
Code 2.1.332. If a later version changes them, builds wait.

## Checking a build

`read_build.py <build id>` is what `/build-user-story` runs first. It
checks that the record Kaiku wrote, in `~/.local/state/kaiku/builds/`,
matches this worktree, its repository and its reservation. Then it prints
where the story and the guide are, and nothing from the story.

## Reservations

A reservation is never taken over, however old it is, since its build may
still be running.

- **`worktrees.py list`** shows them all.
- **`worktrees.py release <id>`** gives one back. Check nothing is running
  there first.
- **`worktrees.py check <worktree>`** says why a worktree is in use, and
  changes nothing.

## How it knows a chat is empty

`claude/hooks/chat-state.py` runs when a chat starts and on every message.
For each Claude process it records `empty` or `used` with the chat's id,
and never any words. `install.sh` adds it for every repository.

- **A chat is empty after a fresh start or `/clear`.** A resumed, forked or
  compacted chat is used, and so is one that has had any message.
- **A used chat never goes back to empty.** Only `/clear` or a restart
  makes a new one.
- **A Claude with nothing recorded counts as used.** Restart one that was
  already running when the hook was added.

Everything is kept in `~/.local/state/mark-house-style/`.

## Tests

`just -g worktree-test` runs them, with made-up repositories and stand-ins
for tmux, Claude, the set-up commands and the process list.
