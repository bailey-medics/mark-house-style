#!/usr/bin/env bats
# Tests for wait-for-internet.sh, which waits for a real HTTPS answer
# before a service starts Claude with Remote Control.
#
# A stand-in curl on the PATH answers from a list of status codes, one a
# call, so nothing reaches the network.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../wait-for-internet.sh"
    BIN="${BATS_TEST_TMPDIR}/bin"
    ANSWERS="${BATS_TEST_TMPDIR}/answers"
    CALLS="${BATS_TEST_TMPDIR}/calls"

    mkdir -p "${BIN}"
    cat > "${BIN}/curl" << 'EOF'
#!/usr/bin/env bash
# Prints the next status code from the answers file, as curl's
# --write-out does, and fails as curl does when there was no answer.
count=$(( $(cat "${CALLS}" 2> /dev/null || echo 0) + 1 ))
echo "${count}" > "${CALLS}"
code="$(sed -n "${count}p" "${ANSWERS}")"
code="${code:-000}"
printf '%s' "${code}"
[ "${code}" != "000" ]
EOF
    chmod +x "${BIN}/curl"

    export PATH="${BIN}:${PATH}" ANSWERS CALLS
    export WAIT_FOR_INTERNET_INTERVAL=0
}

@test "an answer at once is enough" {
    echo 200 > "${ANSWERS}"

    run "${SCRIPT}"

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"HTTP 200"* ]]
    [ "$(cat "${CALLS}")" -eq 1 ]
}

@test "an error status still counts as an answer" {
    echo 404 > "${ANSWERS}"

    run "${SCRIPT}"

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"HTTP 404"* ]]
}

@test "it keeps asking until an answer comes" {
    cat > "${ANSWERS}" << 'EOF'
000
000
000
200
EOF

    run "${SCRIPT}"

    [ "${status}" -eq 0 ]
    [ "$(cat "${CALLS}")" -eq 4 ]
}

@test "it gives up at the deadline" {
    : > "${ANSWERS}"
    export WAIT_FOR_INTERNET_SECONDS=1 WAIT_FOR_INTERNET_INTERVAL=0.2

    run "${SCRIPT}"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"No answer"* ]]
}
