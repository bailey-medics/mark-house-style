#!/usr/bin/env bats
# Tests for author_notes.py, which splits a pull request's author's notes
# into comments and joins them back, and author-notes.sh, which keeps them
# on the pull request through `gh`.
#
# `gh` is a stub on PATH. It keeps the pull request's comments in
# comments.json, as objects with an id, a body, an html_url and a
# user.login:
#
#   - `gh api user --jq .login` prints STUB_LOGIN, or "mark".
#   - `gh api repos/{owner}/{repo}/issues/<n>/comments --paginate --jq <f>`
#     runs the filter over the comments with jq.
#   - `gh api repos/{owner}/{repo}/issues/comments/<id> --jq .body` prints
#     the comment's body.
#   - `gh api --method PATCH .../comments/<id> -F body=@<file> --silent`
#     replaces the body; `--method DELETE` removes the comment.
#   - `gh pr comment <n> --body-file <file> [--attach <path>]...` adds a
#     comment, as STUB_LOGIN, with each `./<name>` it attaches rewritten
#     to https://uploads.example/<name>.

setup() {
    SPLITTER="${BATS_TEST_DIRNAME}/../author_notes.py"
    SCRIPT="${BATS_TEST_DIRNAME}/../author-notes.sh"
    STUB="${BATS_TEST_TMPDIR}/stub"
    NOTES="${BATS_TEST_TMPDIR}/notes"

    mkdir -p "${STUB}/bin" "${NOTES}"
    echo '[]' > "${STUB}/comments.json"
    echo 100 > "${STUB}/next-id"

    cat > "${STUB}/bin/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
comments="${STUB}/comments.json"
login="${STUB_LOGIN:-mark}"

save() {
    local updated
    updated="$(jq "$@" "${comments}")"
    printf '%s\n' "${updated}" > "${comments}"
}

if [ "$1 $2" = "api user" ]; then
    echo "${login}"
    exit 0
fi

if [ "$1 $2" = "pr comment" ]; then
    body_file="$5"
    body="$(cat "${body_file}")"
    shift 5
    while [ "$#" -gt 0 ]; do
        if [ "$1" = "--attach" ]; then
            name="$(basename "$2")"
            echo "$2" >> "${STUB}/attached"
            body="${body//(.\/${name})/(https://uploads.example/${name})}"
            shift 2
        else
            shift
        fi
    done
    id="$(cat "${STUB}/next-id")"
    echo $((id + 1)) > "${STUB}/next-id"
    save --argjson id "${id}" --arg body "${body}" --arg login "${login}" \
        '. + [{id: $id, body: $body, user: {login: $login}, html_url: ("https://github.example/pr#issuecomment-" + ($id | tostring))}]'
    exit 0
fi

if [ "$1" = "api" ]; then
    shift
    method="GET"
    path=""
    filter=""
    body_file=""
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --method) method="$2"; shift 2 ;;
            --jq) filter="$2"; shift 2 ;;
            -F) body_file="${2#body=@}"; shift 2 ;;
            --paginate|--silent) shift ;;
            *) path="$1"; shift ;;
        esac
    done
    id="${path##*/}"

    case "${method} ${path}" in
        "GET repos/{owner}/{repo}/issues/"*"/comments")
            jq -r "${filter}" "${comments}" ;;
        "GET repos/{owner}/{repo}/issues/comments/"*)
            jq -r --argjson id "${id}" '.[] | select(.id == $id) | .body' "${comments}" ;;
        "PATCH repos/{owner}/{repo}/issues/comments/"*)
            echo "${id}" >> "${STUB}/patched"
            save --argjson id "${id}" --arg body "$(cat "${body_file}")" \
                'map(if .id == $id then .body = $body else . end)' ;;
        "DELETE repos/{owner}/{repo}/issues/comments/"*)
            echo "${id}" >> "${STUB}/deleted"
            save --argjson id "${id}" 'map(select(.id != $id))' ;;
        *) echo "gh stub: no ${method} ${path}" >&2; exit 1 ;;
    esac
    exit 0
fi

echo "gh stub: no $*" >&2
exit 1
GH
    chmod +x "${STUB}/bin/gh"
    export STUB
    export PATH="${STUB}/bin:${PATH}"
}

# Notes with an opening and the given number of units, each about 300
# characters long.
write_notes() {
    local file="$1" units="$2" unit

    {
        printf 'Suppliers can now upload a document.\n\n## Units\n\n'
        for unit in $(seq 1 "${units}"); do
            printf '<details>\n<summary><strong>Unit %s: change %s</strong></summary>\n\n' "${unit}" "${unit}"
            printf -- '- **Change %s** - %s\n' "${unit}" "$(printf 'words %.0s' $(seq 1 40))"
            printf '\n</details>\n\n'
        done
        printf '<!-- crp:pr-summary -->\n'
    } > "${file}"
}

comment_ids() {
    jq -r '.[] | select(.body | startswith("<!-- crp:author-notes ")) | .id' "${STUB}/comments.json" | tr '\n' ' '
}

# The splitter

@test "split then join gives the notes back" {
    write_notes "${NOTES}/notes.md" 6

    run python3 "${SPLITTER}" split --limit 1200 "${NOTES}/notes.md" "${NOTES}/parts"
    [ "${status}" -eq 0 ]
    [ "$(echo "${output}" | wc -l)" -ge 2 ]

    python3 "${SPLITTER}" join "${NOTES}/joined.md" $(ls -r "${NOTES}"/parts/part-*.md)
    diff "${NOTES}/notes.md" "${NOTES}/joined.md"
}

@test "split never cuts a unit's section in two" {
    write_notes "${NOTES}/notes.md" 6
    python3 "${SPLITTER}" split --limit 1200 "${NOTES}/notes.md" "${NOTES}/parts"

    for part in "${NOTES}"/parts/part-*.md; do
        opened="$(grep -c '^<details>' "${part}" || true)"
        closed="$(grep -c '^</details>' "${part}" || true)"
        [ "${opened}" -eq "${closed}" ]
        [ "$(wc -c < "${part}")" -le 1200 ]
    done
}

@test "short notes make one part, with its header" {
    write_notes "${NOTES}/notes.md" 2
    python3 "${SPLITTER}" split "${NOTES}/notes.md" "${NOTES}/parts"

    [ "$(ls "${NOTES}/parts" | wc -l)" -eq 1 ]
    head -1 "${NOTES}/parts/part-1.md" | grep -qx '<!-- crp:author-notes 1/1 -->'
    run python3 "${SPLITTER}" number "${NOTES}/parts/part-1.md"
    [ "${output}" = "1 1" ]
}

@test "a section too long for a part stops the split" {
    write_notes "${NOTES}/notes.md" 2

    run python3 "${SPLITTER}" split --limit 500 "${NOTES}/notes.md" "${NOTES}/parts"
    [ "${status}" -eq 2 ]
    [[ "${output}" == *"over the 100 a part can hold"* ]]
}

@test "join refuses when a part is missing" {
    write_notes "${NOTES}/notes.md" 6
    python3 "${SPLITTER}" split --limit 1200 "${NOTES}/notes.md" "${NOTES}/parts"
    rm "${NOTES}/parts/part-2.md"

    run python3 "${SPLITTER}" join "${NOTES}/joined.md" "${NOTES}"/parts/part-*.md
    [ "${status}" -eq 2 ]
    [[ "${output}" == *"missing: 2"* ]]
}

@test "join refuses a part given twice" {
    write_notes "${NOTES}/notes.md" 6
    python3 "${SPLITTER}" split --limit 1200 "${NOTES}/notes.md" "${NOTES}/parts"

    run python3 "${SPLITTER}" join "${NOTES}/joined.md" "${NOTES}/parts/part-1.md" "${NOTES}/parts/part-1.md"
    [ "${status}" -eq 2 ]
    [[ "${output}" == *"there twice"* ]]
}

@test "join refuses a part whose header was changed" {
    write_notes "${NOTES}/notes.md" 2
    python3 "${SPLITTER}" split "${NOTES}/notes.md" "${NOTES}/parts"
    sed -i '2s/part 1 of 1/part one/' "${NOTES}/parts/part-1.md"

    run python3 "${SPLITTER}" join "${NOTES}/joined.md" "${NOTES}/parts/part-1.md"
    [ "${status}" -eq 2 ]
    [[ "${output}" == *"header has been changed"* ]]
}

# Saving and loading through gh

@test "the first save posts each part and prints part 1's address" {
    write_notes "${NOTES}/notes.md" 6

    AUTHOR_NOTES_LIMIT=1200 run bash "${SCRIPT}" save 7 "${NOTES}/notes.md"
    [ "${status}" -eq 0 ]
    [ "${output}" = "https://github.example/pr#issuecomment-100" ]
    [ "$(jq length "${STUB}/comments.json")" -ge 2 ]
    [ ! -f "${STUB}/patched" ]
    [ ! -e "${NOTES}/author-notes-part-1.md" ]
}

@test "load gives back the notes saved" {
    write_notes "${NOTES}/notes.md" 6
    AUTHOR_NOTES_LIMIT=1200 bash "${SCRIPT}" save 7 "${NOTES}/notes.md"

    run bash "${SCRIPT}" load 7 "${NOTES}/loaded.md"
    [ "${status}" -eq 0 ]
    diff "${NOTES}/notes.md" "${NOTES}/loaded.md"
}

@test "a second save edits the parts in place" {
    write_notes "${NOTES}/notes.md" 6
    AUTHOR_NOTES_LIMIT=1200 bash "${SCRIPT}" save 7 "${NOTES}/notes.md"
    before="$(comment_ids)"

    sed -i 's/change 3/change three/' "${NOTES}/notes.md"
    AUTHOR_NOTES_LIMIT=1200 run bash "${SCRIPT}" save 7 "${NOTES}/notes.md"
    [ "${status}" -eq 0 ]
    [ "$(comment_ids)" = "${before}" ]
    [ ! -f "${STUB}/deleted" ]

    bash "${SCRIPT}" load 7 "${NOTES}/loaded.md"
    grep -q 'change three' "${NOTES}/loaded.md"
}

@test "a part with a new local image is posted again, with the image, and the old one deleted" {
    write_notes "${NOTES}/notes.md" 2
    bash "${SCRIPT}" save 7 "${NOTES}/notes.md"
    old="$(comment_ids)"

    printf 'png' > "${NOTES}/form.png"
    sed -i 's/^- \*\*Change 2\*\*/![The form](.\/form.png)\n\n&/' "${NOTES}/notes.md"
    run bash "${SCRIPT}" save 7 "${NOTES}/notes.md"
    [ "${status}" -eq 0 ]

    grep -qx "${NOTES}/form.png" "${STUB}/attached"
    grep -qx "${old% }" "${STUB}/deleted"
    [ "$(comment_ids)" != "${old}" ]
    [ "${output}" = "https://github.example/pr#issuecomment-101" ]

    bash "${SCRIPT}" load 7 "${NOTES}/loaded.md"
    grep -q '(https://uploads.example/form.png)' "${NOTES}/loaded.md"
}

@test "an image the notes name but which is missing stops the save" {
    write_notes "${NOTES}/notes.md" 2
    sed -i 's/^- \*\*Change 2\*\*/![The form](.\/form.png)\n\n&/' "${NOTES}/notes.md"

    run bash "${SCRIPT}" save 7 "${NOTES}/notes.md"
    [ "${status}" -ne 0 ]
    [[ "${output}" == *"./form.png"* ]]
    [ "$(jq length "${STUB}/comments.json")" -eq 0 ]
}

@test "saving fewer parts deletes the ones no longer needed" {
    write_notes "${NOTES}/notes.md" 6
    AUTHOR_NOTES_LIMIT=1200 bash "${SCRIPT}" save 7 "${NOTES}/notes.md"
    [ "$(jq length "${STUB}/comments.json")" -ge 2 ]

    write_notes "${NOTES}/notes.md" 1
    AUTHOR_NOTES_LIMIT=1200 run bash "${SCRIPT}" save 7 "${NOTES}/notes.md"
    [ "${status}" -eq 0 ]
    [ "$(jq length "${STUB}/comments.json")" -eq 1 ]
    [ -s "${STUB}/deleted" ]

    bash "${SCRIPT}" load 7 "${NOTES}/loaded.md"
    diff "${NOTES}/notes.md" "${NOTES}/loaded.md"
}

@test "another person's comments are never read or changed" {
    write_notes "${NOTES}/notes.md" 2
    STUB_LOGIN=someone bash "${SCRIPT}" save 7 "${NOTES}/notes.md"
    theirs="$(comment_ids)"
    their_body="$(jq -r '.[0].body' "${STUB}/comments.json")"

    run bash "${SCRIPT}" load 7 "${NOTES}/loaded.md"
    [ "${status}" -eq 3 ]

    bash "${SCRIPT}" save 7 "${NOTES}/notes.md"
    [ ! -f "${STUB}/patched" ]
    [ ! -f "${STUB}/deleted" ]
    [[ "$(comment_ids)" == "${theirs}"* ]]
    [ "$(jq -r '.[0].body' "${STUB}/comments.json")" = "${their_body}" ]
}

@test "load and url exit 3 when there are no notes" {
    run bash "${SCRIPT}" load 7 "${NOTES}/loaded.md"
    [ "${status}" -eq 3 ]
    [[ "${output}" == *"no author's notes"* ]]

    run bash "${SCRIPT}" url 7
    [ "${status}" -eq 3 ]
}
