#!/usr/bin/env bats
# Tests for update-mac.sh, the Mac's weekly Homebrew upgrade and report.
#
# brew, ssh, say and uname are stubs on PATH that record each call, and the
# banner is posted through a stub notifier app that records it as
# "notifier ...".
# brew prints BREW_OUTDATED for "outdated" and fails "update" when
# BREW_UPDATE_FAILS is set; ssh prints SSH_OUTPUT, or fails when SSH_FAILS
# is set. So nothing here upgrades anything or opens a connection.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../update-mac.sh"
    STUBS="${BATS_TEST_TMPDIR}/stubs"
    export CALLS="${BATS_TEST_TMPDIR}/calls"
    export UPDATES_STATE_DIR="${BATS_TEST_TMPDIR}/state"
    export UPDATES_CONFIG="${BATS_TEST_TMPDIR}/config"
    export UPDATES_NOW=1796000000
    export UPDATES_WEEKDAY=3
    export BREW_OUTDATED=""
    export BREW_UPDATE_FAILS=""
    export SSH_OUTPUT="checked 1795990000"
    export SSH_FAILS=""
    unset UPDATES_SERVER

    mkdir -p "$STUBS" "$UPDATES_STATE_DIR"
    : > "$CALLS"

    cat > "${STUBS}/brew" <<'STUB'
#!/bin/sh
echo "brew $*" >> "$CALLS"
if [ "$1" = "update" ] && [ -n "$BREW_UPDATE_FAILS" ]; then exit 1; fi
if [ "$1" = "outdated" ] && [ -n "$BREW_OUTDATED" ]; then printf '%s\n' "$BREW_OUTDATED"; fi
exit 0
STUB

    cat > "${STUBS}/ssh" <<'STUB'
#!/bin/sh
echo "ssh $*" >> "$CALLS"
if [ -n "$SSH_FAILS" ]; then exit 255; fi
printf '%s\n' "$SSH_OUTPUT"
STUB

    printf '#!/bin/sh\necho "say $*" >> "$CALLS"\n' > "${STUBS}/say"
    printf '#!/bin/sh\necho Darwin\n' > "${STUBS}/uname"
    chmod +x "${STUBS}"/*
    export PATH="${STUBS}:${PATH}"

    stub_notifier
}

# A notifier app for the banner scripts to post through, so no real banner
# appears.
stub_notifier() {
    local app="${BATS_TEST_TMPDIR}/updates-notifier.app"

    mkdir -p "${app}/Contents/MacOS"
    cat > "${app}/Contents/MacOS/terminal-notifier" <<'EOF'
#!/bin/sh
echo "notifier $*" >> "$CALLS"
EOF
    chmod +x "${app}/Contents/MacOS/terminal-notifier"

    export TURVA_NOTIFY_APP="${app}"
    export TURVA_NOTIFY_BANNERS="${BATS_TEST_TMPDIR}/banners"
}

# Writes this Mac's status as checked that many hours ago.
checked_hours_ago() {
    local hours="$1"

    echo "checked $((UPDATES_NOW - hours * 3600))" > "${UPDATES_STATE_DIR}/status"
}

called() {
    local pattern="$1"

    grep -qE -- "$pattern" "$CALLS"
}

# Fails the test if any recorded call matches. A bare `! grep` would not:
# bats only fails on a negated command when it is the test's last line.
no_call() {
    local pattern="$1"

    ! grep -qE -- "$pattern" "$CALLS"
}

@test "the first run upgrades and records what is still out of date" {
    BREW_OUTDATED="git (2.50.0) < 2.56.1
android-platform-tools (36.0.2) != 37.0.3"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    called '^brew upgrade'
    grep -qxF "stuck git: 2.50.0 is installed and 2.56.1 is on offer" "${UPDATES_STATE_DIR}/status"
    grep -qxF "stuck android-platform-tools: 36.0.2 is installed and 37.0.3 is on offer" "${UPDATES_STATE_DIR}/status"
}

@test "an upgrade that leaves nothing behind records only when it ran" {
    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(cat "${UPDATES_STATE_DIR}/status")" = "checked 1796000000" ]
}

@test "a line Homebrew words another way is still recorded" {
    BREW_OUTDATED="odd-tool"

    run "$SCRIPT"

    grep -qxF "stuck odd-tool" "${UPDATES_STATE_DIR}/status"
}

@test "when Homebrew cannot fetch its updates that is recorded and nothing is upgraded" {
    BREW_UPDATE_FAILS=1

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    grep -q "^failed Homebrew could not fetch its list of updates" "${UPDATES_STATE_DIR}/status"
    no_call '^brew upgrade'
}

@test "midweek with a recent upgrade nothing is upgraded" {
    checked_hours_ago 48

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    no_call '^brew'
}

@test "a Monday upgrades" {
    UPDATES_WEEKDAY=1
    checked_hours_ago 48

    run "$SCRIPT"

    called '^brew upgrade'
}

@test "a second run on the same Monday does not upgrade again" {
    UPDATES_WEEKDAY=1
    checked_hours_ago 2

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    no_call '^brew'
}

@test "a missed Monday is made up once the last upgrade is over a week old" {
    checked_hours_ago 200

    run "$SCRIPT"

    called '^brew upgrade'
}

@test "now upgrades whatever the day" {
    checked_hours_ago 2

    run "$SCRIPT" now

    called '^brew upgrade'
}

@test "the server's status is fetched and kept" {
    export UPDATES_SERVER=box
    checked_hours_ago 48
    SSH_OUTPUT="checked 1795990000
stuck remote-tool: it needs libthing"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    called '^ssh .*BatchMode=yes.* box '
    grep -qxF "stuck remote-tool: it needs libthing" "${UPDATES_STATE_DIR}/server.status"
}

@test "with no server named no connection is opened" {
    checked_hours_ago 48

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    no_call '^ssh'
}

@test "a server that cannot be reached keeps the last copy" {
    export UPDATES_SERVER=box
    checked_hours_ago 48
    echo "checked 1795000000" > "${UPDATES_STATE_DIR}/server.status"
    SSH_FAILS=1

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(cat "${UPDATES_STATE_DIR}/server.status")" = "checked 1795000000" ]
}

@test "an answer that is not a status file is thrown away" {
    export UPDATES_SERVER=box
    checked_hours_ago 48
    SSH_OUTPUT="Welcome to the server"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ ! -e "${UPDATES_STATE_DIR}/server.status" ]
}

@test "a banner is shown after an upgrade that left a problem" {
    BREW_OUTDATED="git (2.50.0) < 2.56.1"

    run "$SCRIPT"

    called '^notifier .*MacBook: 1 update is stuck: git'
}

@test "the banner is titled, grouped as updates and not spoken" {
    BREW_OUTDATED="git (2.50.0) < 2.56.1"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    called '^notifier -title Updates need attention -message MacBook: 1 update is stuck: git .*-group updates'
    no_call '^say'
}

@test "no banner is shown after a clean upgrade" {
    run "$SCRIPT"

    [ "$status" -eq 0 ]
    no_call '^notifier'
}

@test "between upgrades a problem already shown is not shown again" {
    export UPDATES_SERVER=box
    checked_hours_ago 48
    SSH_OUTPUT="checked 1795990000
stuck remote-tool: it needs libthing"
    "$SCRIPT"
    : > "$CALLS"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    no_call '^notifier'
}

@test "between upgrades a new problem on the server is shown" {
    export UPDATES_SERVER=box
    checked_hours_ago 48
    "$SCRIPT"
    SSH_OUTPUT="checked 1795990000
stuck remote-tool: it needs libthing"

    run "$SCRIPT"

    called '^notifier .*Server: 1 update is stuck: remote-tool'
}
