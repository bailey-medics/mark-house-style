#!/usr/bin/env bats
# Tests for make-icon.sh, which draws a banner icon for a project with no
# picture of its own.
#
# The icons go to the test's own folder, so the committed ones are not
# touched. Drawing needs Pillow, so the tests that draw are skipped on a
# machine with none set up: they never install it themselves.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../make-icon.sh"
    MADE="${BATS_TEST_TMPDIR}/made"
    PYTHON=""

    mkdir -p "${MADE}"

    if python3 -c 'import PIL' >/dev/null 2>&1; then
        PYTHON="python3"
    elif "${HOME}/.venvs/notifier/bin/python" -c 'import PIL' >/dev/null 2>&1; then
        PYTHON="${HOME}/.venvs/notifier/bin/python"
    fi
}

needs_pillow() {
    if [ -z "${PYTHON}" ]; then
        skip "Pillow is not set up: run just -g checkout-name-icons once"
    fi
}

# Prints "<width>x<height> <mode>", the corner pixel as #rrggbb, and whether
# the middle holds any white.
measure() {
    "${PYTHON}" - "$1" <<'EOF_PY'
import sys
from PIL import Image

picture = Image.open(sys.argv[1])
print(f"{picture.width}x{picture.height} {picture.mode}")
red, green, blue = picture.convert("RGB").getpixel((0, 0))
print(f"#{red:02x}{green:02x}{blue:02x}")
middle = picture.convert("RGB").crop((312, 312, 712, 712))
print("white" if (255, 255, 255) in [colour for _, colour in middle.getcolors(1 << 20)] else "none")
EOF_PY
}

@test "it draws a solid 1024 square with white letters on the colour given" {
    needs_pillow

    run "$SCRIPT" newproj NP "#1f4e79" "${MADE}"

    [ "$status" -eq 0 ]
    [[ "$output" == *"Drew newproj.png: NP in white on #1f4e79."* ]]
    run measure "${MADE}/newproj.png"
    [ "${lines[0]}" = "1024x1024 RGB" ]
    [ "${lines[1]}" = "#1f4e79" ]
    [ "${lines[2]}" = "white" ]
}

@test "without a colour, the same name always gets the same one" {
    needs_pillow
    mkdir -p "${MADE}/again"

    run "$SCRIPT" newproj N "" "${MADE}"
    [ "$status" -eq 0 ]
    first="${output##* on }"

    run "$SCRIPT" newproj N "" "${MADE}/again"
    [ "$status" -eq 0 ]
    [ "${output##* on }" = "${first}" ]
}

@test "it never replaces a picture that is already there" {
    echo "kept" > "${MADE}/newproj.png"

    run "$SCRIPT" newproj N "#1f4e79" "${MADE}"

    [ "$status" -eq 1 ]
    [[ "$output" == *"already there"* ]]
    [ "$(cat "${MADE}/newproj.png")" = "kept" ]
}

@test "it refuses a name that is not a lower case folder name" {
    run "$SCRIPT" "New Proj" N "" "${MADE}"

    [ "$status" -eq 1 ]
    [[ "$output" == *"folder name"* ]]
}

@test "it refuses no letters, or more than three" {
    run "$SCRIPT" newproj "" "" "${MADE}"
    [ "$status" -eq 1 ]

    run "$SCRIPT" newproj ABCD "" "${MADE}"
    [ "$status" -eq 1 ]
    [[ "$output" == *"one to three letters"* ]]
}

@test "it refuses a colour that is not #rrggbb" {
    run "$SCRIPT" newproj N teal "${MADE}"

    [ "$status" -eq 1 ]
    [[ "$output" == *"is not a colour"* ]]
}
