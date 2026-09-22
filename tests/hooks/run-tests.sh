#!/usr/bin/env bash
# Deterministic tests for forte hook scripts.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PASS=0
FAIL=0

ok()   { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
check(){ if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected [$3], got [$2])"; fi; }
contains(){ case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (missing [$3])" ;; esac; }

echo "== charter =="
CHARTER="${REPO_ROOT}/skills/codex-duo/CHARTER.md"
if [ -r "$CHARTER" ]; then ok "charter exists"; else bad "charter exists"; fi
LINES=$(wc -l < "$CHARTER" 2>/dev/null || echo 9999)
if [ "$LINES" -le 60 ]; then ok "charter <= 60 lines (is $LINES)"; else bad "charter <= 60 lines (is $LINES)"; fi
BODY=$(cat "$CHARTER" 2>/dev/null || true)
contains "charter has SUBAGENT-STOP" "$BODY" "<SUBAGENT-STOP>"
contains "charter has state placeholder" "$BODY" "{STATE_PATH}"
contains "charter has gates section" "$BODY" "## Fire at these gates"
contains "charter has suppression section" "$BODY" "## Do not fire when"
contains "charter has handoff section" "$BODY" "## Before firing"
contains "charter names the skill" "$BODY" "forte:codex-duo"
case "$BODY" in *"skills/codex-duo/SKILL.md"*) bad "charter must not name a repo-relative path" ;; *) ok "charter has no repo-relative path" ;; esac

echo
printf 'passed %s, failed %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
