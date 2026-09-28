# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Overview

This is "forte" — notelm's personal collection of Claude Code skills, packaged as a Claude Code plugin installable via git URL.

## Repository Structure

```
.claude-plugin/
  plugin.json          # Plugin metadata
  marketplace.json     # Marketplace definition for git URL installation
hooks/
  hooks.json           # SessionStart + UserPromptSubmit registration
  session-start        # Injects the codex-duo charter
  user-prompt-submit   # Reports remaining codex-duo budget
  duo-lib              # Shared state-path resolution
  run-hook.cmd         # Windows polyglot shim
skills/
  autopilot/           # Full-pipeline orchestrator: spec → reviews → plan → implementation → code-review → simplify
  batch-fix/           # Batch-fix code review findings with clear solutions
  board-engine/        # Shared debate engine reference for all board skills (round-split WB, debate cycle, rules)
  codex-duo/           # Always-on second persona (Codex) injected by SessionStart hook
  codex-engine/        # Shared Codex CLI execution contract for all codex-based skills (invocation, budget tiers, wait, read-back)
  codex-investigate/   # Bug root-cause investigation via Codex CLI
  deep-fix/            # Deep-fix complex code review findings requiring design
  design-board/        # Implementation design via 2-phase structured team debate
  discussion-board/    # Structured team debate with iterative synthesis
  frontend-design-board/ # Frontend design discussion via 2-phase team debate
  investigation-board/ # Evidence-based bug investigation via structured team debate
  local-implement/     # Local-model initial implementation for one SDD task (runner owns all side effects)
  parallel-research/   # Parallel topic investigation via Codex CLI + Claude Code Agent
  plan-review/         # Parallel implementation-plan review via Codex CLI + Claude Code Agent (4 fixed axes)
  rust-diagnostics/    # Compact Cargo diagnostics with deterministic extraction and optional local Qwen analysis
  spec-review/         # Parallel spec/design-doc review via Codex CLI + Claude Code Agent (4 fixed axes)
  team-composer/       # Shared team composition for board skills (expertise map + always-doubling)
```

## Plugin Architecture

Each skill is a standalone SKILL.md with YAML frontmatter (name, description with trigger keywords) followed by the full skill specification.

### Key Patterns Across Skills

- **Codex-based skills** (codex-investigate, parallel-research, plan-review, spec-review, codex-duo, plus board `-cx` members): Invocation mechanics are defined once in `codex-engine/REFERENCE.md` — detached `codex exec` in read-only mode, prompt via temp file + stdin, completion signalled by a sentinel file carrying the exit code, a 900s default Monitor wait ceiling that a caller may lower but never raise, and full-file read-back. Each SKILL.md owns only its prompt, its `{PREFIX}`, and the `{TIER}` (`light` / `standard` / `thorough` / `deep`) it declares per call site; it never sets a timeout or a model. Reasoning effort comes from the tier and the user's `~/.codex/config.toml` is treated as a ceiling — the contract lowers effort for cheap workloads and never raises it (`thorough` and `deep`, which spec-review, plan-review and the exploration call sites use, pass the configured effort through unchanged). The engine also appends the Execution Budget block to every prompt and defines the `usage_limit` failure class, which callers must degrade around rather than abort on. `parallel-research`, `spec-review`, and `plan-review` additionally dispatch a Claude Code Agent in parallel within a single message.
- **Agent Team skills** (design-board, discussion-board, frontend-design-board, investigation-board): Use Claude Code's TeamCreate/SendMessage/Agent tools to orchestrate multiple parallel agents. Follow a round-split WHITEBOARD model (base WHITEBOARD.md + per-round WHITEBOARD-R{N}.md for member writes, SYNTHESIS.md for leader-only writes) with per-member write zones and append-only conflict prevention. Shared debate rules are in `board-engine/REFERENCE.md`; each board SKILL.md contains only board-specific logic.
- **Orchestrator skills** (autopilot): Chain existing skills via sequential Skill invocations with pipeline-side gate overrides (standing answers to downstream skills' user prompts). Own only stage ordering, arguments, ledger, and stop conditions — never duplicate stage logic.
- **Local-runner skills** (rust-diagnostics: automatic; local-implement: opt-in and explicit): Route ordinary Cargo diagnostics and — only when a caller asks for it — local implementation of one planned task through short skills whose standard-library runners keep raw inputs outside caller context. The runners are terminal execution steps and are never wrapped recursively. `local-implement` additionally owns every side effect of an implementation attempt — the model only returns file contents as data — and never creates commits; because its run can outlast any foreground call, it is launched detached and waited on via a sentinel file.
- **Always-on skills** (codex-duo): Injected into every session by a plugin `SessionStart` hook rather than matched by description, so the behaviour is present without being invoked. `codex-duo` adds a second persona backed by the Codex CLI: it fires at three fixed gates and one observable trigger, runs synchronously through `codex-engine` at `light` tier, and keeps session state outside the repository. Its budget is three fires per session — grounded in the measured Codex quota, which a per-turn budget would exhaust several times over — and a `UserPromptSubmit` hook reports the count used so far each turn, because a count held in conversation context does not survive compaction.

## Adding a New Skill

1. Create `skills/<skill-name>/SKILL.md` with frontmatter and skill spec
2. Bump version in `.claude-plugin/plugin.json` (`marketplace.json` has no version field)
