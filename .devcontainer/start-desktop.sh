#!/usr/bin/env bash
# Keep the Unity desktop alive: start it only if noVNC is not already running.
if pgrep -f websockify >/dev/null 2>&1; then
  echo "desktop already running on port 6080"
  exit 0
fi
if [ -x "$HOME/desktop.sh" ]; then
  nohup "$HOME/desktop.sh" >"$HOME/desktop.log" 2>&1 &
  sleep 6
  pgrep -f websockify >/dev/null 2>&1 && echo "desktop started on port 6080" || echo "desktop failed to start, see ~/desktop.log"
else
  echo "setup.sh has not run yet"
fi
