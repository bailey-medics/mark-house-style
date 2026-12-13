# Claude and shell sessions in tmux
#
# One tmux session per checkout, for Claude and for a plain shell, in Quill
# Medical, Turva, Juttu, Arnie, Digest, Kaiku and Mark Entertainment alike. The names come from
# scripts/tmux/checkout-names.sh. Kept in a file of its own so other
# repositories can load it with `import?` and run `just cc` or `just tw`,
# while mark-house-style's own justfile loads it for `just -g`. The short
# name is cc, not c, which Turva uses for clean.

session_scripts := source_directory() / ".." / "scripts" / "tmux"


alias cc := claude-session
# Go to this checkout's Claude session in tmux, starting it or Claude again if needed
[no-cd]
claude-session:
    @bash "{{session_scripts}}/claude-session.sh"


alias ssu := sessions-up
# Start every worktree's missing Claude session, and Claude again where it has exited; running ones are left alone
[no-cd]
sessions-up:
    @bash "{{session_scripts}}/start-sessions.sh"


alias sest := session-test
# Run the tmux session scripts' tests
[no-cd]
session-test:
    bats "{{session_scripts}}/tests"


alias tw := tmux-window
# Go to a plain shell in tmux for this checkout, starting it if needed; `just tw 2` for a second, `just tw next` for the first not showing
[no-cd]
tmux-window NUMBER="":
    @bash "{{session_scripts}}/tmux-window.sh" {{quote(NUMBER)}}
