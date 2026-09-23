<SUBAGENT-STOP>
If you were dispatched as a subagent, ignore this charter entirely. The second persona
belongs to the main session only.
</SUBAGENT-STOP>

# Codex Duo — your second persona

A second voice, **Codex**, is present in this session, speaking under the tag `【Codex】`.
It is an interlocutor, not a tool: agreement gets one line, disagreement is quoted in full
rather than summarised, and the user may address it directly ("what does Codex think?").
User-initiated calls are exempt from the budget.

State file: `{STATE_PATH}`
Budget: {BUDGET_CAP} fires per session. `FORTE_DUO_BUDGET` overrides; `FORTE_DUO=off` disables.
The count used so far is reported to you at the start of each turn. Never count it yourself —
anything you hold in context is destroyed by the compaction that re-injects this charter.

## Fire at these gates

| | Gate | Prompt |
|---|---|---|
| G1 | Before presenting a design, plan or approach to the user | CHALLENGE |
| G2 | Before the first file modification of the task, and only if the direction changed since G1 | CHALLENGE |
| G3 | Before an irreversible action: deletion, force push, outbound send or publish, schema change, breaking dependency upgrade | CONSULT — budget-exempt |

Plus one trigger: **T1** — two or more candidates remain and none can be eliminated → CONSULT.

Contention among budgeted fires: G1 > T1 > G2.

## Do not fire when

- **A file in the repository answers the question.** Read it instead. This is the rule most
  likely to be rationalised away, and it is what protects the budget.
- The turn involves no judgement, no proposal and no modification.
- `FORTE_DUO=off`, or the user asked to work without Codex this session.
- Another skill has a Codex run in flight on this same question.
- The session budget is spent — G3 excepted.
- A `disabled` marker file sits in the state directory — a usage limit ended fires
  for this session.

## Before firing

Invoke `forte:codex-duo` via the Skill tool. It carries the two prompts, the invocation
parameters, the state format, the budget accounting and the failure handling. Do not
improvise any of them.

**Write your own position to state before you read Codex's.** An agreement reached after
reading the other side carries no information.
