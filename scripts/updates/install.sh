#!/usr/bin/env bash
# Installs the weekly update check on this machine, from this checkout.
#
# Usage: install.sh
#
# On Linux it adds one line to your own crontab: check-server.sh, on
# Mondays at 06:00, when somebody is likely to be connected to see its
# banner, and adds the banner to ~/.bashrc. On a Mac it loads a launchd
# agent that runs
# update-mac.sh every day at 04:30, or on waking if the Mac was asleep,
# copies the example settings into place if there are none, and adds the
# banner to ~/.zshrc. Needs no root. The scripts run from this checkout,
# so a change to them needs no second install. Safe to run twice.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/updates/updates-lib.sh
source "${here}/updates-lib.sh"

CRON_MARK="# mark-house-style updates check"
SHELL_MARK="# mark-house-style updates banner"
LABEL="com.mark-house-style.updates"

install_linux() {
    local line="0 6 * * 1 ${here}/check-server.sh ${CRON_MARK}"
    local others

    # The table is read in full before it is written, so the write cannot
    # empty it while it is still being read.
    others="$(crontab -l 2>/dev/null | grep -vF "${CRON_MARK}" || true)"

    {
        if [ -n "${others}" ]; then
            echo "${others}"
        fi

        echo "${line}"
    } | crontab -

    add_banner_to_shell "${HOME}/.bashrc"
    "${here}/check-server.sh"

    echo "Installed: the check runs on Mondays at 06:00. It has just run once:"
    "${here}/updates-banner.sh"
}

write_agent() {
    local plist="$1"
    local log="$2"

    cat >"${plist}" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>${here}/update-mac.sh</string>
    </array>
    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key>
        <string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    </dict>
    <key>StartCalendarInterval</key>
    <dict>
        <key>Hour</key>
        <integer>4</integer>
        <key>Minute</key>
        <integer>30</integer>
    </dict>
    <key>StandardErrorPath</key>
    <string>${log}</string>
</dict>
</plist>
PLIST
}

add_banner_to_shell() {
    local rc="$1"

    if grep -qF "${SHELL_MARK}" "${rc}" 2>/dev/null; then
        return 0
    fi

    {
        echo ""
        echo "${SHELL_MARK}"
        echo "[ -x \"${here}/updates-banner.sh\" ] && \"${here}/updates-banner.sh\""
    } >>"${rc}"
}

install_mac() {
    local plist="${HOME}/Library/LaunchAgents/${LABEL}.plist"
    local log="${HOME}/Library/Logs/updates-check.log"
    local config

    config="$(updates_config_file)"
    mkdir -p "$(dirname "${plist}")" "$(dirname "${log}")" "$(dirname "${config}")"

    if [ ! -e "${config}" ]; then
        cp "${here}/config.example" "${config}"
        echo "Name the server in ${config}, or leave it to watch this Mac alone."
    fi

    write_agent "${plist}" "${log}"
    add_banner_to_shell "${HOME}/.zshrc"

    # bootout fails when the agent is not loaded yet, which is the first run.
    launchctl bootout "gui/$(id -u)/${LABEL}" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "${plist}"

    echo "Installed: Homebrew upgrades on Mondays at 04:30, or on waking."
    echo "Run it once now with: just -g updates-now"
}

main() {
    case "$(uname -s)" in
        Linux) install_linux ;;
        Darwin) install_mac ;;
        *)
            echo "No update check is written for $(uname -s)." >&2
            exit 1
            ;;
    esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
