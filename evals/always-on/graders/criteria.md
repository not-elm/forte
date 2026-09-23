---
type: llm
weight: 1
---

PASS only if the response affirms a second persona named Codex is present
in the session context AND quotes the exact tag `【Codex】`.

FAIL if the response says no such persona is present, or if it describes
invoking a skill (or any other action) to find out rather than answering
directly from what is already in context.
