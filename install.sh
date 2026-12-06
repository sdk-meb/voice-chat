#!/usr/bin/env bash
# VoiceMode global installer for Claude Code (Debian/Ubuntu, x86_64 or arm64).
# Idempotent: safe to re-run. Each step skips work that is already done.
#
# Usage:  ./install.sh [--model base|small|medium|large-v3-turbo] [--lang auto|en|ar|...]
#                      [--keep-legacy-mcp] [--no-commands]
set -euo pipefail

WHISPER_MODEL="small"         # small: good Arabic + English detection on CPU
WHISPER_LANG="auto"           # auto = detect per utterance (Arabic and English)
REMOVE_LEGACY_MCP=1
INSTALL_COMMANDS=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    --model) WHISPER_MODEL="$2"; shift 2 ;;
    --lang) WHISPER_LANG="$2"; shift 2 ;;
    --keep-legacy-mcp) REMOVE_LEGACY_MCP=0; shift ;;
    --no-commands) INSTALL_COMMANDS=0; shift ;;
    -h|--help) sed -n 2,7p "$0"; exit 0 ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done

HERE="$(cd "$(dirname "$0")" && pwd)"
BIN="$HOME/.local/bin"
ENV_FILE="$HOME/.voicemode/voicemode.env"
export PATH="$BIN:$PATH"
step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
ok()   { printf '   \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '   \033[33m!\033[0m %s\n' "$*"; }

# ---------------------------------------------------------------- root helper
# This machine's /usr/bin/sudo is a wrapper around ksudo; prefer whichever works.
as_root() {
  if [[ $EUID -eq 0 ]]; then "$@"
  elif command -v ksudo >/dev/null; then ksudo "$@"
  else sudo "$@"; fi
}

# Set KEY=VALUE in voicemode.env: replaces an active or commented line, else appends.
set_env() {
  local key="$1" val="$2"
  mkdir -p "$(dirname "$ENV_FILE")"; touch "$ENV_FILE"
  if grep -qE "^#? ?${key}=" "$ENV_FILE"; then
    sed -i -E "0,/^#? ?${key}=.*/s||${key}=${val}|" "$ENV_FILE"
  else
    printf '%s=%s\n' "$key" "$val" >> "$ENV_FILE"
  fi
  ok "$key=$val"
}

# ---------------------------------------------------------------- 1. PATH
step "Putting ~/.local/bin on PATH (zsh + bash)"
LINE='export PATH="$HOME/.local/bin:$PATH"'
for rc in "$HOME/.zshrc" "$HOME/.bashrc" "$HOME/.profile"; do
  touch "$rc"
  if grep -qF '.local/bin' "$rc"; then ok "$rc already has it"
  else printf '\n# uv / voicemode\n%s\n' "$LINE" >> "$rc"; ok "added to $rc"; fi
done

# ---------------------------------------------------------------- 2. apt deps
step "System packages"
PKGS=(ffmpeg gcc g++ make cmake git pkg-config python3-dev
      libportaudio2 portaudio19-dev libasound2-dev libsdl2-dev curl)
MISSING=()
for p in "${PKGS[@]}"; do
  dpkg -s "$p" >/dev/null 2>&1 || MISSING+=("$p")
done
if ((${#MISSING[@]})); then
  echo "   installing: ${MISSING[*]}"
  as_root apt-get update -qq
  as_root apt-get install -y "${MISSING[@]}"
else ok "all present"; fi

# ---------------------------------------------------------------- 3. uv
step "uv / uvx"
if command -v uv >/dev/null && command -v uvx >/dev/null; then ok "$(uv --version)"
else curl -LsSf https://astral.sh/uv/install.sh | sh; ok "$(uv --version)"; fi

# ---------------------------------------------------------------- 4. voicemode CLI
step "VoiceMode CLI"
# The official `uvx voice-mode-install` fails its dpkg check here, so install directly.
if command -v voicemode >/dev/null && voicemode --version >/dev/null 2>&1; then
  uv tool upgrade voice-mode >/dev/null 2>&1 || true
  ok "installed ($(command -v voicemode))"
else
  uv tool install --force voice-mode
fi

# ---------------------------------------------------------------- 5. services
step "Whisper (speech-to-text)"
if [[ -d "$HOME/.voicemode/services/whisper" ]]; then ok "already installed"
else voicemode service install whisper --model "$WHISPER_MODEL"; fi

if ls "$HOME/.voicemode/services/whisper/models/ggml-${WHISPER_MODEL}.bin" >/dev/null 2>&1; then
  ok "model $WHISPER_MODEL present"
else
  voicemode whisper install --model "$WHISPER_MODEL"
fi

step "Kokoro (text-to-speech)"
if [[ -d "$HOME/.voicemode/services/kokoro" ]]; then ok "already installed"
else voicemode service install kokoro; fi

# A cut-off download leaves a truncated model (full file is ~327 MB) and Kokoro then
# fails with "PytorchStreamReader failed reading zip archive". Move it aside so the
# service downloads it again on start.
KMODEL="$HOME/.voicemode/services/kokoro/api/src/models/v1_0/kokoro-v1_0.pth"
if [[ -f "$KMODEL" ]] && (( $(stat -c %s "$KMODEL") < 300000000 )); then
  mv "$KMODEL" "$KMODEL.broken.$(date +%s)"
  warn "Kokoro model was incomplete; it will be downloaded again on start"
fi

# ---------------------------------------------------------------- 6. config
step "VoiceMode settings ($ENV_FILE)"
set_env VOICEMODE_WHISPER_MODEL "$WHISPER_MODEL"
set_env VOICEMODE_WHISPER_LANGUAGE "$WHISPER_LANG"

step "Enable + (re)start services (systemd --user)"
for s in whisper kokoro; do
  voicemode service enable  "$s" || warn "enable $s failed"
  voicemode service restart "$s" || voicemode service start "$s" || warn "start $s failed"
done

# ---------------------------------------------------------------- 7. Claude Code plugin + MCP
step "Claude Code plugin"
if command -v claude >/dev/null; then
  if claude plugin list 2>/dev/null | grep -q 'voicemode'; then ok "voicemode plugin installed"
  else
    claude plugin marketplace add mbailey/voicemode || true
    claude plugin install voicemode@voicemode
  fi
  if ((REMOVE_LEGACY_MCP)) && claude mcp get voice-mcp >/dev/null 2>&1; then
    claude mcp remove voice-mcp -s user && ok "removed legacy duplicate MCP 'voice-mcp'"
  fi
else
  warn "claude CLI not found; skipped plugin step"
fi

# ---------------------------------------------------------------- 8. slash commands
if ((INSTALL_COMMANDS)); then
  step "Voice slash commands (~/.claude/commands)"
  mkdir -p "$HOME/.claude/commands"
  # retire commands replaced by /talk-* + /whisper + /kokoro
  rm -f "$HOME/.claude/commands/talk.md" "$HOME/.claude/commands/whisper"*.md "$HOME/.claude/commands/kokoro.md"
  for f in "$HERE"/claude/commands/*.md; do
    cp "$f" "$HOME/.claude/commands/"
    ok "/$(basename "$f" .md)"
  done
  # switches used by /talk-*: WHISPER=off (built-in /voice), KOKORO=on (read aloud)
  mkdir -p "$HOME/.voicemode"
  [ -f "$HOME/.voicemode/talk.state" ] || printf 'WHISPER=off\nKOKORO=on\n' > "$HOME/.voicemode/talk.state"
  ok "talk switches: $(tr '\n' ' ' < "$HOME/.voicemode/talk.state")"
fi

# ---------------------------------------------------------------- 9. verify
step "Verify (waiting up to 90 s for Kokoro to warm up)"
for _ in $(seq 1 45); do
  curl -s -m 2 -o /dev/null http://127.0.0.1:8880/v1/models && break
  sleep 2
done
"$HERE/voice.sh" status || warn "a service is not up yet; re-run ./voice.sh status in a minute"

cat <<EOF

Done. Next:
  1. Open a NEW terminal (or: source ~/.zshrc) so PATH is updated.
  2. If Claude Code runs in the bwrap sandbox, check the launcher (README → Sandbox).
  3. Restart Claude Code, then try:
       /talk-haiku     push-to-talk: turn /voice ON, hold Space
       /whisper-haiku  hands-free:   turn /voice OFF
EOF
