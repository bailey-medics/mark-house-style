#!/usr/bin/env bash
# Names a checkout's tmux sessions, for claude-session.sh and tmux-window.sh.
# Sourced, not run, so the names it sets are used by the script that sources it.
# shellcheck disable=SC2034
#
# checkout_names <folder> sets three names from the checkout's folder, and
# CONTINUE_CLAUDE, or returns 1 for a folder that is none of these:
#
#   folder              CLAUDE_SESSION  SHELL_SESSION   REMOTE_NAME
#   quillmedical        q1              quill-tmux      quillmedical
#   quillmedical-6      q6              quill-6-tmux    quillmedical-6
#   quillmedical-owl    owl             owl-tmux        quillmedical-owl
#   turva               turva           turva-tmux      turva
#   turva-2             turva-2         turva-2-tmux    turva-2
#   juttu-messaging     juttu           juttu-tmux      juttu
#   juttu-messaging-3   juttu-3         juttu-3-tmux    juttu-3
#   arnie               arnie           arnie-tmux      arnie
#   digest              digest          digest-tmux     digest
#   kaiku               kaiku           kaiku-tmux      kaiku
#   mark-entertainment  mark-entertainment  mark-entertainment-tmux  mark-entertainment
#
# REMOTE_NAME is the name Claude's remote control shows on claude.ai. Quill
# Medical's keeps the folder name it has always had. Juttu's folder is
# juttu-messaging, after its GitHub repository, but its names keep the short
# name juttu.
#
# SHELL_SESSION is the checkout's short name, then "-tmux". tmux-window.sh
# adds a number for a second shell, after "-tmux", so a main checkout's
# second shell, turva-tmux-2, cannot be taken for turva-2's first,
# turva-2-tmux. scripts/tmux/titles.conf turns the name into the tab's
# title, such as "Turva Tmux-2".
#
# CONTINUE_CLAUDE is false for Digest, whose Claude starts a fresh
# conversation each time, as its own scripts/digest-session does, so a
# restart never picks up a nightly run's conversation.
#
# Any other checkout can name its own session, in a .tmux-session file at
# its top: one line, such as "ledger", gives ledger and ledger-tmux. So a
# private repository can use `just cc` and `just tw` without its name ever
# being written here. checkout_names <folder> <top> reads it. The name must
# be lower case letters, digits and single hyphens, at most 32 long,
# without "tmux", and not one of the sessions above. When a checkout has
# no names, CHECKOUT_PROBLEM says why.

readonly SESSION_FILE=".tmux-session"
readonly CHECKOUT_REFUSAL="is not a Quill Medical, Turva, Juttu, Arnie, Digest, Kaiku or Mark Entertainment checkout. Sessions are named after quillmedical, turva or juttu-messaging, or any of them with -<number>, and arnie, digest, kaiku or mark-entertainment. Any other checkout can name its own in a ${SESSION_FILE} file at its top."

# Sets DECLARED_SESSION from a checkout's .tmux-session, or sets
# CHECKOUT_PROBLEM and returns 1.
declared_session() {
    local top="$1"
    local file="${top}/${SESSION_FILE}"
    local name

    if [ -z "${top}" ] || [ ! -f "${file}" ]; then
        CHECKOUT_PROBLEM="${CHECKOUT_REFUSAL}"
        return 1
    fi

    name="$(head -n 1 "${file}" | tr -d '[:space:]')"

    if [[ ! "${name}" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || [ "${#name}" -gt 32 ] || [[ "${name}" == *tmux* ]]; then
        CHECKOUT_PROBLEM="has a ${SESSION_FILE} whose name is not lower case letters, digits and single hyphens, at most 32 long, without \"tmux\"."
        return 1
    fi

    if [[ "${name}" =~ ^(q[0-9]+|(turva|juttu)(-[0-9]+)?|owl|arnie|digest|kaiku|mark-entertainment)$ ]]; then
        CHECKOUT_PROBLEM="has a ${SESSION_FILE} naming ${name}, which another project's session already uses."
        return 1
    fi

    DECLARED_SESSION="${name}"
}

checkout_names() {
    local folder="$1"
    local top="${2:-}"

    CHECKOUT_PROBLEM=""

    case "${folder}" in
        quillmedical)
            CLAUDE_SESSION="q1"
            SHELL_SESSION="quill-tmux"
            ;;
        quillmedical-[2-9] | quillmedical-[1-9][0-9])
            CLAUDE_SESSION="q${folder#quillmedical-}"
            SHELL_SESSION="quill-${folder#quillmedical-}-tmux"
            ;;
        quillmedical-owl)
            CLAUDE_SESSION="owl"
            SHELL_SESSION="owl-tmux"
            ;;
        turva)
            CLAUDE_SESSION="turva"
            SHELL_SESSION="turva-tmux"
            ;;
        turva-[2-9] | turva-[1-9][0-9])
            CLAUDE_SESSION="${folder}"
            SHELL_SESSION="${folder}-tmux"
            ;;
        juttu-messaging)
            CLAUDE_SESSION="juttu"
            SHELL_SESSION="juttu-tmux"
            ;;
        juttu-messaging-[2-9] | juttu-messaging-[1-9][0-9])
            CLAUDE_SESSION="juttu-${folder#juttu-messaging-}"
            SHELL_SESSION="${CLAUDE_SESSION}-tmux"
            ;;
        arnie | digest | kaiku | mark-entertainment)
            CLAUDE_SESSION="${folder}"
            SHELL_SESSION="${folder}-tmux"
            ;;
        *)
            declared_session "${top}" || return 1

            CLAUDE_SESSION="${DECLARED_SESSION}"
            SHELL_SESSION="${DECLARED_SESSION}-tmux"
            ;;
    esac

    case "${folder}" in
        quillmedical*) REMOTE_NAME="${folder}" ;;
        *) REMOTE_NAME="${CLAUDE_SESSION}" ;;
    esac

    CONTINUE_CLAUDE=true
    if [ "${folder}" = "digest" ]; then
        CONTINUE_CLAUDE=false
    fi

    return 0
}
