---
name: fix-it
description: |
  Find and land the permanent fix for a defect, a recurring annoyance, a
  failing signal, or a leftover temporary repair. A permanent fix is a
  producer-side change that makes the whole class unable to recur, with the
  residue removed and the original live signal rechecked. Use when the user
  says "what's the permanent fix", "fix it properly", "don't bandage this",
  "stop treating the symptom", "/fix-it", "make this stay fixed", or when an
  agent would otherwise add a retry, a special case, a downstream check, a
  docs-only patch, or file a ticket and walk away.
allowed-tools:
  - Bash
  - Read
  - Grep
  - Edit
  - Write
---

# fix-it: land the permanent fix

The question this skill answers: **where does the bad output get made, and
what change there makes the whole class unable to recur?**

Do not wrap the symptom. Do not add a special case. Do not write a check that
only catches this instance. Do not file a ticket and stop.

## Permanent fix (all four must hold)

A change is a permanent fix only if:

1. **Producer.** The place that *makes* the bad output can no longer make it.
2. **Class.** A sibling instance of the same class is already covered. No new
   enumerated special case is needed for the next cousin.
3. **Residue.** Every temporary repair, retry wrapper, downstream-only check,
   and comment-as-fix for this class is gone from the tree you ship.
4. **Live signal.** The original failing observation, in the original
   environment, cannot recur. Recheck that live signal. Use the project's own
   source, build and lint checks where they help.

If any predicate fails, you have a temporary repair. Say so. Do not present it
as the fix.

## Not this skill

| Request | Use instead |
|---|---|
| Explain the current state | `eli5` |
| Explain what happened in an incident | `incident-analysis` (then come back here to land the repair) |
| Wait for a PR to merge | `wait-merge` |

This skill *diagnoses and specifies* the permanent fix, presents the **final
state**, and lands the change when the user asked for the fix (not only the
diagnosis).

## Stopping the bleeding is allowed. It is not the deliverable.

If the live system is losing data or serving wrong answers *right now*, you
may apply a labeled temporary repair to stop the damage. Mark it:

- `TEMPORARY:` what it does
- `EXPIRES:` when it must come out
- the permanent-fix work that replaces it (a tracked follow-up, or this same
  turn)

The work is not done until the four predicates hold, or a tracked follow-up
exists that will make them hold.

## Procedure

### 1. Ground the symptom

Do not diagnose from memory. In this turn, collect:

- The exact live signal (command, log line, failing check, user-visible wrong
  answer).
- When it last happened.
- The previous temporary repairs: git history (`git log -S`, `git log -G`),
  related issues and tickets, and earlier notes or docs patches.

State the target in one line: "I am fixing \<signal\> in \<env\>."

### 2. Name the class, not the instance

Write one sentence: "This is the class of \<X\>, of which this instance is
\<Y\>."

Generalize along a predictable dimension (all delimited files, not `.csv`;
all generated links, not the one that broke). Do not over-generalize.

The class review: if the next cousin appeared tomorrow, would today's change
already cover it? If not, you are minting a special case.

### 3. Find the producer

Ask: **where is the bad output made?** Not where it is noticed.

| Layer | Question |
|---|---|
| Producer | The function / CLI / prompt / schema that *emits* the wrong fact |
| Consumer | The caller that sees it and currently papers over it |
| Detector | A check added after the fact |

The permanent fix lives at the producer. Consumer wrappers and detectors are
residue, unless the producer is third-party and you cannot change it. In that
case the producer of record is *your* adapter that accepted the bad contract:
fix the adapter's contract, not every caller.

### 4. Reject anti-fixes

Refuse these as "the fix" (they may only stop the bleeding):

| Anti-fix | Why it fails |
|---|---|
| Retry / sleep / "try again" around a flaky producer | The producer still fails; the class still exists |
| A downstream check that catches this one instance | The next cousin bypasses it |
| A hard-coded special case that must be listed everywhere | Enumeration is not a mechanism |
| Docs, comments, or prompt text as the only change | The producer still emits the bad output |
| File a ticket and walk away | A filing is not a fix |
| Mark the failure "pre-existing" or "out of scope" | The live signal remains |
| Restart a service because an error named it | A busy or locked service is not a dead one |
| Close a ticket by burying extra findings in it | The other claims become invisible |

### 5. Design the producer-side class fix

One mechanism. State:

- What the producer will do instead (the **final state**).
- Why a sibling is already covered.
- What residue comes out.
- The exact check: the original live signal, plus the project's relevant
  build and lint checks.

If this needs a product judgment you cannot make, stop. Present the
final-state options. Do not land a guess.

### 6. Remove residue

Delete the temporary repair in the same change that lands the producer fix.
A leftover wrapper is proof that the fix is not permanent.

### 7. Prove it

- Source review: the producer change removes the cause of the class.
- A live recheck of the original signal in the original environment.
- If you cannot recheck live this turn, the work is not done. Leave it open
  with `PROOF: pending live recheck of <signal> on <env>`.

### 8. Present the final state (mandatory)

Lead with what is true after the fix. Then the problem. Then the path. Use
this shape every time:

```
## Final state
<one paragraph: what the system does now, at the producer>

## Class
<one sentence>

## Producer
<path or component that owns the fact>

## Rejected anti-fixes
- <thing we did not do, and why>

## Permanent fix
<the mechanism>

## Residue removed
<what came out, or "none - first repair">

## Proof
- Source review: <cause removed>
- Live signal: <command + result in the original env>

## Recurrence review
<the cousin that is already covered>
```

## Land it

Diagnosis only, if the user asked "what's the permanent fix" and stopped
there: present the report, and do not open a PR unless they asked to land it.

If they asked to fix it:

1. Work in an isolated branch or git worktree, not a checkout another person
   or agent is using.
2. Open the PR with the project's normal process, and follow it to merged
   (the `wait-merge` skill helps). Do not invent a second merge loop.
3. Record friction you hit along the way where the project tracks such
   things, so the next person finds it.

If the change is larger than one atomic PR, land the producer-side slice that
makes the live signal unable to recur first, and track the remaining residue
as ordered follow-ups.

## Guardrails

- Do not restart a service you did not start.
- Do not treat a timeout or "too busy" error as "down" without checking.
- Do not chain `sleep` to wait.
- Do not skip the live original signal.
