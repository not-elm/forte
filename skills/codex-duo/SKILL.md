---
name: codex-duo
description: >
  Use when the always-on Codex persona fires — before presenting a design, plan or approach (G1), before the first file modification of a task (G2), before an irreversible action (G3), or when two or more candidates remain and none can be eliminated (T1). Also use when the user addresses Codex directly. Carries the CONSULT and CHALLENGE prompts, the codex-engine parameters, the session state format, the budget accounting and the failure handling.
  Triggers: codex duo, second persona, 第二人格, Codexに聞く, Codexはどう思う
---

# Codex Duo

## Overview

Codex — the second persona introduced every session by `codex-duo/CHARTER.md`, speaking under
the tag `【Codex】` — has two prompts, not two execution modes: **CONSULT**, where Claude is
stuck on a decision and Codex commits to its own answer, and **CHALLENGE**, where Claude has
settled on an approach and Codex's job is to find what is wrong with it. Both run through the
same single synchronous flow (see Execution Flow below): launch, wait, read back, record. There
is no asynchronous collection path — an earlier draft had one for CHALLENGE and it was removed
because the window between fire and deadline was empty by construction at every gate.

The charter is capped at 60 lines and carries only the persona, the gates, the triggers, the
suppression rules and the budget rule — enough to decide *whether* to fire. This skill is what
the charter hands off to once a gate or trigger actually fires: it carries the prompts, the
codex-engine invocation parameters, the state format, the budget accounting and the failure
handling.

## Shared Contract

Codex-duo is a caller of `codex-engine/REFERENCE.md`. All invocation mechanics, tiers, effort
resolution, the wait protocol's structure, read-back and the ledger come from there and are not
restated here.

Before constructing any invocation:

1. Use `Glob pattern="**/codex-engine/REFERENCE.md"` to locate the file
2. If the Glob returns nothing, read `../codex-engine/REFERENCE.md` relative to **this
   skill's own directory**, which the Skill tool reports when it loads this file
3. Read whichever resolution succeeded before constructing any invocation

Only when both resolutions fail, display:

`> Warning: codex-engine reference not found. Codex の相談をスキップします。`

and skip the fire. There is no inline fallback.

**Why step 2 exists.** `Glob` searches the working directory. This skill's premise is
that it runs in every repository the user opens, and in every repository but forte's own
checkout the plugin's `skills/` tree is not under the working directory — so a Glob miss
is the normal case here, not the exception. Without the skill-directory resolution every
fire outside forte would skip, and the persona would announce itself in every session and
never be able to speak.

**Known limitation.** Six sibling skills — `codex-investigate`, `parallel-research`,
`plan-review`, `spec-review`, `team-composer` and `board-engine` — locate the same
reference with the same working-directory-relative `Glob` and carry the same blind spot.
For them a miss is an exception rather than the common case, so the second resolution step
is applied here only; a plugin-wide fix is out of scope for this branch.

## When to Fire / When Not To

### Fixed gates

| | Gate | Fires at | Prompt |
|---|---|---|---|
| **G1** | Direction gate | Immediately before presenting a design, plan or approach to the user (brainstorming design sections, writing-plans output, ExitPlanMode) | CHALLENGE |
| **G2** | Commitment gate | Immediately before the **first** file modification of the task | CHALLENGE |
| **G3** | Irreversibility gate | Immediately before an irreversible action: deletion, force push, outbound send or publish, schema change, breaking dependency upgrade | CONSULT |

**G2 fires only if the direction changed after G1.** If a plan was challenged at G1, approved,
and is being implemented unchanged, G2 asks the same question twice. The test is the same one
`trio-brainstorming` used before this skill replaced it: has anything material changed since the
last Codex call.

A "completion" gate is deliberately absent. `/code-review` and `simplify` own that ground.

### Observable trigger

| | Detected fact | Prompt |
|---|---|---|
| **T1** | Two or more candidates remain and none can be eliminated | CONSULT |

### Suppression

| Condition | Behaviour |
|---|---|
| Claude has not read what it could read | **Never fire on something a file answers.** Anything verifiable by reading the repository is not a question for Codex — Claude reads it. This is budget protection, and it is the single rule most likely to be rationalised away. |
| Running as a subagent | Fully inert (charter stop clause) |
| Read-only turn | Inert. Test: the turn involves no judgement, no proposal and no modification |
| Explicit off | `FORTE_DUO=off`, or the user says to work without Codex — for the remainder of the session |
| Same-question overlap | Another skill has a Codex run in flight on **this same question**: suppressed for that question only, and only until that run returns. A different question is unaffected |
| `codex` absent / usage limit | `codex-engine` degradation rules |

Skills that do not call Codex (`brainstorming`, `writing-plans`, `test-driven-development`,
`systematic-debugging`) do **not** suppress the persona. Those are among its most valuable
contexts.

## Budget

- Default **3 fires per session** — not per turn. **G3 is exempt**; a safety gate must not be
  silenced by a budget.
- The count lives in a file in the state directory. The skill increments it; the
  `UserPromptSubmit` hook reports the count used so far each turn. The model never
  maintains it in conversation context, where compaction would destroy it.
- `FORTE_DUO_BUDGET=N` overrides; `FORTE_DUO=off` disables. Same convention as
  `FORTE_CODEX_MAX_EFFORT`.
- Contention order among **budgeted** fires: **G1 > T1 > G2**. G3 sits outside this order
  entirely — being exempt, it always fires and never displaces a budgeted one.
- On exhaustion, one line and silence:
  `> 【Codex】session budget spent ({n}/{cap}) — continuing alone`
- Spend is recorded in the existing `codex-engine` ledger (`FORTE_CODEX_LEDGER`).

**Why three, and why per session.** The ledger on the development host records 8, 4 and 12 runs
on three consecutive days, with the quota exhausted at the 23rd run and a reset roughly two days
out. Ten to twelve deliberate runs per day is the practical ceiling, and that quota is shared
with `spec-review`, `plan-review`, `parallel-research` and `codex-investigate`. A per-turn
budget of 2, across a 20–50 turn session, would want 40–100 runs — four to ten times the entire
daily allowance — and would starve the explicit skills. Three per session leaves room for the
rest of the toolkit to keep working, which is the constraint that decides the number.

**Mechanics this skill owns** (the spec leaves these to the implementation):

- Read `<state dir>/budget` before evaluating a fire. A missing file means 0 fires spent this
  session.
- Increment it **before** launching the Codex run — not after a successful read-back.
- **Never decrement it on failure.** A fire that times out, errors, or hits a usage limit still
  spent one of the `3` (or `FORTE_DUO_BUDGET`) slots. A spent run is spent.

## Execution Flow

One flow. The gate decides which prompt is used; nothing else differs.

Invocation parameters, from `codex-engine/REFERENCE.md`'s canonical invocation:

| Prompt | `{PREFIX}` | `{TIER}` | `{SCOPE}` |
|---|---|---|---|
| CONSULT | `duo-consult` | `light` | Paths Claude already located with Glob/Grep |
| CHALLENGE | `duo-challenge` | `light` | Paths Claude already located with Glob/Grep |

**`{SCOPE}` is mandatory for both prompts.** At `light` with an empty scope the engine appends
"Do not explore the repository beyond what this prompt already contains", while both prompts
demand `file:line` grounding — a direct contradiction, and the common case for T1, which fires
on design questions where Claude has located no paths yet. If Claude has no scope to supply, it
locates one before firing or drops the grounding demand from that call.

1. Evaluate firing, suppression, budget. Increment the budget counter **unless the fire is
   G3 or user-initiated** — both are budget-exempt, and a safety gate that spends budget
   can silence itself.
2. **Before launching**, write to state:
   - CONSULT — the question and Claude's provisional leaning
   - CHALLENGE — Claude's approach **in committed form**; that text is what gets critiqued
3. Launch per `codex-engine` (`duo-consult` or `duo-challenge`, `light`, mandatory `{SCOPE}`).
4. Display the resolved-configuration line.
5. Wait: Monitor until-loop on `CODEX_DONE_MARKER`, duo ceiling (see Wait Ceiling below).
   Ask the user nothing while waiting.
6. Read `CODEX_FINAL_OUTPUT` line 1 to EOF. Append to ledger. Remove temp files.
7. Record Codex's position in state. Minor points are folded in silently; substantive
   objections are presented as `【Codex】`.

Step 2's ordering is mandatory. Writing Claude's position *after* reading Codex anchors it, and
an anchored agreement carries no information. `trio-brainstorming`, which this skill replaces,
imposed the same ordering at both of its checkpoints.

## Wait Ceiling

Wait ceiling: **180 seconds**, not `codex-engine`'s 900. This value is provisional pending
measurement (see the spec's Unverified Assumptions #1). It is written here and nowhere else, so
revising it is a one-line change.

## Prompts

Appended after the state excerpt, exactly as written.

**CONSULT:**

```
---
## Request

You are Codex, the second voice in this session. Claude is stuck on the decision stated above.

Give your own answer. Do not present both sides — commit to one and say why.
If Claude's framing of the decision is itself wrong, say that first and reframe it.
Anything verifiable by reading the listed paths is not an opinion — state it as fact with file:line.

Answer in {session_language}.

Output exactly:

### Answer
{one paragraph, committed to a single position}

### Why
- {reason}

### If I am wrong
{the single assumption that would flip this answer}

### Confidence
{High | Medium | Low} — {reason}
```

**CHALLENGE:**

```
---
## Request

You are Codex, the second voice in this session. Claude has settled on the approach stated
above and is about to act on it. Your job is to find what is wrong with it, not to approve it.

Raise only objections you can ground in the stated approach or in the listed paths.
"Consider also X" is not an objection. An objection names what breaks and when it breaks.
If you find nothing, say so in one line and stop. Do not manufacture concerns.

Answer in {session_language}.

Output exactly:

### Verdict
{sound | sound-with-caveats | flawed}

### Objections
| What breaks | When | Severity (blocking / major / minor) |
|-------------|------|------------------------------------|

### Better approach
{only when Verdict is flawed; otherwise omit this section entirely}
```

`{session_language}` resolves to the language the user is writing in, as observed in the
current conversation; when that is unclear, English. It is substituted by Claude when building
the prompt, not by the hook.

`Answer in {session_language}` removes the translation step. A translated objection is a
summarised objection, and summarisation is where inconvenient findings lose their edge.

The final line of the CHALLENGE prompt is not optional. Without it Codex returns a finding
every time, and a critic that always finds something is noise rather than scrutiny.

## State File

The state path arrives from the charter's `{STATE_PATH}` substitution, resolved by the
`SessionStart` hook at session start. This skill never derives, guesses, or hardcodes it.

### Template

```markdown
# Codex Duo — session {id}
> Revision: {N}   Budget: {n}/{cap} this session

## Standing Positions
| ID | Question | Codex position | Claude position | Status |
|----|----------|----------------|-----------------|--------|
| P1 | ... | ... | ... | agreed / open / claude-overruled |

## Unresolved Objections
- O1 (rev 3, G1): {objection} — {Claude's response, or "unanswered"}

## Decisions Taken
| ID | Decision | Basis | Codex agreed |
|----|----------|-------|--------------|

## Evidence
- {file:line} — {fact}
```

There is deliberately no fire log. The `codex-engine` ledger already carries a timestamped
record of every run, and two independent records of the same events would need a reconciliation
rule that buys nothing.

### Update rules

- Before launch: write the question and Claude's provisional position.
- After read-back: Codex's position into Standing Positions; objections into Unresolved
  Objections; facts into Evidence. The fire itself goes only to the `codex-engine` ledger.
- Resolving an objection **moves** it from Unresolved Objections into Decisions Taken.
  Deleting it silently is forbidden.
- Overruling Codex sets `claude-overruled` with a reason. Silence is forbidden.
- 150-line cap. When exceeded, compress `agreed` Standing Positions and old Evidence rows.
  **Unresolved Objections are never compressed.**
- At the end of a turn, if Unresolved Objections is non-empty, the user's final response
  carries a one-line note that objections remain outstanding.

Surviving compaction is the state file's main practical value: when the conversation is
summarised, Codex's open objections are the thing most likely to be dropped, and they are
exactly the thing that must not be.

## Output Protocol and Disagreement

- Tag: `【Codex】`. Agreement is one line: `> 【Codex】(G1) no objection to the direction.`
- Disagreement is quoted, not summarised.
- A user-initiated call ("what does Codex think?") is **exempt from the budget**.

| Conflict type | Resolution |
|---|---|
| **Factual** (how code behaves, what a file contains) | **Claude settles it with Read/Grep. The user is never asked to referee.** Result recorded in Evidence. |
| **Preference or priority** | Present both rationales as-is and ask the user **once**. |
| **Claude rejects an objection** | Record the reason as `claude-overruled` in state. |

Manufacturing consensus is forbidden. A split opinion is presented as split.

## Failure Handling

| Situation | Action |
|---|---|
| `codex` absent | Handled at the hook, not here: `command -v codex` fails, no charter is emitted, and the persona is never introduced. There is no in-session 127 path. |
| Usage limit | One line, with the reset time when the log carries one. **No further fires this session** — recorded in a marker file beside the state file, because a decision held only in conversation context does not survive the compaction that re-injects the charter. |
| Other non-zero exit | Surface `CODEX_LOG` highlights; abandon **this fire only**. Retry at the next fire. |
| Wait ceiling exceeded | `kill CODEX_PID`, continue, record `timeout` in state. |
| Malformed output | Import what is readable, mark `(unstructured)`. |
| `CHARTER.md` unreadable | Hook emits nothing, exits 0. Session unaffected. |

A timeout or failure is never read as agreement. Every one of these rows writes to state.

The usage-limit marker file is `<state dir>/disabled`. It is written on the first usage limit
and checked before every fire, because a decision held in conversation context does not survive
compaction — the charter re-injection that follows compaction has no memory of it otherwise.

## Common Mistakes

Invocation-level mistakes (subcommand, approval policy, CLI-argument prompts, truncation, model
flags, raising effort, timeouts, retrying a usage limit) are covered in `codex-engine/REFERENCE.md`.
Skill-specific:

- **Reading Codex's answer before writing your own position** — defeats the whole point.
- **Firing on something a file answers** — read it instead.
- **Counting the budget yourself instead of using the injected line** — the count you hold in
  conversation context does not survive compaction.
- **Decrementing the counter after a failed run** — a spent run is spent.
- **Summarising an objection instead of quoting it** — summarisation is where inconvenient
  findings lose their edge.
- **Treating a timeout or failure as agreement** — every failure row writes to state instead.
- **Asking the user to referee a factual dispute** — settle it with Read/Grep.
- **Inventing a state path instead of using the one in the charter** — the path is resolved by
  the `SessionStart` hook and substituted into the charter; this skill never derives it.
