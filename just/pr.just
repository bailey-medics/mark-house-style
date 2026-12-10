# A pull request's author's notes
#
# `/pr-condense` replaces a pull request's description with a short summary
# for its reviewers, and keeps the description it replaced, the author's
# notes, in comments on the pull request. The landing skills keep the notes
# up to date there through these recipes. The logic, and its tests, are in
# mark-house-style/scripts/pr/.
pr_script := source_directory() / ".." / "scripts" / "pr" / "author-notes.sh"

# Every recipe starts with `cd "${STACK_REPO:-.}"`, as the unit recipes do,
# so `STACK_REPO=<path> just pr-notes ...` acts on another checkout.


alias prn := pr-notes
# Keep a pull request's author's notes in comments: save <pr> <file>, load <pr> <file>, or url <pr>
[no-cd]
[positional-arguments]
pr-notes *args:
    #!/usr/bin/env bash
    cd "${STACK_REPO:-.}"
    exec bash "{{pr_script}}" "$@"


alias prt := pr-test
# Run the author's notes tests
[no-cd]
pr-test:
    bats "{{source_directory()}}/../scripts/pr/tests"
