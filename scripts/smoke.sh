#!/usr/bin/env bash
# Acceptance smoke test for the built artifact.
#
# The acceptance stage of the pipeline: the REAL binary, in a throwaway git repo,
# asserting the CLI contract both ways -- the verb surface answers, and an unknown
# verb fails instead of pretending. Seconds, not minutes.
#
# Usage: scripts/smoke.sh [path-to-binary]   (default: bin/gg)
set -euo pipefail

BIN="${1:-bin/gg}"
case "$BIN" in
  /*) ;;
  *) BIN="$PWD/$BIN" ;;
esac
[ -x "$BIN" ] || { echo "smoke: not an executable: $BIN" >&2; exit 1; }

ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
export HOME="$ROOT/home"
export XDG_CONFIG_HOME="$ROOT/config" XDG_CACHE_HOME="$ROOT/cache"
export XDG_DATA_HOME="$ROOT/data" XDG_STATE_HOME="$ROOT/state"
mkdir -p "$HOME" "$XDG_CONFIG_HOME"
# gg shells out to git and jj/but flavours: keep the ambient config out of it.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1

fail() { echo "smoke: FAIL: $*" >&2; exit 1; }
ok()   { echo "smoke: ok: $*"; }

WORK="$ROOT/repo"
mkdir -p "$WORK"
cd "$WORK"
git init -q .
git config user.email smoke@example.com
git config user.name Smoke
echo hi > f.txt
git add f.txt
git commit -qm init

# --- happy path -------------------------------------------------------------
out="$("$BIN" --help 2>&1)" || fail "--help exited non-zero"
case "$out" in
  *Setup*|*Inspection*|*Others*|*Usage*) ;;
  *) fail "--help does not print the verb table: $out" ;;
esac
ok "--help prints the verb table"

"$BIN" st >/dev/null || fail "status exited non-zero inside a repository"
ok "status answers in a repository"

"$BIN" id >/dev/null || fail "the change-id verb exited non-zero"
ok "the change-id verb answers"

# --- negative path ----------------------------------------------------------
if "$BIN" does-not-exist >/dev/null 2>&1; then fail "an unknown verb exited 0"; fi
ok "an unknown verb exits non-zero"

if ( cd "$ROOT" && "$BIN" st >/dev/null 2>&1 ); then
  fail "status outside a repository exited 0"
fi
ok "outside a repository it exits non-zero"

echo "smoke: PASS ($BIN)"
