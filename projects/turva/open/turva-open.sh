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
#   turva-open.sh [path]    path defaults to /safety-files
set -euo pipefail

path="${1:-/safety-files}"
case "${path}" in
    /*) ;;
    *) echo "✗ The path must start with /, such as /safety-files." >&2; exit 1 ;;
esac

top="$(git rev-parse --show-toplevel)"
folder="$(basename "${top}")"
case "${folder}" in
    turva | turva-[2-9] | turva-[1-9][0-9]) ;;
    *) echo "✗ This folder is ${folder}, not a Turva checkout (turva or turva-<number>)." >&2; exit 1 ;;
esac
cd "${top}"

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

# Chrome Remote Desktop runs its own X server; its command line names the
# display, and its configuration folder names chrome_remote_desktop.
display="$(ps -eo args= | awk '/Xorg/ && /chrome_remote_desktop/ { for (i = 2; i <= NF; i++) if ($i ~ /^:[0-9]+$/) { print $i; exit } }')"
if [ -z "${display}" ]; then
    echo "✗ Chrome Remote Desktop is off. Start it with just rdp google, then run this again." >&2
    echo "  ${folder}'s address is ${address}${path}" >&2
    exit 1
fi

# A page opens as a new tab in the Chrome window last used, never a new
# window, so pages gather in one window rather than stacking up windows.
# With Chrome not yet running, it opens one window holding the page.
DISPLAY="${display}" setsid -f google-chrome "${address}${path}" >/dev/null 2>&1

echo "✓ Opened ${address}${path} on the remote desktop."
echo "  See it at https://remotedesktop.google.com/access."
