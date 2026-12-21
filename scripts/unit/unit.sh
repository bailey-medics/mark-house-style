#!/usr/bin/env bash
# Builds a piece of work as one branch with one commit per unit, and one
# pull request, for a repository that lands work in "branch" mode.
#
# Usage: unit.sh <command> [arguments]
#
#   new <topic> <message> [base]
#                            Cut feature/<topic> from origin/main, or from
#                            origin/<base> to build on another piece of
#                            work, and commit everything as the first unit.
#   add <message>            Commit everything as the next unit.
#   amend <n> [message]      Fold everything into unit n, counted from 1 at
#                            the oldest, and replay the units above it. With
#                            a message, reword unit n too.
#   continue                 Carry on an amend or a sync that stopped on a
#                            conflict, once the files are settled and added.
#   abort                    Give up an amend or a sync that stopped on a
#                            conflict. An amend's work goes back uncommitted.
#   log                      List the units, numbered, and the pull request.
#   check                    Exit 0 on a unit branch, 1 anywhere else.
#   files [n] [p]            What unit n changes, the last by default, or
#                            its patch with p.
#   sync                     Rebase the branch onto the latest origin/main,
#                            or its base's latest tip. Once the base has
#                            merged, move onto origin/main instead.
#   submit                   Sync, push with a lease, and open the pull
#                            request as a draft against the base when there
#                            is none, or retarget it when its base changed.
#                            In "local" mode it refuses until the branch is
#                            published.
#   publish <title> <body-file>
#                            In "local" mode only: push a branch not yet on
#                            GitHub, level with its base, and open its pull
#                            request ready for review, with this title and
#                            description.
#   sort [step]              Sort uncommitted work into the units it
#                            belongs to, for /srpd. plan (the default) maps
#                            each change to a unit and saves the work;
#                            write <n> writes unit n's share for unit-amend;
#                            check says whether the tip holds all of it;
#                            restore puts it back uncommitted; finish clears
#                            the saved work. See unit_sort.py.
#
# The just recipes `unit-*` call this, so the skills never run a raw
# `git commit`, `git rebase` or `git push`: each of those is blocked for
# them, because a hand-run one is how work used to land half-recorded.
#
# A unit branch is a `feature/*` branch that is not in a gh-stack stack.
# Its units are the commits between where it left origin/main and its tip.
#
# A branch cut with a base builds on another piece of work's branch, whose
# pull request has not merged yet. Two git settings record it, so every
# recipe agrees: `branch.<name>.unitBase`, the base's name, and
# `branch.<name>.unitBaseCommit`, the base's commit the units sit on. The
# base is a unit branch too, so it is rewritten whenever it syncs or
# amends; the recorded commit, not a merge base, is what tells this
# branch's units from the base's old copies. Without the settings the base
# is origin/main, exactly as before.
#
# Exit codes: 0 done, 1 refused or stopped (the message says why), 2 a
# usage error.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
readonly MERGED_SCRIPT="${HERE}/../stack/stack-branch-merged.sh"
readonly LANDING_MODE_SCRIPT="${HERE}/../landing-mode.sh"

# Written in git's own folder while an amend's replay runs, holding the
# fixup commit, so that giving up a stopped amend can put the work back.
readonly AMEND_MARKER="unit-amend-in-progress"

# Written in git's own folder while a sync onto a base runs, holding the
# base commit the units will sit on, or "trunk" once the base has merged.
# A sync that stops on a conflict records it only when it finishes, so the
# branch never claims a base its units are not yet on.
readonly SYNC_MARKER="unit-sync-in-progress"

# A sort keeps the work it set out with as a commit under this ref, new
# files included, made from a private index so it never touches the stash
# list other worktrees share. Its plan sits in git's own folder beside it.
# Git keeps refs under refs/worktree/ apart for each worktree, so a sort in
# one never blocks another, and restore never writes another's work here.
readonly SORT_REF="refs/worktree/unit-sort/saved"
readonly SORT_PLAN="unit-sort.json"
readonly SORT_SCRIPT="${HERE}/unit_sort.py"

fail() {
    echo "✗ $1" >&2

    shift
    for line in "$@"; do
        echo "  ${line}" >&2
    done

    exit 1
}

usage() {
    sed -n '2,41p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2
    exit 2
}

# The trunk's name: what origin/HEAD points at, or main.
trunk() {
    local name

    name="$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)"
    name="${name#origin/}"

    echo "${name:-main}"
}

fetch_trunk() {
    git fetch --quiet origin "$(trunk)"
}

# The other piece of work this branch builds on, or nothing when it is
# built on the trunk.
recorded_base() {
    git config --get "branch.$(current_branch).unitBase" 2>/dev/null || true
}

# The branch the units sit on: the recorded base, or the trunk.
base_branch() {
    local base

    base="$(recorded_base)"

    echo "${base:-$(trunk)}"
}

record_base() {
    local branch="$1"
    local base="$2"
    local commit="$3"

    git config "branch.${branch}.unitBase" "${base}"
    git config "branch.${branch}.unitBaseCommit" "${commit}"
}

forget_base() {
    local branch="$1"

    git config --unset "branch.${branch}.unitBase" 2>/dev/null || true
    git config --unset "branch.${branch}.unitBaseCommit" 2>/dev/null || true
}

# Exit 0 when the base's pull request has merged, 1 when it has not, and 2
# when GitHub could not be asked.
base_merged() {
    local status=0

    bash "${MERGED_SCRIPT}" "$1" >/dev/null || status=$?

    case "${status}" in
        0) return 1 ;;
        1) return 0 ;;
        *) return 2 ;;
    esac
}

current_branch() {
    git branch --show-current
}

# The folder git keeps its own files in, for this worktree.
git_dir() {
    git rev-parse --git-dir
}

# Prefix a bare topic with feature/, leaving an already-prefixed one alone.
branch_name() {
    case "$1" in
        feature/*) echo "$1" ;;
        *) echo "feature/$1" ;;
    esac
}

# True when the branch is in a gh-stack stack. `gh stack view` prints JSON
# with a branches list only for a stacked branch, and a plain message
# otherwise. Without the extension, nothing is stacked.
in_stack() {
    local raw

    raw="$(gh stack view --json 2>/dev/null || true)"

    case "${raw}" in
        *'"branches"'*'"name"'*) return 0 ;;
        *) return 1 ;;
    esac
}

is_unit_branch() {
    local branch

    branch="$(current_branch)"

    case "${branch}" in
        feature/*) ;;
        *) return 1 ;;
    esac

    ! in_stack
}

require_unit_branch() {
    local branch

    branch="$(current_branch)"

    if [ -z "${branch}" ]; then
        fail "Not on a branch: this checkout is detached." \
            "Start a piece of work with: just unit-new <topic> \"<message>\""
    fi

    case "${branch}" in
        feature/*) ;;
        *)
            fail "${branch} is not a unit branch: units live on feature/* branches." \
                "Start a piece of work with: just unit-new <topic> \"<message>\""
            ;;
    esac

    if in_stack; then
        fail "${branch} is in a stack, so it takes the stack recipes, not these." \
            "See: just stack-help"
    fi
}

# Refuse when the branch's pull request has merged and none is open: work
# added now would sit on history that is already on the trunk. GitHub not
# answering is a warning, not a refusal, as it is for stack-add.
require_not_spent() {
    local branch
    local merged
    local status=0

    branch="$(current_branch)"
    merged="$(bash "${MERGED_SCRIPT}" "${branch}")" || status=$?

    case "${status}" in
        0) ;;
        1)
            fail "${branch} is spent: its pull request #${merged} has merged." \
                "Start the next piece of work from origin/$(trunk):" \
                "    just stack-fresh" \
                "    just unit-new <topic> \"<message>\""
            ;;
        *)
            echo "⚠ Could not ask GitHub whether ${branch} has merged; carrying on." >&2
            ;;
    esac
}

# Refuse a message git's autosquash would read as an instruction, so that
# a later amend can never fold the wrong commits together.
require_plain_message() {
    case "$1" in
        fixup!*|squash!*|amend!*)
            fail "A unit's message cannot start with \"${1%%!*}!\": git reads that as folding one commit into another." \
                "Say what the unit does instead."
            ;;
    esac
}

has_changes() {
    [ -n "$(git status --porcelain)" ]
}

require_clean() {
    if has_changes; then
        fail "There is uncommitted work here." \
            "Commit it as a unit first, or fold it into one:" \
            "    just unit-add \"<message>\"" \
            "    just unit-amend <n>"
    fi
}

require_no_operation() {
    local dir

    dir="$(git_dir)"

    if [ -d "${dir}/rebase-merge" ] || [ -d "${dir}/rebase-apply" ]; then
        fail "A rebase is already stopped here." \
            "Settle the conflicted files, git add them, then: just unit-continue" \
            "Or give up the amend or sync with: just unit-abort"
    fi
}

# Where the branch left its base. Units are the commits after it. On the
# trunk that is the merge base. On another piece of work it is the commit
# recorded when the units last moved onto it, because the base rewrites
# its own commits and a merge base would count its old copies as units.
base_commit() {
    local branch
    local commit

    branch="$(current_branch)"

    if [ -n "$(recorded_base)" ]; then
        commit="$(git config --get "branch.${branch}.unitBaseCommit" 2>/dev/null || true)"

        if [ -z "${commit}" ] || ! git merge-base --is-ancestor "${commit}" HEAD 2>/dev/null; then
            fail "${branch} is recorded as built on $(recorded_base), but the commit it sat on is not under it." \
                "Check the branch by hand: git log --oneline origin/$(recorded_base)..HEAD"
        fi

        echo "${commit}"
        return 0
    fi

    git merge-base HEAD "origin/$(trunk)"
}

# The units, oldest first, one full hash a line.
units() {
    local base

    base="$(base_commit)"

    git rev-list --reverse "${base}..HEAD"
}

unit_count() {
    local base

    base="$(base_commit)"

    git rev-list --count "${base}..HEAD"
}

# The hash of unit n, failing with the range when n is not one.
unit_commit() {
    local n="$1"
    local count

    case "${n}" in
        ''|*[!0-9]*) fail "\"${n}\" is not a unit number." ;;
    esac

    count="$(unit_count)"

    if [ "${n}" -lt 1 ] || [ "${n}" -gt "${count}" ]; then
        if [ "${count}" -eq 0 ]; then
            fail "This branch has no units yet."
        fi

        fail "There is no unit ${n}: this branch has units 1 to ${count}."
    fi

    units | sed -n "${n}p"
}

# The unit a stopped rebase was on. Each unit is one "pick" in the rebase's
# list of what it has done, the one that stopped it included, while a
# fixup belongs to the unit picked before it. So the picks done so far
# number the unit, whether a unit or the work being folded into it stopped.
stopped_unit() {
    local done_file

    done_file="$(git_dir)/rebase-merge/done"

    if [ -f "${done_file}" ]; then
        grep -cE '^(pick|p) ' "${done_file}" || true
    else
        echo "?"
    fi
}

# Report a rebase that stopped on a conflict, and leave it in place.
report_conflict() {
    local doing="$1"
    local files

    files="$(git diff --name-only --diff-filter=U | sed 's/^/    /')"

    fail "The ${doing} stopped on a conflict, at unit $(stopped_unit), in:" \
        "${files#    }" \
        "Each file holds both versions between conflict markers." \
        "Settle them, git add them, then: just unit-continue" \
        "Or give up with: just unit-abort"
}

# Rebase the units onto a new base, with no editor. Returns 1 when it
# stopped on a conflict.
replay() {
    GIT_SEQUENCE_EDITOR=: GIT_EDITOR=true \
        git rebase --quiet --interactive --autosquash "$@" >/dev/null 2>&1
}

command_new() {
    local topic="${1:-}"
    local message="${2:-}"
    local base="${3:-}"
    local branch
    local start

    if [ -z "${topic}" ] || [ -z "${message}" ]; then
        usage
    fi

    branch="$(branch_name "${topic}")"

    if [ "${base}" = "$(trunk)" ]; then
        base=""
    fi

    require_plain_message "${message}"
    require_no_operation

    if ! has_changes; then
        fail "There is nothing to commit, so there is no unit to start with."
    fi

    if [ "${base}" = "${branch}" ]; then
        fail "${branch} cannot be built on itself."
    fi

    if [ -n "${base}" ]; then
        require_open_base "${base}"
        start="origin/${base}"
    else
        fetch_trunk
        start="origin/$(trunk)"
    fi

    # Cut from the base's tip only. A branch cut from anywhere else carries
    # commits that are not this work, and its pull request shows them. A
    # re-run after a pre-commit hook stopped the first commit finds the
    # branch made and still at the tip, and commits onto it.
    if [ "$(git rev-parse HEAD)" != "$(git rev-parse "${start}")" ]; then
        if [ -n "${base}" ]; then
            fail "Refusing to start a piece of work here: this checkout is not at ${start}." \
                "Move to it first, carrying the uncommitted work across:" \
                "    git switch --detach ${start}"
        fi

        fail "Refusing to start a piece of work here: this checkout is not at ${start}." \
            "Move to it first, carrying the uncommitted work across:" \
            "    just stack-fresh"
    fi

    if [ "$(current_branch)" != "${branch}" ]; then
        if git show-ref --verify --quiet "refs/heads/${branch}"; then
            fail "${branch} already exists. Choose another topic."
        fi

        git switch --quiet -c "${branch}"
    fi

    if [ -n "${base}" ]; then
        record_base "${branch}" "${base}" "$(git rev-parse "${start}")"
    fi

    git add -A
    git commit --quiet -m "${message}"

    command_log
}

# Fetch a base that is still another piece of work in progress, refusing
# one that has merged or that GitHub does not have.
require_open_base() {
    local base="$1"
    local status=0

    case "${base}" in
        feature/*) ;;
        *) fail "${base} is not a piece of work to build on: a base is a feature/* branch." ;;
    esac

    base_merged "${base}" || status=$?

    case "${status}" in
        0)
            fail "${base} has merged, so there is nothing to build on: its work is on $(trunk)." \
                "Start from origin/$(trunk) instead: just unit-new <topic> \"<message>\""
            ;;
        2)
            echo "⚠ Could not ask GitHub whether ${base} has merged; carrying on." >&2
            ;;
    esac

    if ! git fetch --quiet origin "${base}" 2>/dev/null; then
        fail "GitHub has no branch ${base} to build on." \
            "Push it first, or check the name."
    fi
}

command_add() {
    local message="${1:-}"

    if [ -z "${message}" ]; then
        usage
    fi

    require_plain_message "${message}"
    require_no_operation
    require_unit_branch

    if ! has_changes; then
        fail "There is nothing to commit, so there is no unit to add."
    fi

    require_not_spent

    git add -A
    git commit --quiet -m "${message}"

    command_log
}

command_amend() {
    local n="${1:-}"
    local message="${2:-}"
    local target
    local base

    if [ -z "${n}" ]; then
        usage
    fi

    require_plain_message "${message}"
    require_no_operation
    require_unit_branch
    target="$(unit_commit "${n}")"

    if ! has_changes && [ -z "${message}" ]; then
        fail "There is nothing to fold into unit ${n}, and no new message for it."
    fi

    require_not_spent
    base="$(base_commit)"

    # The work is committed first, as a fixup of unit n, so a pre-commit
    # hook checks it exactly as it checks a new unit. A new message rides on
    # an "amend!" commit, whose body becomes unit n's whole message as it is
    # folded in.
    #
    # Both name unit n by its full hash, never by its subject as
    # `git commit --fixup` does. Autosquash matches a subject to the first
    # unit that has it, so two units with the same subject would put the
    # work in the wrong one.
    git add -A

    if [ -n "${message}" ]; then
        git commit --quiet --allow-empty -m "amend! ${target}" -m "${message}"
    else
        git commit --quiet -m "fixup! ${target}"
    fi

    git rev-parse HEAD > "$(git_dir)/${AMEND_MARKER}"

    if ! replay "${base}"; then
        report_conflict "amend of unit ${n}"
    fi

    rm -f "$(git_dir)/${AMEND_MARKER}"

    command_log
}

command_continue() {
    local dir

    dir="$(git_dir)"

    if [ ! -d "${dir}/rebase-merge" ] && [ ! -d "${dir}/rebase-apply" ]; then
        fail "Nothing is stopped here, so there is nothing to continue."
    fi

    if [ -n "$(git diff --name-only --diff-filter=U)" ]; then
        fail "Some files still hold conflicts. Settle them and git add them first."
    fi

    if ! GIT_EDITOR=true git rebase --continue >/dev/null 2>&1; then
        report_conflict "rebase"
    fi

    rm -f "${dir}/${AMEND_MARKER}"
    finish_sync

    command_log
}

command_abort() {
    local dir
    local fixup=""

    dir="$(git_dir)"

    if [ ! -d "${dir}/rebase-merge" ] && [ ! -d "${dir}/rebase-apply" ]; then
        fail "Nothing is stopped here, so there is nothing to give up."
    fi

    if [ -f "${dir}/${AMEND_MARKER}" ]; then
        fixup="$(cat "${dir}/${AMEND_MARKER}")"
    fi

    git rebase --abort

    # An amend committed its work as a fixup on top before replaying. Undo
    # that commit, keeping its changes, so the work is uncommitted again,
    # exactly as it was before the amend.
    if [ -n "${fixup}" ] && [ "$(git rev-parse HEAD)" = "${fixup}" ]; then
        git reset --quiet --soft HEAD~1
        git restore --quiet --staged .
    fi

    rm -f "${dir}/${AMEND_MARKER}" "${dir}/${SYNC_MARKER}"

    echo "  Gave up. The branch is as it was before."
}

command_log() {
    local branch
    local number=0
    local pull_request
    local behind

    branch="$(current_branch)"

    if ! is_unit_branch; then
        echo "Not a unit branch"
        return 0
    fi

    echo "  ${branch}"

    if [ -n "$(recorded_base)" ]; then
        echo "  Built on $(recorded_base), not origin/$(trunk)."
    fi

    while IFS= read -r commit; do
        [ -z "${commit}" ] && continue
        number=$((number + 1))
        printf '  %3d  %s\n' "${number}" "$(git log -1 --format='%h  %s' "${commit}")"
    done < <(units)

    if [ "${number}" -eq 0 ]; then
        echo "       No units yet."
    fi

    if [ -n "$(recorded_base)" ]; then
        # The base rewrites its own commits, so a count of what this branch
        # lacks would count its old copies too. Whether it has moved at all
        # is the honest answer.
        if git rev-parse --verify --quiet "refs/remotes/origin/$(recorded_base)" >/dev/null \
            && [ "$(git rev-parse "refs/remotes/origin/$(recorded_base)")" != "$(base_commit)" ]; then
            echo "  ⚠ origin/$(recorded_base) has moved on since these units were put on it. just unit-sync moves them onto it."
        fi
    else
        behind="$(git rev-list --count "HEAD..origin/$(trunk)" 2>/dev/null || echo 0)"

        if [ "${behind}" -gt 0 ]; then
            echo "  ⚠ origin/$(trunk) has ${behind} commit(s) this branch does not. just unit-sync brings it level."
        fi
    fi

    # Before the first push there is no copy on GitHub to differ from. After
    # it, a difference is usually an amend that has not been pushed, such as
    # one left by a run that stopped before its push.
    if git rev-parse --verify --quiet "refs/remotes/origin/${branch}" >/dev/null \
        && [ "$(git rev-parse HEAD)" != "$(git rev-parse "refs/remotes/origin/${branch}")" ]; then
        echo "  ⚠ This branch differs from origin/${branch}: its units have not been pushed as they are. just unit-submit pushes them."
    fi

    pull_request="$(gh pr list --head "${branch}" --state open \
        --json number,isDraft \
        --jq '.[0] | select(. != null) | "#\(.number)\(if .isDraft then " (draft)" else " (ready)" end)"' \
        2>/dev/null || true)"

    if [ -n "${pull_request}" ]; then
        echo "  Pull request ${pull_request}"
    elif ! git rev-parse --verify --quiet "refs/remotes/origin/${branch}" >/dev/null; then
        echo "  Local: not on GitHub yet."
    else
        echo "  No open pull request yet."
    fi
}

command_check() {
    is_unit_branch
}

command_files() {
    local n=""
    local patch=""
    local target

    for argument in "$@"; do
        case "${argument}" in
            p) patch="p" ;;
            *) n="${argument}" ;;
        esac
    done

    require_unit_branch

    if [ -z "${n}" ]; then
        n="$(unit_count)"
    fi

    target="$(unit_commit "${n}")"

    # Against the unit below it, never against the trunk: the unit is what
    # is being reviewed, and the trunk would replay every unit beneath it.
    if [ "${patch}" = "p" ]; then
        git show --format='Unit %h: %s%n' "${target}"
    else
        git show --stat --format='Unit %h: %s%n' "${target}"
    fi
}

command_sync() {
    local trunk_name
    local base
    local old_base
    local status=0

    require_no_operation
    require_unit_branch
    require_clean

    trunk_name="$(trunk)"
    base="$(recorded_base)"

    if [ -n "${base}" ]; then
        base_merged "${base}" || status=$?

        case "${status}" in
            0)
                # The base's work is on the trunk now, under whatever commits
                # it merged as, so only this branch's own units move.
                old_base="$(base_commit)"
                fetch_trunk
                move_units "${old_base}" "origin/${trunk_name}" "trunk" \
                    "${base} has merged, so the units moved onto origin/${trunk_name}."
                return 0
                ;;
            2)
                fail "Could not ask GitHub whether ${base} has merged, so the units were not moved." \
                    "Try again once GitHub answers."
                ;;
        esac

        if ! git fetch --quiet origin "${base}" 2>/dev/null; then
            fail "GitHub has no branch ${base} any more, and its pull request has not merged." \
                "Check what happened to it before moving these units."
        fi

        if [ "$(base_commit)" = "$(git rev-parse "origin/${base}")" ]; then
            return 0
        fi

        move_units "$(base_commit)" "origin/${base}" "$(git rev-parse "origin/${base}")" \
            "Moved onto origin/${base}."
        return 0
    fi

    fetch_trunk

    if [ "$(base_commit)" = "$(git rev-parse "origin/${trunk_name}")" ]; then
        return 0
    fi

    if ! replay --onto "origin/${trunk_name}" "$(base_commit)"; then
        report_conflict "sync onto origin/${trunk_name}"
    fi

    echo "  Moved onto origin/${trunk_name}."
}

# Replay the units above old_base onto new_base, then record what they now
# sit on: a base commit, or "trunk" to forget the base. A conflict leaves
# the record in a marker, for unit-continue to finish.
move_units() {
    local old_base="$1"
    local new_base="$2"
    local record="$3"
    local done_message="$4"

    echo "${record}" > "$(git_dir)/${SYNC_MARKER}"

    if ! replay --onto "${new_base}" "${old_base}"; then
        report_conflict "sync onto ${new_base}"
    fi

    finish_sync
    echo "  ${done_message}"
}

# Record the base a finished sync left the units on.
finish_sync() {
    local marker
    local record
    local branch

    marker="$(git_dir)/${SYNC_MARKER}"

    if [ ! -f "${marker}" ]; then
        return 0
    fi

    record="$(cat "${marker}")"
    branch="$(current_branch)"

    if [ "${record}" = "trunk" ]; then
        forget_base "${branch}"
    else
        git config "branch.${branch}.unitBaseCommit" "${record}"
    fi

    rm -f "${marker}"
}

# How the repository lands work, as landing-mode.sh says. It fails, with
# its reason, when that cannot be told, so nothing is pushed on a guess.
landing_mode() {
    local mode

    mode="$(bash "${LANDING_MODE_SCRIPT}" .)" ||
        fail "Could not tell how this repository lands work, so nothing was pushed."

    echo "${mode}"
}

# The number of the branch's open pull request, or nothing.
open_pull_request() {
    local branch="$1"

    gh pr list --head "${branch}" --state open --json number \
        --jq '.[0].number // empty'
}

# A pull request a person closed without merging was closed on purpose.
# Opening a fresh one would quietly undo that, so stop and say so;
# reopening it is theirs to do. A merged one is not counted:
# require_not_spent has already dealt with it, and a name reused after an
# old merge has an open pull request or none at all.
require_not_closed() {
    local branch="$1"
    local closed

    closed="$(gh pr list --head "${branch}" --state closed --json number,mergedAt \
        --jq '[.[] | select(.mergedAt == null)][0].number // empty')"

    if [ -n "${closed}" ]; then
        fail "${branch}'s pull request #${closed} was closed without merging, so no new one is opened." \
            "Reopen #${closed} on GitHub if the work should carry on, then run this again."
    fi
}

# A rebase or an amend rewrites commits already pushed, so the push is
# forced, but only with a lease: it refuses when the branch on GitHub is
# not what this checkout last pushed or fetched, so it can never
# overwrite a push it has not seen. --force-if-includes also refuses
# when the remote tip was fetched but never built on here.
push_branch() {
    local branch="$1"
    local refusal

    if ! refusal="$(git push --quiet --force-with-lease --force-if-includes \
        --set-upstream origin "${branch}" 2>&1)"; then
        case "${refusal}" in
            *"stale info"*|*"remote ref updated since checkout"*)
                fail "GitHub refused the push: ${branch} there has commits this checkout has not seen." \
                    "Someone else pushed to it. Look at what they pushed before going further:" \
                    "    git fetch origin ${branch}" \
                    "    git log ${branch}..origin/${branch}"
                ;;
            *)
                fail "The push of ${branch} failed. Git said:" "${refusal}"
                ;;
        esac
    fi
}

# In "local" mode a piece of work stays on this machine until /publish
# opens its pull request. Every push goes through here or unit-publish, so
# this is the one place a stray push is stopped.
require_published_if_local() {
    local branch="$1"
    local mode

    # Its own line, so a mode that cannot be told stops the push here
    # rather than reading as "not local".
    mode="$(landing_mode)"

    if [ "${mode}" = "local" ] && [ -z "$(open_pull_request "${branch}")" ]; then
        fail "${branch} is not published yet: this repository keeps each piece of work local until it is." \
            "Run /publish when it is ready."
    fi
}

command_submit() {
    local branch
    local number
    local subject
    local base_name
    local current_base

    require_no_operation
    require_unit_branch
    require_clean
    require_not_spent

    branch="$(current_branch)"

    if [ "$(unit_count)" -eq 0 ]; then
        fail "This branch has no units yet, so there is nothing to push."
    fi

    require_published_if_local "${branch}"

    command_sync
    base_name="$(base_branch)"

    push_branch "${branch}"

    number="$(open_pull_request "${branch}")"

    if [ -z "${number}" ]; then
        require_not_closed "${branch}"
    fi

    if [ -z "${number}" ]; then
        subject="$(git log -1 --format=%s "$(units | head -1)")"
        gh pr create --draft --base "${base_name}" --head "${branch}" \
            --title "${subject}" --body "<!-- crp:pr-summary -->" >/dev/null
        number="$(gh pr list --head "${branch}" --state open --json number \
            --jq '.[0].number // empty')"
    else
        # A pull request opened on a base that has since merged, or before
        # a base was recorded, still names the old one. GitHub retargets
        # some itself; this catches the rest.
        current_base="$(gh pr list --head "${branch}" --state open --json baseRefName \
            --jq '.[0].baseRefName // empty')"

        if [ -n "${current_base}" ] && [ "${current_base}" != "${base_name}" ]; then
            gh pr edit "${number}" --base "${base_name}" >/dev/null
            echo "  Pull request #${number} now targets ${base_name}."
        fi
    fi

    echo "  Pushed ${branch}, $(unit_count) unit(s)."
    echo "pull_request=${number}"
    echo "head=$(git rev-parse HEAD)"
}

# The units must sit on their base's latest tip, so the head commit the
# description was written against is the one that is pushed.
require_level_with_base() {
    local base

    base="$(recorded_base)"

    if [ -n "${base}" ]; then
        git fetch --quiet origin "${base}" 2>/dev/null ||
            fail "Could not fetch ${base} from GitHub, so nothing was pushed." \
                "If its pull request has merged, move the units onto origin/$(trunk) with: just unit-sync"

        if [ "$(base_commit)" != "$(git rev-parse "origin/${base}")" ]; then
            fail "origin/${base} has moved on since these units were put on it." \
                "Move them first with: just unit-sync"
        fi

        return 0
    fi

    fetch_trunk

    if ! git merge-base --is-ancestor "origin/$(trunk)" HEAD; then
        fail "origin/$(trunk) has commits this branch does not." \
            "Bring it level first with: just unit-sync"
    fi
}

command_publish() {
    local title="${1:-}"
    local body_file="${2:-}"
    local branch
    local mode

    if [ -z "${title}" ] || [ -z "${body_file}" ]; then
        fail "Usage: unit-publish \"<title>\" <body-file>"
    fi

    if [ ! -f "${body_file}" ]; then
        fail "There is no description at ${body_file}."
    fi

    require_no_operation
    require_unit_branch
    require_clean
    require_not_spent

    branch="$(current_branch)"
    mode="$(landing_mode)"

    if [ "${mode}" != "local" ]; then
        fail "This repository lands work in \"${mode}\" mode, not \"local\", so there is nothing to publish." \
            "Push with: just unit-submit"
    fi

    if [ "$(unit_count)" -eq 0 ]; then
        fail "This branch has no units yet, so there is nothing to publish."
    fi

    if [ -n "$(open_pull_request "${branch}")" ]; then
        fail "${branch} is already published, as pull request #$(open_pull_request "${branch}")." \
            "Push later work with: just unit-submit"
    fi

    require_not_closed "${branch}"
    require_level_with_base

    push_branch "${branch}"

    gh pr create --base "$(base_branch)" --head "${branch}" \
        --title "${title}" --body-file "${body_file}" >/dev/null

    echo "  Published ${branch}, $(unit_count) unit(s), ready for review."
    echo "pull_request=$(open_pull_request "${branch}")"
    echo "head=$(git rev-parse HEAD)"
}

sort_underway() {
    git rev-parse --verify --quiet "${SORT_REF}" >/dev/null
}

# Save every uncommitted change, untracked files included, as a commit on
# top of the tip, without touching the index or the working tree. Prints
# the commit.
save_work() {
    local index
    local tree

    index="$(git_dir)/unit-sort-index"
    cp "$(git rev-parse --git-path index)" "${index}"
    GIT_INDEX_FILE="${index}" git add -A
    tree="$(GIT_INDEX_FILE="${index}" git write-tree)"
    rm -f "${index}"

    git commit-tree "${tree}" -p HEAD -m "unit-sort: the work being sorted"
}

# Map each uncommitted change to the unit that wrote the lines it touches,
# or to the unit a placement names: --place <path>=<n|new>, --rest <n|new>.
# The work is saved, and the plan written, only when every change has a
# home; new work or an unsure change with no placement leaves nothing
# behind.
sort_plan() {
    local plan
    local saved
    local output

    plan="$(git_dir)/${SORT_PLAN}"

    if sort_underway; then
        fail "A sort is already under way here." \
            "Carry it on, or put its work back and clear it with:" \
            "    just unit-sort restore" \
            "    just unit-sort finish"
    fi

    if ! has_changes; then
        fail "There is nothing uncommitted to sort."
    fi

    saved="$(save_work)"

    rm -f "${plan}"
    # shellcheck disable=SC2046 # one argument per unit hash
    output="$(python3 "${SORT_SCRIPT}" plan "${plan}" "${saved}" "$@" $(units))" || exit 1
    echo "${output}"

    if [ -f "${plan}" ]; then
        git update-ref "${SORT_REF}" "${saved}"
    fi
}

sort_finish() {
    local plan

    plan="$(git_dir)/${SORT_PLAN}"

    if ! sort_underway; then
        fail "No sort is under way here."
    fi

    # Clear only when nothing can be lost: every change is folded into the
    # tip, or `restore` has put the saved work back in the tree.
    if ! python3 "${SORT_SCRIPT}" check "${plan}" >/dev/null 2>&1 &&
        ! git diff --quiet "${SORT_REF}" --; then
        fail "The sort's work is neither all folded nor back in the tree." \
            "Put it back with 'just unit-sort restore', then finish." \
            "The saved work is still under ${SORT_REF}."
    fi

    git update-ref -d "${SORT_REF}"
    rm -f "${plan}"
    echo "The sort is cleared."
}

command_sort() {
    local step="${1:-plan}"
    local plan

    [ "$#" -eq 0 ] || shift
    plan="$(git_dir)/${SORT_PLAN}"

    require_unit_branch
    require_no_operation

    # Placements alone mean the plan step: just unit-sort --rest 3
    case "${step}" in
        --place | --rest)
            sort_plan "${step}" "$@"
            return
            ;;
    esac

    case "${step}" in
        plan) sort_plan "$@" ;;
        write)
            [ "$#" -eq 1 ] || fail "Name the unit to write: just unit-sort write <n>"
            python3 "${SORT_SCRIPT}" write "${plan}" "$1"
            ;;
        check) python3 "${SORT_SCRIPT}" check "${plan}" ;;
        restore) python3 "${SORT_SCRIPT}" restore "${plan}" ;;
        finish) sort_finish ;;
        *) fail "unit-sort takes plan, write <n>, check, restore or finish, not \"${step}\"." \
            "Placements go with plan: just unit-sort --place <path>=<n|new> --rest <n|new>" ;;
    esac
}

main() {
    local command="${1:-}"

    if [ -z "${command}" ]; then
        usage
    fi

    shift

    case "${command}" in
        new) command_new "$@" ;;
        add) command_add "$@" ;;
        amend) command_amend "$@" ;;
        continue) command_continue ;;
        abort) command_abort ;;
        log) command_log ;;
        check) command_check ;;
        files) command_files "$@" ;;
        sync) command_sync ;;
        submit) command_submit ;;
        publish) command_publish "$@" ;;
        sort) command_sort "$@" ;;
        *) usage ;;
    esac
}

main "$@"
