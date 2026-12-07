#!/usr/bin/env bats
# Tests for updates-banner.sh, which turns the status files into the lines
# shown on the Mac.
#
# uname is a stub that says Darwin, so the lines are labelled as the Mac
# labels them. The status files and settings are in the test's own folder.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../updates-banner.sh"
    STUBS="${BATS_TEST_TMPDIR}/stubs"
    export UPDATES_STATE_DIR="${BATS_TEST_TMPDIR}/state"
    export UPDATES_CONFIG="${BATS_TEST_TMPDIR}/config"
    export UPDATES_NOW=1796000000
    unset UPDATES_SERVER

    mkdir -p "$STUBS" "$UPDATES_STATE_DIR"
    printf '#!/bin/sh\necho Darwin\n' > "${STUBS}/uname"
    chmod +x "${STUBS}/uname"
    export PATH="${STUBS}:${PATH}"

    echo "checked ${UPDATES_NOW}" > "${UPDATES_STATE_DIR}/status"
}

@test "nothing is printed when all is well" {
    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "one stuck update is named with its reason" {
    echo "stuck remote-tool: it needs libthing (>= 2)" >> "${UPDATES_STATE_DIR}/status"

    run "$SCRIPT"

    [ "$output" = "MacBook: 1 update is stuck: remote-tool (it needs libthing (>= 2))" ]
}

@test "several stuck updates are counted and named" {
    printf 'stuck git: old\nstuck node: old\nstuck deno: old\n' >> "${UPDATES_STATE_DIR}/status"

    run "$SCRIPT"

    [ "$output" = "MacBook: 3 updates are stuck: git, node, deno" ]
}

@test "a failure is shown in its own words" {
    echo "failed Homebrew could not fetch its list of updates" >> "${UPDATES_STATE_DIR}/status"

    run "$SCRIPT"

    [ "$output" = "MacBook: Homebrew could not fetch its list of updates" ]
}

@test "a check that has not run for over a week is a problem" {
    echo "checked $((UPDATES_NOW - 9 * 86400))" > "${UPDATES_STATE_DIR}/status"

    run "$SCRIPT"

    [ "$output" = "MacBook: the last update check seen is 9 days old" ]
}

@test "a machine with no status file says no check has been seen" {
    rm "${UPDATES_STATE_DIR}/status"

    run "$SCRIPT"

    [ "$output" = "MacBook: no update check has been seen yet" ]
}

@test "a server named in the settings with nothing fetched says so" {
    echo "UPDATES_SERVER=box" > "$UPDATES_CONFIG"

    run "$SCRIPT"

    [ "$output" = "Server: no update check has been seen yet" ]
}

@test "the example's placeholder names no server" {
    echo "UPDATES_SERVER=<the name ssh knows the server by>" > "$UPDATES_CONFIG"

    run "$SCRIPT"

    [ -z "$output" ]
}

@test "the server's problems are labelled as the server's" {
    printf 'checked %s\nstuck remote-tool: it needs libthing\n' "$UPDATES_NOW" > "${UPDATES_STATE_DIR}/server.status"

    run "$SCRIPT"

    [ "$output" = "Server: 1 update is stuck: remote-tool (it needs libthing)" ]
}

@test "a server status that is stale is a problem even with none listed" {
    echo "checked $((UPDATES_NOW - 12 * 86400))" > "${UPDATES_STATE_DIR}/server.status"

    run "$SCRIPT"

    [ "$output" = "Server: the last update check seen is 12 days old" ]
}
