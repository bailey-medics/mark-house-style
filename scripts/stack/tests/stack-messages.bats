#!/usr/bin/env bats
# Tests that the stack recipes pass a commit message through as text.
#
# just pastes a "{{message}}" interpolation into a recipe's script before
# bash reads it, so a backtick in the message ran as a command. The
# recipes now take the message as a positional argument. stack-update is
# the one that runs without a real stack, so it stands for all three:
# stack-new, stack-add and stack-update.

setup() {
    RECIPES="${BATS_TEST_DIRNAME}/../../../just/stack.just"
    STUB="${BATS_TEST_TMPDIR}/stub"

    # `gh stack view` prints nothing, which reads as "not in a stack".
    mkdir -p "${STUB}/bin"
    printf '#!/bin/sh\nexit 0\n' > "${STUB}/bin/gh"
    chmod +x "${STUB}/bin/gh"
    export PATH="${STUB}/bin:${PATH}"

    export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig"
    export GIT_CONFIG_NOSYSTEM=1
    git config --global user.name "Test"
    git config --global user.email "test@example.com"
    git config --global init.defaultBranch main

    cd "${BATS_TEST_TMPDIR}"
    git init --quiet work
    cd work
    echo "one" > one.txt
    git add one.txt
    git commit --quiet -m "First"
}

@test "stack-update rewords with a message holding a backtick, as text" {
    echo "more" >> one.txt

    run just --justfile "${RECIPES}" stack-update 'fix: `echo ran` stays text'

    [ "${status}" -eq 0 ]
    [ "$(git log -1 --format=%s)" = 'fix: `echo ran` stays text' ]
}

@test "stack-update with a dollar sign in the message keeps it" {
    run just --justfile "${RECIPES}" stack-update 'fix: keep $HOME literal'

    [ "${status}" -eq 0 ]
    [ "$(git log -1 --format=%s)" = 'fix: keep $HOME literal' ]
}
