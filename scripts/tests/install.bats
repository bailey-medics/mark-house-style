#!/usr/bin/env bats
# Tests for install.sh, which links mark-house-style into the home folder.
# HOME is the test's own folder, so nothing real is linked or edited.

bats_require_minimum_version 1.5.0

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../install.sh"
    export HOME="${BATS_TEST_TMPDIR}/home"
    unset XDG_CONFIG_HOME

    mkdir -p "${HOME}"
}

@test "the t and jg aliases are taken out, and the rest of the file kept" {
    cat >"${HOME}/.bashrc" <<'EOF'
export EDITOR=vim
alias t='just -g'
alias jg='just -g'
alias j='just'
EOF

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(cat "${HOME}/.bashrc")" = $'export EDITOR=vim\nalias j=\'just\'' ]
    [[ "$output" == *"alias t='just -g' removed"* ]]
    [[ "$output" == *"alias jg='just -g' removed"* ]]
}

@test "no alias is added to a shell file that has none" {
    printf 'export EDITOR=vim\n' >"${HOME}/.zshrc"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(cat "${HOME}/.zshrc")" = "export EDITOR=vim" ]
}

@test "a missing shell file is left missing" {
    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ ! -e "${HOME}/.bashrc" ]
    [ ! -e "${HOME}/.zshrc" ]
}

@test "running it twice changes nothing more" {
    printf "alias t='just -g'\n" >"${HOME}/.bashrc"
    "$SCRIPT" >/dev/null

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ ! -s "${HOME}/.bashrc" ]
    [[ "$output" != *"removed"* ]]
}

@test "the global justfile is linked for just -g and for imports" {
    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ -L "${HOME}/.config/just/justfile" ]
    [ "$(readlink "${HOME}/.config/just/justfile")" = "$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)/just/justfile" ]
}

@test "tmux loads the tab titles, once, after what is already there" {
    printf 'set -g mouse on\n' >"${HOME}/.tmux.conf"
    titles_line="source-file $(cd "${BATS_TEST_DIRNAME}/../.." && pwd)/scripts/tmux/titles.conf"

    run "$SCRIPT"
    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(head -1 "${HOME}/.tmux.conf")" = "set -g mouse on" ]
    [ "$(tail -1 "${HOME}/.tmux.conf")" = "${titles_line}" ]
    [ "$(grep -cxF "${titles_line}" "${HOME}/.tmux.conf")" -eq 1 ]
}

@test "a missing tmux config is made with the tab titles in it" {
    run "$SCRIPT"

    [ "$status" -eq 0 ]
    grep -q "scripts/tmux/titles.conf" "${HOME}/.tmux.conf"
}

@test "a link left pointing at a skill that has gone is taken out" {
    house="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
    mkdir -p "${HOME}/.claude/skills"
    ln -s "${house}/claude/skills/t-crpd" "${HOME}/.claude/skills/t-crpd"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ ! -L "${HOME}/.claude/skills/t-crpd" ]
    [ -L "${HOME}/.claude/skills/crpd" ]
    [[ "$output" == *"t-crpd: removed"* ]]
}

@test "a broken link to somewhere else is left alone" {
    mkdir -p "${HOME}/.claude/skills"
    ln -s "${BATS_TEST_TMPDIR}/nowhere" "${HOME}/.claude/skills/somebody-else"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ -L "${HOME}/.claude/skills/somebody-else" ]
}

# Prints how many times the chat state hook is set for an event.
chat_state_hooks() {
    jq --arg event "$1" \
        '[.hooks[$event][]?.hooks[] | select(.command | endswith("/claude/hooks/chat-state.py"))] | length' \
        "${HOME}/.claude/settings.json"
}

@test "the chat state hook is added once for each event, and is never async" {
    run "$SCRIPT"
    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(chat_state_hooks SessionStart)" -eq 1 ]
    [ "$(chat_state_hooks UserPromptSubmit)" -eq 1 ]
    command="$(jq -r '.hooks.UserPromptSubmit[0].hooks[0].command' "${HOME}/.claude/settings.json")"
    [ -x "${command}" ]
    [ "$(jq '.hooks.UserPromptSubmit[0].hooks[0].async' "${HOME}/.claude/settings.json")" = "null" ]
}

@test "hooks and settings already there are kept" {
    mkdir -p "${HOME}/.claude"
    echo '{"model": "opus", "hooks": {"UserPromptSubmit": [{"hooks": [{"type": "command", "command": "mine"}]}]}}' \
        >"${HOME}/.claude/settings.json"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(jq -r .model "${HOME}/.claude/settings.json")" = "opus" ]
    [ "$(jq -r '.hooks.UserPromptSubmit[0].hooks[0].command' "${HOME}/.claude/settings.json")" = "mine" ]
    [ "$(chat_state_hooks UserPromptSubmit)" -eq 1 ]
}

@test "the build skill is linked, with its guide, its blocks and its hook" {
    house="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    skill="${HOME}/.claude/skills/build-user-story"
    [ "$(readlink "${skill}")" = "${house}/claude/skills/build-user-story" ]
    [ -s "${skill}/turva.md" ]
    # Only typing it may start it.
    grep -qx "disable-model-invocation: true" "${skill}/SKILL.md"
    blocked="$(grep '^disallowed-tools:' "${skill}/SKILL.md")"
    for tool in "Bash(git commit:*)" "Bash(git push:*)" "Bash(gh:*)" Agent WebSearch WebFetch; do
        [[ "${blocked}" == *"${tool}"* ]]
    done
    allowed="$(grep '^allowed-tools:' "${skill}/SKILL.md")"
    [[ "${allowed}" == *"Bash(uv run --project ~/github/kaiku kaiku check-build:*)"* ]]
    # disallowed-tools ends at the next message, and this hook does not.
    hook="claude/hooks/block-publishing.py"
    grep -qF "command: \"~/github/mark-house-style/${hook}\"" "${skill}/SKILL.md"
    [ -x "${house}/${hook}" ]
}

@test "the cp skill is linked, can be started by f and never force-pushes" {
    house="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(readlink "${HOME}/.claude/skills/cp")" = "${house}/claude/skills/cp" ]
    # /f starts it for each unit of a main run, so it must not be by hand only.
    run ! grep -q "^disable-model-invocation:" "${house}/claude/skills/cp/SKILL.md"
    grep -q "^disallowed-tools:.*Bash(git push --force:\*)" "${house}/claude/skills/cp/SKILL.md"
}

@test "the r skill is linked, can only be run by hand and never commits or pushes" {
    house="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
    skill="${house}/claude/skills/r/SKILL.md"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(readlink "${HOME}/.claude/skills/r")" = "${house}/claude/skills/r" ]
    grep -qx "disable-model-invocation: true" "${skill}"
    grep -q "^disallowed-tools:.*Bash(git commit:\*)" "${skill}"
    grep -q "^disallowed-tools:.*Bash(git push:\*)" "${skill}"
    grep -q "^disallowed-tools:.*Bash(just stu:\*)" "${skill}"
}

@test "the arpd skill is linked, can only be run by hand and never merges or renames a branch" {
    house="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
    skill="${house}/claude/skills/arpd/SKILL.md"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(readlink "${HOME}/.claude/skills/arpd")" = "${house}/claude/skills/arpd" ]
    grep -qx "disable-model-invocation: true" "${skill}"
    grep -q "^disallowed-tools:.*Bash(gh pr merge:\*)" "${skill}"
    grep -q "^disallowed-tools:.*Bash(git commit:\*)" "${skill}"
    grep -q "^disallowed-tools:.*Bash(git branch -m:\*)" "${skill}"
}

@test "the shared stack-landing rules are not linked as a skill, and both landing skills read them" {
    house="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ -f "${house}/claude/skills/stack-landing.md" ]
    [ ! -e "${HOME}/.claude/skills/stack-landing.md" ]
    grep -q "skills/crpd/../stack-landing.md" "${house}/claude/skills/crpd/SKILL.md"
    grep -q "skills/arpd/../stack-landing.md" "${house}/claude/skills/arpd/SKILL.md"
}
