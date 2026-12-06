# VoiceMode for Claude Code — global setup

Voice conversations with Claude Code using local speech-to-text (Whisper) and
text-to-speech (Kokoro). Everything is installed **per user, globally**: it works
in every project, not just this folder.

## Quick start

```bash
chmod +x install.sh voice.sh
./install.sh            # or: ./install.sh --model small
source ~/.zshrc         # or open a new terminal
claude                  # restart Claude Code from the updated shell
```
Then in Claude Code: `/voicemode:converse`.

## What gets installed

| Component | Where | Purpose |
|---|---|---|
| apt packages | system | `ffmpeg python3-dev libportaudio2 portaudio19-dev libasound2-dev libsdl2-dev cmake g++` — audio + Whisper build |
| uv / uvx | `~/.local/bin` | Python tool runner, used to launch the MCP server |
| VoiceMode CLI | `~/.local/bin/voicemode` (`uv tool install voice-mode`) | `voicemode service …`, diagnostics |
| Whisper.cpp + `base` model | `~/.voicemode/services/whisper` | STT on `127.0.0.1:2022` |
| Kokoro FastAPI | `~/.voicemode/services/kokoro` | TTS on `127.0.0.1:8880` |
| systemd user units | `~/.config/systemd/user/voicemode-*.service` | auto-start at login |
| Claude Code plugin `voicemode@voicemode` | `~/.claude/plugins/` (scope: user) | MCP server, skills, hooks, agent |
| PATH line | `~/.zshrc`, `~/.bashrc`, `~/.profile` | so Claude Code can find `uv`/`uvx` |

### What the plugin provides

- **MCP server** `voicemode` — runs `uv run voicemode`; exposes the `converse` tool.
- **Skills / slash commands** — `/voicemode:converse`, `/voicemode:install`,
  `/voicemode:status`, `voicemode:voicemode` (voices, surveys, recovery).
- **Agent** — `voicemode:voice-only` (talk-only subagent).
- **Hooks** — pre/post tool use, notification, stop, pre-compact, permission-request
  (spoken cues during work).

> The installer removes the old user-level MCP entry `voice-mcp` (`uvx voice-mcp`).
> It is a duplicate of the plugin's server under a legacy package name.
> Keep it with `./install.sh --keep-legacy-mcp`.

## Day-to-day: `voice.sh`

| Command | Does |
|---|---|
| `./voice.sh status` | port check + service status |
| `./voice.sh start` / `stop` / `restart` | both services |
| `./voice.sh logs kokoro` | last 80 log lines (or `whisper`) |
| `./voice.sh test` | speak a test sentence through Kokoro |
| `./voice.sh update` | upgrade CLI + plugin |
| `./voice.sh uninstall` | remove services, CLI, plugin (asks first) |

## Whisper models (this machine is x86_64, CPU only)

| Model | Size | Notes |
|---|---|---|
| base | ~150 MB | default; fast on CPU |
| small | ~460 MB | better accuracy, still OK on CPU |
| large-v3-turbo | ~1.5 GB | accurate, slow without GPU |

Change later: `voicemode whisper install --model small` then `./voice.sh restart`.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `zsh: command not found: voicemode` | `source ~/.zshrc` — `~/.local/bin` not on PATH |
| MCP "Executable not found: uvx" | Claude Code started from a shell without the PATH line; restart it from a new terminal |
| Plugin MCP shows "recent failure cached" | `/mcp` → voicemode → Reconnect |
| `Exec format error: 'sudo'` | `/usr/bin/sudo` here is a script without a shebang calling `ksudo`; `install.sh` uses `ksudo` directly |
| Installer says python3-dev / libportaudio2 missing though installed | installer's `dpkg` check; `install.sh` bypasses it with `uv tool install voice-mode` |
| `systemctl --user … Transport endpoint is not connected` | run from a real login session (not a sandbox/ssh without lingering); or `loginctl enable-linger $USER` |
| Service DOWN | `./voice.sh logs kokoro`; first Kokoro start downloads its model (~1 min) |
| No microphone input | check `arecord -l`; set the default source in pavucontrol |
