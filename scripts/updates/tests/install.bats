#!/usr/bin/env bats
# Tests for install.sh, which puts the update check on a machine.
#
# uname is a stub that answers with FAKE_OS. crontab keeps its table in a
# file in the test's own folder, and launchctl and id only record or
# answer. HOME is the test's own folder, so no real crontab, agent or
# shell start-up file is touched. apt and apt-get are quiet stubs, since
# the Linux install runs the check once.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../install.sh"
    STUBS="${BATS_TEST_TMPDIR}/stubs"
    export CALLS="${BATS_TEST_TMPDIR}/calls"
    export CRONTAB="${BATS_TEST_TMPDIR}/crontab"
    export HOME="${BATS_TEST_TMPDIR}/home"
    export UPDATES_STATE_DIR="${BATS_TEST_TMPDIR}/state"
    export UPDATES_CONFIG="${HOME}/.config/updates-check/config"
    export UPDATES_APT_HISTORY="${BATS_TEST_TMPDIR}/history.log"
    export TURVA_NOTIFY_QUEUE="${BATS_TEST_TMPDIR}/banners.jsonl"
    export FAKE_OS=Linux

    mkdir -p "$STUBS" "$HOME"
    : > "$CALLS"

    printf '#!/bin/sh\necho "$FAKE_OS"\n' > "${STUBS}/uname"
    printf '#!/bin/sh\necho "launchctl $*" >> "$CALLS"\n' > "${STUBS}/launchctl"
    printf '#!/bin/sh\necho 501\n' > "${STUBS}/id"
    printf '#!/bin/sh\n' > "${STUBS}/apt"
    printf '#!/bin/sh\n' > "${STUBS}/apt-get"

    cat > "${STUBS}/crontab" <<'STUB'
#!/bin/sh
if [ "$1" = "-l" ]; then
    [ -e "$CRONTAB" ] || exit 1
    cat "$CRONTAB"
else
    cat > "$CRONTAB"
fi
STUB
    chmod +x "${STUBS}"/*
    export PATH="${STUBS}:${PATH}"
}

@test "on Linux the check goes into the crontab for Mondays at 06:00" {
    run "$SCRIPT"

    [ "$status" -eq 0 ]
    grep -qE '^0 6 \* \* 1 .*/check-server\.sh ' "$CRONTAB"
}

@test "on Linux an install over the old 04:30 line leaves only the new one" {
    echo "30 4 * * 1 /old/check-server.sh # mark-house-style updates check" > "$CRONTAB"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(grep -c 'check-server.sh' "$CRONTAB")" -eq 1 ]
    grep -qE '^0 6 \* \* 1 ' "$CRONTAB"
}

@test "on Linux the banner is added to the shell's start-up file once" {
    "$SCRIPT"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(grep -c 'updates-banner.sh' "${HOME}/.bashrc")" -eq 1 ]
}

@test "on Linux a second install leaves one line and keeps the others" {
    echo "0 1 * * * /usr/local/bin/other-job" > "$CRONTAB"
    "$SCRIPT"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(grep -c 'check-server.sh' "$CRONTAB")" -eq 1 ]
    grep -qxF "0 1 * * * /usr/local/bin/other-job" "$CRONTAB"
}

@test "on Linux the check runs once straight away" {
    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ -e "${UPDATES_STATE_DIR}/status" ]
}

@test "on a Mac the agent runs the update at 04:30 and is loaded" {
    FAKE_OS=Darwin
    plist="${HOME}/Library/LaunchAgents/com.mark-house-style.updates.plist"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    grep -q '/update-mac.sh</string>' "$plist"
    grep -A1 '<key>Hour</key>' "$plist" | grep -q '<integer>4</integer>'
    grep -A1 '<key>Minute</key>' "$plist" | grep -q '<integer>30</integer>'
    grep -q "^launchctl bootstrap gui/501 ${plist}" "$CALLS"
}

@test "on a Mac the banner is added to the shell's start-up file once" {
    FAKE_OS=Darwin
    echo "export EDITOR=vim" > "${HOME}/.zshrc"
    "$SCRIPT"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(grep -c 'updates-banner.sh' "${HOME}/.zshrc")" -eq 1 ]
    grep -qxF "export EDITOR=vim" "${HOME}/.zshrc"
}

@test "on a Mac the example settings are copied only when there are none" {
    FAKE_OS=Darwin
    mkdir -p "$(dirname "$UPDATES_CONFIG")"
    echo "UPDATES_SERVER=box" > "$UPDATES_CONFIG"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(cat "$UPDATES_CONFIG")" = "UPDATES_SERVER=box" ]
}

@test "on a Mac with no settings the example is put in place" {
    FAKE_OS=Darwin

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    grep -q '^UPDATES_SERVER=' "$UPDATES_CONFIG"
}

@test "any other system is refused" {
    FAKE_OS=FreeBSD

    run "$SCRIPT"

    [ "$status" -eq 1 ]
    [[ "$output" == *"No update check is written for FreeBSD"* ]]
}
