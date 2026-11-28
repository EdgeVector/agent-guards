---
name: eli5
description: |
  Explain the current technical or design state of something in plain
  English. Turns a design, a PR, an error, a piece of architecture, or "the
  current state" of an in-flight feature into a short gist, the concrete
  mechanics, and the one decision that matters to the user. Grounds the
  explanation in real state (project notes, the code, the PR, the actual
  error) and never explains "current state" from memory. Offers a diagram
  when one would help. Use when the user says "ELI5", "explain like I'm 5",
  "eli5 the current state", "what is X / what does this mean, simply",
  "explain X to me simply", "I don't understand X", or asks for a
  plain-English status of an in-flight design.
allowed-tools:
  - Bash
  - Read
  - Grep
  - Glob
---

# ELI5: explain the real state in plain English

Users ask for this often ("ELI5 the current state", "what is X, simply",
"ELI5 the issue"). This skill makes the answer consistent and, above all,
**true**: grounded in what the code or design actually is right now, not in
what you half-remember.

## The one rule that matters: ground before you explain

The failure mode of an ELI5 is a confident, fluent explanation of a state that
is not real. Before you write a word, work out *what the user is pointing at*
and **check the source of truth for it**:

| They are pointing at... | Ground it by... |
|---|---|
| "the current state" of an in-flight design or feature | the project's design notes or docs; recent PRs (`gh pr list`, `gh pr view`); the latest commits on the default branch |
| a PR or a change | `gh pr view <n> -R <owner>/<repo> --json title,body,files` plus the actual diff |
| an error or failure | the real error text and the code path that emits it |
| an architecture or concept | the relevant code plus the repo's docs and agent instructions (README, AGENTS.md, CLAUDE.md) |
| "is X done / built yet?" | the default branch on the remote and the relevant PR state; local checkouts and your memory both lag |

If you cannot tell which thing they mean, ask one short clarifying question.
Otherwise pick the most likely target, **state which target you assumed in
one line**, and explain that.

Never assert "this is built" or "X works today" without having just confirmed
it from the code or PR state in this turn. Notes and memory reflect what was
true when they were written.

## The shape of a good ELI5

Keep it tight. Three beats, in this order:

1. **The gist**: the plain-English "it's basically ___" that makes the rest
   click. Lead with it. One analogy is fine here.
2. **The concrete mechanics**: what actually happens, in 2-5 short bullets,
   in the project's own terms. Name the real pieces so it connects to the
   code.
3. **What it means for you**: the payoff. The decision the user has to make,
   what is blocked on what, or "nothing to do, it just works". End here, not
   on a wall of detail.

Then stop. An ELI5 that runs long has failed at being an ELI5.

## Offer a diagram when the thing is structural

If the explanation is about how pieces connect, a flow, or a before/after, a
small diagram beats three paragraphs. Use the `diagram` skill, or the
harness's inline visual tool if it has one. One clean diagram, not
decoration.

## Calibration

- Match the user's actual level. Someone who built the system wants the
  jargon stripped and the gist first, not condescension. Skip what they
  obviously know; spend the words on the part that is actually confusing.
- If the honest answer is "this is more tangled than it should be", say so.
  A clear "here is why it is confusing" beats false simplicity.
- If grounding shows the design has drifted from a note or an earlier
  explanation, flag the drift explicitly ("the note says X, but main now
  does Y").
