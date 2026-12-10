#!/usr/bin/env bash
# Keep a pull request's author's notes in comments on it.
#
# `/pr-condense` replaces a pull request's description with a short summary
# for its reviewers, and keeps the description it replaced, the author's
# notes, in comments marked `<!-- crp:author-notes k/n -->`. The landing
# skills then load the notes, change them as they would have changed the
# description, and save them again. author_notes.py splits them into parts
# GitHub will take, between units, and joins them back.
#
#   author-notes.sh save <pull request> <notes file>
#       Save the notes. A part already there is edited in place, so
#       nobody is notified. A part that holds a local image, such as
#       `![The form](./form.png)`, is posted again with the image
#       attached, from beside the notes file, and its old comment is
#       deleted. Parts no longer needed are deleted. Prints the address
#       of part 1, for the description to link.
#   author-notes.sh load <pull request> <out file>
#       Join the saved parts into the out file. Exit 3 when there are none.
#   author-notes.sh url <pull request>
#       Print the address of part 1. Exit 3 when there are none.
#
# Only comments written by the person `gh` is signed in as are read or
# changed. Run it in the repository's checkout. AUTHOR_NOTES_LIMIT, for
# the tests, sets the most characters a part may hold.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SPLITTER="${HERE}/author_notes.py"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

fail() {
    local line
    for line in "$@"; do
        echo "author-notes: ${line}" >&2
    done
    exit 1
}

usage() {
    sed -n '2,26p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2
    exit 1
}

# Print each saved part as `<number> <id> <url>`, by number. Every saved
# part's body goes into the folder given, as part-<number>.md.
saved_parts() {
    local pull_request="$1" folder="$2"
    local me
    me="$(gh api user --jq .login)"

    rm -rf "${folder}"
    mkdir -p "${folder}"

    gh api "repos/{owner}/{repo}/issues/${pull_request}/comments" --paginate \
        --jq ".[] | select(.user.login == \"${me}\") | select(.body | startswith(\"<!-- crp:author-notes \")) | [.id, .html_url] | @tsv" |
        while IFS=$'\t' read -r id url; do
            gh api "repos/{owner}/{repo}/issues/comments/${id}" --jq .body > "${folder}/comment-${id}.md"
            read -r number _ < <(python3 "${SPLITTER}" number "${folder}/comment-${id}.md")
            mv "${folder}/comment-${id}.md" "${folder}/part-${number}.md"
            printf '%s %s %s\n' "${number}" "${id}" "${url}"
        done | sort -n
}

# Print the name of each local image a file names, such as form.png for
# `![The form](./form.png)`, once each.
local_images() {
    { grep -oE '\]\(\./[^)#]+' "$1" || true; } | sed 's/^](\.\///' | sort -u
}

# Post one part as a new comment, attaching each local image it names.
post_part() {
    local pull_request="$1" part="$2" images_from="$3"
    local attach=() image

    while IFS= read -r image; do
        attach+=(--attach "${images_from}/${image}")
    done < <(local_images "${part}")

    gh pr comment "${pull_request}" --body-file "${part}" "${attach[@]}" >/dev/null
}

command_save() {
    [ "$#" -eq 2 ] || usage
    local pull_request="$1" notes="$2"
    local work="${WORK}/save" number id url part
    local -A old_ids=()

    [ -f "${notes}" ] || fail "There is no notes file at ${notes}."

    while read -r number id url; do
        [ -n "${number}" ] && old_ids["${number}"]="${id}"
    done < <(saved_parts "${pull_request}" "${work}/saved")

    # Write the parts beside the notes, so `./form.png` in a part means the
    # same file it means in the notes.
    local images_from parts=()
    images_from="$(cd "$(dirname "${notes}")" && pwd)"
    local split_out limit=()
    [ -n "${AUTHOR_NOTES_LIMIT:-}" ] && limit=(--limit "${AUTHOR_NOTES_LIMIT}")
    split_out="$(python3 "${SPLITTER}" split "${limit[@]}" "${notes}" "${work}/new")" ||
        fail "The notes could not be split, so nothing was saved."
    mapfile -t parts <<< "${split_out}"

    # Check every image first, so a missing one changes nothing on GitHub.
    local image
    while IFS= read -r image; do
        [ -f "${images_from}/${image}" ] ||
            fail "The notes name ./${image}, but it is not beside the notes file," \
                "so nothing was saved."
    done < <(local_images "${notes}")

    number=0
    for part in "${parts[@]}"; do
        number=$((number + 1))
        cp "${part}" "${images_from}/author-notes-part-${number}.md"
        part="${images_from}/author-notes-part-${number}.md"
        id="${old_ids[${number}]:-}"

        if grep -qE '\]\(\./' "${part}"; then
            post_part "${pull_request}" "${part}" "${images_from}"
            [ -n "${id}" ] && gh api --method DELETE "repos/{owner}/{repo}/issues/comments/${id}" --silent
        elif [ -n "${id}" ]; then
            gh api --method PATCH "repos/{owner}/{repo}/issues/comments/${id}" -F "body=@${part}" --silent
        else
            post_part "${pull_request}" "${part}" "${images_from}"
        fi

        unset "old_ids[${number}]"
        rm -f "${part}"
    done

    for id in "${old_ids[@]}"; do
        gh api --method DELETE "repos/{owner}/{repo}/issues/comments/${id}" --silent
    done

    command_url "${pull_request}"
}

command_load() {
    [ "$#" -eq 2 ] || usage
    local pull_request="$1" out="$2"
    local work="${WORK}/load" parts=()

    saved_parts "${pull_request}" "${work}" >/dev/null
    mapfile -t parts < <(find "${work}" -name 'part-*.md' | sort)
    if [ "${#parts[@]}" -eq 0 ]; then
        echo "author-notes: Pull request #${pull_request} has no author's notes." >&2
        exit 3
    fi

    python3 "${SPLITTER}" join "${out}" "${parts[@]}"
}

command_url() {
    [ "$#" -eq 1 ] || usage
    local pull_request="$1"
    local work="${WORK}/url" number id url

    while read -r number id url; do
        if [ "${number}" = "1" ]; then
            echo "${url}"
            return 0
        fi
    done < <(saved_parts "${pull_request}" "${work}")

    echo "author-notes: Pull request #${pull_request} has no author's notes." >&2
    exit 3
}

[ "$#" -ge 1 ] || usage
step="$1"
shift

case "${step}" in
    save) command_save "$@" ;;
    load) command_load "$@" ;;
    url) command_url "$@" ;;
    *) usage ;;
esac
