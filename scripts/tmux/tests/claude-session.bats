#!/usr/bin/env bats
# Tests for claude-session.sh, which takes the terminal to the worktree's
# Claude Code session in tmux and starts Claude in it when it has exited.
#
# tmux, pgrep, systemctl and claude are stubs that record what they were
# asked, so no tmux server is touched and no claude runs. The answers come
# from SESSION_EXISTS, CLAUDE_RUNNING, WATCHER_ENABLED and CURRENT_SESSION,
# and the session's active pane is always %7. A tmux server is running
# unless NO_SERVER=1. systemd-run is a stub too: it records its options and
# runs the command after them.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../claude-session.sh"
    CALLS="${BATS_TEST_TMPDIR}/calls"
    WORKTREE="${BATS_TEST_TMPDIR}/quillmedical-3"
    unset TMUX TMUX_PANE TERM_PROGRAM SESSION_EXISTS CLAUDE_RUNNING WATCHER_ENABLED CURRENT_SESSION NO_SERVER

    git init -q "${WORKTREE}"
    mkdir -p "${BATS_TEST_TMPDIR}/bin"

    cat > "${BATS_TEST_TMPDIR}/bin/systemd-run" <<EOF
#!/usr/bin/env bash
printf 'systemd-run %s\n' "\$*" >> "${CALLS}"
while [ "\$#" -gt 0 ] && [ "\${1#--}" != "\$1" ]; do
    shift
done
exec "\$@"
EOF

    cat > "${BATS_TEST_TMPDIR}/bin/tmux" <<EOF
#!/usr/bin/env bash
printf 'tmux %s\n' "\$*" >> "${CALLS}"
case "\$1" in
    has-session) [ "\${SESSION_EXISTS:-}" = "1" ] ;;
    list-sessions) [ "\${NO_SERVER:-}" != "1" ] ;;
    display-message)
        case "\$*" in
            *pane_id*) echo "%7" ;;
            *pane_pid*) echo "4242" ;;
            *session_name*) echo "\${CURRENT_SESSION:-other}" ;;
        esac
        ;;
esac
EOF

    cat > "${BATS_TEST_TMPDIR}/bin/pgrep" <<EOF
#!/usr/bin/env bash
printf 'pgrep %s\n' "\$*" >> "${CALLS}"
[ "\${CLAUDE_RUNNING:-}" = "1" ]
EOF

    cat > "${BATS_TEST_TMPDIR}/bin/systemctl" <<EOF
#!/usr/bin/env bash
[ "\${WATCHER_ENABLED:-}" = "1" ]
EOF

    cat > "${BATS_TEST_TMPDIR}/bin/claude" <<EOF
#!/usr/bin/env bash
printf 'claude %s in %s\n' "\$*" "\$PWD" >> "${CALLS}"
EOF

    chmod +x "${BATS_TEST_TMPDIR}"/bin/*
    export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
}

run_in() {
    cd "$1"
    run "$SCRIPT"
}

@test "outside tmux, a running session is attached to and left as it is" {
    SESSION_EXISTS=1 CLAUDE_RUNNING=1 run_in "$WORKTREE"
    [ "$status" -eq 0 ]
    grep -qx "tmux attach -t =q3" "$CALLS"
    [ "$(grep -c -e new-session -e send-keys "$CALLS")" -eq 0 ]
}

@test "a missing session is started with Claude in it, then attached to" {
    run_in "$WORKTREE"
    [ "$status" -eq 0 ]
    grep -q "^tmux new-session -d -s q3 -c .*quillmedical-3 bash -lc 'claude --continue --ide --remote-control quillmedical-3 || claude --ide --remote-control quillmedical-3; exec bash'$" "$CALLS"
    grep -qx "tmux attach -t =q3" "$CALLS"
}

@test "with no tmux server, the session starts the server in a service of its own" {
    NO_SERVER=1 run_in "$WORKTREE"
    [ "$status" -eq 0 ]
    grep -q "^systemd-run --user --quiet --collect --unit=tmux-server --property=Type=forking tmux new-session -d -s q3 " "$CALLS"
}

@test "with a tmux server running, the session is started with no service" {
    run_in "$WORKTREE"
    [ "$status" -eq 0 ]
    [ "$(grep -c systemd-run "$CALLS")" -eq 0 ]
}

@test "a subdirectory of the worktree finds the same session" {
    mkdir -p "${WORKTREE}/backend/app"

    SESSION_EXISTS=1 CLAUDE_RUNNING=1 run_in "${WORKTREE}/backend/app"
    grep -qx "tmux attach -t =q3" "$CALLS"
}

@test "the main checkout is q1" {
    git init -q "${BATS_TEST_TMPDIR}/quillmedical"

    SESSION_EXISTS=1 CLAUDE_RUNNING=1 run_in "${BATS_TEST_TMPDIR}/quillmedical"
    grep -qx "tmux attach -t =q1" "$CALLS"
}

@test "worktrees past 5 get their own session" {
    git init -q "${BATS_TEST_TMPDIR}/quillmedical-6"
    git init -q "${BATS_TEST_TMPDIR}/quillmedical-12"

    SESSION_EXISTS=1 CLAUDE_RUNNING=1 run_in "${BATS_TEST_TMPDIR}/quillmedical-6"
    [ "$status" -eq 0 ]
    SESSION_EXISTS=1 CLAUDE_RUNNING=1 run_in "${BATS_TEST_TMPDIR}/quillmedical-12"
    [ "$status" -eq 0 ]

    grep -qx "tmux attach -t =q6" "$CALLS"
    grep -qx "tmux attach -t =q12" "$CALLS"
}

@test "Claude is looked for in the pane's own process session" {
    SESSION_EXISTS=1 CLAUDE_RUNNING=1 run_in "$WORKTREE"
    grep -qx "pgrep -x -s 4242 claude" "$CALLS"
}

@test "from outside tmux, an exited Claude is typed back in, then attached to" {
    SESSION_EXISTS=1 run_in "$WORKTREE"
    [ "$status" -eq 0 ]
    grep -qx "tmux send-keys -t %7 claude --continue --ide --remote-control quillmedical-3 || claude --ide --remote-control quillmedical-3 Enter" "$CALLS"
    grep -qx "tmux attach -t =q3" "$CALLS"
}

@test "from another session, an exited Claude is typed back in, then switched to" {
    export TMUX=/tmp/tmux-test TMUX_PANE=%1

    SESSION_EXISTS=1 run_in "$WORKTREE"
    grep -q "^tmux send-keys -t %7 " "$CALLS"
    grep -qx "tmux switch-client -t =q3" "$CALLS"
}

@test "from the session's own shell, Claude starts here in the foreground" {
    export TMUX=/tmp/tmux-test TMUX_PANE=%7

    SESSION_EXISTS=1 run_in "${WORKTREE}"
    [ "$status" -eq 0 ]
    grep -qx "claude --continue --ide --remote-control quillmedical-3 in $(cd -P "$WORKTREE" && pwd)" "$CALLS"
    [ "$(grep -c -e send-keys -e switch-client -e attach "$CALLS")" -eq 0 ]
}

@test "inside the session already, with Claude running, nothing is done" {
    export TMUX=/tmp/tmux-test TMUX_PANE=%1 CURRENT_SESSION=q3

    SESSION_EXISTS=1 CLAUDE_RUNNING=1 run_in "$WORKTREE"
    [ "$status" -eq 0 ]
    [ "$(grep -c -e send-keys -e switch-client -e attach "$CALLS")" -eq 0 ]
}

@test "a folder that is none of the projects is refused" {
    git init -q "${BATS_TEST_TMPDIR}/elsewhere"

    run_in "${BATS_TEST_TMPDIR}/elsewhere"
    [ "$status" -eq 1 ]
    [[ "$output" == *"is not a Quill Medical, Turva, Juttu, Arnie, Digest, Kaiku or Mark Entertainment checkout"* ]]
}

@test "a folder outside git is refused" {
    mkdir -p "${BATS_TEST_TMPDIR}/plain"

    run_in "${BATS_TEST_TMPDIR}/plain"
    [ "$status" -eq 1 ]
}

@test "worktree 5 is treated like the others while Owl is off" {
    git init -q "${BATS_TEST_TMPDIR}/quillmedical-5"

    SESSION_EXISTS=1 run_in "${BATS_TEST_TMPDIR}/quillmedical-5"
    [ "$status" -eq 0 ]
    grep -q "^tmux send-keys -t %7 claude --continue --ide --remote-control quillmedical-5 " "$CALLS"
}

@test "quillmedical-owl is the owl session" {
    git init -q "${BATS_TEST_TMPDIR}/quillmedical-owl"

    SESSION_EXISTS=1 CLAUDE_RUNNING=1 run_in "${BATS_TEST_TMPDIR}/quillmedical-owl"
    [ "$status" -eq 0 ]
    grep -qx "tmux attach -t =owl" "$CALLS"
}

@test "worktree 5 is an ordinary q5 while Owl is enabled" {
    git init -q "${BATS_TEST_TMPDIR}/quillmedical-5"

    WATCHER_ENABLED=1 SESSION_EXISTS=1 run_in "${BATS_TEST_TMPDIR}/quillmedical-5"
    [ "$status" -eq 0 ]
    grep -q "^tmux send-keys -t %7 claude --continue --ide --remote-control quillmedical-5 " "$CALLS"
}

@test "Owl's owl session is attached to while its Claude runs" {
    git init -q "${BATS_TEST_TMPDIR}/quillmedical-owl"

    WATCHER_ENABLED=1 SESSION_EXISTS=1 CLAUDE_RUNNING=1 run_in "${BATS_TEST_TMPDIR}/quillmedical-owl"
    [ "$status" -eq 0 ]
    grep -qx "tmux attach -t =owl" "$CALLS"
}

@test "Owl's owl session never has a plain Claude typed into it" {
    git init -q "${BATS_TEST_TMPDIR}/quillmedical-owl"

    WATCHER_ENABLED=1 SESSION_EXISTS=1 run_in "${BATS_TEST_TMPDIR}/quillmedical-owl"
    [ "$status" -eq 1 ]
    [[ "$output" == *"just owl-restart"* ]]
    [ "$(grep -c -e send-keys -e attach "$CALLS")" -eq 0 ]
}

@test "Owl's owl session is never started here when it is missing" {
    git init -q "${BATS_TEST_TMPDIR}/quillmedical-owl"

    WATCHER_ENABLED=1 run_in "${BATS_TEST_TMPDIR}/quillmedical-owl"
    [ "$status" -eq 1 ]
    [ "$(grep -c new-session "$CALLS")" -eq 0 ]
}

@test "from VS Code's terminal, a running Claude is not typed into, and a note says to type /ide" {
    export TERM_PROGRAM=vscode

    SESSION_EXISTS=1 CLAUDE_RUNNING=1 run_in "$WORKTREE"
    [ "$status" -eq 0 ]
    [ "$(grep -c send-keys "$CALLS")" -eq 0 ]
    grep -q "^tmux attach -t =q3 ; display-message .*/ide" "$CALLS"
}

@test "from another terminal, a running Claude is attached to and not asked to link" {
    export TERM_PROGRAM=iTerm.app

    SESSION_EXISTS=1 CLAUDE_RUNNING=1 run_in "$WORKTREE"
    grep -qx "tmux attach -t =q3" "$CALLS"
    [ "$(grep -c send-keys "$CALLS")" -eq 0 ]
}

@test "from VS Code's terminal, a Claude started here is not asked to link, as --ide links it" {
    export TERM_PROGRAM=vscode

    SESSION_EXISTS=1 run_in "$WORKTREE"
    grep -qx "tmux attach -t =q3" "$CALLS"
    [ "$(grep -c "send-keys -t %7 /ide" "$CALLS")" -eq 0 ]
}

@test "Turva's main checkout is turva, and its remote control is named turva" {
    git init -q "${BATS_TEST_TMPDIR}/turva"

    run_in "${BATS_TEST_TMPDIR}/turva"
    [ "$status" -eq 0 ]
    grep -q "^tmux new-session -d -s turva -c .*/turva bash -lc 'claude --continue --ide --remote-control turva || claude --ide --remote-control turva; exec bash'$" "$CALLS"
}

@test "a Turva worktree is turva and its number" {
    git init -q "${BATS_TEST_TMPDIR}/turva-2"

    SESSION_EXISTS=1 CLAUDE_RUNNING=1 run_in "${BATS_TEST_TMPDIR}/turva-2"
    grep -qx "tmux attach -t =turva-2" "$CALLS"
}

@test "Juttu's main checkout is juttu, not its folder's name" {
    git init -q "${BATS_TEST_TMPDIR}/juttu-messaging"

    run_in "${BATS_TEST_TMPDIR}/juttu-messaging"
    grep -q "^tmux new-session -d -s juttu -c .*/juttu-messaging bash -lc 'claude --continue --ide --remote-control juttu " "$CALLS"
}

@test "a Juttu worktree is juttu and its number" {
    git init -q "${BATS_TEST_TMPDIR}/juttu-messaging-3"

    SESSION_EXISTS=1 CLAUDE_RUNNING=1 run_in "${BATS_TEST_TMPDIR}/juttu-messaging-3"
    grep -qx "tmux attach -t =juttu-3" "$CALLS"
}

@test "a project's folder with a word after it is refused" {
    git init -q "${BATS_TEST_TMPDIR}/turva-old"

    run_in "${BATS_TEST_TMPDIR}/turva-old"
    [ "$status" -eq 1 ]
    [ ! -e "$CALLS" ] || [ "$(grep -c -e new-session -e attach "$CALLS")" -eq 0 ]
}

@test "Arnie's checkout is arnie, and Claude carries on its conversation" {
    git init -q "${BATS_TEST_TMPDIR}/arnie"

    SESSION_EXISTS=1 run_in "${BATS_TEST_TMPDIR}/arnie"
    [ "$status" -eq 0 ]
    grep -qx "tmux send-keys -t %7 claude --continue --ide --remote-control arnie || claude --ide --remote-control arnie Enter" "$CALLS"
    grep -qx "tmux attach -t =arnie" "$CALLS"
}

@test "Kaiku's checkout is kaiku, and Claude carries on its conversation" {
    git init -q "${BATS_TEST_TMPDIR}/kaiku"

    SESSION_EXISTS=1 run_in "${BATS_TEST_TMPDIR}/kaiku"
    [ "$status" -eq 0 ]
    grep -qx "tmux send-keys -t %7 claude --continue --ide --remote-control kaiku || claude --ide --remote-control kaiku Enter" "$CALLS"
    grep -qx "tmux attach -t =kaiku" "$CALLS"
}

@test "Mark Entertainment's checkout is mark-entertainment, and Claude carries on its conversation" {
    git init -q "${BATS_TEST_TMPDIR}/mark-entertainment"

    SESSION_EXISTS=1 run_in "${BATS_TEST_TMPDIR}/mark-entertainment"
    [ "$status" -eq 0 ]
    grep -qx "tmux send-keys -t %7 claude --continue --ide --remote-control mark-entertainment || claude --ide --remote-control mark-entertainment Enter" "$CALLS"
    grep -qx "tmux attach -t =mark-entertainment" "$CALLS"
}

@test "Digest's Claude starts a fresh conversation when it has exited" {
    git init -q "${BATS_TEST_TMPDIR}/digest"

    SESSION_EXISTS=1 run_in "${BATS_TEST_TMPDIR}/digest"
    [ "$status" -eq 0 ]
    grep -qx "tmux send-keys -t %7 claude --ide --remote-control digest Enter" "$CALLS"
    grep -qx "tmux attach -t =digest" "$CALLS"
}

@test "a missing session is started by the checkout's own starter when it has one" {
    local repo="${BATS_TEST_TMPDIR}/digest"
    git init -q "${repo}"
    mkdir -p "${repo}/scripts"
    printf '#!/usr/bin/env bash\necho "starter in $PWD" >> "%s"\n' "${CALLS}" > "${repo}/scripts/digest-session"
    chmod +x "${repo}/scripts/digest-session"

    run_in "${repo}"
    [ "$status" -eq 0 ]
    grep -qx "starter in $(cd -P "${repo}" && pwd)" "$CALLS"
    [ "$(grep -c new-session "$CALLS")" -eq 0 ]
    grep -qx "tmux attach -t =digest" "$CALLS"
}

@test "a starter that cannot be run is passed over for the usual start" {
    local repo="${BATS_TEST_TMPDIR}/arnie"
    git init -q "${repo}"
    mkdir -p "${repo}/scripts"
    touch "${repo}/scripts/arnie-session"

    run_in "${repo}"
    [ "$status" -eq 0 ]
    grep -q "^tmux new-session -d -s arnie -c .*/arnie bash -lc 'claude --continue --ide --remote-control arnie " "$CALLS"
}

@test "a starter that fails stops the script before it attaches" {
    local repo="${BATS_TEST_TMPDIR}/digest"
    git init -q "${repo}"
    mkdir -p "${repo}/scripts"
    printf '#!/usr/bin/env bash\nexit 3\n' > "${repo}/scripts/digest-session"
    chmod +x "${repo}/scripts/digest-session"

    run_in "${repo}"
    [ "$status" -eq 3 ]
    [ ! -e "$CALLS" ] || [ "$(grep -c attach "$CALLS")" -eq 0 ]
}

@test "a checkout that names its own session in .tmux-session gets it, and its remote control" {
    git init -q "${BATS_TEST_TMPDIR}/private-ledger"
    echo "ledger" > "${BATS_TEST_TMPDIR}/private-ledger/.tmux-session"

    run_in "${BATS_TEST_TMPDIR}/private-ledger"

    [ "$status" -eq 0 ]
    grep -q "^tmux new-session -d -s ledger -c .*/private-ledger bash -lc 'claude --continue --ide --remote-control ledger || claude --ide --remote-control ledger; exec bash'$" "$CALLS"
    grep -qx "tmux attach -t =ledger" "$CALLS"
}

@test "a .tmux-session naming another project's session is refused, and starts nothing" {
    git init -q "${BATS_TEST_TMPDIR}/private-ledger"
    echo "q1" > "${BATS_TEST_TMPDIR}/private-ledger/.tmux-session"

    run_in "${BATS_TEST_TMPDIR}/private-ledger"

    [ "$status" -eq 1 ]
    [[ "$output" == *"naming q1, which another project's session already uses"* ]]
    [ ! -e "$CALLS" ] || [ "$(grep -c -e new-session -e attach "$CALLS")" -eq 0 ]
}

@test "a .tmux-session with a name that could reach a command is refused" {
    git init -q "${BATS_TEST_TMPDIR}/private-ledger"
    echo "ledger;rm" > "${BATS_TEST_TMPDIR}/private-ledger/.tmux-session"

    run_in "${BATS_TEST_TMPDIR}/private-ledger"

    [ "$status" -eq 1 ]
    [[ "$output" == *"whose name is not lower case letters, digits and single hyphens"* ]]
    [ ! -e "$CALLS" ] || [ "$(grep -c -e new-session -e attach "$CALLS")" -eq 0 ]
}

@test "a .tmux-session name with tmux in it is refused, as it would look like a shell" {
    git init -q "${BATS_TEST_TMPDIR}/private-ledger"
    echo "ledger-tmux" > "${BATS_TEST_TMPDIR}/private-ledger/.tmux-session"

    run_in "${BATS_TEST_TMPDIR}/private-ledger"

    [ "$status" -eq 1 ]
    [[ "$output" == *"without \"tmux\""* ]]
}
