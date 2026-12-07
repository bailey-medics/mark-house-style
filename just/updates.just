# Update checks
#
# Recipes for the weekly update check on the server and the Mac, kept in a
# file of their own so any repository can load them with `import?`, while
# mark-house-style's own justfile loads them for `just -g`. Paths are taken
# from this file's own folder. See "Update checks" in README.md.
updates_scripts := source_directory() / ".." / "scripts" / "updates"


alias upi := updates-install
# Install the weekly update check on this machine: a crontab line on Linux, a launchd agent and the terminal banner on a Mac
[no-cd]
updates-install:
    "{{updates_scripts}}"/install.sh


alias upn := updates-now
# Run the update check now: on a Mac this upgrades Homebrew first, on Linux it only checks
[no-cd]
updates-now:
    #!/usr/bin/env bash
    set -euo pipefail

    if [ "$(uname -s)" = "Darwin" ]; then
        "{{updates_scripts}}"/update-mac.sh now
    else
        "{{updates_scripts}}"/check-server.sh
    fi

    "{{updates_scripts}}"/updates-banner.sh


alias ups := updates-status
# Show any update problems on this machine and the server it watches (nothing means all is well)
[no-cd]
updates-status:
    "{{updates_scripts}}"/updates-banner.sh


alias upt := updates-test
# Run the update checks' tests
[no-cd]
updates-test:
    bats "{{updates_scripts}}/tests"
