: << 'CMDBLOCK'
@echo off
REM Cross-platform polyglot wrapper for hook scripts.
REM Reached as a batch file only when the harness falls back to powershell --
REM i.e. on Windows with no Git Bash. Its value there is the silent exit below.
REM With "shell": "bash" set and Git Bash present, bash runs this file and takes
REM the Unix branch at the bottom instead.
REM
REM Usage: run-hook.cmd <script-name> [args...]

REM No script name means nothing to run. Exit 0 in silence like every other
REM failure path here: a broken plugin must not break a session.
if "%~1"=="" exit /b 0

set "HOOK_DIR=%~dp0"

if exist "C:\Program Files\Git\bin\bash.exe" (
    "C:\Program Files\Git\bin\bash.exe" "%HOOK_DIR%%~1" %2 %3 %4 %5 %6 %7 %8 %9
    exit /b %ERRORLEVEL%
)
if exist "C:\Program Files (x86)\Git\bin\bash.exe" (
    "C:\Program Files (x86)\Git\bin\bash.exe" "%HOOK_DIR%%~1" %2 %3 %4 %5 %6 %7 %8 %9
    exit /b %ERRORLEVEL%
)

where bash >nul 2>nul
if %ERRORLEVEL% equ 0 (
    bash "%HOOK_DIR%%~1" %2 %3 %4 %5 %6 %7 %8 %9
    exit /b %ERRORLEVEL%
)

REM No bash found - exit silently rather than error.
exit /b 0
CMDBLOCK

# Unix: run the named script directly
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT_NAME="${1:-}"
# Mirror of the batch branch: no script name, nothing to run, exit 0 in silence.
# Without this, `exec bash "${SCRIPT_DIR}/"` errors to stderr with a non-zero status.
[ -n "$SCRIPT_NAME" ] || exit 0
shift
exec bash "${SCRIPT_DIR}/${SCRIPT_NAME}" "$@"
