#!/usr/bin/env bash
# Draws a banner icon for a project that has no picture of its own: bold
# white letters on a solid colour, 1024 by 1024 and square to the edges, in
# the style of Digest's D and Mark House Style's MHS.
#
# Usage: make-icon.sh <name> <letters> [colour] [folder]
#
#   name     the project's folder, such as kaiku; the icon is <name>.png
#   letters  one to three letters to draw, such as K
#   colour   a background as #rrggbb; without one, a colour is picked from
#            the name, so the same name always gets the same colour
#   folder   where to write it; icons/ beside this script unless given,
#            which is how the tests run it
#
# Run through `just -g notifier-icon`. It never replaces a picture that is
# already there: delete that first if a new one is wanted. Afterwards, run
# `just -g checkout-name-icons` for the terminal tab picture, then
# `just -g rfb` on the Mac to build the banner's app.
#
# Drawing needs Pillow: this uses the python3 that has it, or sets it up
# once in ~/.venvs/notifier, the folder the banner builder uses, since a
# system Python may refuse pip installs.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

readonly PILLOW_VENV="${TURVA_NOTIFY_VENV:-${HOME}/.venvs/notifier}"

# Prints a python3 that has Pillow: the machine's own when it has it,
# otherwise the one in the venv, which is set up when it is missing.
pillow_python() {
    if python3 -c 'import PIL' >/dev/null 2>&1; then
        echo python3
        return 0
    fi

    if ! "${PILLOW_VENV}/bin/python" -c 'import PIL' >/dev/null 2>&1; then
        echo "Setting up Pillow in ${PILLOW_VENV}, once..." >&2
        python3 -m venv "${PILLOW_VENV}" >&2
        "${PILLOW_VENV}/bin/pip" install --quiet Pillow >&2
    fi

    echo "${PILLOW_VENV}/bin/python"
}

# Draws the icon. Prints the colour it used.
draw_icon() {
    local python="$1"
    local name="$2"
    local letters="$3"
    local colour="$4"
    local target="$5"

    "${python}" - "${name}" "${letters}" "${colour}" "${target}" <<'EOF_PY'
import hashlib
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

SIZE = 1024
WIDEST = 0.70
TALLEST = 0.50

# Deep colours that white letters read well on, all past the 4.5 to 1
# contrast that small text needs.
PALETTE = (
    "#1f4e79",  # navy
    "#0f6b5c",  # deep teal
    "#6a1b9a",  # purple
    "#b3261e",  # red
    "#8a4b08",  # brown
    "#2e5e1e",  # forest green
    "#3949ab",  # indigo
    "#ad1457",  # raspberry
)

FONTS = (
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
    "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
    "/Library/Fonts/Arial Bold.ttf",
)


def colour_for(name: str) -> str:
    """The palette colour the name picks, the same one every time."""
    digest = hashlib.sha256(name.encode("utf-8")).digest()

    return PALETTE[digest[0] % len(PALETTE)]


def font_at(size: int) -> ImageFont.FreeTypeFont:
    """A bold font at the size, or Pillow's own when none is installed."""
    for path in FONTS:
        if Path(path).is_file():
            return ImageFont.truetype(path, size)

    return ImageFont.load_default(size)


def fitted_font(draw: ImageDraw.ImageDraw, letters: str) -> ImageFont.FreeTypeFont:
    """The largest font that keeps the letters inside their share of the square."""
    size = SIZE
    font = font_at(size)

    while size > 8:
        left, top, right, bottom = draw.textbbox((0, 0), letters, font=font)
        if right - left <= SIZE * WIDEST and bottom - top <= SIZE * TALLEST:
            break
        size -= 8
        font = font_at(size)

    return font


name, letters, colour, target = sys.argv[1:5]
colour = colour or colour_for(name)

icon = Image.new("RGB", (SIZE, SIZE), colour)
draw = ImageDraw.Draw(icon)
draw.text((SIZE // 2, SIZE // 2), letters, font=fitted_font(draw, letters), fill="white", anchor="mm")
icon.save(Path(target) / f"{name}.png", optimize=True)

print(colour)
EOF_PY
}

main() {
    local name="${1:-}"
    local letters="${2:-}"
    local colour="${3:-}"
    local target="${4:-${here}/icons}"
    local python
    local used

    if [[ ! "${name}" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
        echo "✗ Give the project's folder name, in lower case. Usage: make-icon.sh <name> <letters> [colour] [folder]" >&2
        exit 1
    fi

    if [[ ! "${letters}" =~ ^[A-Za-z0-9]{1,3}$ ]]; then
        echo "✗ Give one to three letters to draw, such as K. Usage: make-icon.sh <name> <letters> [colour] [folder]" >&2
        exit 1
    fi

    if [ -n "${colour}" ] && [[ ! "${colour}" =~ ^#[0-9A-Fa-f]{6}$ ]]; then
        echo "✗ ${colour} is not a colour: give it as #rrggbb." >&2
        exit 1
    fi

    if [ ! -d "${target}" ]; then
        echo "✗ ${target} is not a folder." >&2
        exit 1
    fi

    if [ -e "${target}/${name}.png" ]; then
        echo "✗ ${target}/${name}.png is already there, so nothing was drawn. Delete it first for a new one." >&2
        exit 1
    fi

    python="$(pillow_python)"
    used="$(draw_icon "${python}" "${name}" "${letters}" "${colour}" "${target}")"

    echo "Drew ${name}.png: ${letters} in white on ${used}."
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
