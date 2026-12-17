#!/usr/bin/env bash
# Opens this Turva worktree's app in Chrome on the remote desktop, at an
# address that names the worktree: http://turva-2.localhost:5193.
#
# Every stack runs on this machine, each on its own port. A browser keeps
# cookies per host name, not per port, so on plain localhost every worktree
# shares one session cookie, and signing in to one signs you out of the
# others. Chrome sends any name ending in .localhost to this machine with no
# set-up, so a name per worktree gives each its own cookies, and the address
# bar says which worktree it is.
#
# Before opening, it makes the worktree's git-ignored app/.env accept the
# name: .localhost in ALLOWED_HOSTS, and SITE_BASE_URL and
# FRONTEND_BASE_URL set to the address, so email links come back to this
# stack. When that changes anything, it recreates the web container, which
# reads app/.env only when it is created.
#
# With --story it opens one of the worktree's Storybook stories instead, in
# light or dark. Each worktree runs its own Storybook on its own port, so
# the port is found from the Storybook server whose working folder is this
# worktree's frontend/.
#
# A page opens as a new tab in the Chrome window last used, never a new
# window, so pages gather in one window rather than stacking up windows.
# With Chrome not yet running, it opens one window holding the page.
#
# With --same-tab, a story opens in the tab already showing instead, so a
# run of stories can be looked through one after another without a tab
# for each. It types the address into that tab's address bar with
# xdotool. Without xdotool, or with no Chrome window showing, it opens a
# new tab as usual and says why.
#
#   turva-open.sh [path]                                         path defaults to /safety-files
#   turva-open.sh --story <story id> [light|dark] [--same-tab]   light by default
set -euo pipefail

# Where to read each process's working folder. Tests point it elsewhere.
proc_root="${TURVA_OPEN_PROC:-/proc}"

# Opens a page in Chrome on the remote desktop. Chrome Remote Desktop runs
# its own X server; its command line names the display, and its
# configuration folder names chrome_remote_desktop.
open_on_desktop() {
    local url="$1" same_tab="${2:-}" display window

    display="$(ps -eo args= | awk '/Xorg/ && /chrome_remote_desktop/ { for (i = 2; i <= NF; i++) if ($i ~ /^:[0-9]+$/) { print $i; exit } }')"
    if [ -z "${display}" ]; then
        echo "✗ Chrome Remote Desktop is off. Start it with just rdp, then run this again." >&2
        echo "  The address is ${url}" >&2
        exit 1
    fi

    if [ -n "${same_tab}" ]; then
        if ! command -v xdotool >/dev/null 2>&1; then
            echo "xdotool is not installed, so this opens a new tab. Install it with sudo apt install xdotool."
        else
            # The Chrome window most recently shown, and in it the tab showing.
            window="$(DISPLAY="${display}" xdotool search --onlyvisible --class google-chrome 2>/dev/null | tail -n 1 || true)"
            if [ -z "${window}" ]; then
                echo "No Chrome window is showing, so this opens a new tab."
            else
                DISPLAY="${display}" xdotool windowactivate --sync "${window}" \
                    key --clearmodifiers ctrl+l \
                    type --delay 1 "${url}"
                DISPLAY="${display}" xdotool key --clearmodifiers Return

                echo "✓ Opened ${url} in the tab showing on the remote desktop."
                echo "  See it at https://remotedesktop.google.com/access."
                return 0
            fi
        fi
    fi

    DISPLAY="${display}" setsid -f google-chrome "${url}" >/dev/null 2>&1

    echo "✓ Opened ${url} on the remote desktop."
    echo "  See it at https://remotedesktop.google.com/access."
}

# Prints the port of the Storybook running from the folder given: a port
# listening on this machine, held by a process working in that folder,
# that serves Storybook's index.json. Fails when there is none.
storybook_port() {
    local want="$1" line pid port cwd

    while read -r line; do
        pid="$(sed -n 's/.*pid=\([0-9][0-9]*\).*/\1/p' <<<"${line}")"
        port="$(awk '{ print $4 }' <<<"${line}")"
        port="${port##*:}"
        [ -n "${pid}" ] || continue

        cwd="$(readlink -f "${proc_root}/${pid}/cwd" 2>/dev/null || true)"
        [ "${cwd}" = "${want}" ] || continue

        if curl -fsS -o /dev/null --max-time 3 "http://localhost:${port}/index.json"; then
            echo "${port}"
            return 0
        fi
    done < <(ss -ltnpH 2>/dev/null)

    return 1
}

mode="app"
same_tab=""
if [ "${1:-}" = "--story" ]; then
    mode="story"
    story="${2:-}"
    scheme="${3:-light}"
    case "${4:-}" in
        "") ;;
        --same-tab) same_tab="yes" ;;
        *) echo "✗ After the colour scheme, the only option is --same-tab, not ${4}." >&2; exit 1 ;;
    esac
    if [ -z "${story}" ]; then
        echo "✗ Name a story, such as safety-document-nodes--admonitions. Storybook's index.json lists them." >&2
        exit 1
    fi
    if ! [[ "${story}" =~ ^[a-z0-9-]+--[a-z0-9-]+$ ]]; then
        echo "✗ ${story} is not a story id, such as safety-document-nodes--admonitions." >&2
        exit 1
    fi
    case "${scheme}" in
        light | dark) ;;
        *) echo "✗ The colour scheme is light or dark, not ${scheme}." >&2; exit 1 ;;
    esac
else
    path="${1:-/safety-files}"
    case "${path}" in
        /*) ;;
        *) echo "✗ The path must start with /, such as /safety-files." >&2; exit 1 ;;
    esac
fi

top="$(git rev-parse --show-toplevel)"
folder="$(basename "${top}")"
case "${folder}" in
    turva | turva-[2-9] | turva-[1-9][0-9]) ;;
    *) echo "✗ This folder is ${folder}, not a Turva checkout (turva or turva-<number>)." >&2; exit 1 ;;
esac
cd "${top}"

if [ "${mode}" = "story" ]; then
    if ! port="$(storybook_port "$(readlink -f "${top}/frontend")")"; then
        echo "✗ ${folder}'s Storybook is not running. Start it with npm run storybook in frontend/, then run this again." >&2
        exit 1
    fi

    # Storybook reads the colorScheme global from the address, and
    # .storybook/preview.tsx draws the story in that scheme.
    open_on_desktop "http://localhost:${port}/?path=/story/${story}&globals=colorScheme:${scheme}" "${same_tab}"
    exit 0
fi

if [ ! -f app/.env ]; then
    echo "✗ ${folder} has no app/.env. Copy it from another worktree first." >&2
    exit 1
fi

# The published port, from the running stack, as s/up finds it. Compose may
# list an IPv4 and an IPv6 binding for the same port; either will do.
if ! published="$(docker compose port frontend 5173 2>/dev/null)" || [ -z "${published}" ]; then
    echo "✗ ${folder}'s stack is not running. Start it with ./s/up -d, then run this again." >&2
    exit 1
fi
published="${published%%$'\n'*}"
port="${published##*:}"
case "${port}" in
    "" | *[!0-9]*) echo "✗ Could not read ${folder}'s frontend port from \"${published}\"." >&2; exit 1 ;;
esac
address="http://${folder}.localhost:${port}"

# Edits only the three settings, keeping every other line as it is, and
# exits 3 when it changed something.
changed=0
python3 - app/.env "${address}" <<'PY' || changed=$?
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
address = sys.argv[2]
lines = path.read_text().splitlines()
wanted = {"SITE_BASE_URL": address, "FRONTEND_BASE_URL": address}
seen: set[str] = set()
out: list[str] = []

for line in lines:
    match = re.match(r"^(ALLOWED_HOSTS|SITE_BASE_URL|FRONTEND_BASE_URL)=(.*)$", line)
    if not match:
        out.append(line)
        continue

    key, value = match.group(1), match.group(2).strip().strip('"').strip("'")
    seen.add(key)
    if key == "ALLOWED_HOSTS":
        hosts = [host.strip() for host in value.split(",") if host.strip()]
        if ".localhost" not in hosts:
            hosts.append(".localhost")
        out.append(f'ALLOWED_HOSTS="{",".join(hosts)}"')
    else:
        out.append(f'{key}="{wanted[key]}"')

if "ALLOWED_HOSTS" not in seen:
    out.append('ALLOWED_HOSTS="localhost,127.0.0.1,web,.localhost"')
for key in ("SITE_BASE_URL", "FRONTEND_BASE_URL"):
    if key not in seen:
        out.append(f'{key}="{wanted[key]}"')

if out != lines:
    path.write_text("\n".join(out) + "\n")
    sys.exit(3)
PY
case "${changed}" in
    0) ;;
    3)
        # Only web is recreated, on the port it has now. A plain `up` would
        # recreate any container whose settings differ from this shell's:
        # each worktree's ports come from variables set when its stack
        # started, and an image bumped on main since would be swapped in
        # under data the new image cannot read.
        if ! web="$(docker compose port web 8000 2>/dev/null)" || [ -z "${web}" ]; then
            echo "✗ app/.env is updated, but ${folder}'s web container is not running. Start the stack with ./s/up -d." >&2
            exit 1
        fi
        web="${web%%$'\n'*}"
        echo "app/.env now accepts ${folder}.localhost; recreating the web container on port ${web##*:}."
        TURVA_WEB_PORT="${web##*:}" docker compose up -d --no-deps --wait web
        ;;
    *) echo "✗ Could not update app/.env." >&2; exit 1 ;;
esac

open_on_desktop "${address}${path}"
