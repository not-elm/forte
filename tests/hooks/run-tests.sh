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
echo "== session-start =="
SS="${REPO_ROOT}/hooks/session-start"
if [ -r "$SS" ]; then ok "session-start exists"; else bad "session-start exists"; fi

FAKEBIN=$(mktemp -d); printf '#!/bin/sh\nexit 0\n' > "$FAKEBIN/codex"; chmod +x "$FAKEBIN/codex"
SCRATCH=$(mktemp -d)

OUT=$(printf '{"session_id":"s1","scratchpad_dir":"%s"}' "$SCRATCH" \
  | PATH="$FAKEBIN:$PATH" bash "$SS" 2>/dev/null)
contains "emits hookSpecificOutput" "$OUT" '"hookEventName": "SessionStart"'
contains "substitutes state path" "$OUT" "$SCRATCH/forte-duo/DUO.md"
case "$OUT" in *'{STATE_PATH}'*) bad "placeholder fully substituted" ;; *) ok "placeholder fully substituted" ;; esac
if [ -d "$SCRATCH/forte-duo" ]; then ok "creates state dir"; else bad "creates state dir"; fi
if command -v python3 >/dev/null 2>&1; then
  if printf '%s' "$OUT" | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null; then
    ok "emits valid JSON"; else bad "emits valid JSON"; fi
else
  ok "emits valid JSON (skipped: no python3)"
fi

# Keep coreutils on PATH so this isolates "codex is missing", not "dirname is missing".
EMPTYBIN=$(mktemp -d)
OUT=$(printf '{"session_id":"s2"}' \
  | PATH="$EMPTYBIN:/usr/bin:/bin" bash "$SS" 2>/dev/null; printf 'RC=%s' "$?")
check "silent when codex absent" "$OUT" "RC=0"

# The prune must spare recent directories and must never follow symlinks.
FAKETMP=$(mktemp -d)
mkdir -p "$FAKETMP/forte-duo/recent"
VICTIM=$(mktemp -d); printf 'keep me' > "$VICTIM/canary"
ln -s "$VICTIM" "$FAKETMP/forte-duo/linked" 2>/dev/null || true
SCRATCH2=$(mktemp -d)
# CLAUDE_PLUGIN_DATA must be cleared: duo_fallback_root prefers it over TMPDIR, so leaving it
# set would point the prune somewhere else entirely and this test would pass without testing.
printf '{"session_id":"s3","scratchpad_dir":"%s"}' "$SCRATCH2" \
  | PATH="$FAKEBIN:$PATH" CLAUDE_PLUGIN_DATA= TMPDIR="$FAKETMP" bash "$SS" >/dev/null 2>&1
if [ -d "$FAKETMP/forte-duo/recent" ]; then ok "prune spares recent dirs"; else bad "prune spares recent dirs"; fi
if [ -f "$VICTIM/canary" ]; then ok "prune does not follow symlinks"; else bad "prune does not follow symlinks"; fi

# Positive case. Without it, both assertions above would pass identically even if the prune's
# find/rm clause never ran at all -- e.g. if PRUNE_ROOT resolution silently failed. `touch -t`
# is POSIX; an inability to age the fixture is a real inability to test and must fail loudly.
mkdir -p "$FAKETMP/forte-duo/stale"
touch -t 202001010000 "$FAKETMP/forte-duo/stale"
SCRATCH3=$(mktemp -d)
printf '{"session_id":"s4","scratchpad_dir":"%s"}' "$SCRATCH3" \
  | PATH="$FAKEBIN:$PATH" CLAUDE_PLUGIN_DATA= TMPDIR="$FAKETMP" bash "$SS" >/dev/null 2>&1
if [ ! -d "$FAKETMP/forte-duo/stale" ]; then ok "prune removes dirs older than 7 days"; else bad "prune removes dirs older than 7 days"; fi
rm -rf "$SCRATCH3"

rm -rf "$FAKETMP" "$VICTIM" "$SCRATCH2"

rm -rf "$FAKEBIN" "$SCRATCH" "$EMPTYBIN"

if [ -r "${REPO_ROOT}/hooks/run-hook.cmd" ]; then ok "run-hook.cmd exists"; else bad "run-hook.cmd exists"; fi

echo
echo "== user-prompt-submit =="
UPS="${REPO_ROOT}/hooks/user-prompt-submit"
if [ -r "$UPS" ]; then ok "user-prompt-submit exists"; else bad "user-prompt-submit exists"; fi

SCRATCH=$(mktemp -d); mkdir -p "$SCRATCH/forte-duo"; printf '1' > "$SCRATCH/forte-duo/budget"
OUT=$(printf '{"session_id":"s1","scratchpad_dir":"%s"}' "$SCRATCH" | bash "$UPS" 2>/dev/null)
contains "reports budget" "$OUT" "[codex-duo] budget 1/3 used this session"
contains "is UserPromptSubmit event" "$OUT" '"hookEventName": "UserPromptSubmit"'

OUT=$(printf '{"session_id":"s1","scratchpad_dir":"%s"}' "$SCRATCH" \
  | FORTE_DUO_BUDGET=5 bash "$UPS" 2>/dev/null)
contains "honours FORTE_DUO_BUDGET" "$OUT" "budget 1/5 used"

printf 'garbage' > "$SCRATCH/forte-duo/budget"
OUT=$(printf '{"session_id":"s1","scratchpad_dir":"%s"}' "$SCRATCH" | bash "$UPS" 2>/dev/null)
check "silent on non-numeric counter" "$OUT" ""

rm -f "$SCRATCH/forte-duo/budget"
OUT=$(printf '{"session_id":"s1","scratchpad_dir":"%s"}' "$SCRATCH" | bash "$UPS" 2>/dev/null)
check "silent when no counter" "$OUT" ""
rm -rf "$SCRATCH"

echo
echo "== hooks.json =="
HJ="${REPO_ROOT}/hooks/hooks.json"
if [ -r "$HJ" ]; then ok "hooks.json exists"; else bad "hooks.json exists"; fi

if command -v python3 >/dev/null 2>&1; then
  PY=$(python3 - "$HJ" <<'PYEOF'
import json, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception:
    print("parse=fail"); sys.exit(0)
print("parse=ok")
h = d.get("hooks", {})
ss = h.get("SessionStart", [])
ups = h.get("UserPromptSubmit", [])
print("ss_matcher=%s" % (ss[0].get("matcher", "") if ss else "<none>"))
print("ups_matcher=%s" % ("present" if (ups and "matcher" in ups[0]) else "absent"))
for label, grps in (("ss", ss), ("ups", ups)):
    for grp in grps:
        for e in grp.get("hooks", []):
            print("%s_entry=%s shell=%s async=%s" % (
                label, e.get("command", ""), e.get("shell", ""), e.get("async", "")))
PYEOF
)
  printf '%s\n' "$PY" | grep -qF 'parse=ok' \
    && ok "hooks.json parses" || bad "hooks.json parses"
  printf '%s\n' "$PY" | grep -qF 'ss_matcher=startup|resume|clear|compact|fork' \
    && ok "SessionStart matcher carries all five values" || bad "SessionStart matcher carries all five values"
  printf '%s\n' "$PY" | grep -qF 'ups_matcher=absent' \
    && ok "UserPromptSubmit has no matcher" || bad "UserPromptSubmit has no matcher"
  printf '%s\n' "$PY" | grep -F 'ss_entry=' | grep -qF 'run-hook.cmd" session-start' \
    && ok "SessionStart routes through run-hook.cmd" || bad "SessionStart routes through run-hook.cmd"
  printf '%s\n' "$PY" | grep -F 'ups_entry=' | grep -qF 'run-hook.cmd" user-prompt-submit' \
    && ok "UserPromptSubmit routes through run-hook.cmd" || bad "UserPromptSubmit routes through run-hook.cmd"
else
  bad "hooks.json structural checks require python3"
fi

# Standing guard against the mode regression found in Task 3. core.fileMode=false means a
# plain chmod never reaches the index, and a 100644 shim fails with EACCES on Linux/macOS
# while passing every behavioural test on Windows.
for f in session-start user-prompt-submit run-hook.cmd; do
  MODE=$(cd "$REPO_ROOT" && git ls-files -s "hooks/$f" | awk '{print $1}')
  if [ "$MODE" = "100755" ]; then ok "hooks/$f is 100755 in the index"
  else bad "hooks/$f is 100755 in the index (is ${MODE:-absent})"; fi
done
MODE=$(cd "$REPO_ROOT" && git ls-files -s hooks/duo-lib | awk '{print $1}')
if [ "$MODE" = "100644" ]; then ok "hooks/duo-lib stays 100644 (sourced, not executed)"
else bad "hooks/duo-lib stays 100644 (is ${MODE:-absent})"; fi

echo
printf 'passed %s, failed %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
