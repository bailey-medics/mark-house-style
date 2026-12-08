# Rendering pages and stories for review
#
# A real browser, at the widths, colour schemes, zoom and motion a review
# asks for, with a report of what can be measured: sideways overflow,
# console errors, failed requests and a keyboard pass. `/crpd` and `/arpd`
# use it to look at a change before landing it, and it takes screenshots
# for a description. The script, and its tests, are in
# mark-house-style/scripts/render/; `just -g render --help` lists the flags.
render_script := source_directory() / ".." / "scripts" / "render" / "render.mjs"
render_tests := source_directory() / ".." / "scripts" / "render" / "tests"
turva_render_tests := source_directory() / ".." / "projects" / "turva" / "render" / "tests"

# The arguments are passed on as "$@", with [positional-arguments], never
# pasted into the script, so an address holding `&` or `$` stays one
# argument.


alias rn := render
# Render addresses in a real browser: just render --from frontend --out <folder> <address>...
[no-cd]
[positional-arguments]
render *args:
    #!/usr/bin/env bash
    exec node "{{render_script}}" "$@"


# Test the render tool and the Turva sign-in; RENDER_PLAYWRIGHT_FROM names a folder with Playwright installed
[no-cd]
render-test:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -z "${RENDER_PLAYWRIGHT_FROM:-}" ]; then
        echo "✗ Set RENDER_PLAYWRIGHT_FROM to a folder with Playwright installed, such as a Turva checkout's frontend/." >&2
        exit 1
    fi
    exec node --test "{{render_tests}}/" "{{turva_render_tests}}/"
