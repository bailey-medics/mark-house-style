#!/usr/bin/env bash
# Says how work lands in a repository: "main" for direct commits to main
# through /cp, "pr" for stacked pull requests through /crpd, "branch" for
# one branch and one pull request per piece of work, with one commit per
# unit, also through /crpd, or "local" for the same branch kept on this
# machine until /publish pushes it.
#
# Usage: landing-mode.sh [--new] [checkout]
#
# The repository decides "main" or "pr", in the CLAUDE.md or AGENTS.md at
# its top, with the words "takes direct commits to `main`". There is no
# list of repositories here: it would be a second copy, free to disagree,
# in a public repository. /f and /cp both run this, so they always agree.
#
#   - The words are read from GitHub's main, after a fetch, never from the
#     checkout, so uncommitted work cannot change how it lands.
#   - Without the words it prints "pr". It does too when either file also
#     says never to commit or push directly to main, or says the
#     repository no longer takes direct commits.
#   - A checkout it cannot read or fetch is an error, with nothing on
#     standard output, so the caller stops rather than guesses.
#
# "branch" is the one exception to the repository deciding. It is declared
# in this repository, in projects/<name>/rules/<name>.md, with the words
# "takes one pull request per piece of work", because it is Mark's own way
# of working in a repository whose instructions are shared with others,
# and those are not his alone to change. <name> is the last part of the
# repository's GitHub name: turva-uk/turva gives turva.
#
#   - Only that one file is read, and only for "branch". "main" and "pr"
#     are still decided by the repository's own files.
#   - A file that says the repository never, or no longer, takes one pull
#     request per piece of work does not declare it.
#   - It is read from this repository's GitHub main too, after a fetch,
#     for the same reason as above.
#   - A repository whose own files say it takes direct commits, while the
#     file here says "branch", is an error: the two disagree, and neither
#     may be guessed.
#
# "local" is declared beside "branch", in the same file, with the words
# "keeps each piece of work local until it is published". It is Mark's own
# way of working too, for the same reason.
#
#   - It needs "branch" declared as well: a local piece of work is a unit
#     branch that has not been pushed yet. The words without "branch" are
#     an error, because the file says two things that do not fit.
#   - A file that says the repository never, or no longer, keeps work
#     local does not declare it.
#
# --new is for a repository so new that GitHub's main has neither file
# yet: only then are the checkout's own files read instead.
#
# LANDING_MODE_HOUSE names the mark-house-style checkout to read the
# projects folder from. It is for the tests; unset, it is the checkout this
# script is in.
set -euo pipefail

# The backticks are Markdown's, not a command to run.
# shellcheck disable=SC2016
readonly DIRECT='takes direct commits to `main`'
# shellcheck disable=SC2016
readonly REFUSED='(never|not|no longer) takes? direct commits|never (commit|push|commit or push|push or commit) (directly )?to `main`'

readonly ONE_PULL_REQUEST='takes one pull request per piece of work'
readonly NOT_ONE_PULL_REQUEST='(never|not|no longer) takes? one pull request per piece of work'

readonly KEPT_LOCAL='keeps each piece of work local until it is published'
readonly NOT_KEPT_LOCAL='(never|not|no longer) keeps? each piece of work local'

HOUSE="${LANDING_MODE_HOUSE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
readonly HOUSE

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

# The last part of the repository's GitHub name, from its origin remote:
# https://github.com/turva-uk/turva.git and git@github.com:turva-uk/turva
# both give turva.
repository_name() {
    local url
    local name

    url="$(git -C "$1" remote get-url origin)" || return 1
    name="${url%/}"
    name="${name%.git}"
    name="${name##*/}"
    name="${name##*:}"

    echo "${name}"
}

# Prints this repository's rules file for the named repository, as it is on
# GitHub's main, or nothing when there is none. Fails when GitHub's main
# cannot be fetched or read.
house_text() {
    local name="$1"
    local path="projects/${name}/rules/${name}.md"

    git -C "${HOUSE}" fetch --quiet origin || return 1

    if git -C "${HOUSE}" cat-file -e "refs/remotes/origin/main:${path}" 2>/dev/null; then
        git -C "${HOUSE}" show "refs/remotes/origin/main:${path}"
    fi
}

main() {
    local new=false
    local checkout
    local top
    local text
    local name
    local house
    local mode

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

    name="$(repository_name "${top}")" ||
        fail "${top} has no origin remote, so its name on GitHub is not known."
    house="$(house_text "${name}")" ||
        fail "Could not read mark-house-style's rules for ${name} on GitHub's main."

    # On one line, so a sentence wrapped across two still matches.
    text="$(tr -s '[:space:]' ' ' <<<"${text}")"
    house="$(tr -s '[:space:]' ' ' <<<"${house}")"

    if grep -qiF -- "${DIRECT}" <<<"${text}" && ! grep -qiE -- "${REFUSED}" <<<"${text}"; then
        mode="main"
    else
        mode="pr"
    fi

    if grep -qiF -- "${ONE_PULL_REQUEST}" <<<"${house}" &&
        ! grep -qiE -- "${NOT_ONE_PULL_REQUEST}" <<<"${house}"; then
        if [ "${mode}" = "main" ]; then
            fail "${name} says it takes direct commits to main, but projects/${name}/rules/${name}.md says it takes one pull request per piece of work."
        fi

        mode="branch"
    fi

    if grep -qiF -- "${KEPT_LOCAL}" <<<"${house}" &&
        ! grep -qiE -- "${NOT_KEPT_LOCAL}" <<<"${house}"; then
        if [ "${mode}" != "branch" ]; then
            fail "projects/${name}/rules/${name}.md says ${name} keeps each piece of work local, but not that it takes one pull request per piece of work."
        fi

        mode="local"
    fi

    echo "${mode}"
}

main "$@"
