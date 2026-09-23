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
contains "charter has budget cap placeholder" "$BODY" "{BUDGET_CAP}"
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

# The pointer path must NOT be a function of scratchpad_dir. That is the whole point: it has to
# resolve identically on an event that carries the field and on one that does not.
OUT=$(printf '{"session_id":"abc123","scratchpad_dir":"/tmp/scratch-xyz"}' \
  | CLAUDE_PLUGIN_DATA=/var/pdata bash -c ". '$LIB'; duo_read_stdin_json; duo_pointer_path" 2>/dev/null)
check "pointer path ignores scratchpad_dir" "$OUT" "/var/pdata/forte-duo/.session-abc123"

OUT=$(printf '{}' \
  | CLAUDE_PLUGIN_DATA= TMPDIR=/tmp bash -c ". '$LIB'; duo_read_stdin_json; duo_pointer_path" 2>/dev/null)
check "pointer path falls back to unknown" "$OUT" "/tmp/forte-duo/.session-unknown"

echo
echo "== session-start =="
SS="${REPO_ROOT}/hooks/session-start"
if [ -r "$SS" ]; then ok "session-start exists"; else bad "session-start exists"; fi

FAKEBIN=$(mktemp -d); printf '#!/bin/sh\nexit 0\n' > "$FAKEBIN/codex"; chmod +x "$FAKEBIN/codex"
SCRATCH=$(mktemp -d)
# Pointer writes are directed into a fixture rather than the developer's real fallback root.
PDATA=$(mktemp -d)

OUT=$(printf '{"session_id":"s1","scratchpad_dir":"%s"}' "$SCRATCH" \
  | PATH="$FAKEBIN:$PATH" CLAUDE_PLUGIN_DATA="$PDATA" bash "$SS" 2>/dev/null)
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

# The cap the charter states must be the cap the UserPromptSubmit line denominates against.
# A charter that hardcodes 3 while the hook prints n/7 tells the model two different numbers.
contains "charter states the default cap" "$OUT" "Budget: 3 fires per session"
case "$OUT" in *'{BUDGET_CAP}'*) bad "cap placeholder fully substituted" ;; *) ok "cap placeholder fully substituted" ;; esac

OUT=$(printf '{"session_id":"s1","scratchpad_dir":"%s"}' "$SCRATCH" \
  | PATH="$FAKEBIN:$PATH" CLAUDE_PLUGIN_DATA="$PDATA" FORTE_DUO_BUDGET=7 bash "$SS" 2>/dev/null)
contains "charter honours FORTE_DUO_BUDGET" "$OUT" "Budget: 7 fires per session"

OUT=$(printf '{"session_id":"s1","scratchpad_dir":"%s"}' "$SCRATCH" \
  | PATH="$FAKEBIN:$PATH" CLAUDE_PLUGIN_DATA="$PDATA" FORTE_DUO_BUDGET=nonsense bash "$SS" 2>/dev/null)
contains "non-numeric cap falls back to 3" "$OUT" "Budget: 3 fires per session"

# The kill switch. Only the hook can see the environment, so only the hook can enforce it.
# One comparison pins silence and exit code together.
OUT=$(printf '{"session_id":"s1","scratchpad_dir":"%s"}' "$SCRATCH" \
  | PATH="$FAKEBIN:$PATH" CLAUDE_PLUGIN_DATA="$PDATA" FORTE_DUO=off bash "$SS" 2>/dev/null; printf 'RC=%s' "$?")
check "FORTE_DUO=off silences session-start" "$OUT" "RC=0"

# The pointer: the directory SessionStart resolved has to be recoverable by a later event that
# does not re-derive it.
SCRATCH_P=$(mktemp -d)
printf '{"session_id":"sp1","scratchpad_dir":"%s"}' "$SCRATCH_P" \
  | PATH="$FAKEBIN:$PATH" CLAUDE_PLUGIN_DATA="$PDATA" bash "$SS" >/dev/null 2>&1
check "session-start writes the state pointer" \
  "$(cat "$PDATA/forte-duo/.session-sp1" 2>/dev/null || true)" "$SCRATCH_P/forte-duo"
rm -rf "$SCRATCH_P"

# Keep coreutils on PATH so this isolates "codex is missing", not "dirname is missing".
EMPTYBIN=$(mktemp -d)
OUT=$(printf '{"session_id":"s2"}' \
  | PATH="$EMPTYBIN:/usr/bin:/bin" bash "$SS" 2>/dev/null; printf 'RC=%s' "$?")
check "silent when codex absent" "$OUT" "RC=0"

# The prune must spare recent directories and must never follow symlinks.
FAKETMP=$(mktemp -d)
mkdir -p "$FAKETMP/forte-duo/recent"
VICTIM=$(mktemp -d); printf 'keep me' > "$VICTIM/canary"
# Age the link target as well. Without this, -mtime +7 matches nothing whether or not find
# follows the link, and the canary survives for a reason unrelated to the guard being tested.
touch -t 202001010000 "$VICTIM"
ln -s "$VICTIM" "$FAKETMP/forte-duo/linked" 2>/dev/null || true
if [ ! -L "$FAKETMP/forte-duo/linked" ]; then
  # MSYS's default `ln -s` silently copies the directory instead of linking; winsymlinks:lnk
  # does produce a real symlink there. On a POSIX host the first attempt already succeeded.
  rm -rf "$FAKETMP/forte-duo/linked"
  MSYS=winsymlinks:lnk ln -s "$VICTIM" "$FAKETMP/forte-duo/linked" 2>/dev/null || true
fi
# Recorded before the run: afterwards, a missing link is a prune that ate it, not a host that
# could not make one, and the two must not report the same way.
SYMLINK_FIXTURE=no
[ -L "$FAKETMP/forte-duo/linked" ] && SYMLINK_FIXTURE=yes
SCRATCH2=$(mktemp -d)
# CLAUDE_PLUGIN_DATA must be cleared: duo_fallback_root prefers it over TMPDIR, so leaving it
# set would point the prune somewhere else entirely and this test would pass without testing.
printf '{"session_id":"s3","scratchpad_dir":"%s"}' "$SCRATCH2" \
  | PATH="$FAKEBIN:$PATH" CLAUDE_PLUGIN_DATA= TMPDIR="$FAKETMP" bash "$SS" >/dev/null 2>&1
if [ -d "$FAKETMP/forte-duo/recent" ]; then ok "prune spares recent dirs"; else bad "prune spares recent dirs"; fi
# A fixture whose absence would make the assertion pass must be asserted to exist. An aged,
# real symlink is what makes this assertion capable of failing: `find -L` matches it and would
# delete the canary, `find -P -type d` does not.
if [ "$SYMLINK_FIXTURE" != yes ]; then
  bad "prune does not follow symlinks (fixture unavailable: ln -s produced no symlink here)"
elif [ -L "$FAKETMP/forte-duo/linked" ] && [ -f "$VICTIM/canary" ]; then
  ok "prune does not follow symlinks"
else
  bad "prune does not follow symlinks (the aged symlink or its target was removed)"
fi

# Positive case. Without it, both assertions above would pass identically even if the prune's
# find/rm clause never ran at all -- e.g. if PRUNE_ROOT resolution silently failed. `touch -t`
# is POSIX; an inability to age the fixture is a real inability to test and must fail loudly.
mkdir -p "$FAKETMP/forte-duo/stale"
touch -t 202001010000 "$FAKETMP/forte-duo/stale"
# Pointers are files, so the -type d clause cannot reach them; they need their own clause.
printf '/gone' > "$FAKETMP/forte-duo/.session-stale"
touch -t 202001010000 "$FAKETMP/forte-duo/.session-stale"
printf '/here' > "$FAKETMP/forte-duo/.session-fresh"
SCRATCH3=$(mktemp -d)
printf '{"session_id":"s4","scratchpad_dir":"%s"}' "$SCRATCH3" \
  | PATH="$FAKEBIN:$PATH" CLAUDE_PLUGIN_DATA= TMPDIR="$FAKETMP" bash "$SS" >/dev/null 2>&1
if [ ! -d "$FAKETMP/forte-duo/stale" ]; then ok "prune removes dirs older than 7 days"; else bad "prune removes dirs older than 7 days"; fi
if [ ! -f "$FAKETMP/forte-duo/.session-stale" ]; then ok "prune removes pointers older than 7 days"; else bad "prune removes pointers older than 7 days"; fi
if [ -f "$FAKETMP/forte-duo/.session-fresh" ]; then ok "prune spares recent pointers"; else bad "prune spares recent pointers"; fi
rm -rf "$SCRATCH3"

rm -rf "$FAKETMP" "$VICTIM" "$SCRATCH2"

echo
echo "== user-prompt-submit =="
UPS="${REPO_ROOT}/hooks/user-prompt-submit"
if [ -r "$UPS" ]; then ok "user-prompt-submit exists"; else bad "user-prompt-submit exists"; fi

SCRATCH_U=$(mktemp -d); mkdir -p "$SCRATCH_U/forte-duo"; printf '1' > "$SCRATCH_U/forte-duo/budget"
OUT=$(printf '{"session_id":"s1","scratchpad_dir":"%s"}' "$SCRATCH_U" | bash "$UPS" 2>/dev/null)
contains "reports budget" "$OUT" "[codex-duo] budget 1/3 used this session"
contains "is UserPromptSubmit event" "$OUT" '"hookEventName": "UserPromptSubmit"'

OUT=$(printf '{"session_id":"s1","scratchpad_dir":"%s"}' "$SCRATCH_U" \
  | FORTE_DUO_BUDGET=5 bash "$UPS" 2>/dev/null)
contains "honours FORTE_DUO_BUDGET" "$OUT" "budget 1/5 used"

OUT=$(printf '{"session_id":"s1","scratchpad_dir":"%s"}' "$SCRATCH_U" \
  | FORTE_DUO=off bash "$UPS" 2>/dev/null; printf 'RC=%s' "$?")
check "FORTE_DUO=off silences user-prompt-submit" "$OUT" "RC=0"

printf 'garbage' > "$SCRATCH_U/forte-duo/budget"
OUT=$(printf '{"session_id":"s1","scratchpad_dir":"%s"}' "$SCRATCH_U" | bash "$UPS" 2>/dev/null)
check "silent on non-numeric counter" "$OUT" ""

rm -f "$SCRATCH_U/forte-duo/budget"
OUT=$(printf '{"session_id":"s1","scratchpad_dir":"%s"}' "$SCRATCH_U" | bash "$UPS" 2>/dev/null)
check "silent when no counter" "$OUT" ""
rm -rf "$SCRATCH_U"

# End to end across the two hooks, with the field the harness guarantees only to SessionStart
# deliberately withheld from the second payload. This is the assertion that the budget
# mechanism does not depend on `scratchpad_dir` reaching UserPromptSubmit.
PDATA2=$(mktemp -d); SCRATCH_E=$(mktemp -d)
printf '{"session_id":"e1","scratchpad_dir":"%s"}' "$SCRATCH_E" \
  | PATH="$FAKEBIN:$PATH" CLAUDE_PLUGIN_DATA="$PDATA2" bash "$SS" >/dev/null 2>&1
printf '2' > "$SCRATCH_E/forte-duo/budget"
OUT=$(printf '{"session_id":"e1"}' | CLAUDE_PLUGIN_DATA="$PDATA2" bash "$UPS" 2>/dev/null)
contains "finds the counter via the pointer with no scratchpad_dir" "$OUT" "budget 2/3 used"

# Control: with the pointer gone, re-derivation from this payload cannot reach the counter.
# Without this the assertion above could pass for reasons other than the pointer.
rm -f "$PDATA2/forte-duo/.session-e1"
OUT=$(printf '{"session_id":"e1"}' | CLAUDE_PLUGIN_DATA="$PDATA2" bash "$UPS" 2>/dev/null)
check "without the pointer the counter is unreachable" "$OUT" ""
rm -rf "$PDATA2" "$SCRATCH_E"

echo
echo "== run-hook.cmd =="
RH="${REPO_ROOT}/hooks/run-hook.cmd"
if [ -r "$RH" ]; then ok "run-hook.cmd exists"; else bad "run-hook.cmd exists"; fi

# Both registered hooks reach the plugin only through this shim, so a break here disables the
# whole feature. Run the happy paths through it, not just past it.
SCRATCH_RH=$(mktemp -d); PDATA3=$(mktemp -d)
OUT=$(printf '{"session_id":"rh1","scratchpad_dir":"%s"}' "$SCRATCH_RH" \
  | PATH="$FAKEBIN:$PATH" CLAUDE_PLUGIN_DATA="$PDATA3" bash "$RH" session-start 2>/dev/null)
contains "run-hook.cmd session-start emits the charter" "$OUT" '"hookEventName": "SessionStart"'
contains "run-hook.cmd session-start substitutes the state path" "$OUT" "$SCRATCH_RH/forte-duo/DUO.md"

printf '1' > "$SCRATCH_RH/forte-duo/budget"
OUT=$(printf '{"session_id":"rh1","scratchpad_dir":"%s"}' "$SCRATCH_RH" \
  | CLAUDE_PLUGIN_DATA="$PDATA3" bash "$RH" user-prompt-submit 2>/dev/null)
contains "run-hook.cmd user-prompt-submit reports budget" "$OUT" "[codex-duo] budget 1/3 used this session"

OUT=$(bash "$RH" </dev/null 2>/dev/null; printf 'RC=%s' "$?")
check "run-hook.cmd with no argument is silent" "$OUT" "RC=0"
rm -rf "$SCRATCH_RH" "$PDATA3"

rm -rf "$FAKEBIN" "$SCRATCH" "$EMPTYBIN" "$PDATA"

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
