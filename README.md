# VoiceMode for Claude Code — global setup

Voice conversations with Claude Code using local speech-to-text (Whisper) and
text-to-speech (Kokoro). Everything is installed **per user, globally**: it works
in every project, not just this folder.

## Quick start

```bash
chmod +x install.sh voice.sh
./install.sh                     # defaults: --model small --lang auto
source ~/.zshrc                  # or open a new terminal
claude                           # restart Claude Code from the updated shell
```
Then in Claude Code: `/whisper on` or `/whisper off`, `/kokoro on` or `/kokoro off`, then `/talk-haiku`.

### install.sh options

| Option | Default | Meaning |
|---|---|---|
| `--model NAME` | `small` | Whisper model: `base`, `small`, `medium`, `large-v3-turbo` |
| `--lang CODE` | `auto` | Whisper language: `auto` (detects Arabic + English per sentence), `en`, `ar`, … |
| `--keep-legacy-mcp` | off | keep the old `voice-mcp` MCP entry |
| `--no-commands` | off | don't copy the slash commands |

Re-running is safe: finished steps are skipped, settings are re-applied and the
services restarted.

## What gets installed

| Component | Where | Purpose |
|---|---|---|
| apt packages | system | `ffmpeg python3-dev libportaudio2 portaudio19-dev libasound2-dev libsdl2-dev cmake g++` — audio + Whisper build |
| uv / uvx | `~/.local/bin` | Python tool runner, used to launch the MCP server |
| VoiceMode CLI | `~/.local/bin/voicemode` (`uv tool install voice-mode`) | `voicemode service …`, diagnostics |
| Whisper.cpp + model | `~/.voicemode/services/whisper` | STT on `127.0.0.1:2022` |
| Kokoro FastAPI | `~/.voicemode/services/kokoro` | TTS on `127.0.0.1:8880` |
| systemd user units | `voicemode-whisper`, `voicemode-kokoro` | auto-start at login |
| Settings | `~/.voicemode/voicemode.env` | `VOICEMODE_WHISPER_MODEL`, `VOICEMODE_WHISPER_LANGUAGE` |
| Claude Code plugin `voicemode@voicemode` | `~/.claude/plugins/` (scope: user) | MCP server, skills, hooks, agent |
| Voice slash commands | `~/.claude/commands/` (from `claude/commands/` here) | `/talk-haiku`, `/talk-sonnet`, `/talk-opus`, `/whisper`, `/kokoro` |
| Switch state | `~/.voicemode/talk.state` | `WHISPER`, `KOKORO` |
| PATH line | `~/.zshrc`, `~/.bashrc`, `~/.profile` | so Claude Code can find `uv`/`uvx` |

### What the plugin provides

- **MCP server** `plugin:voicemode:voicemode` — runs `uv run voicemode`; tools
  `converse`, `service`, `pause_conversation`.
- **Skills / slash commands** — `/voicemode:converse`, `/voicemode:install`,
  `/voicemode:status`, `voicemode:voicemode`.
- **Agent** — `voicemode:voice-only`.
- **Hooks** — sound cues on tool use, stop, notifications, compact, permission requests.

The installer removes the old user-level MCP entry `voice-mcp` (`uvx voice-mcp`),
a duplicate of the plugin's server under a legacy package name.

## Voice commands

Three switches control everything. Their state is in `~/.voicemode/talk.state`
(`WHISPER=on|off`, `KOKORO=on|off`; default off/on).

| Command | What it does |
|---|---|
| `/talk-haiku`, `/talk-sonnet`, `/talk-opus` | Talk with Claude. Input and output depend on the switches below. |
| `./voice.sh whisper [on\|off]` (shell, no model tokens) | Speech input. **on** = speech to speech (Whisper in, Kokoro out, no text). **off** = built-in `/voice` (hold Space, release to send). |
| `./voice.sh kokoro [on\|off]` (shell, no model tokens) | Voice output. **on** = replies are read aloud by Kokoro. **off** = text only. |

How `/talk-*` behaves:

| WHISPER | KOKORO | Input | Output |
|---|---|---|---|
| off | on | built-in `/voice` (typed) | text in the terminal and read aloud |
| off | off | built-in `/voice` (typed) | text only |
| on | on | Whisper (spoken) | spoken only, no text |
| on | off | — | not allowed: `/talk` asks you to turn Kokoro on |

With `WHISPER=on`, turn `/voice` off first so the microphone isn't shared.
Say "stop talk" to end a session.

Example:
```
/kokoro on
/whisper off
/talk-haiku bm_george
```

## Languages

- **Your speech:** `--lang auto` lets Whisper detect Arabic or English each time.
  `base` is weak at this (it heard English as Korean/Arabic); `small` is the
  default, `medium` is better at Arabic but slower on CPU.
- **Claude's speech:** Kokoro has **no Arabic voice**. For Arabic replies use a TTS
  with Arabic voices — e.g. free `openai-edge-tts` (`ar-SA-HamedNeural`,
  `ar-EG-SalmaNeural`) or OpenAI — via `VOICEMODE_TTS_BASE_URLS` in `voicemode.env`.

## Speed

Measured on this CPU-only machine: Kokoro takes **8–25 s** before speaking;
Whisper ~1 s. The TTS is the bottleneck. Faster options:

| Option | Cost | Time to speak |
|---|---|---|
| `openai-edge-tts` (Docker, port 5050) | free | ~1 s |
| OpenAI `tts-1` | paid, cheap | ~1 s |
| Kokoro on GPU | free | ~1–2 s |

Gemini TTS was checked and rejected: free tier ≈ 10 requests/day.

## Sandbox (bwrap launcher)

Claude Code here runs inside a `bwrap` sandbox with an empty tmpfs home. The MCP
server starts inside it, so the launcher must expose:

```bash
--ro-bind-try "$HOME/.local/bin/uv"        "$HOME/.local/bin/uv"
--ro-bind-try "$HOME/.local/bin/uvx"       "$HOME/.local/bin/uvx"
--ro-bind-try "$HOME/.local/bin/voicemode" "$HOME/.local/bin/voicemode"
--ro-bind-try "$HOME/.local/share/uv"      "$HOME/.local/share/uv"   # voicemode's Python env
--bind-try    "$HOME/.cache/uv"            "$HOME/.cache/uv"
--bind-try    "$HOME/.voicemode"           "$HOME/.voicemode"
```

and **forward ports 2022 (Whisper) and 8880 (Kokoro)** — plus 5050 if you add
Edge TTS. Restart `claude` after changing the launcher; `/mcp` Reconnect is not
enough. Audio already works through `PULSE_SERVER=unix:/run/ai-audio/pulse`.

## Day-to-day: `voice.sh`

| Command | Does |
|---|---|
| `./voice.sh status` | port check + service status |
| `./voice.sh start` / `stop` / `restart` | both services |
| `./voice.sh logs kokoro` | last 80 log lines (or `whisper`) |
| `./voice.sh test` | speak a test sentence through Kokoro |
| `./voice.sh update` | upgrade CLI + plugin |
| `./voice.sh uninstall` | remove services, CLI, plugin (asks first) |

## Troubleshooting

| Symptom | Fix |
|---|---|
| `zsh: command not found: voicemode` | `source ~/.zshrc` — `~/.local/bin` not on PATH |
| MCP `Failed to spawn: voicemode` | sandbox can't see `~/.local/share/uv`; add the binds above |
| MCP "Executable not found: uvx" | Claude Code started without the PATH line / bind; restart it |
| `/voicemode:status` says Kokoro unavailable but `./voice.sh status` says up | port 8880 not forwarded into the sandbox |
| Whisper hears the wrong language | `./install.sh --model small --lang auto` (or `--lang en` / `--lang ar`) |
| `Exec format error: 'sudo'` | `/usr/bin/sudo` here is a shebang-less script calling `ksudo`; `install.sh` uses `ksudo` |
| Installer says python3-dev / libportaudio2 missing though installed | installer's `dpkg` check; `install.sh` bypasses it |
| `systemctl --user … Transport endpoint is not connected` | run from a real login session, not inside the sandbox |
| Kokoro "started but not yet listening" | normal — warm-up takes ~20–30 s |
| Kokoro log: `PytorchStreamReader failed reading zip archive` | model download was cut off; re-run `./install.sh` (moves the bad file aside) and restart Kokoro |
| Kokoro DOWN | `./voice.sh logs kokoro`; check memory (`journalctl -k \| grep -i oom`) |
