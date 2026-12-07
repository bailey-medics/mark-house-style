#!/usr/bin/env bash
# Shared pieces of the update checks: where the status files live, what
# time it is, and how a status file is written. Sourced, never run.
#
# A status file is plain text. Its first line is "checked <seconds since
# 1970>". Each line after it is one problem: "stuck <name>: <reason>" for
# an update that could not be installed, or "failed <what went wrong>".
# A file with only its first line means all is well.
#
# The Mac's bash is 3.2, so nothing newer than that is used here.

# Days after which a check that has not run is itself reported.
UPDATES_MAX_AGE_DAYS="${UPDATES_MAX_AGE_DAYS:-8}"

updates_state_dir() {
    echo "${UPDATES_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/updates-check}"
}

updates_config_file() {
    echo "${UPDATES_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/updates-check/config}"
}

# UPDATES_NOW lets a test fix the time.
updates_now() {
    echo "${UPDATES_NOW:-$(date +%s)}"
}

# The server whose status the Mac fetches: the environment's, else the
# config file's, else none.
updates_server() {
    local config

    if [ -n "${UPDATES_SERVER:-}" ]; then
        echo "${UPDATES_SERVER}"
        return 0
    fi

    config="$(updates_config_file)"

    if [ -r "${config}" ]; then
        sed -n 's/^UPDATES_SERVER=//p' "${config}" | grep -v '^<' | head -1 || true
    fi
}

# Writes the problem lines on standard input to a status file, under a
# first line saying when. The file is swapped in whole, so a reader never
# sees half of one.
write_status() {
    local file="$1"
    local new="${file}.new"

    {
        echo "checked $(updates_now)"
        cat
    } >"${new}"

    mv "${new}" "${file}"
}
