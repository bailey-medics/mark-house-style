#!/usr/bin/env bash
# Checks a Debian or Ubuntu machine for updates that could not be
# installed, and writes what it finds to a status file.
#
# Usage: check-server.sh
#
# The machine installs its own updates; this only reports what they left
# behind. An update still waiting is tried in a dry run: one the package
# tool refuses is stuck, and its reason is kept. One it would install is
# only new, and is left for the next upgrade. It also reports a weekly
# full upgrade that has stopped running. Needs no root, and changes
# nothing but its status file. Safe to run twice.
#
# Whenever it finds a problem, it also offers one banner in the banner
# queue, every run until the problem is fixed. The Mac reads the queue
# over a connection of its
# own, such as the banner relay in a VS Code window. So the server never
# connects to the Mac, and the Mac needs no SSH to hear of a problem.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/updates/updates-lib.sh
source "${here}/updates-lib.sh"

APT_HISTORY="${UPDATES_APT_HISTORY:-/var/log/apt/history.log}"

upgradable_packages() {
    LC_ALL=C apt list --upgradable 2>/dev/null | sed -n 's|^\([^/ ]*\)/.*|\1|p'
}

# Prints why the package tool refuses to upgrade a package, and fails if
# it would upgrade it.
refusal_for() {
    local package="$1"
    local output
    local needs

    if output="$(LC_ALL=C apt-get -s install --only-upgrade "${package}" 2>&1)"; then
        return 1
    fi

    needs="$(sed -n 's/^.*Depends: *//p' <<<"${output}" | head -1)"

    if [ -n "${needs}" ]; then
        echo "it needs ${needs}"
    else
        echo "the package tool refused it"
    fi
}

stuck_lines() {
    local package
    local reason

    for package in $(upgradable_packages); do
        if reason="$(refusal_for "${package}")"; then
            echo "stuck ${package}: ${reason}"
        fi
    done
}

# Prints when the last full upgrade started, in seconds since 1970, or
# nothing if the package log records none. Last month's log is read too,
# as the log starts afresh each month.
last_full_upgrade() {
    local started

    started="$(
        {
            zcat -f "${APT_HISTORY}.1.gz" 2>/dev/null || true
            cat "${APT_HISTORY}" 2>/dev/null || true
        } | awk '
            /^Start-Date: / { start = $2 " " $3 }
            /^Commandline: .*(full|dist)-upgrade/ { last = start }
            END { print last }
        '
    )"

    if [ -n "${started}" ]; then
        date -d "${started}" +%s
    fi
}

full_upgrade_line() {
    local last
    local days

    last="$(last_full_upgrade)"

    if [ -z "${last}" ]; then
        echo "failed the package log records no weekly full upgrade"
        return 0
    fi

    days=$((($(updates_now) - last) / 86400))

    if [ "${days}" -gt "${UPDATES_MAX_AGE_DAYS}" ]; then
        echo "failed the weekly full upgrade last ran ${days} days ago"
    fi
}

# Offers a banner on every run that finds a problem, so a problem left
# unfixed is raised again each week. A banner lost is better than a check
# that fails, so nothing here can fail the run.
offer_banner() {
    local problems
    local count
    local body

    problems="$(UPDATES_LABEL=Server "${here}/updates-banner.sh")"

    if [ -z "${problems}" ] || ! command -v python3 >/dev/null 2>&1; then
        return 0
    fi

    count="$(grep -c . <<<"${problems}")"
    body="$(head -1 <<<"${problems}")"

    if [ "${count}" -gt 1 ]; then
        body="${body} (and $((count - 1)) more: open a terminal)"
    fi

    python3 "${here}/../notification/notification-queue.py" write -- \
        "Updates need attention" "${body}" "updates" "Updates" "" \
        >/dev/null 2>&1 || true
}

main() {
    local dir

    dir="$(updates_state_dir)"
    mkdir -p "${dir}"

    {
        stuck_lines
        full_upgrade_line
    } | write_status "${dir}/status"

    offer_banner
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
