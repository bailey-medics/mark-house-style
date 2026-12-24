#!/usr/bin/env bash
# Closes out the issues a merged pull request finished: ticks the boxes of
# their checklists that the caller confirmed, adds a line to the end of
# each issue's description linking the pull request, moves the issue to
# Done on every project board it sits on, and closes it as completed. An
# issue already closed, as GitHub closes one a closing link names, gets
# all of that but the closing, and stays closed. /close-issues runs it; it
# decides which boxes are confirmed, and asks the person about the rest.
#
# It closes out items of a repository's local to-do list the same way:
# ticks the item, adds the line linking the pull request to its end and
# moves it under ## Done. Nothing links a pull request to an item, so the
# caller names the item, by its statement, once the person has agreed.
#
# It marks work as started too, for /f, where the repository asks for it:
# moves an issue to In progress on its boards, and moves a to-do item
# under ## In progress, its line opening with the worktree working on it,
# such as "turva-5: ", so the list says which session is doing what.
#
# Usage:
#   close-issues.sh pr [<pull request>]
#       Prints number=, state=, merged_at= and merge_commit=. Without a
#       number, the pull request of the branch checked out.
#   close-issues.sh wait <pull request>
#       Waits until the pull request has merged or closed, then prints
#       what `pr` prints. CLOSE_ISSUES_INTERVAL sets the seconds between
#       checks, 120 by default, and CLOSE_ISSUES_TIMEOUT the seconds to
#       give up after, a day by default.
#   close-issues.sh candidates <pull request>
#       Lists the issues the pull request closes or mentions, one a line:
#       number, state, "closes" or "mentions", and title, split by tabs.
#       Pull requests it mentions are left out.
#   close-issues.sh checklist <issue>
#       Lists the issue's checklist, one box a line: its number, "x" or
#       " ", and its text, split by tabs. Boxes in code blocks are left
#       out, so the numbers match what `close` ticks.
#   close-issues.sh close <issue> <pull request> [--tick <n>]...
#           [--note <text>] [--done-column <name>] [--with-open-sub-issues]
#       Closes the issue out, as the first paragraph says. --tick names a
#       box by its number from `checklist`; --note adds a paragraph after
#       the line linking the pull request.
#   close-issues.sh start <issue> [--column <name>]
#       Moves the issue to In progress, or the column named, on every
#       board it sits on, unless it is there already or further on, such
#       as In review or Done.
#   close-issues.sh todo <to-do list>
#       Lists the items under ## To do and ## In progress, one a line: the
#       statement, its opening bold text, and the item's whole text, split
#       by a tab. An item in progress is listed without its worktree.
#   close-issues.sh todo-start <to-do list> <statement> <worktree>
#       Moves the item with that statement from ## To do to the end of
#       ## In progress, its line opening with "<worktree>: ". The section
#       is added before ## Done when the list has none.
#   close-issues.sh todo-close <to-do list> <pull request> <statement>
#           [--note <text>]
#       Ticks the item with that statement, under ## To do or
#       ## In progress, adds the line linking the pull request to its end
#       and moves it to the top of ## Done, without its worktree.
#       --note adds a line after it.
#
# What `close` refuses, with exit code 2 and nothing changed:
#
#   - a pull request that has not merged, including one closed without
#     merging;
#   - an issue with open sub-issues, unless --with-open-sub-issues says
#     the person chose to close it anyway;
#   - a board the issue sits on with no Status column named Done, or the
#     name given with --done-column;
#   - a box number the checklist does not have.
#
# What `todo-close` refuses, the same way: a pull request that has not
# merged, a statement no item has or more than one has, and an item
# already under ## Done for another pull request. It stops, changing
# nothing, if another session wrote the list while it was working.
#
# What `start` refuses: a closed issue, and a board with no column of
# that name. What `todo-start` refuses: a statement no item has or more
# than one has, an item already done, and an item in progress in another
# worktree. Both change nothing when they refuse.
#
# Everything is checked before anything is changed. It never comments on
# an issue: the outcome goes at the end of the issue's description. A
# second run on the same pair changes nothing it has already done.
set -euo pipefail

fail() {
    echo "✗ $1" >&2
    exit 1
}

refuse() {
    echo "✗ $1" >&2
    exit 2
}

usage() {
    sed -n '/^# Usage:/,/^# What/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2
    exit 1
}

is_number() {
    [[ "${1:-}" =~ ^[0-9]+$ ]]
}

# Stops with the usage unless every argument is a number.
numbers_or_usage() {
    local argument
    for argument in "$@"; do
        is_number "${argument}" || usage
    done
}

# Prints each checklist box outside code blocks as number, mark and text,
# split by tabs. With ticks set, such as ",1,3,", prints the body instead,
# with those boxes ticked.
checklist_awk() {
    awk -v ticks="${2:-}" '
        /^[[:space:]]*(```|~~~)/ { fence = !fence }
        !fence && /^[[:space:]]*[-*+] \[[ xX]\] / {
            n++
            start = index($0, "[")
            mark = substr($0, start + 1, 1)
            if (ticks == "") {
                print n "\t" (mark == " " ? " " : "x") "\t" substr($0, start + 4)
                next
            }
            if (index(ticks, "," n ",") && mark == " ") {
                $0 = substr($0, 1, start) "x" substr($0, start + 2)
            }
        }
        ticks != "" { print }
    ' "$1"
}

pr_state() {
    gh pr view ${1:+"$1"} --json number,state,mergedAt,mergeCommit \
        | jq -r '"number=\(.number)", "state=\(.state)",
                 "merged_at=\(.mergedAt // "")",
                 "merge_commit=\(.mergeCommit.oid // "")"'
}

# Prints the line that records the pull request, such as "Done in PR #326,
# merged on 15 December 2026 as 71c3ceb….", or refuses when it has not
# merged. The second argument names what is then left as it is.
done_line() {
    local pr="$1"
    local subject="$2"
    local json state date sha

    json="$(gh pr view "${pr}" --json number,state,mergedAt,mergeCommit)"
    state="$(jq -r '.state' <<< "${json}")"
    if [ "${state}" != "MERGED" ]; then
        refuse "PR #${pr} has not merged (it is ${state}), so ${subject} is left as it is."
    fi

    date="$(LC_ALL=C date -u -d "$(jq -r '.mergedAt' <<< "${json}")" '+%-d %B %Y')"
    sha="$(jq -r '.mergeCommit.oid' <<< "${json}")"

    echo "Done in PR #${pr}, merged on ${date} as ${sha}."
}

cmd_wait() {
    local pr="$1"
    local interval="${CLOSE_ISSUES_INTERVAL:-120}"
    local timeout="${CLOSE_ISSUES_TIMEOUT:-86400}"
    local waited=0
    local state

    while true; do
        # A failed check, such as GitHub being briefly unreachable, is
        # tried again at the next interval rather than ending the wait.
        state="$(gh pr view "${pr}" --json state 2>/dev/null | jq -r '.state' 2>/dev/null || true)"
        if [ "${state}" = "MERGED" ] || [ "${state}" = "CLOSED" ]; then
            break
        fi

        if [ "${waited}" -ge "${timeout}" ]; then
            fail "PR #${pr} is still open after ${timeout} seconds."
        fi

        sleep "${interval}"
        waited=$((waited + interval))
    done

    pr_state "${pr}"
}

cmd_candidates() {
    local pr="$1"
    local json repo closes numbers number info source

    json="$(gh pr view "${pr}" --json number,body,closingIssuesReferences)"
    repo="$(gh repo view --json nameWithOwner | jq -r '.nameWithOwner')"
    closes="$(jq -r '.closingIssuesReferences[].number' <<< "${json}")"

    numbers="$(
        {
            printf '%s\n' "${closes}"
            jq -r '.body' <<< "${json}" \
                | grep -oE "(^|[^A-Za-z0-9/&])#[0-9]+|github\.com/${repo}/issues/[0-9]+" \
                | grep -oE '[0-9]+$' || true
        } | grep -E '^[0-9]+$' | awk '!seen[$0]++'
    )"

    for number in ${numbers}; do
        [ "${number}" = "${pr}" ] && continue

        # gh refuses to show a pull request as an issue, which is how a
        # mentioned pull request is told apart and left out.
        info="$(gh issue view "${number}" --json number,state,title 2>/dev/null)" || continue

        source="mentions"
        if grep -qx "${number}" <<< "${closes}"; then
            source="closes"
        fi

        jq -r --arg source "${source}" \
            '"\(.number)\t\(.state)\t\($source)\t\(.title)"' <<< "${info}"
    done
}

cmd_checklist() {
    local issue="$1"
    local body

    body="${WORK}/body.md"
    gh issue view "${issue}" --json body | jq -r '.body' | tr -d '\r' > "${body}"
    checklist_awk "${body}"
}

issue_json() {
    # shellcheck disable=SC2016
    gh api graphql -F owner='{owner}' -F repo='{repo}' -F number="$1" -f query='
        query($owner: String!, $repo: String!, $number: Int!) {
          repository(owner: $owner, name: $repo) {
            issue(number: $number) {
              state
              body
              subIssues(first: 100) { nodes { number state } }
              projectItems(first: 20) {
                nodes {
                  id
                  project {
                    id
                    title
                    field(name: "Status") {
                      ... on ProjectV2SingleSelectField { id options { id name } }
                    }
                  }
                  fieldValueByName(name: "Status") {
                    ... on ProjectV2ItemFieldSingleSelectValue { name }
                  }
                }
              }
            }
          }
        }' | jq '.data.repository.issue'
}

cmd_close() {
    local issue="$1"
    local pr="$2"
    shift 2

    local ticks=","
    local note=""
    local done_column="Done"
    local allow_open_subs=false

    while [ "$#" -gt 0 ]; do
        case "$1" in
            --tick)
                is_number "${2:-}" || fail "--tick takes a box number from checklist."
                ticks="${ticks}$2,"
                shift 2
                ;;
            --note)
                [ -n "${2:-}" ] || fail "--note takes the text to add."
                note="$2"
                shift 2
                ;;
            --done-column)
                [ -n "${2:-}" ] || fail "--done-column takes the column's name."
                done_column="$2"
                shift 2
                ;;
            --with-open-sub-issues)
                allow_open_subs=true
                shift
                ;;
            *)
                fail "Unknown option: $1"
                ;;
        esac
    done

    # Check everything first, so a refusal leaves the issue as it was.
    local line
    line="$(done_line "${pr}" "issue #${issue}")"

    local json open_subs missing
    json="$(issue_json "${issue}")"
    [ "${json}" != "null" ] || fail "There is no issue #${issue} here."

    open_subs="$(jq -r '[.subIssues.nodes[] | select(.state == "OPEN") | "issue #\(.number)"] | join(", ")' <<< "${json}")"
    if [ -n "${open_subs}" ] && [ "${allow_open_subs}" = false ]; then
        refuse "Issue #${issue} has open sub-issues: ${open_subs}. Nothing was changed."
    fi

    missing="$(jq -r --arg column "${done_column}" '
        [.projectItems.nodes[]
         | select(([.project.field.options[]?.name] | index($column)) == null)
         | .project.title] | join(", ")' <<< "${json}")"
    if [ -n "${missing}" ]; then
        refuse "No \"${done_column}\" in the Status column of: ${missing}. Nothing was changed."
    fi

    local body new count number
    body="${WORK}/body.md"
    new="${WORK}/new.md"
    jq -r '.body' <<< "${json}" | tr -d '\r' > "${body}"

    count="$(checklist_awk "${body}" | wc -l)"
    for number in $(tr ',' ' ' <<< "${ticks}"); do
        if [ "${number}" -lt 1 ] || [ "${number}" -gt "${count}" ]; then
            refuse "Issue #${issue} has no box ${number}: its checklist has ${count}. Nothing was changed."
        fi
    done

    # The description: tick the boxes, then add the line linking the pull
    # request, once.
    if [ "${ticks}" = "," ]; then
        cp "${body}" "${new}"
    else
        checklist_awk "${body}" "${ticks}" > "${new}"
    fi

    # A line written before 24 December 2026 reads "Done in #326,", so
    # either form counts as done.
    if grep -qF -e "Done in PR #${pr}," -e "Done in #${pr}," "${new}"; then
        echo "appended=already"
    else
        # Strip trailing blank lines, so the addition sits one blank line
        # below the description whatever it ended with.
        sed -i -e ':a' -e '/^\n*$/{$d;N;ba' -e '}' "${new}"

        local addition=""
        if ! grep -qx '## Done' "${new}"; then
            addition=$'\n## Done\n'
        fi
        addition+=$'\n'"${line}"$'\n'
        if [ -n "${note}" ]; then
            addition+=$'\n'"${note}"$'\n'
        fi
        printf '%s' "${addition}" >> "${new}"
        echo "appended=yes"
    fi

    if cmp -s "${body}" "${new}"; then
        echo "description=unchanged"
    else
        gh issue edit "${issue}" --body-file "${new}" > /dev/null
        echo "description=updated"
    fi
    echo "ticked=$(checklist_awk "${new}" | awk -F'\t' -v t="${ticks}" 'index(t, "," $1 ",") { printf "%s%s", sep, $1; sep = "," }')"

    # The boards: move the issue to Done on each one it is not already.
    local items item
    items="$(jq -c --arg column "${done_column}" '
        .projectItems.nodes[]
        | {item: .id, project: .project.id, title: .project.title,
           field: .project.field.id,
           option: (.project.field.options[] | select(.name == $column) | .id),
           status: (.fieldValueByName.name // "")}' <<< "${json}")"

    while IFS= read -r item; do
        [ -n "${item}" ] || continue
        if [ "$(jq -r '.status' <<< "${item}")" = "${done_column}" ]; then
            echo "board=$(jq -r '.title' <<< "${item}"): already ${done_column}"
            continue
        fi

        gh project item-edit \
            --project-id "$(jq -r '.project' <<< "${item}")" \
            --id "$(jq -r '.item' <<< "${item}")" \
            --field-id "$(jq -r '.field' <<< "${item}")" \
            --single-select-option-id "$(jq -r '.option' <<< "${item}")" > /dev/null
        echo "board=$(jq -r '.title' <<< "${item}"): moved to ${done_column}"
    done <<< "${items}"

    if [ "$(jq -r '.state' <<< "${json}")" = "OPEN" ]; then
        gh issue close "${issue}" --reason completed > /dev/null
        echo "closed=yes"
    else
        echo "closed=already"
    fi
}

# Prints each item of a to-do list as its section, first line, last line,
# mark, the indent of its follow-on lines, its statement, its whole text
# on one line and the worktree working on it, split by tabs. An item is a
# top-level box and the indented lines below it. Its statement is its
# opening bold text, or its first line when it opens with none. Under
# ## In progress, an item opens with its worktree, such as "turva-5: ",
# which is taken off the statement and the text.
todo_items() {
    awk '
        function flush(    statement, rest, end, owner) {
            if (!start) {
                return
            }
            gsub(/\t/, " ", text)
            owner = ""
            if (section == "In progress" && match(text, /^[A-Za-z0-9._-]+: /)) {
                owner = substr(text, 1, RLENGTH - 2)
                text = substr(text, RLENGTH + 1)
            }
            statement = text
            if (substr(text, 1, 2) == "**") {
                rest = substr(text, 3)
                end = index(rest, "**")
                if (end) {
                    statement = substr(rest, 1, end - 1)
                }
            }
            print section "\t" start "\t" last "\t" mark "\t" indent "\t" statement "\t" text "\t" owner
            start = 0
        }
        { sub(/\r$/, "") }
        /^## / {
            flush()
            section = substr($0, 4)
            sub(/[[:space:]]+$/, "", section)
            next
        }
        /^[-*+] \[[ xX]\] / {
            flush()
            start = NR
            last = NR
            mark = (substr($0, 4, 1) == " ") ? " " : "x"
            text = substr($0, 7)
            indent = ""
            next
        }
        start && /^[ \t]+[^ \t]/ {
            last = NR
            line = $0
            if (indent == "") {
                match(line, /^[ \t]+/)
                indent = substr(line, 1, RLENGTH)
            }
            sub(/^[ \t]+/, "", line)
            text = text " " line
            next
        }
        { flush() }
        END { flush() }
    ' "$1"
}

cmd_todo() {
    local file="$1"

    [ -f "${file}" ] || fail "No to-do list at ${file}."
    todo_items "${file}" | awk -F'\t' '$1 == "To do" || $1 == "In progress" { print $6 "\t" $7 }'
}

# Prints the one item that reads the statement, refusing none or several.
todo_match() {
    local file="$1"
    local copy="$2"
    local statement="$3"
    local matches count

    matches="$(todo_items "${copy}" | STATEMENT="${statement}" awk -F'\t' '$6 == ENVIRON["STATEMENT"]')"
    count="$(grep -c . <<< "${matches}" || true)"

    if [ "${count}" -eq 0 ]; then
        refuse "No item in ${file} reads \"${statement}\". Nothing was changed."
    fi
    if [ "${count}" -gt 1 ]; then
        refuse "${count} items in ${file} read \"${statement}\". Nothing was changed."
    fi

    printf '%s\n' "${matches}"
}

# Writes the new list over the old one, unless another session wrote the
# list since it was read: then its change is left alone, and it says so.
todo_write() {
    local file="$1"
    local before="$2"
    local new="$3"
    local doing="$4"
    local temporary

    if ! cmp -s "${before}" "${file}"; then
        fail "${file} changed while it was being ${doing}. Nothing was changed; run it again."
    fi

    temporary="$(mktemp "${file}.XXXXXX")"
    cp "${new}" "${temporary}"
    chmod --reference="${file}" "${temporary}"
    mv -f "${temporary}" "${file}"
}

cmd_todo_start() {
    local file="$1"
    local statement="$2"
    local worktree="$3"

    [ -f "${file}" ] || fail "No to-do list at ${file}."
    [ -n "${statement}" ] || fail "todo-start takes the item's statement, as todo prints it."
    [[ "${worktree}" =~ ^[A-Za-z0-9._-]+$ ]] \
        || fail "todo-start takes the worktree's folder name, such as turva-5."

    local before working
    before="${WORK}/todo-before.md"
    working="${WORK}/todo-working.md"
    cp "${file}" "${before}"
    tr -d '\r' < "${before}" > "${working}"

    # The section goes before ## Done, or at the end of a list with none.
    # Done comes after To do, so the item's lines stay where they were.
    if ! grep -qx '## In progress' "${working}"; then
        if grep -qx '## Done' "${working}"; then
            awk '!added && $0 == "## Done" { print "## In progress"; print ""; added = 1 } { print }' \
                "${working}" > "${WORK}/todo-section.md"
            mv "${WORK}/todo-section.md" "${working}"
        else
            sed -i -e ':a' -e '/^\n*$/{$d;N;ba' -e '}' "${working}"
            printf '\n## In progress\n' >> "${working}"
        fi
    fi

    local matches section start last owner
    matches="$(todo_match "${file}" "${working}" "${statement}")"
    section="$(cut -f 1 <<< "${matches}")"
    start="$(cut -f 2 <<< "${matches}")"
    last="$(cut -f 3 <<< "${matches}")"
    owner="$(cut -f 8 <<< "${matches}")"

    if [ "${section}" = "In progress" ]; then
        if [ "${owner}" = "${worktree}" ]; then
            echo "item=${statement}"
            echo "todo=already"
            return
        fi
        refuse "\"${statement}\" is already in progress in ${owner:-another worktree}. Nothing was changed."
    fi
    if [ "${section}" != "To do" ]; then
        refuse "\"${statement}\" is under ## ${section}, not ## To do. Nothing was changed."
    fi

    # Take the item out, with the blank line above it where To do empties,
    # and add it to the end of ## In progress, after the items there.
    local new heading
    new="${WORK}/todo-new.md"
    heading="$(grep -nx '## In progress' "${working}" | head -n 1 | cut -d: -f1)"

    WORKTREE="${worktree}" awk -v s="${start}" -v e="${last}" -v h="${heading}" '
        function add() {
            if (!content) {
                print ""
            }
            printf "%s", block
            blanks = 0
            added = 1
        }
        NR == FNR {
            if (FNR == s - 1 && $0 ~ /^[[:space:]]*$/) {
                blank_before = 1
            }
            if (FNR >= s && FNR <= e) {
                item = $0
                if (FNR == s) {
                    item = substr(item, 1, 6) ENVIRON["WORKTREE"] ": " substr(item, 7)
                }
                block = block item "\n"
            }
            next
        }
        FNR >= s && FNR <= e { next }
        FNR == e + 1 && blank_before && /^[[:space:]]*$/ { next }
        FNR == h {
            print
            inside = 1
            next
        }
        inside && /^## / {
            add()
            print ""
            inside = 0
        }
        inside && /^[[:space:]]*$/ {
            blanks++
            next
        }
        inside {
            while (blanks > 0) {
                print ""
                blanks--
            }
            print
            content = 1
            next
        }
        { print }
        END {
            if (inside && !added) {
                add()
            }
        }
    ' "${working}" "${working}" > "${new}"

    todo_write "${file}" "${before}" "${new}" "started"

    echo "item=${statement}"
    echo "todo=started"
}

# Moves the issue to the column on every board, unless it is there already
# or further on. Checks every board first, so a refusal changes nothing.
cmd_start() {
    local issue="$1"
    shift

    local column="In progress"

    while [ "$#" -gt 0 ]; do
        case "$1" in
            --column)
                [ -n "${2:-}" ] || fail "--column takes the column's name."
                column="$2"
                shift 2
                ;;
            *)
                fail "Unknown option: $1"
                ;;
        esac
    done

    local json missing
    json="$(issue_json "${issue}")"
    [ "${json}" != "null" ] || fail "There is no issue #${issue} here."

    if [ "$(jq -r '.state' <<< "${json}")" != "OPEN" ]; then
        refuse "Issue #${issue} is closed, so it is not started. Nothing was changed."
    fi

    missing="$(jq -r --arg column "${column}" '
        [.projectItems.nodes[]
         | select(([.project.field.options[]?.name] | index($column)) == null)
         | .project.title] | join(", ")' <<< "${json}")"
    if [ -n "${missing}" ]; then
        refuse "No \"${column}\" in the Status column of: ${missing}. Nothing was changed."
    fi

    # Where the item stands against the column, by the order of the board's
    # own columns: behind it, at it, or further on.
    local items item
    items="$(jq -c --arg column "${column}" '
        .projectItems.nodes[]
        | [.project.field.options[].name] as $names
        | (.fieldValueByName.name // "") as $status
        | {item: .id, project: .project.id, title: .project.title,
           field: .project.field.id,
           option: (.project.field.options[] | select(.name == $column) | .id),
           status: $status,
           place: (if $status == $column then "at"
                   elif ($names | index($status)) != null
                        and ($names | index($status)) > ($names | index($column)) then "past"
                   else "behind" end)}' <<< "${json}")"

    if [ -z "${items}" ]; then
        echo "board=none"
        return
    fi

    while IFS= read -r item; do
        [ -n "${item}" ] || continue
        case "$(jq -r '.place' <<< "${item}")" in
            at)
                echo "board=$(jq -r '.title' <<< "${item}"): already ${column}"
                ;;
            past)
                echo "board=$(jq -r '.title' <<< "${item}"): left in $(jq -r '.status' <<< "${item}")"
                ;;
            *)
                gh project item-edit \
                    --project-id "$(jq -r '.project' <<< "${item}")" \
                    --id "$(jq -r '.item' <<< "${item}")" \
                    --field-id "$(jq -r '.field' <<< "${item}")" \
                    --single-select-option-id "$(jq -r '.option' <<< "${item}")" > /dev/null
                echo "board=$(jq -r '.title' <<< "${item}"): moved to ${column}"
                ;;
        esac
    done <<< "${items}"
}

cmd_todo_close() {
    local file="$1"
    local pr="$2"
    local statement="$3"
    shift 3

    local note=""

    while [ "$#" -gt 0 ]; do
        case "$1" in
            --note)
                [ -n "${2:-}" ] || fail "--note takes the text to add."
                note="$2"
                shift 2
                ;;
            *)
                fail "Unknown option: $1"
                ;;
        esac
    done

    [ -f "${file}" ] || fail "No to-do list at ${file}."
    [ -n "${statement}" ] || fail "todo-close takes the item's statement, as todo prints it."

    # Check everything first, so a refusal leaves the list as it was.
    local line
    line="$(done_line "${pr}" "the to-do list")"

    local before matches
    before="${WORK}/todo-before.md"
    cp "${file}" "${before}"
    matches="$(todo_match "${file}" "${before}" "${statement}")"

    # cut, not read, since a tab is white space to read and an empty
    # field, such as an item with no follow-on lines, would shift the rest.
    local section start last indent text owner
    section="$(cut -f 1 <<< "${matches}")"
    start="$(cut -f 2 <<< "${matches}")"
    last="$(cut -f 3 <<< "${matches}")"
    indent="$(cut -f 5 <<< "${matches}")"
    text="$(cut -f 7 <<< "${matches}")"
    owner="$(cut -f 8 <<< "${matches}")"

    if [ "${section}" = "Done" ]; then
        if [[ "${text}" == *"Done in PR #${pr},"* || "${text}" == *"Done in #${pr},"* ]]; then
            echo "item=${statement}"
            echo "todo=already"
            return
        fi
        refuse "\"${statement}\" is already under ## Done, for another pull request. Nothing was changed."
    fi
    if [ "${section}" != "To do" ] && [ "${section}" != "In progress" ]; then
        refuse "\"${statement}\" is under ## ${section}, not ## To do or ## In progress. Nothing was changed."
    fi

    # Tick the item, add the line to its end and move it to the top of
    # ## Done, which is added at the end of the list when it has none.
    local working new done_heading
    working="${WORK}/todo-working.md"
    new="${WORK}/todo-new.md"
    tr -d '\r' < "${before}" > "${working}"

    if ! grep -qx '## Done' "${working}"; then
        sed -i -e ':a' -e '/^\n*$/{$d;N;ba' -e '}' "${working}"
        printf '\n## Done\n' >> "${working}"
    fi
    done_heading="$(grep -nx '## Done' "${working}" | head -n 1 | cut -d: -f1)"

    ADD_LINE="${indent:-      }${line}" \
        ADD_NOTE="${note:+${indent:-      }${note}}" \
        awk -v s="${start}" -v e="${last}" -v d="${done_heading}" -v o="${owner}" '
            NR == FNR {
                if (FNR == s - 1 && $0 ~ /^[[:space:]]*$/) {
                    blank_before = 1
                }
                if (FNR >= s && FNR <= e) {
                    item = $0
                    if (FNR == s) {
                        # An item in progress leaves its worktree behind.
                        if (o != "") {
                            item = substr(item, 1, 6) substr(item, 7 + length(o) + 2)
                        }
                        item = substr(item, 1, 3) "x" substr(item, 5)
                    }
                    block = block item "\n"
                }
                if (FNR == e) {
                    block = block ENVIRON["ADD_LINE"] "\n"
                    if (ENVIRON["ADD_NOTE"] != "") {
                        block = block ENVIRON["ADD_NOTE"] "\n"
                    }
                }
                next
            }
            FNR >= s && FNR <= e { next }
            FNR == e + 1 && blank_before && /^[[:space:]]*$/ { next }
            FNR == d {
                print
                pending = 1
                next
            }
            pending && /^[[:space:]]*$/ {
                print
                blank_after = 1
                next
            }
            pending {
                if (!blank_after) {
                    print ""
                }
                printf "%s", block
                if (/^#/) {
                    print ""
                }
                pending = 0
            }
            { print }
            END {
                if (pending) {
                    if (!blank_after) {
                        print ""
                    }
                    printf "%s", block
                }
            }
        ' "${working}" "${working}" > "${new}"

    todo_write "${file}" "${before}" "${new}" "closed out"

    echo "item=${statement}"
    echo "todo=closed"
}

main() {
    local command="${1:-}"

    WORK="$(mktemp -d)"
    trap 'rm -rf "${WORK}"' EXIT

    shift || true

    case "${command}" in
        pr)
            [ "$#" -le 1 ] || usage
            numbers_or_usage "$@"
            pr_state "$@"
            ;;
        wait)
            [ "$#" -eq 1 ] || usage
            numbers_or_usage "$1"
            cmd_wait "$1"
            ;;
        candidates)
            [ "$#" -eq 1 ] || usage
            numbers_or_usage "$1"
            cmd_candidates "$1"
            ;;
        checklist)
            [ "$#" -eq 1 ] || usage
            numbers_or_usage "$1"
            cmd_checklist "$1"
            ;;
        close)
            [ "$#" -ge 2 ] || usage
            numbers_or_usage "$1" "$2"
            cmd_close "$@"
            ;;
        todo)
            [ "$#" -eq 1 ] || usage
            cmd_todo "$1"
            ;;
        start)
            [ "$#" -ge 1 ] || usage
            numbers_or_usage "$1"
            cmd_start "$@"
            ;;
        todo-start)
            [ "$#" -eq 3 ] || usage
            cmd_todo_start "$@"
            ;;
        todo-close)
            [ "$#" -ge 3 ] || usage
            numbers_or_usage "$2"
            cmd_todo_close "$@"
            ;;
        *)
            usage
            ;;
    esac
}

main "$@"
