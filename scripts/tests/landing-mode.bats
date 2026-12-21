#!/usr/bin/env bats
# Tests for landing-mode.sh, which says whether a repository takes direct
# commits to main, stacked pull requests, or one pull request per piece of
# work.
#
# Each test has its own checkout, and a bare repository standing in for
# GitHub, so nothing reaches the network. A second pair stands in for
# mark-house-style, whose projects folder can declare "branch" and "local".

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../landing-mode.sh"
    GITHUB="${BATS_TEST_TMPDIR}/sample.git"
    CHECKOUT="${BATS_TEST_TMPDIR}/checkout"
    HOUSE_GITHUB="${BATS_TEST_TMPDIR}/house.git"
    HOUSE="${BATS_TEST_TMPDIR}/house"

    git init -q --bare -b main "${GITHUB}"
    git init -q -b main "${CHECKOUT}"
    git -C "${CHECKOUT}" remote add origin "${GITHUB}"

    git init -q --bare -b main "${HOUSE_GITHUB}"
    git init -q -b main "${HOUSE}"
    git -C "${HOUSE}" remote add origin "${HOUSE_GITHUB}"
    house_file README.md 'Mark house style.'
    export LANDING_MODE_HOUSE="${HOUSE}"
}

# Commits the text as the named file in the stand-in mark-house-style, and
# pushes it to main.
house_file() {
    mkdir -p "$(dirname "${HOUSE}/$1")"
    printf '%s\n' "$2" > "${HOUSE}/$1"
    git -C "${HOUSE}" add -- "$1"
    git -C "${HOUSE}" -c user.name=Test -c user.email=test@example.com \
        -c core.hooksPath=/dev/null -c commit.gpgsign=false commit -q -m "Add $1"
    git -C "${HOUSE}" push -q origin main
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

# --- branch, declared in mark-house-style --------------------------------

@test "the words in the repository's rules file here mean branch" {
    push_file AGENTS.md 'Never commit or push directly to `main`.'
    house_file projects/sample/rules/sample.md \
        '- **Sample takes one pull request per piece of work**, with one commit per unit.'
    lands_by branch
}

@test "the words count when wrapped across two lines" {
    house_file projects/sample/rules/sample.md $'Sample takes one pull request\n  per piece of work.'
    lands_by branch
}

@test "a rules file here without the words leaves pull requests" {
    house_file projects/sample/rules/sample.md 'Use British English.'
    lands_by pr
}

@test "another repository's rules file is not read" {
    house_file projects/other/rules/other.md 'Other takes one pull request per piece of work.'
    house_file projects/sample/rules/other.md 'Sample takes one pull request per piece of work.'
    lands_by pr
}

@test "branch here against direct commits there is an error, not a mode" {
    push_file CLAUDE.md 'This repository takes direct commits to `main`.'
    house_file projects/sample/rules/sample.md 'Sample takes one pull request per piece of work.'

    run "$SCRIPT" "${CHECKOUT}"
    [ "$status" -eq 1 ]
    [[ "$output" == *"says it takes direct commits"* ]]
    [ -z "$("$SCRIPT" "${CHECKOUT}" 2>/dev/null)" ]
}

@test "an unpushed rules file here changes nothing" {
    mkdir -p "${HOUSE}/projects/sample/rules"
    echo 'Sample takes one pull request per piece of work.' > "${HOUSE}/projects/sample/rules/sample.md"
    lands_by pr
}

@test "the name comes from the origin remote, with or without .git" {
    house_file projects/sample/rules/sample.md 'Sample takes one pull request per piece of work.'
    mv "${GITHUB}" "${BATS_TEST_TMPDIR}/sample"
    git -C "${CHECKOUT}" remote set-url origin "${BATS_TEST_TMPDIR}/sample/"
    lands_by branch
}

@test "a mark-house-style that cannot be fetched is an error, not a mode" {
    git -C "${HOUSE}" remote set-url origin "${BATS_TEST_TMPDIR}/gone.git"

    run "$SCRIPT" "${CHECKOUT}"
    [ "$status" -eq 1 ]
    [[ "$output" == *"mark-house-style's rules"* ]]
    [ -z "$("$SCRIPT" "${CHECKOUT}" 2>/dev/null)" ]
}

@test "saying it does not take one pull request per piece of work leaves pull requests" {
    for sentence in \
        'Sample no longer takes one pull request per piece of work.' \
        'Sample never takes one pull request per piece of work.' \
        'Sample does not take one pull request per piece of work.'; do
        house_file projects/sample/rules/sample.md "${sentence}"
        lands_by pr
    done
}

# --- local, declared in mark-house-style beside branch ------------------

@test "the words with branch in the rules file here mean local" {
    house_file projects/sample/rules/sample.md $'- **Sample takes one pull request per piece of work.**\n- **Sample keeps each piece of work local until it is published.**'

    lands_by local
}

@test "the local words count when wrapped across two lines" {
    house_file projects/sample/rules/sample.md $'Sample takes one pull request per piece of work. It keeps\n  each piece of work local until it is published.'

    lands_by local
}

@test "the local words without branch are an error, not a mode" {
    house_file projects/sample/rules/sample.md 'Sample keeps each piece of work local until it is published.'

    run "$SCRIPT" "${CHECKOUT}"

    [ "$status" -eq 1 ]
    [[ "$output" == *"not that it takes one pull request per piece of work"* ]]
    [ -z "$("$SCRIPT" "${CHECKOUT}" 2>/dev/null)" ]
}

@test "local here against direct commits there is an error, not a mode" {
    push_file CLAUDE.md 'This repository takes direct commits to `main`.'
    house_file projects/sample/rules/sample.md $'Sample takes one pull request per piece of work.\nSample keeps each piece of work local until it is published.'

    run "$SCRIPT" "${CHECKOUT}"

    [ "$status" -eq 1 ]
    [[ "$output" == *"says it takes direct commits"* ]]
}

@test "saying it does not keep work local leaves branch" {
    local sentence

    for sentence in \
        'Sample no longer keeps each piece of work local until it is published.' \
        'Sample never keeps each piece of work local until it is published.' \
        'Sample does not keep each piece of work local until it is published.'; do
        house_file projects/sample/rules/sample.md $'Sample takes one pull request per piece of work.\n'"${sentence}"
        lands_by branch
    done
}

@test "an unpushed local line here changes nothing" {
    house_file projects/sample/rules/sample.md 'Sample takes one pull request per piece of work.'
    echo 'Sample keeps each piece of work local until it is published.' >> "${HOUSE}/projects/sample/rules/sample.md"

    lands_by branch
}
