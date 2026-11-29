#!/usr/bin/env bats
# Tests for block-publishing.py, which stops a build committing or publishing.

bats_require_minimum_version 1.5.0

setup() {
    HOOK="${BATS_TEST_DIRNAME}/block-publishing.py"
}

# Gives the hook a Bash command, as Claude Code does. Its exit code is kept.
try() {
    jq -n --arg command "$1" '{tool_name: "Bash", tool_input: {command: $command}}' | "${HOOK}"
}

@test "commits, pushes, gh and the stack recipes are refused however they are written" {
    while IFS= read -r command; do
        run try "${command}"
        echo "${command}: ${status}"
        [ "$status" -eq 2 ]
        [[ "$output" == *"A build may not use"* ]]
    done <<'COMMANDS'
git commit -m "x"
git commit
git push
git push origin HEAD
git -C /somewhere push
git -c user.name=x -C "/some where" commit --amend
/usr/bin/git push
cd frontend && git push
(git push)
echo "$(git push)"
timeout 30 git push
env A=b git commit
bash -c 'git commit'
git add -A; git commit -m x
GIT_DIR=x git commit-tree abc
gh pr create
gh
/usr/bin/gh issue create
true && gh api user
bash -c "gh pr create"
just stack-new a "b"
just -g stack-submit
just -g stu
just stfr
COMMANDS
}

@test "a command split over two lines, or on a later line, is refused" {
    run try $'git \\\n  push'
    [ "$status" -eq 2 ]

    run try $'./s/lint\ngit push'
    [ "$status" -eq 2 ]
}

@test "what a build needs is allowed" {
    while IFS= read -r command; do
        run try "${command}"
        echo "${command}: ${status} ${output}"
        [ "$status" -eq 0 ]
        [ -z "$output" ]
    done <<'COMMANDS'
git status --short
git diff --stat
git -C ~/github/turva-port-quill show 42cbb133:frontend/src/stories/user-stories/stepStory.tsx
git log --oneline -5
./s/frontend
./s/frontend test:ci
./s/lint
npm run test-storybook:ci
npx vitest run src/components/highlight/Highlight.test.tsx
uv run --project ~/github/kaiku kaiku check-build abc-123
~/github/mark-house-style/scripts/worktree/worktrees.py release 0123456789abcdef
just test
just start
grep -rn pushState frontend/src
COMMANDS
}

@test "anything that cannot be read is refused" {
    for input in "" "{" "[]" "{}" '{"tool_input": null}' '{"tool_input": {"command": 1}}'; do
        run bash -c 'printf "%s" "$1" | "$2"' bash "${input}" "${HOOK}"
        echo "${input}: ${status}"
        [ "$status" -eq 2 ]
    done
}
