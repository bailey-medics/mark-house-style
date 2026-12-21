#!/usr/bin/env bats
# Tests for unit.sh, which builds a piece of work as one branch with one
# commit per unit and one pull request.
#
# Each test works in a scratch clone of a bare repository standing in for
# GitHub, so pushes are real. `gh` is a stub on PATH:
#
#   - `gh stack view` prints a stack only when STUB_STACKED is set.
#   - `gh pr list --head <branch> --state <state> ... --jq <filter>` runs
#     the filter over pulls-<state>-<branch>.json, with each / in the
#     branch written _, then over pulls-<state>.json, or an empty list.
#   - `gh pr create` records its arguments and opens pull request #101,
#     against the base it was given.
#   - `gh pr edit` records its arguments.

bats_require_minimum_version 1.5.0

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
    base=""
    previous=""
    for argument in "$@"; do
        [ "${previous}" = "--base" ] && base="${argument}"
        previous="${argument}"
    done
    echo "[{\"number\":101,\"isDraft\":true,\"baseRefName\":\"${base}\"}]" > "${STUB}/pulls-open.json"
    exit 0
fi

if [ "$1 $2" = "pr edit" ]; then
    printf '%s\n' "$@" > "${STUB}/edited"
    exit 0
fi

state=""
head=""
filter="."
while [ "$#" -gt 0 ]; do
    case "$1" in
        --state) state="$2"; shift ;;
        --head) head="$2"; shift ;;
        --jq) filter="$2"; shift ;;
    esac
    shift
done

file="${STUB}/pulls-${state}-${head//\//_}.json"
if [ ! -f "${file}" ]; then
    file="${STUB}/pulls-${state}.json"
fi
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

    # A stand-in mark-house-style, so landing-mode.sh never reaches GitHub.
    # It declares nothing until a test says so, which reads as "pr".
    HOUSE_REMOTE="${BATS_TEST_TMPDIR}/house.git"
    HOUSE="${BATS_TEST_TMPDIR}/house"
    git init --quiet --bare "${HOUSE_REMOTE}"
    git clone --quiet "${HOUSE_REMOTE}" "${HOUSE}" 2>/dev/null
    house_rules 'Use British English.'
    export LANDING_MODE_HOUSE="${HOUSE}"
}

# Writes the stand-in mark-house-style's rules file for this repository,
# whose origin is remote.git, and pushes it.
house_rules() {
    local text="$1"

    mkdir -p "${HOUSE}/projects/remote/rules"
    printf '%s\n' "${text}" > "${HOUSE}/projects/remote/rules/remote.md"
    git -C "${HOUSE}" add -A
    git -C "${HOUSE}" commit --quiet -m "Rules"
    git -C "${HOUSE}" push --quiet origin HEAD:main
}

# Declares this repository's work local until it is published.
local_mode() {
    house_rules $'Remote takes one pull request per piece of work.\nRemote keeps each piece of work local until it is published.'
}

# A description for unit-publish, outside the checkout.
description() {
    echo "The opener." > "${BATS_TEST_TMPDIR}/body.md"
    echo "${BATS_TEST_TMPDIR}/body.md"
}

# Whether GitHub's stand-in has the branch at all.
on_github() {
    local branch="$1"

    [ -n "$(git --git-dir="${REMOTE}" branch --list "${branch}")" ]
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

# Another piece of work on GitHub, feature/base, with a unit of its own,
# and this checkout moved to its tip.
base_on_github() {
    other_clone
    (cd "${OTHER}" && git switch --quiet -c feature/base \
        && echo "base work" > base-work.txt && git add base-work.txt \
        && git commit --quiet -m "Base work" && git push --quiet origin feature/base)
    git fetch --quiet origin
    git switch --quiet --detach origin/feature/base
}

# Two units built on feature/base.
two_units_on_base() {
    base_on_github
    echo "one" > one.txt
    unit new topic "Unit one" feature/base
    echo "two" > two.txt
    unit add "Unit two"
}

# The base rewrites its own unit and pushes, as a unit branch does when it
# syncs or amends.
base_rewrites_itself() {
    (cd "${OTHER}" && echo "base work, amended" > base-work.txt \
        && git commit --quiet --all --amend -m "Base work, amended" \
        && git push --quiet --force origin feature/base)
}

# The base's pull request merges into main with a merge commit.
base_merges() {
    (cd "${OTHER}" && git switch --quiet main && git pull --quiet origin main \
        && git merge --quiet --no-ff feature/base -m "Merge feature/base" \
        && git push --quiet origin main)
    echo '[{"number":274}]' > "${STUB}/pulls-merged-feature_base.json"
    echo '[]' > "${STUB}/pulls-open-feature_base.json"
}

own_subjects() {
    git log --reverse --format=%s "$(git config branch.feature/topic.unitBaseCommit)..HEAD"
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

# --- building on another piece of work -------------------------------------

@test "new with a base cuts from the base's tip and records it" {
    base_on_github
    echo "one" > one.txt

    run unit new topic "Unit one" feature/base

    [ "${status}" -eq 0 ]
    [ "$(git branch --show-current)" = "feature/topic" ]
    [ "$(git config branch.feature/topic.unitBase)" = "feature/base" ]
    [ "$(git config branch.feature/topic.unitBaseCommit)" = "$(git rev-parse origin/feature/base)" ]
    [[ "${output}" == *"Built on feature/base"* ]]
    [[ "${output}" == *"  1  "*"Unit one"* ]]
    [[ "${output}" != *"Base work"* ]]
}

@test "new with a base refuses away from the base's tip" {
    base_on_github
    git switch --quiet --detach origin/main
    echo "one" > one.txt

    run unit new topic "Unit one" feature/base

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"not at origin/feature/base"* ]]
    [[ "${output}" == *"git switch --detach origin/feature/base"* ]]
}

@test "new refuses a base whose pull request has merged" {
    base_on_github
    echo '[{"number":274}]' > "${STUB}/pulls-merged-feature_base.json"
    echo "one" > one.txt

    run unit new topic "Unit one" feature/base

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"feature/base has merged"* ]]
}

@test "new refuses a base GitHub does not have" {
    echo "one" > one.txt

    run unit new topic "Unit one" feature/missing

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"no branch feature/missing"* ]]
}

@test "new refuses a base that is not a piece of work" {
    echo "one" > one.txt

    run unit new topic "Unit one" release

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"not a piece of work"* ]]
}

@test "new with main as the base records no base" {
    echo "one" > one.txt

    run unit new topic "Unit one" main

    [ "${status}" -eq 0 ]
    [ -z "$(git config --get branch.feature/topic.unitBase || true)" ]
}

@test "units on a base are numbered from the branch's own first unit" {
    two_units_on_base

    run unit log

    [[ "${output}" == *"  1  "*"Unit one"* ]]
    [[ "${output}" == *"  2  "*"Unit two"* ]]
    [[ "${output}" != *"Base work"* ]]

    echo "more" >> one.txt
    run unit amend 1

    [ "${status}" -eq 0 ]
    [ "$(own_subjects)" = "$(printf 'Unit one\nUnit two')" ]
    [ "$(git show HEAD~1:one.txt)" = "$(printf 'one\nmore')" ]
}

@test "log says when the base has moved on" {
    two_units_on_base
    base_rewrites_itself
    git fetch --quiet origin

    run unit log

    [[ "${output}" == *"origin/feature/base has moved on"* ]]
}

@test "sync moves only the branch's own units onto a base that rewrote itself" {
    two_units_on_base
    base_rewrites_itself

    run unit sync

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Moved onto origin/feature/base"* ]]
    [ "$(git config branch.feature/topic.unitBaseCommit)" = "$(git rev-parse origin/feature/base)" ]
    [ "$(own_subjects)" = "$(printf 'Unit one\nUnit two')" ]
    ! git log --format=%s | grep -qx "Base work"
}

@test "a sync onto the base that conflicts records the new base only once continued" {
    base_on_github
    echo "mine" > base-work.txt
    unit new topic "Unit one" feature/base
    old_base="$(git config branch.feature/topic.unitBaseCommit)"
    base_rewrites_itself

    run unit sync

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"base-work.txt"* ]]
    [ "$(git config branch.feature/topic.unitBaseCommit)" = "${old_base}" ]

    echo "settled" > base-work.txt
    git add base-work.txt
    run unit continue

    [ "${status}" -eq 0 ]
    [ "$(git config branch.feature/topic.unitBaseCommit)" = "$(git rev-parse origin/feature/base)" ]
    [ "$(own_subjects)" = "Unit one" ]
}

@test "abort of a stopped sync onto the base keeps the old base" {
    base_on_github
    echo "mine" > base-work.txt
    unit new topic "Unit one" feature/base
    old_base="$(git config branch.feature/topic.unitBaseCommit)"
    old_head="$(git rev-parse HEAD)"
    base_rewrites_itself
    run unit sync

    run unit abort

    [ "${status}" -eq 0 ]
    [ "$(git rev-parse HEAD)" = "${old_head}" ]
    [ "$(git config branch.feature/topic.unitBaseCommit)" = "${old_base}" ]
    [ ! -f .git/unit-sync-in-progress ]
}

@test "sync moves the units onto main once the base has merged, and forgets the base" {
    two_units_on_base
    base_merges

    run unit sync

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"feature/base has merged"* ]]
    [ -z "$(git config --get branch.feature/topic.unitBase || true)" ]
    git merge-base --is-ancestor origin/main HEAD
    [ "$(subjects)" = "$(printf 'Unit one\nUnit two')" ]
}

@test "sync onto main drops the base's old copies when it merged rewritten" {
    two_units_on_base
    base_rewrites_itself
    base_merges

    run unit sync

    [ "${status}" -eq 0 ]
    [ "$(subjects)" = "$(printf 'Unit one\nUnit two')" ]
    ! git log --format=%s | grep -qx "Base work"
}

@test "submit opens the pull request against the base" {
    two_units_on_base

    run unit submit

    [ "${status}" -eq 0 ]
    grep -A1 -x -- "--base" "${STUB}/created" | grep -qx "feature/base"
    [ "$(git rev-parse HEAD)" = "$(git --git-dir="${REMOTE}" rev-parse feature/topic)" ]
}

@test "submit retargets the pull request to main once the base has merged" {
    two_units_on_base
    unit submit
    base_merges

    run unit submit

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"#101 now targets main"* ]]
    grep -A1 -x -- "--base" "${STUB}/edited" | grep -qx "main"
}

@test "submit on main leaves a pull request against main alone" {
    three_units
    unit submit

    run unit submit

    [ "${status}" -eq 0 ]
    [ ! -f "${STUB}/edited" ]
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

@test "the new recipe passes a base through" {
    base_on_github
    echo "one" > one.txt
    recipes="${BATS_TEST_DIRNAME}/../../../just/unit.just"

    run just --justfile "${recipes}" unit-new topic "Unit one" feature/base

    [ "${status}" -eq 0 ]
    [ "$(git config branch.feature/topic.unitBase)" = "feature/base" ]
}

# --- sort ----------------------------------------------------------------

# Two units: unit one writes a.txt, unit two writes b.txt and c.txt.
two_units_of_lines() {
    printf 'a1\na2\na3\n' > a.txt
    unit new topic "Unit one"
    printf 'b1\nb2\n' > b.txt
    printf 'c1\n' > c.txt
    unit add "Unit two"
}

unit_file() {
    git show "$(git rev-list --reverse origin/main..HEAD | sed -n "$1p"):$2"
}

@test "sort sends each change to the unit that wrote its lines, and the folds add back up" {
    two_units_of_lines
    printf 'a1\nA2\na3\n' > a.txt
    printf 'B1\nb2\n' > b.txt

    run unit sort

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"unit 1    a.txt  line 2"* ]]
    [[ "${output}" == *"unit 2    b.txt  line 1"* ]]
    [[ "${output}" == *"result=ready"* ]]

    unit sort write 1
    unit amend 1
    unit sort write 2
    unit amend 2
    run unit sort check

    [ "${status}" -eq 0 ]
    [ "$(subjects)" = "$(printf 'Unit one\nUnit two')" ]
    [ "$(unit_file 1 a.txt)" = "$(printf 'a1\nA2\na3')" ]
    [ "$(unit_file 1 b.txt 2>/dev/null)" = "" ]
    [ "$(unit_file 2 b.txt)" = "$(printf 'B1\nb2')" ]

    unit sort finish
    ! git rev-parse --verify --quiet refs/worktree/unit-sort/saved
}

@test "sort gives a line added between a unit's lines to that unit" {
    two_units_of_lines
    printf 'a1\nnew\na2\na3\n' > a.txt

    run unit sort

    [[ "${output}" == *"unit 1    a.txt  after line 1"* ]]
    [[ "${output}" == *"result=ready"* ]]
}

@test "sort gives a deleted file to the unit that wrote it" {
    two_units_of_lines
    rm c.txt

    run unit sort
    [[ "${output}" == *"unit 2"*"c.txt"* ]]

    unit sort write 2
    unit amend 2
    run unit sort check

    [ "${status}" -eq 0 ]
    ! git cat-file -e HEAD:c.txt
}

@test "sort stops on a change to lines from before the branch, and saves nothing" {
    two_units_of_lines
    echo "changed" > base.txt

    run unit sort

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"new       base.txt"*"lines written before this branch"* ]]
    [[ "${output}" == *"result=stop"* ]]
    ! git rev-parse --verify --quiet refs/worktree/unit-sort/saved
    [ "$(cat base.txt)" = "changed" ]
}

@test "sort counts a new file as new work" {
    two_units_of_lines
    echo "fresh" > fresh.txt

    run unit sort

    [[ "${output}" == *"new       fresh.txt"*"a new file"* ]]
    [[ "${output}" == *"result=stop"* ]]
}

@test "sort is unsure of one change across two units' lines" {
    printf 'a1\n' > a.txt
    unit new topic "Unit one"
    printf 'a1\na2\n' > a.txt
    unit add "Unit two"
    printf 'A1\nA2\n' > a.txt

    run unit sort

    [[ "${output}" == *"unsure    a.txt  lines 1-2"*"units 1 and 2"* ]]
    [[ "${output}" == *"result=stop"* ]]
}

@test "sort write refuses when the tip lacks a lower unit's share" {
    two_units_of_lines
    printf 'a1\nA2\na3\n' > a.txt
    printf 'B1\nb2\n' > b.txt
    unit sort

    run unit sort write 2

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"a.txt at the tip is not what the units below 2 should have left"* ]]
}

@test "sort restore puts the work back uncommitted, and plan refuses while a sort is under way" {
    two_units_of_lines
    printf 'a1\nA2\na3\n' > a.txt
    printf 'B1\nb2\n' > b.txt
    unit sort
    unit sort write 1

    run unit sort
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"A sort is already under way here."* ]]

    unit sort restore
    [ "$(cat a.txt)" = "$(printf 'a1\nA2\na3')" ]
    [ "$(cat b.txt)" = "$(printf 'B1\nb2')" ]
}

@test "a sort under way in one worktree leaves another worktree free to sort" {
    two_units_of_lines
    printf 'a1\nA2\na3\n' > a.txt
    unit sort

    git worktree add --quiet --detach "${BATS_TEST_TMPDIR}/second" origin/main
    cd "${BATS_TEST_TMPDIR}/second"
    printf 'x1\nx2\n' > x.txt
    unit new elsewhere "Elsewhere one"
    printf 'X1\nx2\n' > x.txt

    run unit sort

    [ "${status}" -eq 0 ]
    [[ "${output}" != *"A sort is already under way here."* ]]
    [[ "${output}" == *"unit 1    x.txt  line 1"* ]]

    # Each worktree holds its own sort, so finishing one leaves the other.
    unit sort restore
    unit sort finish
    cd "${WORK}"
    git rev-parse --verify --quiet refs/worktree/unit-sort/saved
}

@test "sort finish clears a sort whose work restore put back, and keeps the work" {
    two_units_of_lines
    printf 'a1\nA2\na3\n' > a.txt
    printf 'B1\nb2\n' > b.txt
    unit sort
    unit sort write 1
    unit amend 1
    unit sort restore

    run unit sort finish

    [ "${status}" -eq 0 ]
    ! git rev-parse --verify --quiet refs/worktree/unit-sort/saved
    [ "$(cat a.txt)" = "$(printf 'a1\nA2\na3')" ]
    [ "$(cat b.txt)" = "$(printf 'B1\nb2')" ]
}

@test "sort finish refuses while unfolded work is neither in the tip nor in the tree" {
    two_units_of_lines
    printf 'a1\nA2\na3\n' > a.txt
    printf 'B1\nb2\n' > b.txt
    unit sort
    unit sort write 1
    unit amend 1

    run unit sort finish

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"neither all folded nor back in the tree"* ]]
    git rev-parse --verify --quiet refs/worktree/unit-sort/saved
}

# --- sort, with the person's placements -----------------------------------

@test "sort places a change to lines from before the branch in the unit named" {
    two_units_of_lines
    echo "changed" > base.txt

    run unit sort --place base.txt=1

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"unit 1    base.txt"*"placed in unit 1: lines written before this branch"* ]]
    [[ "${output}" == *"result=ready"* ]]
    [[ "${output}" != *"new_unit="* ]]

    unit sort write 1
    unit amend 1
    run unit sort check

    [ "${status}" -eq 0 ]
    [ "$(unit_file 1 base.txt)" = "changed" ]
    [ "$(subjects)" = "$(printf 'Unit one\nUnit two')" ]
}

@test "sort sends work placed in new to a unit after the last, added last" {
    two_units_of_lines
    printf 'a1\nA2\na3\n' > a.txt
    echo "fresh" > fresh.txt

    run unit sort --rest new

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"unit 1    a.txt"* ]]
    [[ "${output}" == *"unit 3    fresh.txt"*"placed in a new unit: a new file"* ]]
    [[ "${output}" == *"new_unit=3"* ]]
    [[ "${output}" == *"result=ready"* ]]

    unit sort write 1
    # The new unit's file waits outside the tree until its own share.
    [ ! -e fresh.txt ]
    unit amend 1
    run unit sort write 3
    [[ "${output}" == *"just unit-add"* ]]
    [ "$(cat fresh.txt)" = "fresh" ]
    unit add "Unit three"
    run unit sort check

    [ "${status}" -eq 0 ]
    [ "$(subjects)" = "$(printf 'Unit one\nUnit two\nUnit three')" ]
    [ "$(unit_file 3 fresh.txt)" = "fresh" ]
    [ "$(unit_file 1 a.txt)" = "$(printf 'a1\nA2\na3')" ]
    ! git cat-file -e "$(git rev-list --reverse origin/main..HEAD | sed -n 2p):fresh.txt"
}

@test "sort folds a new file placed in a unit only into that unit" {
    two_units_of_lines
    printf 'a1\nA2\na3\n' > a.txt
    echo "fresh" > fresh.txt

    run unit sort --place fresh.txt=2
    [[ "${output}" == *"result=ready"* ]]

    unit sort write 1
    [ ! -e fresh.txt ]
    unit amend 1
    unit sort write 2
    unit amend 2
    run unit sort check

    [ "${status}" -eq 0 ]
    [ "$(subjects)" = "$(printf 'Unit one\nUnit two')" ]
    [ "$(unit_file 2 fresh.txt)" = "fresh" ]
}

@test "sort still stops, and makes no unit, while any change has no placement" {
    two_units_of_lines
    echo "changed" > base.txt
    echo "fresh" > fresh.txt

    run unit sort --place base.txt=1

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"new       fresh.txt"* ]]
    [[ "${output}" == *"result=stop"* ]]
    [[ "${output}" != *"new_unit="* ]]
    ! git rev-parse --verify --quiet refs/worktree/unit-sort/saved
    [ "$(subjects)" = "$(printf 'Unit one\nUnit two')" ]
}

@test "sort refuses a placement below a unit that wrote some of the change's lines" {
    printf 'a1\n' > a.txt
    unit new topic "Unit one"
    printf 'a1\na2\n' > a.txt
    unit add "Unit two"
    printf 'A1\nA2\n' > a.txt

    run unit sort --rest 1

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"cannot go in unit 1: unit 2 wrote some of its lines"* ]]
    ! git rev-parse --verify --quiet refs/worktree/unit-sort/saved

    run unit sort --rest 2

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"placed in unit 2: lines from units 1 and 2"* ]]
    [[ "${output}" == *"result=ready"* ]]
}

@test "sort refuses a placement in a unit that does not exist, or for a file with nothing to place" {
    two_units_of_lines
    echo "changed" > base.txt

    run unit sort --rest 9
    [ "${status}" -eq 1 ]
    [[ "${output}" == *'"9" is not a unit here'* ]]

    run unit sort --place a.txt=1
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"a.txt has no new or unsure change to place"* ]]
    ! git rev-parse --verify --quiet refs/worktree/unit-sort/saved
}

@test "sort restore brings back a new file placed in a new unit, and finish clears it" {
    two_units_of_lines
    printf 'a1\nA2\na3\n' > a.txt
    echo "fresh" > fresh.txt
    unit sort --rest new
    unit sort write 1
    unit amend 1

    unit sort restore
    [ "$(cat fresh.txt)" = "fresh" ]

    run unit sort finish

    [ "${status}" -eq 0 ]
    ! git rev-parse --verify --quiet refs/worktree/unit-sort/saved
}

# --- local mode ------------------------------------------------------------

@test "submit refuses in local mode until the branch is published" {
    local_mode
    three_units

    run unit submit

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"not published yet"* ]]
    [[ "${output}" == *"/publish"* ]]
    run ! on_github feature/topic
    [ ! -f "${STUB}/created" ]
}

@test "submit pushes in local mode once the branch is published" {
    local_mode
    three_units
    echo '[{"number":101,"isDraft":false,"baseRefName":"main"}]' > "${STUB}/pulls-open.json"

    run unit submit

    [ "${status}" -eq 0 ]
    [ "$(git rev-parse HEAD)" = "$(git --git-dir="${REMOTE}" rev-parse feature/topic)" ]
    [ ! -f "${STUB}/created" ]
}

@test "submit pushes nothing when how the repository lands work cannot be told" {
    three_units
    git -C "${HOUSE}" remote set-url origin "${BATS_TEST_TMPDIR}/gone.git"

    run unit submit

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"Could not tell how this repository lands work"* ]]
    run ! on_github feature/topic
}

@test "submit is unchanged in branch mode" {
    house_rules 'Remote takes one pull request per piece of work.'
    three_units

    run unit submit

    [ "${status}" -eq 0 ]
    grep -qx -- "--draft" "${STUB}/created"
}

@test "publish pushes and opens the pull request ready for review" {
    local_mode
    three_units

    run unit publish "Topic: three units" "$(description)"

    [ "${status}" -eq 0 ]
    [ "$(git rev-parse HEAD)" = "$(git --git-dir="${REMOTE}" rev-parse feature/topic)" ]
    run ! grep -qx -- "--draft" "${STUB}/created"
    grep -qx -- "Topic: three units" "${STUB}/created"
    grep -qx -- "${BATS_TEST_TMPDIR}/body.md" "${STUB}/created"
    grep -qx -- "main" "${STUB}/created"
}

@test "publish prints the pull request and the head commit" {
    local_mode
    three_units

    run unit publish "Topic: three units" "$(description)"

    [ "${status}" -eq 0 ]
    [[ "${output}" == *"pull_request=101"* ]]
    [[ "${output}" == *"head=$(git rev-parse HEAD)"* ]]
}

@test "publish refuses outside local mode" {
    house_rules 'Remote takes one pull request per piece of work.'
    three_units

    run unit publish "Topic: three units" "$(description)"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *'"branch" mode, not "local"'* ]]
    run ! on_github feature/topic
}

@test "publish refuses a branch already published" {
    local_mode
    three_units
    echo '[{"number":101,"isDraft":false,"baseRefName":"main"}]' > "${STUB}/pulls-open.json"

    run unit publish "Topic: three units" "$(description)"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"already published, as pull request #101"* ]]
    [ ! -f "${STUB}/created" ]
}

@test "publish refuses uncommitted work" {
    local_mode
    three_units
    echo "loose" > loose.txt

    run unit publish "Topic: three units" "$(description)"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"uncommitted work"* ]]
    run ! on_github feature/topic
}

@test "publish refuses a branch behind main, so the head it was described at is pushed" {
    local_mode
    three_units
    other_clone
    (cd "${OTHER}" && echo "new" > new.txt && git add new.txt \
        && git commit --quiet -m "New on main" && git push --quiet origin main)

    run unit publish "Topic: three units" "$(description)"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"just unit-sync"* ]]
    run ! on_github feature/topic
}

@test "publish refuses where a person closed the pull request" {
    local_mode
    three_units
    echo '[{"number":88,"mergedAt":null}]' > "${STUB}/pulls-closed.json"

    run unit publish "Topic: three units" "$(description)"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"#88 was closed without merging"* ]]
    run ! on_github feature/topic
}

@test "publish needs a title and a description that exists" {
    local_mode
    three_units

    run unit publish "Topic: three units"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"Usage: unit-publish"* ]]

    run unit publish "Topic: three units" "${BATS_TEST_TMPDIR}/missing.md"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"There is no description"* ]]
}

@test "log says a branch is not on GitHub yet, until it is pushed" {
    three_units

    run unit log

    [[ "${output}" == *"Local: not on GitHub yet."* ]]

    unit submit
    run unit log

    [[ "${output}" != *"Local: not on GitHub yet."* ]]
}

@test "publish on a base GitHub no longer has points to unit-sync" {
    local_mode
    base_on_github
    echo "one" > one.txt
    unit new topic "Unit one" feature/base
    git --git-dir="${REMOTE}" branch --quiet -D feature/base

    run unit publish "Topic: one unit" "$(description)"

    [ "${status}" -eq 1 ]
    [[ "${output}" == *"just unit-sync"* ]]
    run ! on_github feature/topic
}
