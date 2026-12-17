#!/usr/bin/env bats
# Tests for turva-link.sh's settings: the hooks and the merge rules go in
# .claude/settings.local.json, which Turva's git ignores, never in the
# .claude/settings.json Turva commits.
#
# Each test has its own checkout named turva, so the script accepts it. The
# script copies the real Turva rules from this repository, which is
# harmless in a throwaway checkout.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../turva-link.sh"
    HOUSE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
    CHECKOUT="${BATS_TEST_TMPDIR}/turva"
    LOCAL="${CHECKOUT}/.claude/settings.local.json"
    SHARED="${CHECKOUT}/.claude/settings.json"

    git init -q -b main "${CHECKOUT}"
    mkdir -p "${CHECKOUT}/.claude"
    printf '%s\n' '**/.claude/*' '!/.claude/settings.json' > "${CHECKOUT}/.gitignore"
    commit .gitignore
}

# Commits the named file in the checkout.
commit() {
    git -C "${CHECKOUT}" add -- "$1"
    git -C "${CHECKOUT}" -c user.name=Test -c user.email=test@example.com \
        -c core.hooksPath=/dev/null -c commit.gpgsign=false commit -q -m "Add $1"
}

link() {
    (cd "${CHECKOUT}" && "${SCRIPT}" --quiet)
}

# How many hooks in the file run the command, across every event.
count() {
    python3 -c '
import json, sys
settings = json.load(open(sys.argv[1]))
print(sum(h["command"] == sys.argv[2]
          for groups in settings.get("hooks", {}).values()
          for g in groups for h in g["hooks"]))' "$1" "$2"
}

@test "puts the banner hooks and the merge rules in the local settings" {
    link

    [ "$(count "${LOCAL}" "${HOUSE}/scripts/notification/notification.sh")" -eq 1 ]
    [ "$(count "${LOCAL}" "${HOUSE}/scripts/notification/notification.sh needs-input")" -eq 2 ]
    [ "$(count "${LOCAL}" "${HOUSE}/scripts/turva-link.sh --quiet")" -eq 1 ]
    grep -q '"Bash(gh pr merge:\*)"' "${LOCAL}"
    [ ! -e "${SHARED}" ]
}

@test "leaves the settings Turva commits as they are" {
    printf '%s\n' '{ "attribution": { "commit": "" } }' > "${SHARED}"
    commit .claude/settings.json

    link

    [ "$(cat "${SHARED}")" = '{ "attribution": { "commit": "" } }' ]
    [ -z "$(git -C "${CHECKOUT}" status --short)" ]
    [ "$(count "${LOCAL}" "${HOUSE}/scripts/notification/notification.sh")" -eq 1 ]
}

@test "keeps what the local settings already hold" {
    printf '%s\n' '{ "permissions": { "allow": ["Workflow(claude-security:scan)"] } }' > "${LOCAL}"

    link

    grep -q 'Workflow(claude-security:scan)' "${LOCAL}"
    grep -q '"Bash(gh pr merge:\*)"' "${LOCAL}"
}

@test "moves an old untracked settings.json into the local settings, so no hook runs twice" {
    cat > "${SHARED}" <<JSON
{
  "permissions": { "allow": ["Bash(bats *)"], "defaultMode": "auto" },
  "hooks": {
    "Stop": [{ "hooks": [{ "type": "command", "command": "${HOUSE}/scripts/notification/notification.sh", "timeout": 15 }] }]
  }
}
JSON

    link

    [ ! -e "${SHARED}" ]
    grep -q 'Bash(bats \*)' "${LOCAL}"
    grep -q '"defaultMode": "auto"' "${LOCAL}"
    [ "$(count "${LOCAL}" "${HOUSE}/scripts/notification/notification.sh")" -eq 1 ]
}

@test "points an old project hook at the script here" {
    printf '%s\n' '{ "hooks": { "Stop": [{ "hooks": [{ "type": "command", "command": "$CLAUDE_PROJECT_DIR/s/notification/notification.sh" }] }] } }' > "${LOCAL}"

    link

    ! grep -q 'CLAUDE_PROJECT_DIR' "${LOCAL}"
    [ "$(count "${LOCAL}" "${HOUSE}/scripts/notification/notification.sh")" -eq 1 ]
}

@test "changes nothing when run again" {
    link
    first="$(cat "${LOCAL}")"

    link

    [ "$(cat "${LOCAL}")" = "${first}" ]
}
