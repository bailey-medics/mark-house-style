# Worktrees for builds

Scripts that find a worktree nobody is using, and reserve it, so that a
build can be handed to it without getting in anybody's way.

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
for tmux and the process list.
