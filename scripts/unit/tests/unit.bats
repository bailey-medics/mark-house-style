#!/usr/bin/env bats
# Tests for unit.sh, which builds a piece of work as one branch with one
# commit per unit and one pull request.
#
# Each test works in a scratch clone of a bare repository standing in for
# GitHub, so pushes are real. `gh` is a stub on PATH:
#
#   - `gh stack view` prints a stack only when STUB_STACKED is set.
#   - `gh pr list --state <state> ... --jq <filter>` runs the filter over
#     the file pulls-<state>.json, or over an empty list.
#   - `gh pr create` records its arguments and opens pull request #101.

setup() {
    SCRIPT="${BATS_TEST_DIRNAME}/../unit.sh"
    STUB="${BATS_TEST_TMPDIR}/stub"

    mkdir -p "${STUB}/bin"
    cat > "${STUB}/bin/gh" <<'GH'
#!/usr/bin/env bash
if [ "$1" = "stack" ]; then
    if [ -n "${STUB_STACKED:-}" ]; then
        echo '{"branches":[{"name":"feature/stacked"}]}'
    else
        echo "Not in a stack"
    fi
    exit 0
fi

if [ "$1 $2" = "pr create" ]; then
    printf '%s\n' "$@" > "${STUB}/created"
    echo '[{"number":101,"isDraft":true}]' > "${STUB}/pulls-open.json"
    exit 0
fi

state=""
filter="."
while [ "$#" -gt 0 ]; do
    case "$1" in
        --state) state="$2"; shift ;;
        --jq) filter="$2"; shift ;;
    esac
    shift
done

file="${STUB}/pulls-${state}.json"
if [ -f "${file}" ]; then
    jq -r "${filter}" "${file}"
else
    echo '[]' | jq -r "${filter}"
fi
GH
    chmod +x "${STUB}/bin/gh"

    # Nothing from the person's own git set-up, such as a global hooks
    # folder, may reach the scratch repositories.
    export GIT_CONFIG_GLOBAL="${BATS_TEST_TMPDIR}/gitconfig"
    export GIT_CONFIG_NOSYSTEM=1
    git config --global user.name "Test"
    git config --global user.email "test@example.com"
    git config --global init.defaultBranch main
    git config --global advice.detachedHead false

    export STUB PATH="${STUB}/bin:${PATH}"

    REMOTE="${BATS_TEST_TMPDIR}/remote.git"
    WORK="${BATS_TEST_TMPDIR}/work"
    OTHER="${BATS_TEST_TMPDIR}/other"

    git init --quiet --bare "${REMOTE}"
    git clone --quiet "${REMOTE}" "${WORK}" 2>/dev/null
    cd "${WORK}"
    echo "base" > base.txt
    git add base.txt
    git commit --quiet -m "Base"
    git push --quiet origin main
    git remote set-head origin main
}

unit() {
    bash "${SCRIPT}" "$@"
}

# A second clone, standing in for another person pushing to GitHub.
other_clone() {
    git clone --quiet "${REMOTE}" "${OTHER}" 2>/dev/null
}

# Start a branch with three units, each adding a file of its own.
three_units() {
    echo "one" > one.txt
    unit new topic "Unit one"
    echo "two" > two.txt
    unit add "Unit two"
    echo "three" > three.txt
    unit add "Unit three"
}

subjects() {
    git log --reverse --format=%s origin/main..HEAD
}

# --- new -----------------------------------------------------------------

@test "new refuses when there is nothing to commit" {
    run unit new topic "Unit one"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"nothing to commit"* ]]
    [ "$(git branch --show-current)" = "main" ]
}

@test "new refuses away from the tip of origin/main" {
    echo "local" > local.txt
    git add local.txt
    git commit --quiet -m "Not on GitHub"
    echo "work" > work.txt

    run unit new topic "Unit one"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"not at origin/main"* ]]
    [ "$(git branch --show-current)" = "main" ]
}

@test "new cuts feature/<topic> and commits everything as the first unit" {
    echo "one" > one.txt
    mkdir sub
    echo "new" > sub/untracked.txt

    run unit new topic "Unit one"

    [ "${status}" -eq 0 ]
    [ "$(git branch --show-current)" = "feature/topic" ]
    [ "$(subjects)" = "Unit one" ]
    [ -z "$(git status --porcelain)" ]
    [[ "${output}" == *"  1  "*"Unit one"* ]]
}

@test "new keeps a feature/ prefix it is given" {
    echo "one" > one.txt

    run unit new feature/given "Unit one"

    [ "${status}" -eq 0 ]
    [ "$(git branch --show-current)" = "feature/given" ]
}

@test "new run again after a hook stopped the commit lands on the same branch" {
    echo "one" > one.txt
    mkdir -p .git/hooks
    printf '#!/bin/sh\nexit 1\n' > .git/hooks/pre-commit
    chmod +x .git/hooks/pre-commit

    run unit new topic "Unit one"

    [ "${status}" -ne 0 ]
    [ "$(git branch --show-current)" = "feature/topic" ]

    rm .git/hooks/pre-commit
    run unit new topic "Unit one"

    [ "${status}" -eq 0 ]
    [ "$(subjects)" = "Unit one" ]
}

@test "new refuses a topic whose branch already exists elsewhere" {
    git branch feature/topic
    echo "one" > one.txt

    run unit new topic "Unit one"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"already exists"* ]]
}

# --- add -----------------------------------------------------------------

@test "add commits everything as the next unit" {
    three_units

    [ "$(subjects)" = "$(printf 'Unit one\nUnit two\nUnit three')" ]
}

@test "add refuses on main" {
    echo "work" > work.txt

    run unit add "Unit"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"not a unit branch"* ]]
}

@test "add refuses on a branch in a stack" {
    echo "one" > one.txt
    unit new topic "Unit one"
    echo "two" > two.txt

    STUB_STACKED=1 run unit add "Unit two"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"in a stack"* ]]
}

@test "add refuses on a branch whose pull request has merged" {
    echo "one" > one.txt
    unit new topic "Unit one"
    echo '[{"number":90}]' > "${STUB}/pulls-merged.json"
    echo "two" > two.txt

    run unit add "Unit two"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"#90 has merged"* ]]
}

@test "add refuses when there is nothing to commit" {
    echo "one" > one.txt
    unit new topic "Unit one"

    run unit add "Unit two"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"nothing to commit"* ]]
}

# --- amend ---------------------------------------------------------------

@test "amend folds the work into a middle unit and replays the units above" {
    three_units
    echo "more" >> two.txt

    run unit amend 2

    [ "${status}" -eq 0 ]
    [ "$(subjects)" = "$(printf 'Unit one\nUnit two\nUnit three')" ]
    [ -z "$(git status --porcelain)" ]

    unit_two="$(git rev-list --reverse origin/main..HEAD | sed -n 2p)"
    [ "$(git show "${unit_two}:two.txt")" = "$(printf 'two\nmore')" ]
    [ "$(git show --format= --name-only HEAD)" = "three.txt" ]
}

@test "amend with a message rewords the unit as well" {
    three_units
    echo "more" >> one.txt

    run unit amend 1 "Unit one, reworded"

    [ "${status}" -eq 0 ]
    [ "$(subjects)" = "$(printf 'Unit one, reworded\nUnit two\nUnit three')" ]
}

@test "amend with only a message rewords the unit and changes no file" {
    three_units
    before="$(git rev-parse HEAD^{tree})"

    run unit amend 3 "Unit three, reworded"

    [ "${status}" -eq 0 ]
    [ "$(subjects)" = "$(printf 'Unit one\nUnit two\nUnit three, reworded')" ]
    [ "$(git rev-parse HEAD^{tree})" = "${before}" ]
}

@test "amend folds into the unit named, when an earlier unit has the same subject" {
    echo "one" > one.txt
    unit new topic "Same words"
    echo "two" > two.txt
    unit add "Unit two"
    echo "three" > three.txt
    unit add "Same words"
    echo "more" >> three.txt

    run unit amend 3

    [ "${status}" -eq 0 ]
    unit_one="$(git rev-list --reverse origin/main..HEAD | sed -n 1p)"
    unit_three="$(git rev-list --reverse origin/main..HEAD | sed -n 3p)"
    [ "$(git show --format= --name-only "${unit_one}")" = "one.txt" ]
    [ "$(git show "${unit_three}:three.txt")" = "$(printf 'three\nmore')" ]
}

@test "amend rewords the unit named, when an earlier unit has the same subject" {
    echo "one" > one.txt
    unit new topic "Same words"
    echo "three" > three.txt
    unit add "Same words"

    run unit amend 2 "Unit two, reworded"

    [ "${status}" -eq 0 ]
    [ "$(subjects)" = "$(printf 'Same words\nUnit two, reworded')" ]
}

@test "new and add refuse a message git would read as a fixup" {
    echo "one" > one.txt

    run unit new topic "fixup! Something"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"fixup!"* ]]
    [ "$(git branch --show-current)" = "main" ]

    unit new topic "Unit one"
    echo "two" > two.txt

    for message in "squash! Unit one" "amend! Unit one"; do
        run unit add "${message}"

        [ "${status}" -eq 1 ]
    done

    [ "$(subjects)" = "Unit one" ]
}

@test "amend refuses a unit that does not exist" {
    three_units
    echo "more" >> one.txt

    run unit amend 4

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"units 1 to 3"* ]]

    run unit amend two

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"not a unit number"* ]]
}

@test "amend refuses with nothing to fold in and no message" {
    three_units

    run unit amend 2

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"nothing to fold"* ]]
}

@test "an amend that conflicts stops, and abort puts the work back uncommitted" {
    echo "one" > shared.txt
    unit new topic "Unit one"
    echo "two" > shared.txt
    unit add "Unit two"
    before="$(git rev-parse HEAD)"
    echo "changed" > shared.txt

    run unit amend 1

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"conflict, at unit 1"* ]]
    [[ "${output}" == *"shared.txt"* ]]
    [ -d .git/rebase-merge ]

    run unit abort

    [ "${status}" -eq 0 ]
    [ "$(git rev-parse HEAD)" = "${before}" ]
    [ "$(cat shared.txt)" = "changed" ]
    [ "$(git status --porcelain)" = " M shared.txt" ]
    [ ! -f .git/unit-amend-in-progress ]
}

@test "continue carries an amend through each conflict once it is settled" {
    echo "one" > shared.txt
    unit new topic "Unit one"
    echo "two" > shared.txt
    unit add "Unit two"
    echo "changed" > shared.txt
    run unit amend 1
    [ "${status}" -eq 1 ]

    # First the work folding into unit 1, which was written on top of
    # unit 2, then unit 2 replayed on the new unit 1.
    echo "changed" > shared.txt
    git add shared.txt
    run unit continue

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"conflict, at unit 2, in:"*"shared.txt"* ]]

    echo "two" > shared.txt
    git add shared.txt
    run unit continue

    [ "${status}" -eq 0 ]
    [ "$(subjects)" = "$(printf 'Unit one\nUnit two')" ]
    unit_one="$(git rev-list --reverse origin/main..HEAD | sed -n 1p)"
    [ "$(git show "${unit_one}:shared.txt")" = "changed" ]
    [ "$(cat shared.txt)" = "two" ]
}

@test "other commands refuse while a rebase is stopped" {
    echo "one" > shared.txt
    unit new topic "Unit one"
    echo "two" > shared.txt
    unit add "Unit two"
    echo "changed" > shared.txt
    run unit amend 1

    run unit add "Unit three"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"already stopped"* ]]
}

# --- check, log and files ------------------------------------------------

@test "check says whether this is a unit branch by its exit code" {
    run unit check
    [ "${status}" -eq 1 ]

    echo "one" > one.txt
    unit new topic "Unit one"

    run unit check
    [ "${status}" -eq 0 ]
    [ -z "${output}" ]

    STUB_STACKED=1 run unit check
    [ "${status}" -eq 1 ]
}

@test "log numbers the units and names the pull request" {
    three_units
    echo '[{"number":101,"isDraft":true}]' > "${STUB}/pulls-open.json"

    run unit log

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"feature/topic"* ]]
    [[ "${output}" == *"  1  "*"Unit one"* ]]
    [[ "${output}" == *"  3  "*"Unit three"* ]]
    [[ "${output}" == *"#101 (draft)"* ]]
}

@test "log warns when the branch has commits GitHub has not been sent" {
    three_units
    unit submit
    echo "four" > four.txt
    unit amend 3

    run unit log

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"not been pushed"* ]]
}

@test "log is quiet about pushing when GitHub has the branch as it is" {
    three_units
    unit submit

    run unit log

    [ "${status}" -eq 0 ]
    [[ "${output}" != *"not been pushed"* ]]
}

@test "log does not warn about pushing before the first push" {
    three_units

    run unit log

    [ "${status}" -eq 0 ]
    [[ "${output}" != *"not been pushed"* ]]
}

@test "log says so off a unit branch" {
    run unit log

    [ "${status}" -eq 0 ]
    [ "${output}" = "Not a unit branch" ]
}

@test "files shows the last unit by default, and any unit's patch with p" {
    three_units

    run unit files

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Unit three"* ]]
    [[ "${output}" == *"three.txt"* ]]
    [[ "${output}" != *"two.txt"* ]]

    run unit files 2 p

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Unit two"* ]]
    [[ "${output}" == *"+two"* ]]
}

# --- sync ----------------------------------------------------------------

@test "sync moves the units onto a newer origin/main" {
    three_units
    other_clone
    (cd "${OTHER}" && echo "later" > later.txt && git add later.txt \
        && git commit --quiet -m "Later on main" && git push --quiet origin main)

    run unit sync

    [ "${status}" -eq 0 ]
    git merge-base --is-ancestor origin/main HEAD
    [ "$(subjects)" = "$(printf 'Unit one\nUnit two\nUnit three')" ]
}

@test "sync refuses uncommitted work" {
    three_units
    echo "loose" > loose.txt

    run unit sync

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"uncommitted work"* ]]
}

# --- submit --------------------------------------------------------------

@test "submit pushes and opens a draft pull request, once" {
    three_units

    run unit submit

    [ "${status}" -eq 0 ]
    [ "$(git rev-parse HEAD)" = "$(git --git-dir="${REMOTE}" rev-parse feature/topic)" ]
    grep -qx -- "--draft" "${STUB}/created"
    grep -qx -- "Unit one" "${STUB}/created"
    [[ "${output}" == *"pull_request=101"* ]]
    [[ "${output}" == *"head=$(git rev-parse HEAD)"* ]]

    rm "${STUB}/created"
    echo "four" > four.txt
    unit add "Unit four"
    run unit submit

    [ "${status}" -eq 0 ]
    [ ! -f "${STUB}/created" ]
    [ "$(git rev-parse HEAD)" = "$(git --git-dir="${REMOTE}" rev-parse feature/topic)" ]
}

@test "submit force-pushes an amended branch it pushed itself" {
    three_units
    unit submit
    echo "more" >> one.txt
    unit amend 1

    run unit submit

    [ "${status}" -eq 0 ]
    [ "$(git rev-parse HEAD)" = "$(git --git-dir="${REMOTE}" rev-parse feature/topic)" ]
}

@test "submit refuses to overwrite a push it has not seen" {
    three_units
    unit submit
    other_clone
    (cd "${OTHER}" && git switch --quiet feature/topic && echo "theirs" > theirs.txt \
        && git add theirs.txt && git commit --quiet -m "Someone else's" \
        && git push --quiet origin feature/topic)
    theirs="$(git --git-dir="${REMOTE}" rev-parse feature/topic)"
    echo "more" >> one.txt
    unit amend 1

    run unit submit

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"refused the push"* ]]
    [ "$(git --git-dir="${REMOTE}" rev-parse feature/topic)" = "${theirs}" ]
}

@test "submit refuses a push the checkout fetched but never built on" {
    three_units
    unit submit
    other_clone
    (cd "${OTHER}" && git switch --quiet feature/topic && echo "theirs" > theirs.txt \
        && git add theirs.txt && git commit --quiet -m "Someone else's" \
        && git push --quiet origin feature/topic)
    theirs="$(git --git-dir="${REMOTE}" rev-parse feature/topic)"
    git fetch --quiet origin
    echo "more" >> one.txt
    unit amend 1

    run unit submit

    [ "${status}" -eq 1 ]
    [ "$(git --git-dir="${REMOTE}" rev-parse feature/topic)" = "${theirs}" ]
}

@test "submit shows git's own reason when GitHub refuses a push for another" {
    three_units
    printf '#!/bin/sh\necho "rejected by policy" >&2\nexit 1\n' > "${REMOTE}/hooks/pre-receive"
    chmod +x "${REMOTE}/hooks/pre-receive"

    run unit submit

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"rejected by policy"* ]]
    [[ "${output}" != *"Someone else pushed"* ]]
}

@test "submit refuses to open a new pull request where a person closed one" {
    three_units
    echo '[{"number":95,"mergedAt":null}]' > "${STUB}/pulls-closed.json"

    run unit submit

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"#95 was closed"* ]]
    [ ! -f "${STUB}/created" ]
}

@test "submit is not stopped by a pull request that merged long ago from a reused name" {
    three_units
    echo '[{"number":80,"mergedAt":"2026-01-01T00:00:00Z"}]' > "${STUB}/pulls-closed.json"
    echo '[{"number":101,"isDraft":true}]' > "${STUB}/pulls-open.json"

    run unit submit

    [ "${status}" -eq 0 ]
}

@test "submit refuses on a branch whose pull request has merged" {
    three_units
    echo '[{"number":90}]' > "${STUB}/pulls-merged.json"

    run unit submit

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"#90 has merged"* ]]
}

@test "submit refuses uncommitted work" {
    three_units
    echo "loose" > loose.txt

    run unit submit

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"uncommitted work"* ]]
}

# --- the just recipes ------------------------------------------------------

@test "the recipes pass a message holding a backtick through untouched" {
    echo "one" > one.txt
    recipes="${BATS_TEST_DIRNAME}/../../../just/unit.just"

    run just --justfile "${recipes}" unit-new topic 'fix: `stu` keeps the message'

    [ "${status}" -eq 0 ]
    [ "$(subjects)" = 'fix: `stu` keeps the message' ]

    echo "two" >> one.txt
    run just --justfile "${recipes}" unit-amend 1 'fix: `$(echo no)` stays text'

    [ "${status}" -eq 0 ]
    [ "$(subjects)" = 'fix: `$(echo no)` stays text' ]
}
