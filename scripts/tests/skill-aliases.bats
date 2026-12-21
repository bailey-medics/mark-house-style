#!/usr/bin/env bats
# Tests that a skill's short name, such as /pub for /publish, runs with
# exactly the tools of the skill it stands for, so the two cannot drift.

setup() {
    SKILLS="${BATS_TEST_DIRNAME}/../../claude/skills"
}

# Prints one front matter field of a skill's SKILL.md.
field() {
    local skill="$1"
    local name="$2"

    sed -n '2,/^---$/p' "${SKILLS}/${skill}/SKILL.md" | grep "^${name}:"
}

@test "/pub has the same tools as /publish" {
    run diff <(field pub allowed-tools) <(field publish allowed-tools)

    [ "$status" -eq 0 ]
}

@test "/pub blocks the same tools as /publish" {
    run diff <(field pub disallowed-tools) <(field publish disallowed-tools)

    [ "$status" -eq 0 ]
}

@test "/pub is started only by a person, as /publish is" {
    run diff <(field pub disable-model-invocation) <(field publish disable-model-invocation)

    [ "$status" -eq 0 ]
    [ "$(field pub disable-model-invocation)" = "disable-model-invocation: true" ]
}

@test "/pub points to /publish's instructions" {
    run grep -F "readlink -f ~/.claude/skills/publish/SKILL.md" "${SKILLS}/pub/SKILL.md"

    [ "$status" -eq 0 ]
}
