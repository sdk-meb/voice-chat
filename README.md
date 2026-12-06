# VoiceMode + voice chat for Claude Code

Three entry points, each with install and uninstall:

| Script | What it manages |
|---|---|
| `./main` | Local services, started on demand: **Whisper** (speech to text, :2022), **Kokoro** (text to speech, :8880), **Edge TTS** (Arabic voices, Docker, :5050) |
| `./voice-plugin` | The Claude Code **plugin** (MCP server, skills, hooks) and our **slash commands** |
| `./chat` | **Voice chat** with Claude (`app/voice_chat.py`) and its setup files |

## Layout

```
voice/
├── main             services
├── chat             voice chat
├── voice-plugin     plugin and slash commands
├── lib/common.sh    helpers shared by the three scripts
├── app/             voice_chat.py, and the Claude setup files it uses
├── edge/            Dockerfile and docker-compose.yml for Edge TTS
├── commands/        /talk-haiku, /talk-sonnet, /talk-opus (copied to ~/.claude/commands)
└── chats/           saved voice chats (created on first use)
```

## First-time setup

```bash
./main install              # packages, uv, VoiceMode CLI, Whisper (small), Kokoro, Edge image
./voice-plugin add          # Claude Code plugin (MCP server, skills, hooks)
./voice-plugin install      # slash commands: /talk-haiku, /talk-sonnet, /talk-opus
./chat install              # check ffmpeg, uv, claude; create the chat setup files
```
Then restart Claude Code.

Options: `./main install --model medium --lang auto` (Whisper model and language; `--lang en` or `--lang ar` to fix one language). `--no-edge` skips the Edge image.

Nothing runs at boot. `./chat` starts the services it needs and stops them when it exits.

## ./main: services

| Command | Does |
|---|---|
| `./main install [--model M] [--lang L] [--no-edge]` | installs Whisper, Kokoro and the Edge image. Nothing is left running, and nothing starts at boot |
| `./main start` / `stop` / `restart` `[whisper\|kokoro\|edge]` | all services, or only the ones named |
| `./main status` | up/down for each service |
| `./main check whisper\|kokoro\|edge` | exit 0 if that service is up |
| `./main logs [whisper\|kokoro]` | last 80 log lines |
| `./main uninstall [whisper\|kokoro\|edge] [-y]` | stops and removes the programs (Edge: container and local image). Keeps models and settings |
| `./main purge [-y]` | uninstall everything, then delete `~/.voicemode` (models, settings, logs) and the voice-mode CLI. Each step asks first |

Kokoro takes up to 30 seconds to warm up. If its log shows `PytorchStreamReader failed reading zip archive`, the model download was cut off. `./main install` moves the bad file aside and downloads it again.

The `/talk-*` commands don't start anything. Run `./main start` before using them and `./main stop` when you're done.

Kept by `./main purge`: apt packages (ffmpeg, portaudio, ...), uv and Docker.

## ./voice-plugin: plugin and commands

| Command | Does |
|---|---|
| `./voice-plugin add` | adds the marketplace and installs `voicemode@voicemode`; removes the old `voice-mcp` duplicate |
| `./voice-plugin install` | copies `commands/*.md` to `~/.claude/commands` |
| `./voice-plugin uninstall` (or `remove`) | uninstalls the plugin, removes the marketplace entry and our commands |
| `./voice-plugin purge` | `uninstall`, plus any leftover `voice-mcp` entry |

Settings and services are not touched here. Use `./main purge` and `./chat purge` for those.

## ./chat: voice chat

```bash
./chat                      # talk: Whisper in, Claude, Kokoro out (default Haiku)
./chat run -h               # all options
./chat --model claude-sonnet-5-5 --voice bm_george
./chat --api                # paid Anthropic API instead of your Claude Code login
./chat whisper [on|off]     # switch speech input for /talk-* commands
./chat kokoro [on|off]      # switch voice output for /talk-* commands
./chat uninstall [-y]       # remove the setup files and talk.state (recreated on next run)
./chat purge [-y]           # uninstall, and delete saved chats (asks first)
```

Before starting, `./chat` asks `app/voice_chat.py --needs` which services the chat uses. It starts only the ones that are down and stops those again when the chat exits, including on Ctrl+C. An invalid option is rejected before anything starts.

`./chat` runs Claude through `claude -p` with your Claude Code login, so it needs no API key. It uses `app/claude-settings.json` and `app/mcp.json`, which turn off the voicemode plugin and MCP servers for those calls only. Your normal Claude Code setup is unchanged.

Keys: Enter starts recording, Enter again stops and sends, `q` quits.

## Edge TTS (Arabic voices)

Kokoro has no Arabic voice. Edge TTS is a Docker container that speaks with Microsoft Edge voices, free and online.

- `./main install` builds the image from `edge/docker-compose.yml` and `edge/Dockerfile`. The Dockerfile upgrades `edge-tts` on top of `travisvn/openai-edge-tts:latest`, because the published image's old version gets HTTP 403 from Microsoft.
- `./chat --tts edge` starts it on `127.0.0.1:5050` for that chat and stops it on exit. `./main start edge` and `./main stop edge` do it by hand.
- Docker with the compose plugin is needed. Your user must be able to run it: `sudo usermod -aG docker $USER`, then log in again.

```bash
./chat --lang ar --replay-lang Arabic --tts edge
```

With `--lang ar`, Edge uses `ar-SA-HamedNeural` (male) by default. `ar-EG-SalmaNeural` (female) is another option, set with `--voice`. An English voice cannot read Arabic text and returns HTTP 500.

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
| `./chat` says a service did not start | `./main logs whisper` (or `kokoro`, `edge`) shows why |
| `./chat` says no credentials or claude error | log in to Claude Code (`claude`, then `/login`) |
| Claude replies don't appear in `./chat` | check the `claude -p` error shown; the voicemode plugin is disabled for these calls by `app/claude-settings.json` |
| Edge returns HTTP 500 | Arabic text with an English voice; use `--lang ar` or `--voice ar-SA-HamedNeural`. If it still fails, `docker logs voicemode-edge-tts` |
