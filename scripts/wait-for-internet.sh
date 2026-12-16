#!/usr/bin/env bash
# Waits until the box can really reach Anthropic, for up to thirty minutes.
#
# Usage: wait-for-internet.sh
#
# Run as ExecStartPre by every user service on the dev box that starts
# Claude with Remote Control. Remote Control tries to connect once, when
# Claude starts, and never again, so a Claude started before the internet
# is up never shows in the Claude app.
#
# A name lookup is not enough. After a power cut the router restarts too,
# and the box gets its address before the router's own internet is up. The
# router answers lookups from its cache meanwhile, so a check with
# `getent hosts` passed at once, and every session started without Remote
# Control. So this makes a real HTTPS request instead, and any HTTP answer
# at all, even an error status, counts: it proves the whole path works.
#
# It exits 0 once an answer comes, and 1 if none has come by the deadline.
# A service that should start anyway after the deadline runs it with a `-`
# in front, as `ExecStartPre=-…`, so its sessions start late rather than
# never. Its TimeoutStartSec must be longer than the wait.
#
# WAIT_FOR_INTERNET_URL, WAIT_FOR_INTERNET_SECONDS and
# WAIT_FOR_INTERNET_INTERVAL change what is asked, how long to wait in all
# and how long between tries. The tests use them.

set -euo pipefail

readonly URL="${WAIT_FOR_INTERNET_URL:-https://api.anthropic.com}"
readonly SECONDS_IN_ALL="${WAIT_FOR_INTERNET_SECONDS:-1800}"
readonly INTERVAL="${WAIT_FOR_INTERNET_INTERVAL:-5}"

# Prints the HTTP status of one request to the URL, or 000 when no answer
# came at all.
status() {
    curl --silent --output /dev/null --max-time 10 \
        --write-out '%{http_code}' "${URL}" 2> /dev/null || true
}

main() {
    local started="${SECONDS}"
    local code

    while true; do
        code="$(status)"

        if [ -n "${code}" ] && [ "${code}" != "000" ]; then
            echo "Reached ${URL} after $((SECONDS - started)) seconds (HTTP ${code})."
            return 0
        fi

        if [ $((SECONDS - started)) -ge "${SECONDS_IN_ALL}" ]; then
            echo "✗ No answer from ${URL} in ${SECONDS_IN_ALL} seconds." >&2
            return 1
        fi

        sleep "${INTERVAL}"
    done
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
