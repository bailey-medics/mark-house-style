#!/usr/bin/env bash
# Prints one line for each update problem on this machine and on the
# server it watches, and nothing at all when both are well.
#
# Usage: updates-banner.sh
#
# Reads the status files the checks wrote, and changes nothing. A check
# that has not run for over a week is a problem too, since silence would
# otherwise pass for good news. Run from the shell's start-up file, so it
# never fails and never waits on the network.
#
# The Mac's bash is 3.2, so nothing newer than that is used here.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/updates/updates-lib.sh
source "${here}/updates-lib.sh"

# UPDATES_LABEL names this machine for a reader somewhere else, such as
# the server's banner shown on the Mac.
local_label() {
    if [ -n "${UPDATES_LABEL:-}" ]; then
        echo "${UPDATES_LABEL}"
    elif [ "$(uname -s)" = "Darwin" ]; then
        echo "MacBook"
    else
        echo "This machine"
    fi
}

stuck_line() {
    local label="$1"
    local file="$2"
    local count
    local names

    count="$(grep -c '^stuck ' "${file}")"

    if [ "${count}" = "0" ]; then
        return 0
    fi

    if [ "${count}" = "1" ]; then
        echo "${label}: 1 update is stuck: $(sed -n 's/^stuck \([^:]*\): \(.*\)$/\1 (\2)/p' "${file}")"
        return 0
    fi

    names="$(sed -n 's/^stuck \([^:]*\):.*$/\1/p' "${file}" | paste -sd, - | sed 's/,/, /g')"

    echo "${label}: ${count} updates are stuck: ${names}"
}

report() {
    local label="$1"
    local file="$2"
    local checked
    local days

    if [ ! -r "${file}" ]; then
        echo "${label}: no update check has been seen yet"
        return 0
    fi

    checked="$(sed -n 's/^checked //p' "${file}" | head -1)"
    days=$((($(updates_now) - ${checked:-0}) / 86400))

    if [ "${days}" -gt "${UPDATES_MAX_AGE_DAYS}" ]; then
        echo "${label}: the last update check seen is ${days} days old"
    fi

    stuck_line "${label}" "${file}"
    sed -n "s/^failed /${label}: /p" "${file}"
}

main() {
    local dir

    dir="$(updates_state_dir)"

    report "$(local_label)" "${dir}/status"

    if [ -n "$(updates_server)" ] || [ -e "${dir}/server.status" ]; then
        report "Server" "${dir}/server.status"
    fi

    return 0
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
