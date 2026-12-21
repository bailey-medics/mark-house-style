---
name: pub
description: "Short for /publish: publish a piece of work kept local, with the full gates, a ready pull request and a short reviewer description"
argument-hint: ""
allowed-tools: Bash(readlink:*), Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git fetch:*), Bash(git ls-files:*), Bash(git add:*), Bash(git -C *), Bash(git check-ignore:*), Bash(mkdir:*), Bash(cp:*), Bash(wc:*), Bash(~/github/mark-house-style/scripts/landing-mode.sh:*), Bash(just unit-log:*), Bash(just unit-files:*), Bash(just unit-check), Bash(just unit-sync), Bash(just unit-amend:*), Bash(just unit-continue), Bash(just unit-abort), Bash(just unit-publish:*), Bash(just unit-submit:*), Bash(just -g unit-log:*), Bash(just -g unit-files:*), Bash(just -g unit-check), Bash(just -g unit-sync), Bash(just -g unit-amend:*), Bash(just -g unit-continue), Bash(just -g unit-abort), Bash(just -g unit-publish:*), Bash(just -g unit-submit:*), Bash(gh pr list:*), Bash(gh pr view:*), Bash(gh pr edit:*), Bash(gh pr checks:*), Bash(gh run view:*), Bash(gh run rerun:*), Bash(gh issue view:*), Bash(./s/lint:*), Bash(./s/test:*), Bash(./s/frontend:*), Bash(./s/up:*), Bash(npx vitest run:*)
disallowed-tools: Bash(gh pr merge:*), Bash(gh stack merge:*), Bash(gh pr create:*), Bash(gh pr ready:*), Bash(git commit:*), Bash(git push:*), Bash(git rebase:*), Bash(git reset:*), Bash(git cherry-pick:*), Bash(git stash:*), Bash(git branch -m:*), Bash(git branch -M:*), mcp__github__merge_pull_request, mcp__github__enable_pr_auto_merge
disable-model-invocation: true
---

# Publish, under its short name

`/pub` is `/publish`. Read `/publish`'s instructions and follow them
exactly, as if `/publish` had been run:

```bash
readlink -f ~/.claude/skills/publish/SKILL.md
```

This file holds only the same front matter, so the short name runs with
the same tools. `scripts/tests/skill-aliases.bats` checks the two never
drift apart.
