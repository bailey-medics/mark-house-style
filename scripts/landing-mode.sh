#!/usr/bin/env bash
# Says how work lands in a repository: "main" for direct commits to main
# through /cp, or "pr" for stacked pull requests through /crpd.
#
# Usage: landing-mode.sh [--new] [checkout]
#
# The repository decides, in the CLAUDE.md or AGENTS.md at its top, with
# the words "takes direct commits to `main`". There is no list of
# repositories here: it would be a second copy, free to disagree, in a
# public repository. /f and /cp both run this, so they always agree.
#
#   - The words are read from GitHub's main, after a fetch, never from the
#     checkout, so uncommitted work cannot change how it lands.
#   - Without the words it prints "pr". It does too when either file also
#     says never to commit or push directly to main, or says the
#     repository no longer takes direct commits.
#   - A checkout it cannot read or fetch is an error, with nothing on
#     standard output, so the caller stops rather than guesses.
#
# --new is for a repository so new that GitHub's main has neither file
# yet: only then are the checkout's own files read instead.
set -euo pipefail

# The backticks are Markdown's, not a command to run.
# shellcheck disable=SC2016
readonly DIRECT='takes direct commits to `main`'
# shellcheck disable=SC2016
readonly REFUSED='(never|not|no longer) takes? direct commits|never (commit|push|commit or push|push or commit) (directly )?to `main`'

fail() {
    echo "✗ $1" >&2
    exit 1
}

# Prints the instruction files on GitHub's main, or nothing when it has none.
github_text() {
    local top="$1"
    local names
    local name

    if ! git -C "${top}" rev-parse --verify --quiet refs/remotes/origin/main >/dev/null; then
        return 0
    fi

    names="$(git -C "${top}" ls-tree --name-only refs/remotes/origin/main -- CLAUDE.md AGENTS.md)" || return 1

    for name in ${names}; do
        git -C "${top}" show "refs/remotes/origin/main:${name}" || return 1
        echo
    done
}

# Prints the checkout's own instruction files, or nothing when it has none.
checkout_text() {
    local top="$1"
    local name

    for name in CLAUDE.md AGENTS.md; do
        if [ -f "${top}/${name}" ]; then
            cat "${top}/${name}" || return 1
            echo
        fi
    done
}

main() {
    local new=false
    local checkout
    local top
    local text

    if [ "${1:-}" = "--new" ]; then
        new=true
        shift
    fi

    if [ "$#" -gt 1 ]; then
        fail "Usage: landing-mode.sh [--new] [checkout]"
    fi

    checkout="${1:-.}"
    top="$(git -C "${checkout}" rev-parse --show-toplevel 2>/dev/null)" ||
        fail "${checkout} is not a git checkout."
    git -C "${top}" fetch --quiet origin ||
        fail "Could not fetch ${top} from GitHub, so how it lands work is not known."
    text="$(github_text "${top}")" ||
        fail "Could not read the instructions on GitHub's main for ${top}."

    if [ -z "${text}" ] && [ "${new}" = true ]; then
        text="$(checkout_text "${top}")" || fail "Could not read the instructions in ${top}."
    fi

    # On one line, so a sentence wrapped across two still matches.
    text="$(tr -s '[:space:]' ' ' <<<"${text}")"

    if grep -qiF -- "${DIRECT}" <<<"${text}" && ! grep -qiE -- "${REFUSED}" <<<"${text}"; then
        echo main
    else
        echo pr
    fi
}

main "$@"
