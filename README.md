# mark-house-style

Mark's own set-up for coding agents: working instructions, skills, rules,
hooks, just recipes and helper scripts. It is cloned once and linked into the
home folder, so it applies in every repository and every worktree, with no
copies to keep in step.

## Install

```bash
git clone https://github.com/bailey-medics/mark-house-style.git ~/github/mark-house-style
~/github/mark-house-style/scripts/install.sh
```

The install script links:

- **`~/.claude/CLAUDE.md`** to `claude/CLAUDE.md`, the general working
  instructions.
- **`~/.claude/rules`** to `claude/rules`, the path-scoped rules.
- **Each skill** into `~/.claude/skills/`, one by one.
- **`~/.config/just/justfile`** to `just/justfile`, the personal recipes.

It also adds a session-start hook that pulls this repository, hooks that
record whether each Claude's chat is empty (never what it says; see
`scripts/worktree/README.md`), and ignores `CLAUDE.local.md` everywhere. It is safe to run again.

The personal recipes run as plain `just <recipe>` in any repository whose
justfile loads them with one line:

```just
import? '~/.config/just/justfile'
```

Elsewhere, run them with `just -g <recipe>`. The install script takes out
the old `t` and `jg` shell aliases for `just -g`; a shell already open
keeps knowing `t` until it starts again, or until `unalias t`.

## In a Turva checkout or worktree

```bash
just -g turva-link
```

That copies the Turva rules in `projects/turva/rules/` into `.claude/rules`,
read-only, adds a session-start hook that refreshes the copies,
writes a git-ignored `CLAUDE.local.md` importing Turva's `AGENTS.md`, and
puts the tab-topic and notification hooks, pointed at the scripts here, in
`.claude/settings.local.json`. Turva commits its own `.claude/settings.json`,
so nothing personal goes there: an older worktree's untracked copy is moved
into `settings.local.json` the first time this runs.

## Layout

- **`claude/`** - what Claude Code reads in every repository.
- **`projects/`** - additions for one repository, such as `projects/turva/`.
- **`just/justfile`** - personal recipes; each runs in the repository it is
  called from. Topics another repository may want, the banners and the
  remote desktop, rendering for review, the tmux sessions, stacked pull
  requests, unit branches and the update checks, are in files of their
  own: `just/banners.just`, `just/remote-desktop.just`,
  `just/render.just`, `just/session.just`, `just/stack.just`,
  `just/unit.just` and `just/updates.just`. The main justfile loads them.
  `just/unit.just` is the stack recipes' sibling, for a repository that
  does not stack: a piece of work is one `feature/<topic>` branch with one
  commit per unit and one pull request. `just -g unit-help` lists its
  recipes, and `just -g unit-test` runs their tests.
  `just/render.just` draws pages and stories in a real browser for a
  review: `just render --from frontend --out <folder> <address>` renders
  each address at 320, 390, 768 and 1440 wide, in light and dark, and at
  200% zoom, then writes the pictures and a `report.md` of sideways
  overflow, console errors, failed requests and a keyboard pass. It uses
  the repository's own Playwright, and `just -g render-test` runs its
  tests with `RENDER_PLAYWRIGHT_FROM` naming where Playwright is.
  A repository usually loads the whole global justfile with one `import?`
  line; one whose own recipes clash, such as Quill Medical's, loads just
  the files it needs instead.
- **`scripts/`** - the helper scripts the recipes and hooks call, with their
  tests.
- **`vscode/`** - VS Code extensions of Mark's own. `vscode/checkout-name/`
  shows a short name for each checkout, such as `Quill-2`, in the title
  bar, and opens Claude and tmux terminals with the project's banner icon
  on their tabs; `just -g checkout-name-install` installs it.
- **`plans/`** - plans for this repository.

## Remote desktop

A Linux dev box can show its desktop two ways, and `just -g rdp` switches between
them or turns both off. Only one runs at a time, because both start XFCE for
the same user. Nothing starts at boot, so after a restart both are off, and
whichever is on turns itself off after `AUTO_OFF_HOURS` with no key press
or mouse movement in the desktop, 12 unless the settings file says
otherwise. Switching on again restarts that clock. A desktop in use stays
on: when the clock runs out it waits for the time that is left since the
last use. A long job nobody touches counts as unused.

- **`just -g rdp`** - Chrome Remote Desktop, the default. It works in a browser through
  most filters, but gives one window, so two screens means stretching it.
- **`just -g rdp windows`** - RDP through a Microsoft dev tunnel, with true full
  screen on each display in Windows App. On the Mac, run
  `~/bin/devtunnel connect <tunnel>` and leave it open, then connect Windows
  App to `localhost:3389`. The switch prints the command with the name filled
  in.
- **`just -g rdp off`** - stop both, so no remote desktop is reachable. The RDP
  desktop stays open on the box, and the automatic off does this. Use VS
  Code's tunnel or Tailscale to get back in and turn one on.
- **`just -g rdp kill`** - stop every remote desktop process, closing the RDP
  desktop and stopping the RDP server too, to free their memory. Anything
  unsaved in either desktop is lost. VS Code's tunnel, Tailscale and SSH are
  left running.
- **`just -g rdp status`** - which one is running.

Set it up once with `just -g rdi`, and again after the switch changes. It installs
the switch owned by root, lets your account run its five modes through sudo
with no password, and installs the tunnel host as a user service. The tunnel's name goes in
`~/.config/remote-desktop/config`, outside this repository; see
`scripts/remote-desktop/config.example`. `just -g rdtune 10000 30` sets RDP's video
cap per screen and frame rate, and `just -g rdt` runs the tests.

## Update checks

A machine that updates itself can still leave an update behind: one whose
maker asks for something the machine does not have is refused every week,
and nothing says so. `scripts/updates/` reports those, and a check that has
stopped running, on the Mac's screen.

- **`just -g upi`** - install it on this machine. Run it once on the server
  and once on the Mac. It needs no root.
- **On the server**, a line in your own crontab runs the check on Mondays at
  06:00. The server installs its own updates; the check tries each one
  still waiting in a dry run, and records the ones the package tool
  refuses, with its reason. It also records a weekly full upgrade that has
  not run for over a week. Whenever it finds a problem, it offers one
  banner in the banner queue, every week until the problem is fixed. The
  banner reaches the Mac through the banner
  relay with no SSH. A banner waits only five minutes, which is why the
  check runs at an hour when a window is likely to be connected. Each new
  terminal on the server also shows a line for as long as a problem lasts.
- **On the Mac**, a launchd agent runs every day at 04:30, or on waking. On
  a Monday, or when the last upgrade is over a week old, it runs
  `brew upgrade` and records what is still out of date. Every day it
  fetches the server's status over SSH, when the settings file names a
  server. Leave the server out where SSH is blocked: the server's own
  banner then tells the Mac.
- **The banner** on the Mac is a macOS notification after an upgrade, and
  whenever the Mac's problems change, plus a line in each new terminal for
  as long as a problem lasts. When both machines are well, neither shows.
  Both machines' banners come from the Updates notifier, built by
  `just -g rfb`, so System Settings, Notifications can set Updates alone
  to stay on screen until dismissed.
- **`just -g ups`** - show the problems now. **`just -g upn`** - run the
  check now, which on the Mac upgrades first.

The Mac learns which server to watch from
`~/.config/updates-check/config`, outside this repository; see
`scripts/updates/config.example`. Only what Homebrew installed is upgraded
and checked: an application installed another way keeps its own updater.
Tests: `just -g upt`.

## Skills

The skills, such as `/crpd`, `/f`, `/g` and `/p`, serve every repository.
What is particular to one, such as its test commands or its plans folder,
comes from that repository's "For the shared skills" section, in its
`CLAUDE.md`, its `AGENTS.md`, or a rule here such as
`projects/turva/rules/turva.md`.

`/crpd` lands uncommitted work as one unit, and `/arpd` folds work into a
unit already landed, then fixes any red CI. How depends on the
repository, as `scripts/landing-mode.sh` says. On a stack, such as Quill
Medical's, `/crpd` makes a new stacked branch with its own pull request,
and `/arpd` amends the stacked branch checked out and rebases the
branches above. In one pull request per piece of work, such as Turva's,
`/crpd` adds the unit as the next commit on the piece of work's branch,
opening its one draft pull request with the first, and `/arpd 3` folds
the work into unit 3 and replays the units above it. `/srpd` sorts the
work instead: each change goes into the unit that wrote the lines it
touches, through `just unit-sort`, and any change no unit wrote stops the
run so the person decides where it goes. It works in one pull request per
piece of work only, for now. Either way, each
reviews the unit before anything is pushed, as `/r fix` does: it renders
what a person sees with the repository's render command, fixes what it
confirms with a failing test first, and writes the rest into the unit's
description. A render that fails stops the run before the push. What the two share, such as the Never list and how a pull request
is described, is written once in `claude/skills/landing.md`, which both
read first, with what is particular to stacks in
`claude/skills/stack-landing.md` and to one pull request per piece of work
in `claude/skills/branch-landing.md`. They are plain files, not skills, so
they are not linked.

`/pr-condense` rewrites a pull request's description for its reviewers,
once the author has read the detailed one the landing skills write. A
one or two sentence opener, the plan's link and one screenshot are on
show, and the summary is folded beneath them, after Simon Willison's
"details-summary" post: why, what it does now, what changed, the
decisions already taken, safety, how to test it, and what is left for
later. The detailed description, the author's notes,
moves to a git-ignored file in the main checkout,
`local/author-pr-descriptions/<number>.md`, so it stays private to the
author. Later landing runs update the notes there, and add a "Changed
since this summary" line to the description, until `/pr-condense` is run
again.

`/publish`, or `/pub`, hands over a piece of work in a repository that
keeps its work local. Once `/g` has gone through every item in the plan's
`## Debrief`, it runs the full gates, pushes the branch for the first
time with `just unit-publish`, opens its pull request ready for review
with the details-summary description, and fixes any red CI. Until then
nothing of the work is on GitHub. `scripts/tests/skill-aliases.bats`
checks `/pub` runs with exactly `/publish`'s tools.

`/close-issues` closes out the issues a merged pull request finished,
waiting in the background for the merge when it has not happened yet. It
ticks only the checklist boxes it finds evidence for, and asks about the
rest. It adds a line linking the pull request to the end of each issue's
description, never a comment, then moves the issue to Done on its boards
and closes it. `scripts/close-issues/close-issues.sh` does the GitHub work,
and refuses an unmerged pull request, open sub-issues or a board with no
Done column before changing anything. The landing skills leave issues
alone.

`/mhs` commits and pushes this repository to `main` in the background, from
any session, after reading the diff for secrets and home details.

`/cp` commits and pushes the checkout it is run from straight to `main`,
for the repositories that take direct commits, such as Arnie, Digest and
this one. It checks the repository's own `CLAUDE.md` or `AGENTS.md` says
so on GitHub's `main`, that `main` is not behind GitHub, that the diff holds no secrets or
home details, and that the tests pass; anywhere else it points to `/crpd`.

`/f` builds a plan, and works out for itself how each unit lands:
through `/crpd` as a draft pull request, or through `/cp` straight to
`main`. Both it and `/cp` ask `scripts/landing-mode.sh`, which prints
`main` only when the repository's own instructions, on GitHub's `main`,
include the words "takes direct commits to `main`", and `pr` otherwise.
There is no list of repositories to keep in step, with one exception: it
prints `branch`, for one pull request per piece of work with one commit
per unit, when this repository's `projects/<name>/rules/<name>.md` says
the repository "takes one pull request per piece of work". That way of
working is Mark's own, in a repository whose instructions are shared.
The same file can add that the repository "keeps each piece of work
local until it is published", and the check then prints `local`: the
same branch, kept in its worktree until `/publish` pushes it, with the
long notes in the plan's `## Debrief` rather than on a pull request.
Turva lands this way. Nothing is backed up until `/publish`. A skill
given an answer it does not know stops rather than guessing. `/f` says which it will
use before it builds anything, and stops if a plan mixes the two. Typing
`/f main` is needed only for a new repository with no instructions on
GitHub yet. `bats scripts/tests` tests the check.

`/r` reviews the branch the worktree is on for the edge cases a diff review
misses. It reads each file the branch touches in full, attacks it with a
fixed list (doing it twice, late values, dates, keyboard, 320 pixels,
checks that fail open), and looks for the same fault in sibling files. On
its own it reports and changes nothing. `/r fix` also fixes what it
confirms, failing test first, and leaves the fixes uncommitted. It never
commits, pushes or touches a pull request.

`/build-user-story <id>` builds one user story that Kaiku has handed to a
reserved worktree, as working Storybook screens, and leaves them
uncommitted for review. Only typing it starts it, and Kaiku types it
through `scripts/worktree/start_build.py`. It first checks that the build
is for that worktree, with `read_build.py`. It then follows the guide
beside it named after the repository, such as `turva.md`, and refuses a
repository with no guide. The story is private and the repository may be
public, so only the story's principles are built. `disallowed-tools`
blocks commits, pushes and `gh`, but only until the next message. So the
skill also starts its own hook, `claude/hooks/block-publishing.py`, which
is meant to block them until `/clear`. Use `/clear` before `/crpd`, so the
chat that writes the pull request has not read the story. `bats
claude/hooks` tests the hook.

`/repo-join <folder> [icon]` joins a new repository with one checkout to
the set-up, as Kaiku was: its tmux sessions and tab titles, its banners
and the name they speak, its VS Code checkout name and tab picture, and
the banner hooks in its own git-ignored `.claude/settings.local.json`.
With no icon given, it draws one with `just -g notifier-icon`. If the
repository does not say how it lands work, it asks, and adds the line
`/f` and `/cp` look for. It runs the tests and commits nothing.

A personal skill hides a repository's own skill of the same name, so a
repository keeps no copy of these. `install.sh` links each one into
`~/.claude/skills/`, and takes out any link left pointing at a skill that
has gone, such as the old `t-crpd`.
