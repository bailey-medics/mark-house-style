# Hours calculator

Works out how many hours you have spent on a repository, from when you send prompts to Claude Code. It needs no timesheet: a hook notes the time of each prompt, and a report turns those times into hours per day and per week.

It is personal tooling. It does nothing until a Claude Code hook calls it, and it only ever logs prompts sent from inside the repository you name.

## How prompts become hours

- **Prompts close together form one block of work.** A silence of more than 20 minutes ends the block.
- **Each block gets 5 minutes after its last prompt**, for reading the final reply.
- **Each block also gets a lead-in**, for writing its first prompt. It is the prompt's length at 40 characters a minute, never under 3 minutes and never over 30, so pasted text cannot inflate it.
- **A block counts towards the day it started on.**

Every one of these numbers can be changed on the report, with `--gap`, `--pad`, `--rate`, `--lead-min` and `--lead-cap`.

## What it keeps, and where

One log per repository, at `~/.local/share/hours/<repository name>.jsonl`. It is outside every repository, so it is never committed.

Each line holds a time, a Claude Code session id, the worktree's folder name and the prompt's length in characters. **It never holds the text of a prompt.**

## Turning it on

Add a `UserPromptSubmit` hook to your own `~/.claude/settings.json`, naming the repository to track:

```json
"hooks": {
  "UserPromptSubmit": [
    {
      "hooks": [
        {
          "type": "command",
          "command": "python3 ~/github/mark-house-style/scripts/hours/hours.py --repo ~/github/turva hook",
          "timeout": 5,
          "async": true
        }
      ]
    }
  ]
}
```

Any worktree of the repository counts, so `turva-2` and `turva-3` add to the same log as `turva`. To track a second repository, add a second hook with its own `--repo`.

To count the prompts you sent before the hook was set up, load them from Claude Code's saved transcripts. It is safe to run twice:

```sh
python3 ~/github/mark-house-style/scripts/hours/hours.py --repo ~/github/turva backfill
```

## Using it

`hours.py` below is short for the full path above. Set `HOURS_REPO=~/github/turva` in your shell to leave `--repo` off; otherwise put `--repo <path>` straight after `hours.py`, before the command.

```sh
hours.py report                       # hours per day and per week
hours.py report --since 2026-11-01    # from a date onwards
```

## Adding work that sends no prompts

Some work never reaches Claude Code: a meeting, a review read in the browser, a phone call, thinking on a walk. There are two ways to count it.

- **The timer**, for a stretch with a start and an end. It is merged with your prompts, so a stretch covered by both counts once.
- **Adding by hand**, for a length of time with no start or end. It is counted on top of everything else that day.

If you sent prompts during the work, use the timer. Time added by hand over the same stretch would count it twice.

### The timer

```sh
hours.py start "reviewing pull requests"
hours.py stop
hours.py status                       # is it running, and for how long?
```

Forgot to press start or stop? Give the real time with `--at`:

```sh
hours.py start "client call" --at 15:30
hours.py stop --at 16:10
```

- **One timer runs at a time.** Starting a new one stops the old one.
- **A timer left running counts for 4 hours at most**, and the report says so.
- **The note is optional.** It shows in `status`, so you can see what is being timed.

### Adding by hand

```sh
hours.py add 45m "thinking on a walk"
```

Write the length as `45m`, `2h`, `1h30m` or `1.5h`. The note is optional, and it is what tells you later why the time is there.

### Adding to a certain day

Both ways mean today unless you say otherwise.

**A length of time on another day** takes `--date`, written as year, month and day:

```sh
hours.py add 2h "site visit" --date 2026-12-09
```

It answers "Added 120 minutes on Wed 09 Dec 2026", so you can check it landed on the right day.

**A stretch with a start and an end on another day** takes a full date and time on `--at`:

```sh
hours.py start "workshop" --at 2026-12-09T14:00
hours.py stop --at 2026-12-09T15:30
```

- **The timer only goes back as far as its last change.** If you have started or stopped it since that time, it refuses. Use `add --date` instead.
- **Nothing can be timed in the future.**

## Tests

```sh
python3 -m unittest discover -s scripts/hours
```
