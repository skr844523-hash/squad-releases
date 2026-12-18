#!/usr/bin/env bash
# STRIDE / Unity setup for a fresh GitHub Codespace.
# One paste, unattended, idempotent. Every step is logged and failures are
# collected instead of stopping the run.
#
#   curl -sL <this-script> | bash
#
LOG="$HOME/unity-setup.log"
FAILED=()
STARTED=$(date +%s)
: > "$LOG"

say() { printf '\n\033[1m== %s\033[0m\n' "$*" | tee -a "$LOG"; }
run() {
  # run <label> <command...>
  local label="$1"; shift
  say "$label"
  if "$@" >>"$LOG" 2>&1; then
    echo "   ok: $label" | tee -a "$LOG"
  else
    echo "   FAILED: $label (see $LOG)" | tee -a "$LOG"
    FAILED+=("$label")
  fi
}
need() { command -v "$1" >/dev/null 2>&1; }

say "Unity on Codespaces - setup starting ($(date))"
echo "log: $LOG"
df -h / | tail -1 | tee -a "$LOG"

# ---------------------------------------------------------------- 1. packages
say "1/6 system packages (desktop, VNC, browser, GL)"
sudo apt-get update -qq >>"$LOG" 2>&1 || FAILED+=("apt update")
PKGS="xvfb x11vnc novnc websockify openbox xterm unzip wget curl mesa-utils libgl1-mesa-dri libglu1-mesa libgbm1 libxkbcommon0 libxcb-cursor0 libnss3 libasound2t64"
if ! sudo apt-get install -y -qq $PKGS >>"$LOG" 2>&1; then
  # older Ubuntu images still ship libasound2
  sudo apt-get install -y -qq $(echo "$PKGS" | sed 's/libasound2t64/libasound2/') >>"$LOG" 2>&1 \
    && echo "   (used libasound2 fallback)" | tee -a "$LOG" \
    || FAILED+=("system packages")
fi
# a browser, because Unity sign-in hands off to one
sudo apt-get install -y -qq firefox >>"$LOG" 2>&1 || \
  sudo apt-get install -y -qq firefox-esr >>"$LOG" 2>&1 || FAILED+=("browser")
echo "   packages done" | tee -a "$LOG"

# ---------------------------------------------------------------- 2. Unity Hub
say "2/6 Unity Hub"
if ! need unityhub; then
  wget -qO /tmp/unityhub.deb https://hub.unity3d.com/linux/repos/deb/pool/main/u/unity/unityhub_amd64/UnityHubSetup-4.0.3-amd64.deb >>"$LOG" 2>&1 \
    && sudo apt-get install -y -qq /tmp/unityhub.deb >>"$LOG" 2>&1 \
    && echo "   hub installed" | tee -a "$LOG" \
    || FAILED+=("unity hub")
else
  echo "   hub already present" | tee -a "$LOG"
fi

# ---------------------------------------------------------------- 3. Unity CLI + editor
say "3/6 Unity CLI, editor and Android module (large download, 15-30 min)"
if ! need unity; then
  curl -fsSL https://unity.com/install.sh | bash >>"$LOG" 2>&1 || true
  export PATH="$HOME/.local/bin:$PATH"
fi
if need unity; then
  echo "   unity cli: $(command -v unity)" | tee -a "$LOG"
  if ls -d "$HOME"/Unity/Hub/Editor/* >/dev/null 2>&1; then
    echo "   editor already installed" | tee -a "$LOG"
  else
    EDITOR_VERSION="${EDITOR_VERSION:-6000.0.32f1}"
    ( unity install "$EDITOR_VERSION" --module android || unity install --version "$EDITOR_VERSION" --module android ) >>"$LOG" 2>&1 \
      && echo "   editor + android module installed" | tee -a "$LOG" \
      || FAILED+=("unity editor install")
  fi
else
  FAILED+=("unity cli")
fi

# ---------------------------------------------------------------- 4. unityhub:// handler
say "4/6 unityhub:// hand-back handler"
sudo tee /usr/local/bin/unityhub-url >/dev/null <<'URLH'
#!/usr/bin/env bash
exec /usr/bin/unityhub --no-sandbox "$1"
URLH
sudo chmod +x /usr/local/bin/unityhub-url
mkdir -p "$HOME/.local/share/applications"
cat > "$HOME/.local/share/applications/unityhub-url.desktop" <<'DESK'
[Desktop Entry]
Name=Unity Hub URL
Exec=/usr/local/bin/unityhub-url %u
Type=Application
Terminal=false
MimeType=x-scheme-handler/unityhub;
NoDisplay=true
DESK
xdg-mime default unityhub-url.desktop x-scheme-handler/unityhub >>"$LOG" 2>&1 || true
echo "   handler registered" | tee -a "$LOG"

# ---------------------------------------------------------------- 5. desktop
say "5/6 starting the desktop and Unity Hub"
pkill -f 'websockify' 2>/dev/null || true
pkill -f 'Xvfb :1' 2>/dev/null || true
cat > "$HOME/desktop.sh" <<'DESKTOP'
#!/usr/bin/env bash
export DISPLAY=:1
Xvfb :1 -screen 0 1440x900x24 &
sleep 2
openbox &
sleep 1
unityhub --no-sandbox &
x11vnc -display :1 -forever -shared -nopw -rfbport 5900 -quiet &
websockify --web=/usr/share/novnc 6080 localhost:5900
DESKTOP
chmod +x "$HOME/desktop.sh"
nohup "$HOME/desktop.sh" >"$HOME/desktop.log" 2>&1 &
sleep 8
if pgrep -f websockify >/dev/null; then
  echo "   desktop running (see ~/desktop.log)" | tee -a "$LOG"
else
  echo "   FAILED: desktop did not start" | tee -a "$LOG"
  FAILED+=("desktop start")
fi

# ---------------------------------------------------------------- 6. summary
say "6/6 summary"
SECS=$(( $(date +%s) - STARTED ))
{
  echo
  echo "---------------------------------------------"
  echo " SETUP FINISHED in $((SECS/60)) min $((SECS%60)) s"
  echo "---------------------------------------------"
  echo " unityhub : $(need unityhub && echo installed || echo MISSING)"
  echo " unity cli: $(need unity && echo installed || echo MISSING)"
  echo " editor   : $(ls -d "$HOME"/Unity/Hub/Editor/* 2>/dev/null | tail -1 || echo MISSING)"
  echo " desktop  : $(pgrep -f websockify >/dev/null && echo running on port 6080 || echo NOT running)"
  echo " disk left: $(df -h / | awk 'NR==2 {print $4 " free of " $2}')"
  echo " log      : $LOG"
  if [ ${#FAILED[@]} -eq 0 ]; then
    echo " failures : none"
  else
    echo " failures : ${FAILED[*]}"
  fi
  echo "---------------------------------------------"
  echo " NEXT, in the Codespaces Ports tab:"
  echo "  1. find the row for port 6080 (it is forwarded automatically)"
  echo "  2. leave its visibility as Private - only your GitHub account can open it"
  echo "  3. tap the forwarded https URL for 6080"
  echo "  4. in the desktop, Unity Hub is already open: sign in,"
  echo "     then Add -> Get a free personal license"
} | tee -a "$LOG"
