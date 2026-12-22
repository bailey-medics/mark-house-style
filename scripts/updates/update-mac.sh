#!/usr/bin/env bash
# Upgrades everything Homebrew installed on a Mac, records what would not
# upgrade, fetches the server's own status, and shows a banner if either
# machine has a problem.
#
# Usage: update-mac.sh [now]
#
# launchd runs it every day. It upgrades on a Monday, or when the last
# upgrade is more than a week old, so a Monday spent switched off is made
# up the next day. "now" upgrades whatever the day. The server's status is
# fetched on every run, over a connection the Mac opens, so a day when the
# server cannot be reached costs nothing. Safe to run twice.
#
# The Mac's bash is 3.2, so nothing newer than that is used here.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/updates/updates-lib.sh
source "${here}/updates-lib.sh"

# Succeeds when an upgrade should run now.
upgrade_due() {
    local mode="$1"
    local status="$2"
    local checked
    local age

    if [ "${mode}" = "now" ] || [ ! -r "${status}" ]; then
        return 0
    fi

    checked="$(sed -n 's/^checked //p' "${status}" | head -1)"
    age=$(($(updates_now) - ${checked:-0}))

    if [ "${age}" -lt 43200 ]; then
        return 1
    fi

    [ "${UPDATES_WEEKDAY:-$(date +%u)}" = "1" ] || [ "${age}" -gt 604800 ]
}

# Turns Homebrew's "name (installed) < newest" lines into status lines.
outdated_lines() {
    local log="$1"
    local outdated

    if ! outdated="$(brew outdated --verbose 2>>"${log}")"; then
        echo "failed Homebrew could not list what is out of date; see ${log}"
        return 0
    fi

    if [ -n "${outdated}" ]; then
        sed -E \
            -e 's/^([^ ]+) \((.*)\) (<|!=) (.*)$/stuck \1: \2 is installed and \4 is on offer/' \
            -e 't' \
            -e 's/^/stuck /' <<<"${outdated}"
    fi
}

run_upgrade() {
    local dir="$1"
    local log="${dir}/last-run.log"

    : >"${log}"

    if ! brew update >>"${log}" 2>&1 </dev/null; then
        echo "failed Homebrew could not fetch its list of updates; see ${log}" |
            write_status "${dir}/status"
        return 0
    fi

    # A failed upgrade leaves its package out of date, which is what gets
    # reported, so the exit code adds nothing.
    brew upgrade >>"${log}" 2>&1 </dev/null || true

    outdated_lines "${log}" | write_status "${dir}/status"
}

# Copies the server's status file here. A failed fetch keeps the last
# copy, whose age then shows on the banner.
fetch_server_status() {
    local dir="$1"
    local server
    local new="${dir}/server.status.new"

    server="$(updates_server)"

    if [ -z "${server}" ]; then
        return 0
    fi

    # The server works out its own folder, so the variables must reach it
    # unexpanded.
    # shellcheck disable=SC2016
    if ssh -o BatchMode=yes -o ConnectTimeout=10 "${server}" \
        'cat "${XDG_STATE_HOME:-$HOME/.local/state}/updates-check/status"' \
        >"${new}" 2>/dev/null </dev/null && grep -q '^checked [0-9]' "${new}"; then
        mv "${new}" "${dir}/server.status"
    else
        rm -f "${new}"
    fi
}

# Shows a banner when there are problems, on the day of an upgrade and
# whenever the problems have changed, so one stuck update does not nag
# every morning.
show_banner() {
    local dir="$1"
    local upgraded="$2"
    local problems
    local count
    local body

    problems="$("${here}/updates-banner.sh")"

    if [ "${upgraded}" = "0" ] && [ "${problems}" = "$(cat "${dir}/banner-shown" 2>/dev/null || true)" ]; then
        return 0
    fi

    printf '%s\n' "${problems}" >"${dir}/banner-shown"

    if [ -z "${problems}" ]; then
        return 0
    fi

    count="$(grep -c . <<<"${problems}")"
    body="$(head -1 <<<"${problems}")"

    if [ "${count}" -gt 1 ]; then
        body="${body} (and $((count - 1)) more: open a terminal)"
    fi

    # Posted through the banner scripts, so it comes from the Updates
    # notifier rather than Script Editor. Nothing is spoken: the check runs
    # at 04:30, or on waking.
    "${here}/../notification/notification-show.sh" \
        "Updates need attention" "${body}" "updates" "" \
        >/dev/null 2>&1 || true
}

main() {
    local mode="${1:-}"
    local dir
    local upgraded=0

    dir="$(updates_state_dir)"
    mkdir -p "${dir}"

    if upgrade_due "${mode}" "${dir}/status"; then
        run_upgrade "${dir}"
        upgraded=1
    fi

    fetch_server_status "${dir}"
    show_banner "${dir}" "${upgraded}"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
