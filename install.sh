#!/usr/bin/env bash
# VoiceMode global installer for Claude Code (Debian/Ubuntu, x86_64 or arm64).
# Idempotent: safe to re-run. Each step skips work that is already done.
#
# Usage:  ./install.sh [--model base|small|medium|large-v3-turbo] [--keep-legacy-mcp]
set -euo pipefail

WHISPER_MODEL="base"          # CPU-only box: base is a good speed/accuracy balance
REMOVE_LEGACY_MCP=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    --model) WHISPER_MODEL="$2"; shift 2 ;;
    --keep-legacy-mcp) REMOVE_LEGACY_MCP=0; shift ;;
    -h|--help) sed -n 2,6p "$0"; exit 0 ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done

BIN="$HOME/.local/bin"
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
if command -v uv >/dev/null; then ok "$(uv --version)"
else curl -LsSf https://astral.sh/uv/install.sh | sh; ok "$(uv --version)"; fi

# ---------------------------------------------------------------- 4. voicemode CLI
step "VoiceMode CLI"
if command -v voicemode >/dev/null; then
  uv tool upgrade voice-mode >/dev/null 2>&1 || true
  ok "installed ($(command -v voicemode))"
else
  uv tool install voice-mode
fi

# ---------------------------------------------------------------- 5. services
step "Whisper (speech-to-text, model: $WHISPER_MODEL)"
if [[ -d "$HOME/.voicemode/services/whisper" ]]; then ok "already installed"
else voicemode service install whisper --model "$WHISPER_MODEL"; fi

step "Kokoro (text-to-speech)"
if [[ -d "$HOME/.voicemode/services/kokoro" ]]; then ok "already installed"
else voicemode service install kokoro; fi

step "Enable + start services (systemd --user)"
for s in whisper kokoro; do
  voicemode service enable "$s" || warn "enable $s failed"
  voicemode service start  "$s" || warn "start $s failed"
done

# ---------------------------------------------------------------- 6. Claude Code plugin + MCP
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

# ---------------------------------------------------------------- 7. verify
step "Verify"
sleep 3
"$(dirname "$0")/voice.sh" status || true

cat <<EOF

Done. Next:
  1. Open a NEW terminal (or: source ~/.zshrc) so PATH is updated.
  2. Restart Claude Code from that terminal (or /mcp -> voicemode -> Reconnect).
  3. In Claude Code run:  /voicemode:converse
EOF
