#!/usr/bin/env bats
# Tests for landing-mode.sh, which says whether a repository takes direct
# commits to main or pull requests.
#
# Each test has its own checkout, and a bare repository standing in for
# GitHub, so nothing reaches the network.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../landing-mode.sh"
    GITHUB="${BATS_TEST_TMPDIR}/github.git"
    CHECKOUT="${BATS_TEST_TMPDIR}/checkout"

    git init -q --bare -b main "${GITHUB}"
    git init -q -b main "${CHECKOUT}"
    git -C "${CHECKOUT}" remote add origin "${GITHUB}"
}

# Commits the text as the named file, and pushes it to main.
push_file() {
    printf '%s\n' "$2" > "${CHECKOUT}/$1"
    git -C "${CHECKOUT}" add -- "$1"
    git -C "${CHECKOUT}" -c user.name=Test -c user.email=test@example.com \
        -c core.hooksPath=/dev/null -c commit.gpgsign=false commit -q -m "Add $1"
    git -C "${CHECKOUT}" push -q origin main
}

# Runs the script and checks it prints only the mode given.
lands_by() {
    local mode="$1"
    shift

    run "$SCRIPT" "$@" "${CHECKOUT}"
    [ "$status" -eq 0 ]
    [ "$output" = "${mode}" ]
}

@test "the words in CLAUDE.md mean main" {
    push_file CLAUDE.md '- **Kaiku takes direct commits to `main`.** There are no branches.'
    lands_by main
}

@test "the words in AGENTS.md mean main" {
    push_file AGENTS.md 'Arnie takes direct commits to `main`: no pull request.'
    lands_by main
}

@test "the words still count when wrapped across two lines" {
    push_file CLAUDE.md $'- **This repository takes direct\n  commits to `main`.**'
    lands_by main
}

@test "instructions without the words mean pull requests" {
    push_file CLAUDE.md 'Use British English.'
    lands_by pr
}

@test "no instructions at all mean pull requests" {
    push_file README.md 'This README takes direct commits to `main`.'
    lands_by pr
}

@test "a rule against direct commits in the other file wins" {
    push_file CLAUDE.md 'This repository takes direct commits to `main`.'
    push_file AGENTS.md $'Never commit or push directly\nto `main`.'
    lands_by pr
}

@test "saying it no longer takes direct commits means pull requests" {
    push_file CLAUDE.md 'This repository no longer takes direct commits to `main`.'
    lands_by pr
}

@test "never committing unless asked is not a rule against direct commits" {
    push_file CLAUDE.md 'It takes direct commits to `main`. Never commit or push unless asked.'
    lands_by main
}

@test "an uncommitted or unpushed line changes nothing, even with --new" {
    push_file CLAUDE.md 'Use British English.'
    echo 'This repository takes direct commits to `main`.' > "${CHECKOUT}/CLAUDE.md"
    lands_by pr
    lands_by pr --new

    git -C "${CHECKOUT}" -c user.name=Test -c user.email=test@example.com \
        -c core.hooksPath=/dev/null -c commit.gpgsign=false commit -q -a -m "Not pushed"
    lands_by pr
    lands_by pr --new
}

@test "a change on GitHub is fetched first" {
    push_file CLAUDE.md 'This repository takes direct commits to `main`.'
    git clone -q "${GITHUB}" "${BATS_TEST_TMPDIR}/behind"
    push_file CLAUDE.md 'Every change goes through a pull request.'

    run "$SCRIPT" "${BATS_TEST_TMPDIR}/behind"
    [ "$status" -eq 0 ]
    [ "$output" = "pr" ]
}

@test "a new repository's own file counts only with --new" {
    echo 'This repository takes direct commits to `main`.' > "${CHECKOUT}/CLAUDE.md"
    lands_by pr
    lands_by main --new
}

@test "it works from a folder inside the checkout" {
    push_file CLAUDE.md 'This repository takes direct commits to `main`.'
    mkdir "${CHECKOUT}/docs"
    cd "${CHECKOUT}/docs"

    run "$SCRIPT"
    [ "$status" -eq 0 ]
    [ "$output" = "main" ]
}

@test "a failed fetch is an error, not a mode" {
    push_file CLAUDE.md 'This repository takes direct commits to `main`.'
    git -C "${CHECKOUT}" remote set-url origin "${BATS_TEST_TMPDIR}/gone.git"

    run "$SCRIPT" "${CHECKOUT}"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Could not fetch"* ]]
    [ -z "$("$SCRIPT" "${CHECKOUT}" 2>/dev/null)" ]
}

@test "a folder that is not a checkout is an error" {
    mkdir "${BATS_TEST_TMPDIR}/plain"

    run "$SCRIPT" "${BATS_TEST_TMPDIR}/plain"
    [ "$status" -eq 1 ]
    [[ "$output" == *"is not a git checkout"* ]]
}
