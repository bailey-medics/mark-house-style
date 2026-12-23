# Issues and pull requests read like a colleague explaining it in chat

Write an issue or a pull request description the way you'd explain it to
a colleague in chat: warm, plain and direct. It still has to be complete
enough that someone who missed the conversation can pick it up.

This adds a voice to the writing rules in `CLAUDE.md` (British English,
short sentences, no dashes, sentence case) and repeats none of them.

## The voice

- **Open with where it came from and the gist**, in one or two
  sentences: "Marcus suggested this in chat: we could do with ...".
- **Talk as "we", with contractions**: "we'd", "it doesn't", "it's".
- **Say what it means in practice**, not only the fact: "so in practice
  most demos only ever show one person and one file".
- **Give an opinion with its reason**: "It wouldn't suit us: a believable
  safety case needs hazards written by hand."
- **Put links inline, beside the words they back up**, pinned to a
  commit.
- **Ask open questions as real questions**, not as statements of doubt.
- **Name people in plain text**, never with an `@` unless they are meant
  to be notified.

## Issues

Use headings that name the situation, in this order, leaving out any
that don't fit:

- **Where we are now**, or **What goes wrong** for a bug.
- **A template to borrow from**, or **Where to look** for a bug.
- **What it could look like**.
- **Still to decide**, holding the open questions.
- **Done when**, a checklist of things someone can see or check, never
  tasks like "investigate".

## Pull request descriptions

The voice applies, and the structure does not change. A repository or
skill that sets a description's shape, such as `/pr-condense` or a
triage layout, keeps its headings, order and length. Write the words
inside them in this voice: the opener says what the change does in
practice, and each point reads as one colleague telling another.
