#!/usr/bin/env bash
set -euo pipefail
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_DIR"

# If invoked with --in-terminal and we are not already inside a terminal
# that was opened for this purpose, re-launch ourselves inside one so Nir
# can watch progress and read any error.
if [ "${1:-}" = "--in-terminal" ] && [ -z "${CRYSTAL_BALLS_IN_TERMINAL:-}" ]; then
  SELF="$REPO_DIR/scripts/run_round.sh"
  export CRYSTAL_BALLS_IN_TERMINAL=1
  if command -v gnome-terminal >/dev/null 2>&1; then
    exec gnome-terminal -- bash -c "CRYSTAL_BALLS_IN_TERMINAL=1 '$SELF'; echo; read -p 'Press Enter to close.'"
  elif command -v x-terminal-emulator >/dev/null 2>&1; then
    exec x-terminal-emulator -e bash -c "CRYSTAL_BALLS_IN_TERMINAL=1 '$SELF'; echo; read -p 'Press Enter to close.'"
  elif command -v konsole >/dev/null 2>&1; then
    exec konsole -e bash -c "CRYSTAL_BALLS_IN_TERMINAL=1 '$SELF'; echo; read -p 'Press Enter to close.'"
  elif command -v xfce4-terminal >/dev/null 2>&1; then
    exec xfce4-terminal -e "bash -c \"CRYSTAL_BALLS_IN_TERMINAL=1 '$SELF'; echo; read -p 'Press Enter to close.'\""
  else
    echo "No terminal emulator found (tried gnome-terminal, x-terminal-emulator, konsole, xfce4-terminal)."
    echo "Running here instead."
  fi
fi

say() { echo "[$(date +%H:%M:%S)] $*"; }
PY="$REPO_DIR/.venv/bin/python"

# Strip our own --in-terminal flag (used only for the re-launch above) so
# the rest of "$@" is clean arguments for run_round.py (--round, --only,
# --mock-llm, etc).
if [ "${1:-}" = "--in-terminal" ]; then
  shift
fi

say "Crystal Balls, run round."
say "Pulling latest from GitHub..."
if ! git pull --rebase; then
  say "git pull failed. Fix the conflict (or ask OpenCode) and double-click again."
  exit 1
fi

say "Checking the model server..."
# After a long idle time the 17 GB model must be read from disk again. On this machine that cold
# start takes about 7-8 minutes (measured 2026-12-05: 442 seconds), and Ollama's first answer can
# take the whole time. Until now the icon printed nothing while it waited, so it looked frozen.
# From now on we show the elapsed time every 15 seconds, so nobody has to guess or close the window.
wait_for_model() {
  local tries="${1:-2}" t el last log rcfile rc start
  for t in $(seq 1 "$tries"); do
    log="$(mktemp)"; rcfile="$(mktemp)"; rm -f "$rcfile"
    # Run the real ping in the background and leave its exit code in rcfile when it is done.
    ( timeout 1500 "$PY" -m pipeline.common --ping >"$log" 2>&1; echo $? >"$rcfile" ) &
    start=$(date +%s); last=0
    while [ ! -s "$rcfile" ]; do
      sleep 5
      [ -s "$rcfile" ] && break
      el=$(( $(date +%s) - start ))
      if [ $(( el - last )) -ge 15 ]; then
        say "Still loading the model from disk… ${el}s elapsed (a cold start takes about 8 minutes). Please wait and do not close this window."
        last=$el
      fi
    done
    wait
    rc="$(cat "$rcfile" 2>/dev/null || echo 1)"
    if [ "$rc" = "0" ]; then rm -f "$log" "$rcfile"; return 0; fi
    say "The model did not answer yet (attempt $t of $tries). $(tail -n 1 "$log" 2>/dev/null)"
    rm -f "$log" "$rcfile"
    sleep 5
  done
  return 1
}

if ! wait_for_model 2; then
  say "The model server did not answer. Is Ollama running? Start it and double-click again."
  exit 1
fi
say "The model is ready."

# Bible 13.22 / 13.23: from 2026-11-08 a normal week is the text-only method (pipeline/text_round.py):
# measurement, delta, crystal and the judge for all 32 countries. It continues an unfinished round, else
# starts today's. Everything is saved after every step, so an interruption loses at most one call.
say "Running the text-only method. On this hardware a normal week takes about 16 to 25 hours of"
say "machine time. If interrupted (or after a power cut), double-click this icon again and it continues."
systemd-inhibit --what=sleep:idle --why="Crystal Balls round" \
  "$PY" -m pipeline.text_round --weekly "$@"

say "Saving to GitHub..."
git add -A
if git diff --cached --quiet; then
  say "Nothing new to commit."
else
  git commit -m "Round $(date +%F)" && git push || say "Push failed; your work is saved locally. Run the icon again later to push."
fi

ANSWER="n"
read -r -p "Publish to the website now? (y/n) " ANSWER || true
if [ "$ANSWER" = "y" ]; then "$REPO_DIR/scripts/publish.sh"; fi
say "Done."

if [ -n "${CRYSTAL_BALLS_IN_TERMINAL:-}" ]; then
  read -r -p "Press Enter to close. " || true
fi
