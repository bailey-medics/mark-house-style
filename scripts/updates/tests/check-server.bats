#!/usr/bin/env bats
# Tests for check-server.sh, the server's check for updates left behind.
#
# apt and apt-get are stubs on PATH. apt lists the packages named in
# WAITING as upgradable; apt-get refuses a dry run for those also named in
# REFUSED. The package log is a file in the test's own folder, so nothing
# here reads or changes the real machine.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../check-server.sh"
    STUBS="${BATS_TEST_TMPDIR}/stubs"
    export UPDATES_STATE_DIR="${BATS_TEST_TMPDIR}/state"
    export UPDATES_APT_HISTORY="${BATS_TEST_TMPDIR}/history.log"
    export UPDATES_NOW=1796000000
    export TURVA_NOTIFY_QUEUE="${BATS_TEST_TMPDIR}/banners.jsonl"
    export WAITING=""
    export REFUSED=""

    mkdir -p "$STUBS"

    cat > "${STUBS}/apt" <<'STUB'
#!/bin/sh
echo "Listing..."
for name in $WAITING; do echo "${name}/stable 2.0 amd64 [upgradable from: 1.0]"; done
STUB

    cat > "${STUBS}/apt-get" <<'STUB'
#!/bin/sh
for name in $REFUSED; do
    if [ "$4" = "$name" ]; then
        echo "The following packages have unmet dependencies:"
        echo " ${name} : Depends: libthing (>= 2) but 1 is to be installed"
        exit 100
    fi
done
STUB
    chmod +x "${STUBS}"/*
    export PATH="${STUBS}:${PATH}"

    upgrade_ran_days_ago 2 > "$UPDATES_APT_HISTORY"
}

# Prints a package log entry for a full upgrade that many days ago.
upgrade_ran_days_ago() {
    local days="$1"

    echo "Start-Date: $(date -d "@$((UPDATES_NOW - days * 86400))" '+%Y-%m-%d  %H:%M:%S')"
    echo "Commandline: apt-get -yq full-upgrade"
}

status() {
    cat "${UPDATES_STATE_DIR}/status"
}

@test "an update the package tool refuses is recorded with its reason" {
    WAITING="remote-tool"
    REFUSED="remote-tool"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [[ "$(status)" == *"stuck remote-tool: it needs libthing (>= 2) but 1 is to be installed"* ]]
}

@test "an update that would install is only new, and is not recorded" {
    WAITING="browser remote-tool"
    REFUSED="remote-tool"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [[ "$(status)" != *"browser"* ]]
    [[ "$(status)" == *"stuck remote-tool"* ]]
}

@test "with nothing waiting the status holds only when it was checked" {
    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(status)" = "checked 1796000000" ]
}

@test "a refusal with no reason given is still recorded" {
    WAITING="remote-tool"
    printf '#!/bin/sh\nexit 100\n' > "${STUBS}/apt-get"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [[ "$(status)" == *"stuck remote-tool: the package tool refused it"* ]]
}

@test "a weekly full upgrade that has stopped running is recorded" {
    upgrade_ran_days_ago 9 > "$UPDATES_APT_HISTORY"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [[ "$(status)" == *"failed the weekly full upgrade last ran 9 days ago"* ]]
}

@test "a package log with no full upgrade in it is recorded" {
    printf 'Start-Date: 2026-01-01  04:00:00\nCommandline: /usr/bin/unattended-upgrade\n' > "$UPDATES_APT_HISTORY"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [[ "$(status)" == *"failed the package log records no weekly full upgrade"* ]]
}

@test "a full upgrade in last month's log counts" {
    upgrade_ran_days_ago 3 | gzip > "${UPDATES_APT_HISTORY}.1.gz"
    : > "$UPDATES_APT_HISTORY"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(status)" = "checked 1796000000" ]
}

@test "a new problem offers one banner in the queue, named for a reader on the Mac" {
    WAITING="remote-tool"
    REFUSED="remote-tool"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(wc -l < "$TURVA_NOTIFY_QUEUE")" -eq 1 ]
    grep -q '"title": "Updates need attention"' "$TURVA_NOTIFY_QUEUE"
    grep -q '"body": "Server: 1 update is stuck: remote-tool ' "$TURVA_NOTIFY_QUEUE"
    grep -q '"group": "updates"' "$TURVA_NOTIFY_QUEUE"
}

@test "the same problem a week later offers its banner again" {
    WAITING="remote-tool"
    REFUSED="remote-tool"
    "$SCRIPT"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(wc -l < "$TURVA_NOTIFY_QUEUE")" -eq 2 ]
}

@test "a problem that changes offers a banner saying what it is now" {
    WAITING="remote-tool"
    REFUSED="remote-tool"
    "$SCRIPT"
    WAITING="remote-tool other-tool"
    REFUSED="remote-tool other-tool"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(wc -l < "$TURVA_NOTIFY_QUEUE")" -eq 2 ]
    tail -n 1 "$TURVA_NOTIFY_QUEUE" | grep -q "2 updates are stuck"
}

@test "with nothing wrong no banner is offered" {
    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ ! -e "$TURVA_NOTIFY_QUEUE" ]
}

@test "a problem that clears stops the banners" {
    WAITING="remote-tool"
    REFUSED="remote-tool"
    "$SCRIPT"
    WAITING=""
    REFUSED=""

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(wc -l < "$TURVA_NOTIFY_QUEUE")" -eq 1 ]
}

@test "more than one problem names the first and counts the rest" {
    WAITING="remote-tool"
    REFUSED="remote-tool"
    upgrade_ran_days_ago 9 > "$UPDATES_APT_HISTORY"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    grep -q "(and 1 more: open a terminal)" "$TURVA_NOTIFY_QUEUE"
}
