# shellcheck shell=bash
# Pulls mark-house-style before a Mac banner script builds anything, so the
# Mac never builds from an old copy. Sourced by refresh-banners.sh and
# notification-relay-install.sh.
#
# It pulls forward only: with changes made on the Mac, or commits GitHub
# hasn't got, it stops and builds nothing, and with GitHub out of reach it
# builds from the copy it has. TURVA_NOTIFY_HOUSE names another checkout to
# pull, for the tests.
#
# The Mac's bash is 3.2, so nothing newer than that is used here.

# Brings the checkout level with GitHub, forward only. Fails, saying why, when
# that would lose or mix up work; carries on, saying so, when GitHub can't be
# reached.
pull_house() {
    local house="$1"

    if [ -n "$(git -C "${house}" status --porcelain --untracked-files=no)" ]; then
        echo "✗ mark-house-style has changes here that aren't committed, so nothing was pulled or rebuilt." >&2
        return 1
    fi

    if ! git -C "${house}" fetch --quiet 2>/dev/null; then
        echo "Couldn't reach GitHub, so rebuilding from the copy here."
        return 0
    fi

    if ! git -C "${house}" merge --ff-only --quiet "@{upstream}" 2>/dev/null; then
        echo "✗ mark-house-style here has gone a different way from GitHub, so nothing was pulled or rebuilt." >&2
        return 1
    fi

    echo "mark-house-style is at: $(git -C "${house}" log --oneline -1)"
}

# Pulls, then, when that changed anything, runs the calling script again
# from its new copy, as bash reads a script as it goes. Exits when the pull
# fails. Call it as: pull_house_then_rerun "${BASH_SOURCE[0]}" "$@"
pull_house_then_rerun() {
    local script="$1"
    local here
    local house
    local before

    shift

    if [ "${TURVA_NOTIFY_PULLED:-0}" = "1" ]; then
        return 0
    fi

    here="$(cd "$(dirname "${script}")" && pwd)"
    house="${TURVA_NOTIFY_HOUSE:-$(cd "${here}/../.." && pwd)}"
    before="$(git -C "${house}" rev-parse HEAD 2>/dev/null || true)"

    pull_house "${house}" || exit 1

    if [ "$(git -C "${house}" rev-parse HEAD 2>/dev/null || true)" != "${before}" ]; then
        TURVA_NOTIFY_PULLED=1 exec "${script}" ${1+"$@"}
    fi
}
