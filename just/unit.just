# One branch, one commit per unit, one pull request
#
# Recipes for a repository that lands work in "branch" mode: a piece of
# work is one `feature/<topic>` branch, each unit of it is one commit, and
# the whole branch is one pull request. It is the stack recipes' sibling,
# for a repository that does not stack. `/crpd`, `/arpd` and `/f` drive
# them, and they work just as well by hand: `just -g unit-help` lists them.
# The logic, and its tests, are in mark-house-style/scripts/unit/.
unit_script := source_directory() / ".." / "scripts" / "unit" / "unit.sh"

# Every recipe starts with `cd "${STACK_REPO:-.}"`, as the stack recipes do,
# so `STACK_REPO=<path> just unit-log` acts on another checkout.
#
# The recipes that take a message pass it on as "$@", with
# [positional-arguments], never as "{{message}}": just pastes an
# interpolation into the script before bash reads it, so a message holding
# a backtick, such as "fix: `stu` keeps the message", would be run as a
# command.


alias unn := unit-new
# Start a piece of work: cut feature/<topic> from origin/main, or from origin/<base> to build on another piece of work, and commit everything as unit 1
[no-cd]
[positional-arguments]
unit-new topic message base="":
    #!/usr/bin/env bash
    cd "${STACK_REPO:-.}"
    exec bash "{{unit_script}}" new "$@"


alias una := unit-add
# Commit everything as the next unit on this branch
[no-cd]
[positional-arguments]
unit-add message:
    #!/usr/bin/env bash
    cd "${STACK_REPO:-.}"
    exec bash "{{unit_script}}" add "$@"


alias unam := unit-amend
# Fold everything into unit n and replay the units above it; a message rewords it too
[no-cd]
[positional-arguments]
unit-amend n message="":
    #!/usr/bin/env bash
    cd "${STACK_REPO:-.}"
    exec bash "{{unit_script}}" amend "$@"


alias unc := unit-continue
# Carry on an amend or sync that stopped on a conflict, once the files are settled and added
[no-cd]
unit-continue:
    #!/usr/bin/env bash
    cd "${STACK_REPO:-.}"
    exec bash "{{unit_script}}" continue


alias unab := unit-abort
# Give up an amend or sync that stopped on a conflict, putting an amend's work back uncommitted
[no-cd]
unit-abort:
    #!/usr/bin/env bash
    cd "${STACK_REPO:-.}"
    exec bash "{{unit_script}}" abort


alias unl := unit-log
# List this branch's units, numbered, and its pull request
[no-cd]
unit-log:
    #!/usr/bin/env bash
    cd "${STACK_REPO:-.}"
    exec bash "{{unit_script}}" log


# Says by its exit code alone whether this is a unit branch, for scripts and
# skills that branch on it: 0 on one, 1 anywhere else, a stack included.
# Exit 0 on a unit branch, 1 anywhere else, printing nothing
[no-cd]
[no-exit-message]
unit-check:
    #!/usr/bin/env bash
    cd "${STACK_REPO:-.}"
    exec bash "{{unit_script}}" check >/dev/null 2>&1


alias unf := unit-files
# What unit n changes against the unit below it, the last by default; add p for the patch
[no-cd]
[positional-arguments]
unit-files n="" patch="":
    #!/usr/bin/env bash
    cd "${STACK_REPO:-.}"
    exec bash "{{unit_script}}" files "$@"


alias uns := unit-sync
# Rebase this branch's units onto the latest origin/main, or its base's tip
[no-cd]
unit-sync:
    #!/usr/bin/env bash
    cd "${STACK_REPO:-.}"
    exec bash "{{unit_script}}" sync


alias unsu := unit-submit
# Sync, push with a lease, and open the pull request as a draft when there is none
[no-cd]
unit-submit:
    #!/usr/bin/env bash
    cd "${STACK_REPO:-.}"
    exec bash "{{unit_script}}" submit


alias unpu := unit-publish
# In local mode, push a piece of work for the first time and open its pull request ready for review, with this title and description
[no-cd]
[positional-arguments]
unit-publish title body_file:
    #!/usr/bin/env bash
    cd "${STACK_REPO:-.}"
    exec bash "{{unit_script}}" publish "$@"


alias unso := unit-sort
# Sort uncommitted work into the units it belongs to, for /srpd: plan [--place <path>=<n|new>] [--rest <n|new>], write <n>, check, restore or finish
[no-cd]
[positional-arguments]
unit-sort *args:
    #!/usr/bin/env bash
    cd "${STACK_REPO:-.}"
    exec bash "{{unit_script}}" sort "$@"


alias unh := unit-help
# List the unit commands, one per line, with their arguments
[no-cd]
unit-help:
    #!/usr/bin/env bash
    set -euo pipefail

    # Read back out of `just --list`, as stack-help does, so the list cannot
    # go stale when a recipe gains an argument.
    echo ""
    echo "  Run any of these as 'just' in a repository that imports the global"
    echo "  justfile, or as 'just -g' anywhere else:"
    echo ""
    just -g --list 2>/dev/null \
        | grep -E '^\s+unit-[a-z-]+( |$)' \
        | sed -E 's/^[[:space:]]+/  /; s/[[:space:]]+# .*\[alias: ([a-z]+)\]$/   (\1)/; s/[[:space:]]+# .*$//'
    echo ""


alias unt := unit-test
# Run the unit recipes' tests
[no-cd]
unit-test:
    bats "{{source_directory()}}/../scripts/unit/tests"
