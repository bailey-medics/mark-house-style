#!/usr/bin/env bats
# Tests for turva-open.sh, which opens a Turva worktree's app on the remote
# desktop at an address naming the worktree.
#
# Each test has its own checkout folder, and stand-ins for docker, ps and
# setsid on PATH, so no stack, X server or browser is touched. The stand-ins
# write what they were asked to do to a log.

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
    cat > "${BIN}/setsid" <<'SH'
#!/usr/bin/env bash
echo "DISPLAY=${DISPLAY} setsid $*" >> "${LOG}"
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
    [[ "${output}" == *"just rdp google"* ]]
    [[ "${output}" == *"http://turva-3.localhost:5203/safety-files"* ]]
    ! grep -q 'setsid' "${LOG}"
}

@test "refuses a worktree with no app/.env" {
    rm app/.env

    run "${SCRIPT}"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"no app/.env"* ]]
}
