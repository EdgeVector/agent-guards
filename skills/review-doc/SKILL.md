---
name: review-doc
description: |
  Review an HTML or Markdown technical document in three sequential passes:
  logic (poke holes), prose (plain, consistent technical English), then
  diagrams (render and look), and apply the fixes after each pass. Use when
  the user says "review this doc", "review the page 3 times", "logic then
  prose then diagrams", "review-doc", or asks to review a technical write-up
  before calling it done. This is a review loop. It does not turn the page
  into the approved design.
---

# review-doc: three passes, then fix

Run the three passes **in order**. Do not skip to polish. After each pass,
**apply** the fixes. A list of issues with no edits is not this skill.

The page under review is a **review draft** unless the user already named it
as the approved design. Do not retitle it "architecture note" or "the
design". If the project keeps approved designs somewhere else (a design
directory, an RFC process, a wiki), say so on the page when the page argues
for a change.

## Pass 1: logic (poke holes)

Read the page as an adversary. Ask what would make the system it describes
produce a wrong answer, lose data, or disagree with itself.

Check at least:

- **Stated vs implied invariants.** Every rule the design depends on is
  written down. Nothing important lives only in a diagram or an example.
- **Identity.** Each object, request, or event has an identity that stays the
  same on every machine and every retry. The key holds enough fields to avoid
  collisions (not a timestamp taken when it is applied).
- **Idempotency.** Applying the same change twice is a no-op: no error, no
  extra record.
- **Ordering and time.** What happens with clock skew, two writes with the
  same timestamp, late or reordered messages, and partial batches.
- **Concurrency.** Two writers, two devices, or two users at once. Name the
  winner and say whether the loser's change is kept, merged or lost.
- **Failure and recovery.** A crash at every step: before, during, and after
  the write. A restore from backup. A rollback of a release.
- **Local vs shared state.** What one participant sees before its changes are
  shared, and how the two views converge.
- **Scale and limits.** Sizes, counts and rates the design assumes, and what
  happens past them.
- **Contradictions.** Two sections, a table and the prose, or a diagram and
  the text that disagree.

If a hole is real, patch the page. If it is an accepted cost (for example, a
lost concurrent edit under last-write-wins), state it as an accepted cost.

## Pass 2: prose (plain, consistent technical English)

- Write in plain technical English. Prefer the active voice and short,
  direct sentences.
- Give each term one meaning, and use the same term for the same thing for
  the whole page. Define a term the first time it appears.
- Prefer the concrete word to the abstract one, and an example to a
  generalization.
- Remove filler, hedges, and repeated explanations.
- Do not call the page a design or a decision if it is a review.

## Pass 3: diagrams

Follow the `diagram` skill (black-and-white technical drawings).

- Shape encodes type. A legend if there are 3+ classes.
- Hatch = stored data. Dashed = remote, or not yours.
- Orthogonal connectors, joint marks, one stroke weight.
- Figure numbers match document order, and each figure agrees with the text.
- Render the page (a browser screenshot, or SVG to PNG) and **look**. Fix
  collisions, hatch over text, clipped labels and missing joints.

## After the three passes

- Reopen the page if the user has been viewing it.
- If the user asked to repeat the loop, this skill is the loop. Do not invent
  a fourth pass.
- Do not file the page as an approved design unless the user approves it.

## Don't

- Don't review from memory of an earlier draft. Read the current file.
- Don't skip the render-and-look step for figures.
- Don't promote a working review to an approved design in the title block.
