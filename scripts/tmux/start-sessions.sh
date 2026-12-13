#!/usr/bin/env bash
# Start the Claude session of every worktree on the box that is missing
# one, and start Claude again in any whose Claude has exited. Run by
# `just -g sessions-up`, and at every boot by the box's own boot script.
#
# It finds the worktrees itself: every folder in ~/github is named by
# checkout-names.sh, as `just cc` names it, so a new worktree such as
# turva-4 is picked up with no list to edit. Only Quill Medical, Turva,
# Juttu and Kaiku checkouts are started here:
#
#   - Owl, Arnie, Digest and Mark Entertainment have services of their
#     own, which start their sessions with the environment and flags each
#     needs.
#   - A checkout that names its own session in a .tmux-session file is a
#     private repository, started by hand with `just cc` when it is wanted.
#     Its name is never written in this public repository, so it is told
#     apart by the file, not by name.
#   - A folder with no session name, such as a spare copy, is skipped.
#
# A session whose Claude is running is never touched, so this is safe to
# run at any time: it does not interrupt work in progress. Claude is typed
# back into a session only when its pane is sitting at a bash prompt, so
# keys never land in some other program left running there.
#
# Claude carries on the last conversation in its folder, or starts a fresh
# one when there is none, with Remote Control on so every session shows up
# in the Claude app. There is no --ide: at boot no VS Code window is open.
#
# SESSIONS_ROOT stands in for ~/github in the tests.

set -euo pipefail

if ! command -v tmux > /dev/null; then
    echo "✗ tmux is not installed. This is for the dev box." >&2
    exit 1
fi

# shellcheck source=checkout-names.sh
source "$(dirname "${BASH_SOURCE[0]}")/checkout-names.sh"
# shellcheck source=start-tmux.sh
source "$(dirname "${BASH_SOURCE[0]}")/start-tmux.sh"

root="${SESSIONS_ROOT:-${HOME}/github}"

# Set when a session could not be started, so the run fails at the end
# rather than at the first, and the other sessions still start.
failed=0

# Whether this run starts the folder's session: a Quill Medical, Turva,
# Juttu or Kaiku checkout, by the same names checkout-names.sh gives.
started_here() {
    case "$1" in
        quillmedical | quillmedical-[2-9] | quillmedical-[1-9][0-9]) return 0 ;;
        turva | turva-[2-9] | turva-[1-9][0-9]) return 0 ;;
        juttu-messaging | juttu-messaging-[2-9] | juttu-messaging-[1-9][0-9]) return 0 ;;
        kaiku) return 0 ;;
        *) return 1 ;;
    esac
}

# The command that starts Claude in the session, from checkout_names.
claude_command() {
    if [ "${CONTINUE_CLAUDE}" = true ]; then
        echo "claude --continue --remote-control ${REMOTE_NAME} || claude --remote-control ${REMOTE_NAME}"
    else
        echo "claude --remote-control ${REMOTE_NAME}"
    fi
}

# Starts a missing session with Claude in it.
start_session() {
    local name="$1"
    local path="$2"
    local command="$3"

    if ! start_tmux new-session -d -s "${name}" -c "${path}" "bash -lc '${command}; exec bash'"; then
        echo "✗ Couldn't start ${name} in ${path}" >&2
        failed=1
        return
    fi

    echo "Started ${name} in ${path}"
}

# Starts Claude again in a session whose Claude has exited, and leaves a
# running one alone.
restart_claude() {
    local name="$1"
    local command="$2"
    local pane_id pane_pid pane_command

    pane_id="$(tmux display-message -p -t "=${name}:" '#{pane_id}')"
    pane_pid="$(tmux display-message -p -t "=${name}:" '#{pane_pid}')"

    # The pane is its process session's leader, so its pid is the session id.
    if pgrep -x -s "${pane_pid}" claude > /dev/null; then
        return
    fi

    pane_command="$(tmux display-message -p -t "=${name}:" '#{pane_current_command}')"

    if [ "${pane_command}" != "bash" ]; then
        echo "✗ Claude is not running in ${name}, but ${pane_command} is, so nothing was typed there. Start it with \`just cc\` in its checkout." >&2
        failed=1
        return
    fi

    tmux send-keys -t "${pane_id}" "${command}" Enter
    echo "Started Claude again in ${name}"
}

for path in "${root}"/*/; do
    path="${path%/}"
    folder="$(basename "${path}")"

    started_here "${folder}" || continue
    checkout_names "${folder}" "${path}" || continue

    command="$(claude_command)"

    if tmux has-session -t "=${CLAUDE_SESSION}" 2> /dev/null; then
        restart_claude "${CLAUDE_SESSION}" "${command}"
    else
        start_session "${CLAUDE_SESSION}" "${path}" "${command}"
    fi
done

exit "${failed}"
