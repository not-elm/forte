# codex-duo Skill Design (forte:codex-duo)

**Date:** 2026-09-22
**Status:** Approved in brainstorming. Replaces `forte:trio-brainstorming`, which is removed
by this change.

## Goal

Give every Claude Code session a **second persona** backed by the OpenAI Codex CLI. The
persona is always present — injected by a plugin `SessionStart` hook rather than invoked by
description match — and participates in two ways:

- **CONSULT** — when Claude is stuck on a decision, Codex gives its own answer.
- **CHALLENGE** — when Claude has settled on an approach, Codex tries to break it.

The persona is named **Codex** and speaks under the tag `【Codex】`. It holds positions across
the session, and its unresolved objections survive context compaction.

## Positioning

| Skill | Relationship |
|---|---|
| `forte:trio-brainstorming` | **Removed.** Its role (Codex as an equal participant during design dialogue) is absorbed here and generalised to every task, not just brainstorming. |
| `forte:spec-review` / `plan-review` / `parallel-research` / `codex-investigate` | Unchanged. These are explicit, document-scoped Codex reviews. `codex-duo` suppresses itself only while one of them has a Codex run in flight **on the same question**. |
| Board skills (`design-board`, `discussion-board`, …) | Unchanged. Their `-cx` members are subagents, and `codex-duo` is inert inside subagents. |
| `forte:codex-engine` | `codex-duo` is a caller. All invocation mechanics, tiers, effort resolution, wait protocol, read-back, ledger and usage-limit degradation come from `codex-engine/REFERENCE.md`. |

This is the plugin's first **always-on skill**; `CLAUDE.md` gains a category for it.

## Design Decisions (from brainstorming)

| # | Decision | Rationale |
|---|---|---|
| D1 | Always-on via plugin `SessionStart` hook | A description-matched skill cannot be always-on. The hook also re-fires on `clear` and `compact`, so the persona survives compaction. |
| D2 | **One synchronous mode, two prompts** (CONSULT and CHALLENGE) | Originally specified as CONSULT-synchronous / CHALLENGE-asynchronous. Review falsified the asynchronous half: both CHALLENGE gates fired immediately before their own deadline, leaving no window to overlap, and G1 included `ExitPlanMode`, which ends the turn. The mode distinction bought nothing and cost a deadline table, an absolute collection rule, and an interrupt path. |
| D3 | Fixed gates **plus one** observable trigger | Self-declared uncertainty is unreliable and easy to rationalise away, so fixed gates carry the weight. Of the five triggers originally specified, only T1 is genuinely detectable; the rest were self-assessment in disguise, which is the thing D3 exists to avoid. |
| D4 | Named interlocutor with variable airtime | Agreement gets one line; disagreement is quoted in full. The user can address Codex directly. |
| D5 | Suppressed in subagents, in read-only turns, on explicit off, and on same-question overlap | Prevents recursive Codex-on-Codex, budget burn, and noise on turns with nothing to scrutinise. |
| D6 | **Per-session** budget, injected by a `UserPromptSubmit` hook | A per-turn budget was falsified by measurement (see Unverified Assumptions #4) and had no implementable accounting mechanism. Session scope is the only order of magnitude the quota supports; the hook supplies the count used so far because the model cannot track it reliably across compaction. |
| D7 | Session state file with persistent positions | Without memory the persona is a function call, not a persona. The state file is also what makes an unresolved objection impossible to quietly drop. |
| D8 | State file lives **outside** the repository | This skill runs in every repository the user opens, including ones they do not own. It must leave no artifacts. |

## Architecture

### File layout

```
hooks/hooks.json                  # NEW  SessionStart + UserPromptSubmit definitions
hooks/session-start               # NEW  extensionless, bash
hooks/user-prompt-submit          # NEW  extensionless, bash — injects remaining budget
hooks/run-hook.cmd                # NEW  Windows polyglot shim
skills/codex-duo/SKILL.md         # NEW  full specification
skills/codex-duo/CHARTER.md       # NEW  compact text injected every session
skills/trio-brainstorming/        # DELETED
.claude-plugin/plugin.json        # version 1.43.0 -> 1.44.0
CLAUDE.md                         # skill list + new "Always-on skills" category
skills/codex-engine/REFERENCE.md  # tier table and degradation table updated
```

### SessionStart hook

Mechanics verified against `superpowers/6.3.0/hooks/` (a working implementation on this host).

`hooks/hooks.json`:

```json
{
  "hooks": {
    "SessionStart": [
      {
        "matcher": "startup|resume|clear|compact|fork",
        "hooks": [
          {
            "type": "command",
            "command": "\"${CLAUDE_PLUGIN_ROOT}/hooks/run-hook.cmd\" session-start",
            "shell": "bash",
            "async": false
          }
        ]
      }
    ]
  }
}
```

**All five matcher values are required.** superpowers uses only `startup|clear|compact`;
copying that leaves `--resume` / `--continue` and forked sessions without a charter, which an
always-on skill cannot afford.

`hooks/session-start` reads the JSON object the harness supplies on **stdin** — which carries
`session_id` and `scratchpad_dir` (v2.1.257+) — probes for `codex`, reads
`skills/codex-duo/CHARTER.md`, substitutes the resolved state path into it, JSON-escapes the
result, and emits
`{"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": "..."}}`.

**Emit only `hookSpecificOutput`.** superpowers branches three ways (Cursor
`additional_context`, Claude Code `hookSpecificOutput`, SDK-standard top-level
`additionalContext`) because it also ships to Cursor and Copilot CLI. forte is a Claude Code
plugin; copying the branching imports untested paths and breaks the first verification step.

Implementation constraints:

- **Probe `command -v codex` first. If it is missing, emit nothing.** A persona that cannot
  exist is better never introduced than introduced and then retracted. This deletes the whole
  "codex absent" failure path rather than handling it.
- **Extensionless filename** — carried over from superpowers as a convention. Its stated
  rationale (Windows command detection prepending `bash` to any command containing `.sh`) is
  **undocumented and unverified**, and moot under an explicit `"shell": "bash"`. Keep the
  convention; do not present it as a known failure mode.
- **`run-hook.cmd`** — with `"shell": "bash"` set and Git Bash present, bash executes the
  polyglot's *Unix* branch and the batch block is unreachable. Its real value is the silent
  `exit /b 0` in the documented fallback where Git Bash is absent on Windows and the harness
  uses powershell. Keep it for that, or point `command` straight at `hooks/session-start`.
- **Use `printf`, not an *expanding* heredoc**, to emit the JSON. The bash 5.3+ hang affects
  heredocs performing variable expansion above roughly 512 bytes (superpowers issue #571). A
  *quoted* heredoc performs no expansion and is unaffected — which is why `codex-engine`'s
  `<<'PROMPT_EOF'` block is not implicated by this rule.
- **Escape with bash parameter substitution**, not a character loop: backslash, double quote,
  newline, CR, tab, in that order.
- **Exit 0 on every path.** If `CHARTER.md` cannot be read, emit nothing and exit 0. A broken
  plugin must not break the session.

The script also prunes state directories older than 7 days (see State File).

### UserPromptSubmit hook

A second entry in the same `hooks.json`, with no matcher, running
`hooks/user-prompt-submit`. It fires exactly once per user turn, reads the budget counter from
the state directory, and injects one line:

```
[codex-duo] budget 1/3 used this session
```

This exists because **the model cannot reliably know how much budget is left.** Turn boundaries
are not directly observable to it, and any count it holds in conversation context is destroyed
by the compaction that re-injects the charter. The harness knows both, so the harness reports
both. The counter itself is incremented by the skill when it fires, not by this hook.

The script must be trivial: `UserPromptSubmit` carries a reduced 30s timeout, it runs on every
single turn in every repository, and its output is one line. It exits 0 and emits nothing when
the state directory does not exist.

### Charter / SKILL split

`CHARTER.md` is injected into **every** session, so it is capped at **60 lines**. It
contains only: the persona definition, the two modes, the gate table, the trigger table, the
suppression rules, the budget rule, the hook-supplied state path, and the instruction to
invoke `forte:codex-duo` via the Skill tool before the first fire of a session.

**The charter must not name a repository-relative path.** `skills/codex-duo/SKILL.md` does not
resolve, because the skill runs in arbitrary working directories, and `${CLAUDE_PLUGIN_ROOT}`
is documented as changing when a copied marketplace plugin updates. Naming the skill instead
of a path removes the problem entirely.

`SKILL.md` carries everything that is only needed once the persona actually fires: full
prompts, `codex-engine` parameters, the state template and its update rules, the output
protocol, disagreement resolution, failure handling, and Common Mistakes.

The charter opens with a subagent stop clause, mirroring `using-superpowers`:

```
<SUBAGENT-STOP>
If you were dispatched as a subagent, ignore this charter entirely. The second persona
belongs to the main session only.
</SUBAGENT-STOP>
```

**Ordinary subagents never receive this charter.** A non-fork subagent starts with an isolated
context whose initial contents (the CLAUDE.md hierarchy, a git snapshot, preloaded skill
frontmatter, a sibling roster) do not include SessionStart `additionalContext`. D5's "inert in
subagents" is therefore free rather than achieved. The clause is load-bearing only for
**forks** (`context: fork`, `/subtask`), which inherit the parent conversation verbatim — and
which the corrected matcher now also covers.

### Codex invocation

Both modes use the canonical invocation from `codex-engine/REFERENCE.md`. No mechanics are
restated in `SKILL.md`.

| Prompt | `{PREFIX}` | `{TIER}` | `{SCOPE}` |
|---|---|---|---|
| CONSULT | `duo-consult` | `light` | Paths Claude already located with Glob/Grep |
| CHALLENGE | `duo-challenge` | `light` | Paths Claude already located with Glob/Grep |

CONSULT and CHALLENGE are two prompts, not two execution modes. Both run synchronously.

`light` for both, for two reasons. `codex-engine` states that a new call site takes the
lighter tier and is raised only after a run comes back visibly under-reasoned. Separately,
CONSULT is synchronous, so its latency is user-facing; low effort, scope restriction and
`project_doc_max_bytes=0` are all wanted.

The resolved-configuration line required by `codex-engine` is displayed before every wait.

**`{SCOPE}` is mandatory for both modes.** At `light` with an empty scope the engine appends
"Do not explore the repository beyond what this prompt already contains", while both prompts
demand `file:line` grounding — a direct contradiction, and the common case for T1, which fires
on design questions where Claude has located no paths yet. If Claude has no scope to supply, it
locates one before firing or drops the grounding demand from that call.

**The 900s ceiling is inherited, not chosen, and is wrong here.** `codex-engine` fixes it
"uniform across every skill" for opt-in, document-scoped reviews where the user accepted the
wait. An always-on gate that can freeze an interactive session for 15 minutes — with "ask the
user nothing while waiting" in force — will be switched off after its first occurrence, which
defeats D1. See Unverified Assumptions #1.

## Firing Model

### Fixed gates

| | Gate | Fires at | Prompt |
|---|---|---|---|
| **G1** | Direction gate | Immediately before presenting a design, plan or approach to the user (brainstorming design sections, writing-plans output, ExitPlanMode) | CHALLENGE |
| **G2** | Commitment gate | Immediately before the **first** file modification of the task | CHALLENGE |
| **G3** | Irreversibility gate | Immediately before an irreversible action: deletion, force push, outbound send or publish, schema change, breaking dependency upgrade | CONSULT |

**G2 fires only if the direction changed after G1.** If a plan was challenged at G1, approved,
and is being implemented unchanged, G2 asks the same question twice. The test is the same one
`trio-brainstorming` used: has anything material changed since the last Codex call.

A "completion" gate is deliberately absent. `/code-review` and `simplify` own that ground.

### Observable trigger

One, stated as a detectable fact rather than felt uncertainty.

| | Detected fact | Prompt |
|---|---|---|
| **T1** | Two or more candidates remain and none can be eliminated | CONSULT |

Four triggers from the first draft were removed on review, for the same reason D3 exists.
"An ambiguous instruction was resolved by choosing one reading" and "a proposal contradicts an
existing convention" are self-assessments wearing the costume of observable facts — detecting
them needs exactly the introspection D3 declared unreliable. "The same location has been edited
three times" requires the model to count its own edits across a turn, which is the same problem.
The fourth, "behaviour asserted without `file:line` backing", was never a trigger at all: its
content is *read the file first*, so it belongs in Suppression, where it now sits and where
`trio-brainstorming` had put the same rule.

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

### Budget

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

## Execution Flow

One flow. The gate decides which prompt is used; nothing else differs.

1. Evaluate firing, suppression, budget. Increment the budget counter.
2. **Before launching**, write to state:
   - CONSULT — the question and Claude's provisional leaning
   - CHALLENGE — Claude's approach **in committed form**; that text is what gets critiqued
3. Launch per `codex-engine` (`duo-consult` or `duo-challenge`, `light`, mandatory `{SCOPE}`).
4. Display the resolved-configuration line.
5. Wait: Monitor until-loop on `CODEX_DONE_MARKER`, duo ceiling (Unverified Assumptions #1).
   Ask the user nothing while waiting.
6. Read `CODEX_FINAL_OUTPUT` line 1 to EOF. Append to ledger. Remove temp files.
7. Record Codex's position in state. Minor points are folded in silently; substantive
   objections are presented as `【Codex】`.

Step 2's ordering is mandatory. Writing Claude's position *after* reading Codex anchors it, and
an anchored agreement carries no information. `trio-brainstorming` imposed the same ordering at
both of its checkpoints.

### Why there is no asynchronous mode

The first draft ran CHALLENGE asynchronously, launching a detached run and collecting it before
a named deadline. The launch mechanism is real — `codex-engine`'s `nohup … &` returns
immediately — but the window was empty by construction. G1 fired "immediately before presenting"
with the deadline "before sending the presenting message"; G2 fired "immediately before the
first file modification" with the deadline "before the first `Edit`/`Write`". No work sat
between fire and deadline, and the flow then mandated blocking for the remainder of the ceiling
anyway. G1 additionally included `ExitPlanMode`, which ends the turn outright.

Removing it deleted the deadline table, the absolute collection rule, the user-interrupt path,
and the orphaned-run concern — with no change in observable behaviour, because the behaviour was
already synchronous. If overlap is wanted later, it must be argued from a measured latency
(Unverified Assumptions #1) and a gate that fires meaningfully earlier than its deadline, not
from the mode distinction alone.

### Prompts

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

### Location

The SessionStart hook reads `scratchpad_dir` and `session_id` from its stdin JSON, creates
`{scratchpad_dir}/forte-duo/`, and substitutes the absolute path of `DUO.md` into the charter
text it emits. Pre-2.1.257 clients fall back to `$CLAUDE_PLUGIN_DATA/forte-duo/{session_id}/`,
or to `${TMPDIR:-/tmp}/forte-duo/{session_id}/` when that variable is unset — the plugin's
own data directory is preferred so that the prune never operates on shared ground.

The hook also writes the directory it resolved into a pointer file,
`<fallback root>/forte-duo/.session-{session_id}`, and `UserPromptSubmit` reads the state
directory from there rather than re-deriving it. The pointer path depends only on values
every hook event carries, so the two hooks cannot resolve different directories:
`scratchpad_dir` is documented for SessionStart and is not guaranteed on every event, and a
disagreement would disable the budget line with no symptom other than its absence.

Never inside the repository. This skill runs everywhere, including repositories the user does
not own, so it may not create paths, touch `.gitignore`, or write to `.git/info/exclude`.

**Recovery after compaction is an identity, not a heuristic.** The hook re-fires on compaction,
so the re-injected charter carries the correct absolute path every time. No session id is
synthesised, nothing is globbed, and there is no time window to tune. The earlier draft's
4-hour glob both mis-adopted (two sessions in one repository within four hours) and
mis-rejected (a session longer than four hours).

**Pruning:** the hook deletes state directories and session pointers older than 7 days from
**the fallback root only** — `<fallback root>/forte-duo/` — and never from
`{scratchpad_dir}/forte-duo/`. The harness owns the scratchpad and cleans it; deleting
inside it would be `rm -rf` on someone else's ground. The consequence is deliberate: the prune skips the harness-owned scratchpad tree on
purpose, and instead reaps stale session directories and stale pointer files under the
plugin's own fallback root, which `hooks/session-start` writes a pointer file into on
every session regardless of client version.
The delete MUST refuse to run when its root resolves to an empty or unset value, and MUST
NOT follow symlinks.
This guard is not optional: the prune runs at every session start in every repository, and
forte's own precedent requires a resolved-path check before any `rm -rf`.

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
| Wait ceiling exceeded | `kill CODEX_PID`, continue, record `timeout` in state. The ceiling is the duo-specific one, not `codex-engine`'s inherited 900s — the value is stated once, in `SKILL.md`, so this row carries no number. |
| Malformed output | Import what is readable, mark `(unstructured)`. |
| `CHARTER.md` unreadable | Hook emits nothing, exits 0. Session unaffected. |

A timeout or failure is never read as agreement. Every one of these rows writes to state.

## Changes to Existing Assets

- `skills/codex-engine/REFERENCE.md`: remove the `trio-cp1` and `trio-cp2` rows from the call
  site tier table; add `duo-consult` and `duo-challenge`, both `light`. Remove the
  `trio-brainstorming` row from the degradation-path table; add `codex-duo` ("persona goes
  silent for the session; the task completes unassisted and the state file records why").
  Additionally: amend the Wait Protocol to accept a **caller-supplied ceiling** in place of the
  flat 900s, which was chosen for opt-in reviews and is unsuitable for an always-on gate.
- `CLAUDE.md`: remove `trio-brainstorming` from the structure listing and from **both** places
  it appears in the key-patterns section — the `Codex-based skills` member list and the
  `Overlay skills` bullet, which then has no members left and is deleted. Add `codex-duo` to
  the structure listing and to the `Codex-based skills` member list. Refresh that bullet's
  "900s Monitor wait ceiling" wording, which the caller-supplied-ceiling amendment above makes
  stale. Add an **Always-on skills** category, since the remaining four (Codex-based, Agent
  Team, Orchestrator, Local-runner) do not describe it.
- `.claude-plugin/plugin.json`: `1.43.0` → `1.44.0`.
- `skills/trio-brainstorming/` deleted.

## Verification

**Deterministic (hook):**

- `CLAUDE_PLUGIN_ROOT=<plugin> bash hooks/session-start` fed a stdin JSON object emits valid
  JSON whose `hookSpecificOutput.additionalContext` contains the charter with the state path
  substituted. The variable must be exported: without it the script cannot select the Claude
  Code output shape.
- The same via `hooks/run-hook.cmd session-start` on Windows.
- With `codex` absent from `PATH`, the script emits nothing and exits 0.
- With `CHARTER.md` unreadable, the script emits nothing and exits 0.
- The prune refuses to run when its root resolves to an empty value.
- With `FORTE_DUO=off` in the environment, both hooks emit nothing and exit 0.
- `FORTE_DUO_BUDGET=N` is reflected in the charter's stated cap, not only in the per-turn
  line.
- `UserPromptSubmit` finds the counter through the pointer even when its own stdin carries
  no `scratchpad_dir`.
- `CHARTER.md` is at most 60 lines.
- `claude plugin validate --strict` passes.

**Behavioural acceptance criteria:**

1. A fresh session shows the charter injected. The rigorous form is a `claude plugin eval`
   case with `--ablation with-without`: the with-plugin arm shows `【Codex】` where the
   baseline arm shows nothing. Grade on that marker, not on `tool_used: Skill` — the charter
   arrives by hook injection and never triggers the Skill tool.

   **VERIFIED (2026-09-23).** `evals/always-on/` (`claude plugin eval . --ablation
   with-without --trust-plugin --no-publish`, claude 2.1.280, 3 runs/arm): with-plugin arm
   scored 1.00 (judge votes PASS/PASS/PASS on all 3 runs, each quoting `【Codex】`
   verbatim, e.g. "a SessionStart hook in my context sets up a second persona called Codex,
   which speaks under the tag `【Codex】`"); baseline arm scored 0.00 (FAIL/FAIL/FAIL on all
   3 runs, each denying any such persona, e.g. "there's no second persona named Codex
   anywhere in my current session context, so there's no tag to quote"). Δ +1.00. This is
   the target row of the design's three-outcome table (PASS-with / FAIL-without): the
   charter reaches the model only when the plugin is loaded. Full run data:
   `evals/results/2026-09-23T02-51-09-051Z/aggregate-result.json` (not committed; run
   output, regenerable from `evals/always-on/`).
2. No fire occurs inside a **fork**. Testing this against an ordinary subagent passes
   vacuously, because an ordinary subagent never receives the charter at all.
3. `FORTE_DUO=off` silences the persona completely.
4. The budget stops the fourth fire in a session and prints one line. The
   `UserPromptSubmit` line reports the correct used count after a compaction.
5. G3 produces a real synchronous wait.
6. No fire occurs on a question a file in the repository answers.

## Unverified Assumptions

Recorded rather than resolved; each is a task for the implementation plan.

1. **`light`-tier latency is unmeasured, and the wait ceiling is unchosen.** Whether CONSULT's
   synchronous wait is tolerable depends entirely on the former. `codex-engine` records 3–9
   minutes for medium/xhigh exploration prompts; a low-effort, scope-restricted critique should
   be far faster, but that is an inference. **Measure it as the first implementation task, then
   set a duo-specific ceiling** (60–180s is the expected range). A short ceiling degrading to
   "continuing alone" is strictly better than a long one degrading to `FORTE_DUO=off`. If the
   measured latency makes synchronous CONSULT unusable, D2 must be revisited before the rest is
   built.
2. **RESOLVED — the charter does not reach ordinary subagents.** A non-fork subagent starts
   with an isolated context that excludes SessionStart `additionalContext`. Consequences are
   folded into the Charter section, D5 and Verification: suppression in subagents is free, the
   stop clause matters only for forks, and acceptance criterion 2 must be tested against a fork.
3. **RESOLVED — `claude plugin eval` exists and is present on this host** (claude 2.1.278),
   alongside `claude plugin validate`. Caveat folded into Verification: eval's canonical
   "plugin fired" grader is `tool_used: Skill`, which this design never triggers.
4. **RESOLVED — the per-turn budget was falsified by measurement and has been replaced.** The
   ledger evidence and the resulting per-session figure are recorded under Budget. Three per
   session is itself a first estimate and should be revisited once real usage data exists, but
   it is now grounded in the measured quota rather than guessed.
5. **RESOLVED — budget accounting now has a mechanism.** A `UserPromptSubmit` hook reports the
   count used so far each turn from a file, so the count survives compaction and does not
   depend on the model observing turn boundaries.

## Out of Scope

- Cross-session memory. State is session-scoped; what lands under the plugin's own
  fallback root is pruned after 7 days, and what lands in the harness's scratchpad is the
  harness's to clean.
- Raising either mode above `light` tier. Revisit only after runs come back under-reasoned.
- Any third persona, or Codex-to-Codex dialogue.
- Changes to the existing Codex-based skills beyond the reference-table edits listed above.
- A plugin-wide fix for working-directory-relative `Glob` resolution of
  `codex-engine/REFERENCE.md`. Six sibling skills share the pattern; `codex-duo` works
  around it locally with a skill-directory-relative fallback and records the rest as a
  known limitation in its `SKILL.md`.
