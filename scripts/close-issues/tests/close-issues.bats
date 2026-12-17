#!/usr/bin/env bats
# Tests for close-issues.sh, which closes out the issues a merged pull
# request finished.
#
# A stand-in gh answers from files in the test's own folder and records
# every call, so nothing reaches GitHub. The tests read the calls to see
# what would have changed there.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../close-issues.sh"
    STUB="${BATS_TEST_TMPDIR}/stub"
    mkdir -p "${STUB}/bin"
    : > "${STUB}/calls"

    cat > "${STUB}/bin/gh" <<'GH'
#!/usr/bin/env bash
# Records the call, then answers from the stub folder.
printf '%s\n' "$*" >> "${STUB}/calls"

case "$1 $2" in
    "pr view")
        number="$3"
        if [ -s "${STUB}/pr-${number}.seq" ]; then
            file="$(head -n 1 "${STUB}/pr-${number}.seq")"
            sed -i 1d "${STUB}/pr-${number}.seq"
            cat "${STUB}/${file}"
        else
            cat "${STUB}/pr-${number}.json"
        fi
        ;;
    "repo view")
        echo '{"nameWithOwner":"example/repo"}'
        ;;
    "issue view")
        if [ -f "${STUB}/issue-$3.json" ]; then
            cat "${STUB}/issue-$3.json"
        else
            echo "GraphQL: Could not resolve to an issue with the number of $3." >&2
            exit 1
        fi
        ;;
    "api graphql")
        for argument in "$@"; do
            case "${argument}" in
                number=*) number="${argument#number=}" ;;
            esac
        done
        cat "${STUB}/graphql-${number}.json"
        ;;
    "issue edit")
        while [ "$#" -gt 0 ]; do
            if [ "$1" = "--body-file" ]; then
                cp "$2" "${STUB}/edited-body.md"
            fi
            shift
        done
        ;;
    "project item-edit" | "issue close")
        ;;
    *)
        echo "The stand-in gh does not know: $*" >&2
        exit 1
        ;;
esac
GH
    chmod +x "${STUB}/bin/gh"
    export STUB PATH="${STUB}/bin:${PATH}"
}

# Writes a pull request in the given state, merged or not.
pull_request() {
    local number="$1" state="$2"
    jq -n --argjson number "${number}" --arg state "${state}" '{
        number: $number,
        state: $state,
        mergedAt: (if $state == "MERGED" then "2026-12-15T14:20:59Z" else null end),
        mergeCommit: (if $state == "MERGED" then {oid: "71c3ceb0083629307c6736fe6c26049a13f58324"} else null end),
        closingIssuesReferences: [],
        body: ""
    }' > "${STUB}/pr-${number}.json"
}

# Writes issue 291, with the body given, open, on one board in "In
# progress". Pass a jq filter to change it, such as '.state = "CLOSED"'.
issue_291() {
    local body="$1" change="${2:-.}"
    printf '%s' "${body}" > "${STUB}/body.md"
    jq -n --rawfile body "${STUB}/body.md" '{data: {repository: {issue: {
        state: "OPEN",
        body: $body,
        subIssues: {nodes: []},
        projectItems: {nodes: [{
            id: "ITEM",
            project: {id: "PROJECT", title: "Delivery", field: {id: "FIELD", options: [
                {id: "OPTION-PROGRESS", name: "In progress"},
                {id: "OPTION-DONE", name: "Done"}
            ]}},
            fieldValueByName: {name: "In progress"}
        }]}
    }}}}' | jq "(.data.repository.issue) |= (${change})" > "${STUB}/graphql-291.json"
    jq -n --rawfile body "${STUB}/body.md" '{number: 291, state: "OPEN", title: "Replace the alerts", body: $body}' \
        > "${STUB}/issue-291.json"
}

CHECKLIST='## The problem

Some text.

## Done when

- [ ] The first thing
- [ ] The second thing
- [x] The third thing
'

calls_matching() {
    grep -c -- "$1" "${STUB}/calls" || true
}

@test "close ticks the chosen boxes, adds the link, moves the board and closes" {
    pull_request 326 MERGED
    issue_291 "${CHECKLIST}"

    run bash "${SCRIPT}" close 291 326 --tick 1 --tick 3
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"appended=yes"* ]]
    [[ "${output}" == *"ticked=1,3"* ]]
    [[ "${output}" == *"board=Delivery: moved to Done"* ]]
    [[ "${output}" == *"closed=yes"* ]]

    grep -qx -- '- \[x\] The first thing' "${STUB}/edited-body.md"
    grep -qx -- '- \[ \] The second thing' "${STUB}/edited-body.md"
    grep -qx -- '- \[x\] The third thing' "${STUB}/edited-body.md"
    tail -n 3 "${STUB}/edited-body.md" | head -n 1 | grep -qx '## Done'
    tail -n 1 "${STUB}/edited-body.md" \
        | grep -qx 'Done in #326, merged on 15 December 2026 as 71c3ceb0083629307c6736fe6c26049a13f58324.'

    [ "$(calls_matching 'project item-edit --project-id PROJECT --id ITEM --field-id FIELD --single-select-option-id OPTION-DONE')" -eq 1 ]
    [ "$(calls_matching 'issue close 291 --reason completed')" -eq 1 ]
}

@test "close never comments on the issue" {
    pull_request 326 MERGED
    issue_291 "${CHECKLIST}"

    run bash "${SCRIPT}" close 291 326 --tick 1
    [ "${status}" -eq 0 ]
    [ "$(calls_matching 'comment')" -eq 0 ]
}

@test "close keeps every word of the description it does not tick" {
    pull_request 326 MERGED
    issue_291 "${CHECKLIST}"

    run bash "${SCRIPT}" close 291 326
    [ "${status}" -eq 0 ]

    diff <(printf '%s' "${CHECKLIST}") <(head -n "$(printf '%s' "${CHECKLIST}" | wc -l)" "${STUB}/edited-body.md")
}

@test "close adds the note as a paragraph after the link" {
    pull_request 326 MERGED
    issue_291 "${CHECKLIST}"

    run bash "${SCRIPT}" close 291 326 --note "It moved 15 messages, not sixteen."
    [ "${status}" -eq 0 ]
    tail -n 1 "${STUB}/edited-body.md" | grep -qx 'It moved 15 messages, not sixteen.'
    tail -n 3 "${STUB}/edited-body.md" | head -n 1 | grep -q '^Done in #326,'
}

@test "close refuses a pull request that has not merged, and changes nothing" {
    pull_request 326 OPEN
    issue_291 "${CHECKLIST}"

    run bash "${SCRIPT}" close 291 326 --tick 1
    [ "${status}" -eq 2 ]
    [[ "${output}" == *"#326 has not merged (it is OPEN)"* ]]
    [ "$(calls_matching 'issue edit')" -eq 0 ]
    [ "$(calls_matching 'item-edit')" -eq 0 ]
    [ "$(calls_matching 'issue close')" -eq 0 ]
}

@test "close refuses a pull request closed without merging" {
    pull_request 326 CLOSED
    issue_291 "${CHECKLIST}"

    run bash "${SCRIPT}" close 291 326
    [ "${status}" -eq 2 ]
    [[ "${output}" == *"it is CLOSED"* ]]
    [ "$(calls_matching 'issue close')" -eq 0 ]
}

@test "close refuses an issue with open sub-issues, and changes nothing" {
    pull_request 326 MERGED
    issue_291 "${CHECKLIST}" '.subIssues.nodes = [{number: 400, state: "OPEN"}, {number: 401, state: "CLOSED"}]'

    run bash "${SCRIPT}" close 291 326 --tick 1
    [ "${status}" -eq 2 ]
    [[ "${output}" == *"open sub-issues: #400."* ]]
    [ "$(calls_matching 'issue edit')" -eq 0 ]
    [ "$(calls_matching 'issue close')" -eq 0 ]
}

@test "close goes ahead past open sub-issues when told to" {
    pull_request 326 MERGED
    issue_291 "${CHECKLIST}" '.subIssues.nodes = [{number: 400, state: "OPEN"}]'

    run bash "${SCRIPT}" close 291 326 --with-open-sub-issues
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"closed=yes"* ]]
}

@test "close refuses a board with no Done column, and changes nothing" {
    pull_request 326 MERGED
    issue_291 "${CHECKLIST}" '.projectItems.nodes[0].project.field.options = [{id: "A", name: "Shipped"}]'

    run bash "${SCRIPT}" close 291 326
    [ "${status}" -eq 2 ]
    [[ "${output}" == *'No "Done" in the Status column of: Delivery.'* ]]
    [ "$(calls_matching 'issue edit')" -eq 0 ]
}

@test "close uses the Done column named" {
    pull_request 326 MERGED
    issue_291 "${CHECKLIST}" '.projectItems.nodes[0].project.field.options = [{id: "SHIPPED", name: "Shipped"}]'

    run bash "${SCRIPT}" close 291 326 --done-column Shipped
    [ "${status}" -eq 0 ]
    [ "$(calls_matching 'single-select-option-id SHIPPED')" -eq 1 ]
}

@test "close refuses a box the checklist does not have, and changes nothing" {
    pull_request 326 MERGED
    issue_291 "${CHECKLIST}"

    run bash "${SCRIPT}" close 291 326 --tick 4
    [ "${status}" -eq 2 ]
    [[ "${output}" == *"no box 4: its checklist has 3."* ]]
    [ "$(calls_matching 'issue edit')" -eq 0 ]
}

@test "a second run changes nothing it has already done" {
    pull_request 326 MERGED
    issue_291 "${CHECKLIST}"
    run bash "${SCRIPT}" close 291 326 --tick 1
    [ "${status}" -eq 0 ]

    issue_291 "$(cat "${STUB}/edited-body.md")" '.state = "CLOSED" | .projectItems.nodes[0].fieldValueByName.name = "Done"'
    : > "${STUB}/calls"

    run bash "${SCRIPT}" close 291 326 --tick 1
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"appended=already"* ]]
    [[ "${output}" == *"description=unchanged"* ]]
    [[ "${output}" == *"board=Delivery: already Done"* ]]
    [[ "${output}" == *"closed=already"* ]]
    [ "$(calls_matching 'issue edit')" -eq 0 ]
    [ "$(calls_matching 'item-edit')" -eq 0 ]
    [ "$(calls_matching 'issue close')" -eq 0 ]
}

@test "an issue already closed is ticked, linked and moved, but not closed again" {
    pull_request 326 MERGED
    # GitHub closes an issue itself when the pull request's closing link merges.
    issue_291 "${CHECKLIST}" '.state = "CLOSED"'

    run bash "${SCRIPT}" close 291 326 --tick 1
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"appended=yes"* ]]
    [[ "${output}" == *"ticked=1"* ]]
    [[ "${output}" == *"board=Delivery: moved to Done"* ]]
    [[ "${output}" == *"closed=already"* ]]

    grep -qx -- '- \[x\] The first thing' "${STUB}/edited-body.md"
    tail -n 1 "${STUB}/edited-body.md" | grep -q '^Done in #326'
    [ "$(calls_matching 'item-edit')" -eq 1 ]
    [ "$(calls_matching 'issue close')" -eq 0 ]
    [ "$(calls_matching 'issue reopen')" -eq 0 ]
}

@test "a box inside a code block is not counted or ticked" {
    pull_request 326 MERGED
    issue_291 '```markdown
- [ ] An example box
```

- [ ] The real box
'

    run bash "${SCRIPT}" checklist 291
    [ "${status}" -eq 0 ]
    [ "${output}" = "$(printf '1\t \tThe real box')" ]

    run bash "${SCRIPT}" close 291 326 --tick 1
    [ "${status}" -eq 0 ]
    grep -qx -- '- \[ \] An example box' "${STUB}/edited-body.md"
    grep -qx -- '- \[x\] The real box' "${STUB}/edited-body.md"
}

@test "a description with Windows line endings is ticked" {
    pull_request 326 MERGED
    issue_291 $'- [ ] One\r\n- [ ] Two\r\n'

    run bash "${SCRIPT}" close 291 326 --tick 2
    [ "${status}" -eq 0 ]
    grep -qx -- '- \[x\] Two' "${STUB}/edited-body.md"
}

@test "a second pull request adds its line under the Done heading already there" {
    pull_request 330 MERGED
    issue_291 "${CHECKLIST}
## Done

Done in #326, merged on 15 December 2026 as abc.
"

    run bash "${SCRIPT}" close 291 330
    [ "${status}" -eq 0 ]
    [ "$(grep -cx '## Done' "${STUB}/edited-body.md")" -eq 1 ]
    tail -n 1 "${STUB}/edited-body.md" | grep -q '^Done in #330,'
}

@test "checklist lists each box with its number and mark" {
    issue_291 "${CHECKLIST}"

    run bash "${SCRIPT}" checklist 291
    [ "${status}" -eq 0 ]
    [ "${lines[0]}" = "$(printf '1\t \tThe first thing')" ]
    [ "${lines[2]}" = "$(printf '3\tx\tThe third thing')" ]
}

@test "candidates lists the issues a pull request closes or mentions, and no pull requests" {
    jq -n '{number: 326, closingIssuesReferences: [{number: 291}],
            body: "Fixes the alerts. See #323, #326 and https://github.com/example/repo/issues/324, and #325, a pull request. Not blob/x.md#12."}' \
        > "${STUB}/pr-326.json"
    echo '{"number": 291, "state": "OPEN", "title": "Alerts"}' > "${STUB}/issue-291.json"
    echo '{"number": 323, "state": "OPEN", "title": "Contrast"}' > "${STUB}/issue-323.json"
    echo '{"number": 324, "state": "CLOSED", "title": "Old"}' > "${STUB}/issue-324.json"

    run bash "${SCRIPT}" candidates 326
    [ "${status}" -eq 0 ]
    [ "${#lines[@]}" -eq 3 ]
    [ "${lines[0]}" = "$(printf '291\tOPEN\tcloses\tAlerts')" ]
    [ "${lines[1]}" = "$(printf '323\tOPEN\tmentions\tContrast')" ]
    [ "${lines[2]}" = "$(printf '324\tCLOSED\tmentions\tOld')" ]
}

@test "wait returns once the pull request has merged" {
    pull_request 326 OPEN
    cp "${STUB}/pr-326.json" "${STUB}/open.json"
    pull_request 326 MERGED
    cp "${STUB}/pr-326.json" "${STUB}/merged.json"
    printf 'open.json\nopen.json\nmerged.json\n' > "${STUB}/pr-326.seq"

    CLOSE_ISSUES_INTERVAL=0 run bash "${SCRIPT}" wait 326
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"state=MERGED"* ]]
    [[ "${output}" == *"merge_commit=71c3ceb0083629307c6736fe6c26049a13f58324"* ]]
}

@test "wait gives up after its time" {
    pull_request 326 OPEN

    CLOSE_ISSUES_INTERVAL=1 CLOSE_ISSUES_TIMEOUT=1 run bash "${SCRIPT}" wait 326
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"still open after 1 seconds"* ]]
}

@test "a missing or wrong argument prints the usage" {
    run bash "${SCRIPT}" close 291
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"Usage:"* ]]

    run bash "${SCRIPT}" checklist abc
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"Usage:"* ]]
}
