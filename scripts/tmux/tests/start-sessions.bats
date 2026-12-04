#!/usr/bin/env bats
# Tests for start-sessions.sh, which starts the Claude session of every
# worktree that is missing one, and Claude again where it has exited.
#
# tmux, pgrep and systemd-run are stubs that record what they were asked,
# so no tmux server is touched and no claude runs. tmux answers
# `has-session` from EXISTING, a list of session names, and `list-sessions`
# from SERVER_RUNNING or a marker the first new-session leaves, as a real
# server would stay up. Every session's pane is %7, with pid 4242, running
# PANE_COMMAND, or bash. pgrep finds Claude running in it unless
# CLAUDE_EXITED=1. A new-session for FAIL_SESSION fails. systemd-run
# records its options and runs the command after them.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../start-sessions.sh"
    CALLS="${BATS_TEST_TMPDIR}/calls"
    SERVER_UP="${BATS_TEST_TMPDIR}/server-up"
    export SESSIONS_ROOT="${BATS_TEST_TMPDIR}/github"
    export TMUX_WAIT_TRIES=2
    unset EXISTING SERVER_RUNNING CLAUDE_EXITED PANE_COMMAND FAIL_SESSION

    mkdir -p "${BATS_TEST_TMPDIR}/bin"
    for folder in quillmedical quillmedical-2 turva turva-3 juttu-messaging-3 kaiku; do
        mkdir -p "${SESSIONS_ROOT}/${folder}"
    done

    cat > "${BATS_TEST_TMPDIR}/bin/tmux" <<EOF
#!/usr/bin/env bash
printf 'tmux %s\n' "\$*" >> "${CALLS}"
case "\$1" in
    has-session)
        [[ " \${EXISTING:-} " == *" \${3#=} "* ]]
        ;;
    list-sessions)
        [ "\${SERVER_RUNNING:-}" = "1" ] || [ -e "${SERVER_UP}" ]
        ;;
    new-session)
        [ "\$4" != "\${FAIL_SESSION:-}" ] || exit 1
        touch "${SERVER_UP}"
        ;;
    display-message)
        case "\$*" in
            *pane_id*) echo "%7" ;;
            *pane_pid*) echo "4242" ;;
            *pane_current_command*) echo "\${PANE_COMMAND:-bash}" ;;
        esac
        ;;
esac
EOF

    cat > "${BATS_TEST_TMPDIR}/bin/pgrep" <<EOF
#!/usr/bin/env bash
printf 'pgrep %s\n' "\$*" >> "${CALLS}"
[ "\${CLAUDE_EXITED:-}" != "1" ]
EOF

    cat > "${BATS_TEST_TMPDIR}/bin/systemd-run" <<EOF
#!/usr/bin/env bash
printf 'systemd-run %s\n' "\$*" >> "${CALLS}"
while [ "\$#" -gt 0 ] && [ "\${1#--}" != "\$1" ]; do
    shift
done
exec "\$@"
EOF

    chmod +x "${BATS_TEST_TMPDIR}"/bin/*
    export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
}

started() {
    grep "^tmux new-session " "$CALLS" | awk '{print $5}' | tr '\n' ' '
}

@test "every worktree gets its session, named as just cc names it" {
    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(started)" = "juttu-3 kaiku q1 q2 turva turva-3 " ]
}

@test "a new worktree is picked up with no list to edit" {
    mkdir -p "${SESSIONS_ROOT}/turva-4"

    run "$SCRIPT"

    [[ " $(started)" == *" turva-4 "* ]]
}

@test "Owl, Arnie and Digest are left to their own services" {
    for folder in quillmedical-owl arnie digest; do
        mkdir -p "${SESSIONS_ROOT}/${folder}"
    done

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(started)" = "juttu-3 kaiku q1 q2 turva turva-3 " ]
}

@test "a checkout that names its own session is not started" {
    mkdir -p "${SESSIONS_ROOT}/ledger-books"
    echo "ledger" > "${SESSIONS_ROOT}/ledger-books/.tmux-session"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [[ "$(started)" != *ledger* ]]
}

@test "folders with no session name are skipped" {
    mkdir -p "${SESSIONS_ROOT}/quillmedical-4-2" "${SESSIONS_ROOT}/mark-house-style"

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(started)" = "juttu-3 kaiku q1 q2 turva turva-3 " ]
}

@test "Claude carries on its conversation, under the name the phone shows" {
    run "$SCRIPT"

    grep -q "^tmux new-session -d -s q2 -c ${SESSIONS_ROOT}/quillmedical-2 bash -lc 'claude --continue --remote-control quillmedical-2 || claude --remote-control quillmedical-2; exec bash'$" "$CALLS"
    grep -q "^tmux new-session -d -s juttu-3 -c ${SESSIONS_ROOT}/juttu-messaging-3 bash -lc 'claude --continue --remote-control juttu-3 || claude --remote-control juttu-3; exec bash'$" "$CALLS"
}

@test "the first session starts the server in its own service, and the rest ask it" {
    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(grep -c "^systemd-run " "$CALLS")" -eq 1 ]
    grep -q "^systemd-run --user --quiet --collect --unit=tmux-server --property=Type=forking tmux new-session -d -s juttu-3 " "$CALLS"
}

@test "a session with Claude running is left as it is" {
    EXISTING="q1 turva" SERVER_RUNNING=1 run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(started)" = "juttu-3 kaiku q2 turva-3 " ]
    [ "$(grep -c send-keys "$CALLS")" -eq 0 ]
}

@test "Claude is looked for in the pane's own process session" {
    EXISTING="turva" SERVER_RUNNING=1 run "$SCRIPT"

    grep -qx "pgrep -x -s 4242 claude" "$CALLS"
}

@test "an exited Claude is typed back in at the bash prompt" {
    EXISTING="turva" SERVER_RUNNING=1 CLAUDE_EXITED=1 run "$SCRIPT"

    [ "$status" -eq 0 ]
    [[ "$output" == *"Started Claude again in turva"* ]]
    grep -qx "tmux send-keys -t %7 claude --continue --remote-control turva || claude --remote-control turva Enter" "$CALLS"
}

@test "nothing is typed into a pane running some other program, and the run fails" {
    EXISTING="turva" SERVER_RUNNING=1 CLAUDE_EXITED=1 PANE_COMMAND=vim run "$SCRIPT"

    [ "$status" -eq 1 ]
    [[ "$output" == *"Claude is not running in turva, but vim is"* ]]
    [ "$(grep -c send-keys "$CALLS")" -eq 0 ]
    [ "$(started)" = "juttu-3 kaiku q1 q2 turva-3 " ]
}

@test "a session that fails to start does not stop the others, but the run fails" {
    FAIL_SESSION=q2 SERVER_RUNNING=1 run "$SCRIPT"

    [ "$status" -eq 1 ]
    [[ "$output" == *"Couldn't start q2"* ]]
    [ "$(started)" = "juttu-3 kaiku q1 q2 turva turva-3 " ]
}

@test "an empty folder of checkouts starts nothing" {
    rm -rf "${SESSIONS_ROOT:?}"/*

    run "$SCRIPT"

    [ "$status" -eq 0 ]
    [ "$(started)" = "" ]
}
