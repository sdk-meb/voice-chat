# VoiceMode + voice chat for Claude Code

Three entry points, kept separate:

| Script | What it manages |
|---|---|
| `./main` | Local services: **Whisper** (speech to text, port 2022) and **Kokoro** (text to speech, port 8880) |
| `./voice-plugin` | The Claude Code **plugin** (MCP server, skills, hooks) and our **slash commands** |
| `./chat` | **Voice chat** with Claude (`voice_chat.py`) and its settings |

## First-time setup

```bash
./main install              # packages, uv, VoiceMode CLI, Whisper (small), Kokoro, services
./voice-plugin add          # Claude Code plugin (MCP server, skills, hooks)
./voice-plugin install      # slash commands: /talk-haiku, /talk-sonnet, /talk-opus
./chat install              # check ffmpeg, uv, claude; create the chat setup files
```
Then restart Claude Code.

Options: `./main install --model medium --lang auto` (Whisper model and language; `--lang en` or `--lang ar` to fix one language).

## ./main — services

| Command | Does |
|---|---|
| `./main install [--model M] [--lang L]` | installs and configures Whisper and Kokoro, enables and starts them |
| `./main start` / `stop` / `restart` | both services |
| `./main status` | port check and service status |
| `./main logs [whisper\|kokoro]` | last 80 log lines |

Kokoro takes up to 30 seconds to warm up. If its log shows `PytorchStreamReader failed reading zip archive`, the model download was cut off. `./main install` moves the bad file aside and downloads it again.

## ./voice-plugin — plugin and commands

| Command | Does |
|---|---|
| `./voice-plugin add` | adds the marketplace and installs `voicemode@voicemode`; removes the old `voice-mcp` duplicate |
| `./voice-plugin install` | copies `commands/*.md` to `~/.claude/commands` |
| `./voice-plugin remove` | uninstalls the plugin and deletes our commands (keeps settings and services) |
| `./voice-plugin purge` | `remove`, then optionally deletes `~/.voicemode/voicemode.env` and `talk.state` (asks first) |

## ./chat — voice chat

```bash
./chat                      # talk: Whisper in, Claude, Kokoro out (default Haiku)
./chat --model claude-sonnet-5-5 --voice bm_george
./chat --api                # paid Anthropic API instead of your Claude Code login
./chat whisper [on|off]     # switch speech input for /talk-* commands
./chat kokoro [on|off]      # switch voice output for /talk-* commands
```

`./chat` runs Claude through `claude -p` with your Claude Code login, so it needs no API key. It uses `voice_chat.claude-settings.json` and `voice_chat.mcp.json`, which turn off the voicemode plugin and MCP servers for those calls only. Your normal Claude Code setup is unchanged.

Keys: Enter starts recording, Enter again stops and sends, `q` quits.

## Slash commands in Claude Code

| Command | You speak with | Claude answers | Notes |
|---|---|---|---|
| `/talk-haiku`, `/talk-sonnet`, `/talk-opus` | built-in `/voice` (hold Space, release to send) | text, and Kokoro if `KOKORO=on` | turn `/voice` on first |
| same, with `WHISPER=on` | Whisper, hands-free | Kokoro only, no text | turn `/voice` off first; needs `KOKORO=on` |

Switches live in `~/.voicemode/talk.state` (`WHISPER=off`, `KOKORO=on` by default). Change them with `./chat whisper` and `./chat kokoro`, which run in the shell and use no model tokens.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `command not found: voicemode` | `source ~/.zshrc`; `~/.local/bin` must be on PATH |
| Plugin shows "Failed to spawn: voicemode" | the sandbox can't see `~/.local/share/uv`; mount it (see the launcher notes) |
| `/voicemode:status` says Kokoro unavailable but `./main status` says up | port 8880 is not forwarded into the sandbox |
| Whisper hears the wrong language | `./main install --lang auto` (or `en` / `ar`), then `./main restart` |
| `./chat` says no credentials or claude error | log in to Claude Code (`claude`, then `/login`) |
| Claude replies don't appear in `./chat` | check the `claude -p` error shown; the voicemode plugin is disabled for these calls by `voice_chat.claude-settings.json` |
