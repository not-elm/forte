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
echo "== duo-lib =="
LIB="${REPO_ROOT}/hooks/duo-lib"
if [ -r "$LIB" ]; then ok "duo-lib exists"; else bad "duo-lib exists"; fi

OUT=$(printf '{"session_id":"abc123","scratchpad_dir":"/tmp/scratch-xyz"}' \
  | bash -c ". '$LIB'; duo_read_stdin_json; duo_state_dir" 2>/dev/null)
check "scratchpad wins" "$OUT" "/tmp/scratch-xyz/forte-duo"

OUT=$(printf '{"session_id":"abc123"}' \
  | CLAUDE_PLUGIN_DATA= TMPDIR=/tmp bash -c ". '$LIB'; duo_read_stdin_json; duo_state_dir" 2>/dev/null)
check "session_id fallback" "$OUT" "/tmp/forte-duo/abc123"

OUT=$(printf '{"session_id":"abc123"}' \
  | CLAUDE_PLUGIN_DATA=/var/pdata TMPDIR=/tmp bash -c ". '$LIB'; duo_read_stdin_json; duo_state_dir" 2>/dev/null)
check "plugin data wins over TMPDIR" "$OUT" "/var/pdata/forte-duo/abc123"

OUT=$(printf '{"session_id":"abc123","scratchpad_dir":"/tmp/scratch-xyz"}' \
  | CLAUDE_PLUGIN_DATA=/var/pdata bash -c ". '$LIB'; duo_read_stdin_json; duo_state_dir" 2>/dev/null)
check "scratchpad beats plugin data" "$OUT" "/tmp/scratch-xyz/forte-duo"

OUT=$(printf '{}' \
  | CLAUDE_PLUGIN_DATA= TMPDIR=/tmp bash -c ". '$LIB'; duo_read_stdin_json; duo_state_dir" 2>/dev/null)
check "unknown fallback" "$OUT" "/tmp/forte-duo/unknown"

OUT=$(printf '' \
  | CLAUDE_PLUGIN_DATA= TMPDIR=/tmp bash -c ". '$LIB'; duo_read_stdin_json; duo_state_dir" 2>/dev/null)
check "empty stdin is safe" "$OUT" "/tmp/forte-duo/unknown"

echo
printf 'passed %s, failed %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
