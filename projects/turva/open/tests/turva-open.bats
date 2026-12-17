#!/usr/bin/env bats
# Tests for turva-open.sh, which opens a Turva worktree's app on the remote
# desktop at an address naming the worktree.
#
# Each test has its own checkout folder, and stand-ins for docker, ps, ss,
# curl and setsid on PATH, so no stack, X server, Storybook or browser is
# touched. The stand-ins write what they were asked to do to a log. Each
# process's working folder is read from a stand-in /proc.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../turva-open.sh"
    BIN="${BATS_TEST_TMPDIR}/bin"
    LOG="${BATS_TEST_TMPDIR}/log"
    CHECKOUT="${BATS_TEST_TMPDIR}/turva-3"
    export LOG

    mkdir -p "${BIN}" "${CHECKOUT}/app"
    git init -q "${CHECKOUT}"
    cat > "${CHECKOUT}/app/.env" <<'ENV'
# Django
DEBUG="true"
ALLOWED_HOSTS="localhost,127.0.0.1,web"
CSRF_TRUSTED_ORIGINS="https://localhost,http://localhost"
SITE_BASE_URL="http://localhost:5173"
ENV
    : > "${LOG}"

    export FAKE_PORT="0.0.0.0:5203"
    export FAKE_WEB_PORT="0.0.0.0:8030"
    export FAKE_PS="/usr/lib/xorg/Xorg :20 -auth /home/someone/.Xauthority -configdir /tmp/chrome_remote_desktop_abc"

    cat > "${BIN}/docker" <<'SH'
#!/usr/bin/env bash
case "$*" in
    "compose port frontend 5173") [ -n "${FAKE_PORT}" ] && printf '%s\n' "${FAKE_PORT}" ;;
    "compose port web 8000") [ -n "${FAKE_WEB_PORT}" ] && printf '%s\n' "${FAKE_WEB_PORT}" ;;
    *) echo "TURVA_WEB_PORT=${TURVA_WEB_PORT:-} docker $*" >> "${LOG}" ;;
esac
SH
    cat > "${BIN}/ps" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "/sbin/init" "${FAKE_PS}"
SH
    # Two Storybooks: another worktree's on 6006, and this one's on 6016.
    # This worktree's frontend also holds 6017, which is not Storybook.
    PROC="${BATS_TEST_TMPDIR}/proc"
    mkdir -p "${PROC}/101" "${PROC}/202" "${PROC}/303" "${CHECKOUT}/frontend" "${BATS_TEST_TMPDIR}/turva-4/frontend"
    ln -s "${BATS_TEST_TMPDIR}/turva-4/frontend" "${PROC}/101/cwd"
    ln -s "${CHECKOUT}/frontend" "${PROC}/202/cwd"
    ln -s "${CHECKOUT}/frontend" "${PROC}/303/cwd"
    export TURVA_OPEN_PROC="${PROC}"
    export FAKE_SS='LISTEN 0 511 127.0.0.1:6006 0.0.0.0:* users:(("node-MainThread",pid=101,fd=40))
LISTEN 0 511 127.0.0.1:6017 0.0.0.0:* users:(("node-MainThread",pid=303,fd=41))
LISTEN 0 511 127.0.0.1:6016 0.0.0.0:* users:(("node-MainThread",pid=202,fd=40))'
    export FAKE_STORYBOOKS="6006 6016"

    cat > "${BIN}/ss" <<'SH'
#!/usr/bin/env bash
[ -n "${FAKE_SS}" ] && printf '%s\n' "${FAKE_SS}"
exit 0
SH
    cat > "${BIN}/curl" <<'SH'
#!/usr/bin/env bash
url="${*: -1}"
for port in ${FAKE_STORYBOOKS}; do
    [ "${url}" = "http://localhost:${port}/index.json" ] && exit 0
done
exit 22
SH
    cat > "${BIN}/setsid" <<'SH'
#!/usr/bin/env bash
echo "DISPLAY=${DISPLAY} setsid $*" >> "${LOG}"
SH
    # Chrome's windows on the remote desktop, the last the one most recently shown.
    export FAKE_WINDOWS="1001
2002"
    cat > "${BIN}/xdotool" <<'SH'
#!/usr/bin/env bash
if [ "${1}" = "search" ]; then
    [ -n "${FAKE_WINDOWS}" ] && printf '%s\n' "${FAKE_WINDOWS}"
    exit 0
fi
echo "DISPLAY=${DISPLAY} xdotool $*" >> "${LOG}"
SH
    chmod +x "${BIN}"/*
    export PATH="${BIN}:${PATH}"
    cd "${CHECKOUT}"
}

@test "refuses a folder that is not a Turva checkout" {
    mkdir -p "${BATS_TEST_TMPDIR}/elsewhere"
    git init -q "${BATS_TEST_TMPDIR}/elsewhere"
    cd "${BATS_TEST_TMPDIR}/elsewhere"

    run "${SCRIPT}"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"not a Turva checkout"* ]]
}

@test "refuses a path that does not start with a slash" {
    run "${SCRIPT}" safety-files

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"must start with /"* ]]
}

@test "says to start the stack when it is not running" {
    FAKE_PORT="" run "${SCRIPT}"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"./s/up -d"* ]]
    [ ! -s "${LOG}" ]
}

@test "makes app/.env accept the worktree's name, keeping every other line" {
    run "${SCRIPT}"

    [ "${status}" -eq 0 ]
    grep -qx 'ALLOWED_HOSTS="localhost,127.0.0.1,web,.localhost"' app/.env
    grep -qx 'SITE_BASE_URL="http://turva-3.localhost:5203"' app/.env
    grep -qx 'FRONTEND_BASE_URL="http://turva-3.localhost:5203"' app/.env
    grep -qx '# Django' app/.env
    grep -qx 'DEBUG="true"' app/.env
    grep -qx 'CSRF_TRUSTED_ORIGINS="https://localhost,http://localhost"' app/.env
    [ "$(grep -c '^ALLOWED_HOSTS=' app/.env)" -eq 1 ]
}

@test "recreates only the web container, on the port it has now, when app/.env changed" {
    FAKE_WEB_PORT=$'0.0.0.0:8030\n[::]:8030' run "${SCRIPT}"

    [ "${status}" -eq 0 ]
    grep -qx 'TURVA_WEB_PORT=8030 docker compose up -d --no-deps --wait web' "${LOG}"
    [ "$(grep -c 'docker compose up' "${LOG}")" -eq 1 ]
}

@test "recreates nothing when the web container is not running" {
    FAKE_WEB_PORT="" run "${SCRIPT}"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"web container is not running"* ]]
    ! grep -q 'docker compose up' "${LOG}"
    ! grep -q 'setsid' "${LOG}"
}

@test "leaves the web container alone when app/.env was already right" {
    run "${SCRIPT}"
    : > "${LOG}"
    run "${SCRIPT}"

    [ "${status}" -eq 0 ]
    ! grep -q 'docker compose up' "${LOG}"
}

@test "opens the worktree's address on the remote desktop's display" {
    run "${SCRIPT}"

    [ "${status}" -eq 0 ]
    grep -qx 'DISPLAY=:20 setsid -f google-chrome http://turva-3.localhost:5203/safety-files' "${LOG}"
    [[ "${output}" == *"Opened http://turva-3.localhost:5203/safety-files"* ]]
}

@test "opens a new tab, never a new window" {
    run "${SCRIPT}"

    [ "${status}" -eq 0 ]
    ! grep -q -- '--new-window' "${LOG}"
}

@test "opens the path it is given" {
    run "${SCRIPT}" /settings

    [ "${status}" -eq 0 ]
    grep -q -- 'google-chrome http://turva-3.localhost:5203/settings$' "${LOG}"
}

@test "reads the port from the first of an IPv4 and an IPv6 binding" {
    FAKE_PORT=$'0.0.0.0:5203\n[::]:5203' run "${SCRIPT}"

    [ "${status}" -eq 0 ]
    grep -qx 'SITE_BASE_URL="http://turva-3.localhost:5203"' app/.env
}

@test "adds the settings app/.env does not have" {
    printf 'DEBUG="true"\n' > app/.env

    run "${SCRIPT}"

    [ "${status}" -eq 0 ]
    grep -qx 'ALLOWED_HOSTS="localhost,127.0.0.1,web,.localhost"' app/.env
    grep -qx 'SITE_BASE_URL="http://turva-3.localhost:5203"' app/.env
    grep -qx 'FRONTEND_BASE_URL="http://turva-3.localhost:5203"' app/.env
}

@test "says how to start the remote desktop when it is off, and opens nothing" {
    FAKE_PS="/usr/lib/xorg/Xorg -core :0 -seat seat0" run "${SCRIPT}"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"Start it with just rdp, then"* ]]
    [[ "${output}" == *"http://turva-3.localhost:5203/safety-files"* ]]
    ! grep -q 'setsid' "${LOG}"
}

@test "refuses a worktree with no app/.env" {
    rm app/.env

    run "${SCRIPT}"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"no app/.env"* ]]
}

# --- Storybook stories -----------------------------------------------------

@test "opens a story on this worktree's own Storybook, in light by default" {
    run "${SCRIPT}" --story safety-document-nodes--admonitions

    [ "${status}" -eq 0 ]
    grep -qx 'DISPLAY=:20 setsid -f google-chrome http://localhost:6016/?path=/story/safety-document-nodes--admonitions&globals=colorScheme:light' "${LOG}"
    [[ "${output}" == *"Opened http://localhost:6016/"* ]]
}

@test "opens a story in dark when asked" {
    run "${SCRIPT}" --story form-radio-field--default dark

    [ "${status}" -eq 0 ]
    grep -q -- 'google-chrome http://localhost:6016/?path=/story/form-radio-field--default&globals=colorScheme:dark$' "${LOG}"
}

@test "opens a story with no stack running and no app/.env" {
    rm "${CHECKOUT}/app/.env"

    FAKE_PORT="" run "${SCRIPT}" --story safety-document-nodes--admonitions

    [ "${status}" -eq 0 ]
    grep -q 'localhost:6016' "${LOG}"
}

@test "skips a port of this worktree's that is not Storybook" {
    FAKE_SS='LISTEN 0 511 127.0.0.1:6017 0.0.0.0:* users:(("node-MainThread",pid=303,fd=41))
LISTEN 0 511 127.0.0.1:6016 0.0.0.0:* users:(("node-MainThread",pid=202,fd=40))' \
        run "${SCRIPT}" --story safety-document-nodes--admonitions

    [ "${status}" -eq 0 ]
    grep -q 'localhost:6016' "${LOG}"
    ! grep -q 'localhost:6017' "${LOG}"
}

@test "says to start Storybook when only another worktree's is running" {
    FAKE_SS='LISTEN 0 511 127.0.0.1:6006 0.0.0.0:* users:(("node-MainThread",pid=101,fd=40))' \
        run "${SCRIPT}" --story safety-document-nodes--admonitions

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"turva-3's Storybook is not running"* ]]
    [[ "${output}" == *"npm run storybook"* ]]
    [ ! -s "${LOG}" ]
}

@test "asks for a story id when none is given" {
    run "${SCRIPT}" --story

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"Name a story"* ]]
    [ ! -s "${LOG}" ]
}

@test "refuses a story id that is not one" {
    run "${SCRIPT}" --story 'admonitions&globals=x'

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"is not a story id"* ]]
    [ ! -s "${LOG}" ]
}

@test "refuses a colour scheme that is not light or dark" {
    run "${SCRIPT}" --story safety-document-nodes--admonitions dim

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"light or dark, not dim"* ]]
    [ ! -s "${LOG}" ]
}

@test "says how to start the remote desktop when it is off, for a story too" {
    FAKE_PS="/usr/lib/xorg/Xorg -core :0 -seat seat0" run "${SCRIPT}" --story safety-document-nodes--admonitions

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"Start it with just rdp, then"* ]]
    [[ "${output}" == *"http://localhost:6016/?path=/story/safety-document-nodes--admonitions"* ]]
    ! grep -q 'setsid' "${LOG}"
}

@test "opens a story in the tab showing when asked, typing its address there" {
    run "${SCRIPT}" --story form-radio-field--default dark --same-tab

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"in the tab showing"* ]]
    grep -qx 'DISPLAY=:20 xdotool windowactivate --sync 2002 key --clearmodifiers ctrl+l type --delay 1 http://localhost:6016/?path=/story/form-radio-field--default&globals=colorScheme:dark' "${LOG}"
    grep -qx 'DISPLAY=:20 xdotool key --clearmodifiers Return' "${LOG}"
    ! grep -q 'setsid' "${LOG}"
}

@test "opens a new tab when asked for the tab showing but no Chrome window is showing" {
    FAKE_WINDOWS="" run "${SCRIPT}" --story form-radio-field--default light --same-tab

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"No Chrome window is showing"* ]]
    grep -qx 'DISPLAY=:20 setsid -f google-chrome http://localhost:6016/?path=/story/form-radio-field--default&globals=colorScheme:light' "${LOG}"
    ! grep -q 'xdotool' "${LOG}"
}

@test "opens a new tab without being asked for the tab showing" {
    run "${SCRIPT}" --story form-radio-field--default

    [ "${status}" -eq 0 ]
    grep -q 'setsid -f google-chrome' "${LOG}"
    ! grep -q 'xdotool' "${LOG}"
}

@test "refuses an option after the colour scheme that is not --same-tab" {
    run "${SCRIPT}" --story form-radio-field--default light --new-window

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"only option is --same-tab, not --new-window"* ]]
    [ ! -s "${LOG}" ]
}
