#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["anthropic", "requests", "pynput"]
# ///
"""Hold-to-talk voice chat: mic -> Whisper -> Claude -> Kokoro -> speakers.

Usage:
    ./chat                       # Haiku via your Claude Code login (no API key)
    ./chat --model claude-sonnet-5-5 --voice bm_george
    ./chat --enter               # Enter-to-start / Enter-to-stop instead of holding Space
    ./chat --project ~/Workspace/some-project   # talk about a project: Claude can read its files (read-only)
    ./chat --lang ar --replay-lang Arabic --tts edge --voice ar-SA-HamedNeural
                                 # you speak Arabic; Claude replies in Arabic; Edge TTS reads it
    ./chat --name trip-plan      # name this chat (default: date and time)
    ./chat --resume              # continue the most recent saved chat
    ./chat --resume trip-plan    # continue a named chat
    ./chat --api                 # use the paid Anthropic API (needs ANTHROPIC_API_KEY or ant auth login)

Keys (default):
    hold Space     record; release Space to send
    Ctrl+C         quit

The mode is chosen from XDG_SESSION_TYPE: x11 = hold Space, anything else (wayland) = Enter.
--enter forces Enter mode.

Needs: Whisper on 127.0.0.1:2022, Kokoro on 127.0.0.1:8880, ffmpeg (ffmpeg + ffplay).
By default Claude replies through `claude -p`, which uses your Claude Code login.
With --api, replies come from the Anthropic API and are billed as API tokens.
"""

import argparse
import json
import os
import queue
import signal
import subprocess
import tempfile
import time

import anthropic
import requests

HERE = os.path.dirname(os.path.abspath(__file__))  # app/
ROOT = os.path.dirname(HERE)                        # the voice project folder
# Claude Code setup used only by voice chat, kept apart from your normal Claude Code config.
CLAUDE_SETTINGS = os.path.join(HERE, "claude-settings.json")
CLAUDE_MCP = os.path.join(HERE, "mcp.json")

WHISPER_URL = "http://127.0.0.1:2022/v1/audio/transcriptions"
KOKORO_URL = "http://127.0.0.1:8880/v1/audio/speech"  # local Kokoro: English, Spanish, French, Hindi, ...
EDGE_URL = "http://127.0.0.1:5050/v1/audio/speech"    # openai-edge-tts server (Edge voices, incl. Arabic)
OPENAI_URL = "https://api.openai.com/v1/audio/speech"  # paid, needs OPENAI_API_KEY
TTS_DEFAULT_VOICE = {"kokoro": "af_heart", "edge": "en-US-AriaNeural", "openai": "alloy"}
SYSTEM = (
    "You are a voice assistant. Reply in 1-3 short sentences of plain spoken "
    "language: no lists, code, markdown, URLs or symbols."
)
MAX_HISTORY = 20  # messages kept (about 10 exchanges)
CHATS_DIR = os.path.join(ROOT, "chats")  # saved chats, kept apart from Claude Code sessions


def chat_path(name: str) -> str:
    return os.path.join(CHATS_DIR, f"{name}.json")


def latest_chat() -> str | None:
    if not os.path.isdir(CHATS_DIR):
        return None
    files = [f for f in os.listdir(CHATS_DIR) if f.endswith(".json")]
    if not files:
        return None
    newest = max(files, key=lambda f: os.path.getmtime(os.path.join(CHATS_DIR, f)))
    return newest[:-len(".json")]


def save_chat(name: str, history: list[dict], args: argparse.Namespace) -> None:
    os.makedirs(CHATS_DIR, exist_ok=True)
    data = {"model": args.model, "project": args.project, "history": history}
    with open(chat_path(name), "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)


class SpaceWatcher:
    """Global Space-bar events: 'down' on press, 'up' on release (needs X11 via pynput)."""

    def __init__(self) -> None:
        from pynput import keyboard  # imported here so --enter works without it

        self._kb = keyboard
        self.events: queue.Queue[str] = queue.Queue()
        self.listener = keyboard.Listener(on_press=self._on_press, on_release=self._on_release)
        self.listener.start()

    def _on_press(self, key) -> None:
        if key == self._kb.Key.space:
            self.events.put("down")  # auto-repeat sends extra 'down's while held; they are ignored

    def _on_release(self, key) -> None:
        if key == self._kb.Key.space:
            self.events.put("up")

    def wait(self, wanted: str) -> None:
        """Block until the wanted event arrives (short timeouts keep Ctrl+C responsive)."""
        while True:
            try:
                if self.events.get(timeout=0.2) == wanted:
                    return
            except queue.Empty:
                pass

    def stop(self) -> None:
        self.listener.stop()


def start_recording(path: str, device: str) -> subprocess.Popen:
    """Start recording mono 16 kHz WAV; stop it with stop_recording()."""
    fmt = ["-f", "pulse"] if device == "pulse" else ["-f", "alsa"]
    return subprocess.Popen(
        ["ffmpeg", "-loglevel", "error", *fmt, "-i", device,
         "-ac", "1", "-ar", "16000", "-y", path],
        stdin=subprocess.DEVNULL,
    )


def stop_recording(proc: subprocess.Popen) -> None:
    proc.send_signal(signal.SIGINT)  # lets ffmpeg finish the WAV header
    proc.wait()


def transcribe(path: str, lang: str) -> str:
    data = {"model": "whisper-1"}
    if lang != "auto":
        data["language"] = lang
    with open(path, "rb") as f:
        r = requests.post(WHISPER_URL, data=data, files={"file": f}, timeout=120)
    r.raise_for_status()
    return r.json().get("text", "").strip()


def speak(text: str, tts: str, voice: str, path: str) -> None:
    """Read the reply aloud with the chosen speech engine."""
    if tts == "kokoro":
        url, headers, model = KOKORO_URL, {}, "kokoro"
    elif tts == "edge":
        url, headers, model = EDGE_URL, {"Authorization": "Bearer local-key"}, "tts-1"
    else:
        url, headers, model = OPENAI_URL, {"Authorization": f"Bearer {os.environ['OPENAI_API_KEY']}"}, "tts-1"
    # Kokoro returns WAV; the Edge and OpenAI servers are asked for MP3 (widely supported).
    fmt = "wav" if tts == "kokoro" else "mp3"
    r = requests.post(
        url, headers=headers, timeout=300,
        json={"model": model, "input": text, "voice": voice, "response_format": fmt},
    )
    r.raise_for_status()
    with open(path, "wb") as f:
        f.write(r.content)
    subprocess.run(["ffplay", "-nodisp", "-autoexit", "-loglevel", "quiet", path])


def ensure_claude_setup() -> None:
    """Create the voice-chat Claude settings if missing: no plugins, no MCP servers."""
    if not os.path.exists(CLAUDE_SETTINGS):
        with open(CLAUDE_SETTINGS, "w") as f:
            json.dump({"enabledPlugins": {"voicemode@voicemode": False}}, f, indent=2)
    if not os.path.exists(CLAUDE_MCP):
        with open(CLAUDE_MCP, "w") as f:
            json.dump({"mcpServers": {}}, f, indent=2)


def ask_claude(history: list[dict], args: argparse.Namespace, client=None) -> str:
    """Reply to the last user message. Default: Claude Code's own login via print mode."""
    if args.api:
        msg = client.messages.create(
            model=args.model, max_tokens=300, system=SYSTEM, messages=history,
        )
        return "".join(b.text for b in msg.content if b.type == "text").strip()

    lines = [f"{'User' if m['role'] == 'user' else 'Assistant'}: {m['content']}" for m in history[:-1]]
    prompt = ("Conversation so far:\n" + "\n".join(lines) + "\n\n" if lines else "")
    prompt += f"User: {history[-1]['content']}\nAssistant:"

    system = SYSTEM
    cmd = ["claude", "-p", "--model", args.model,
           "--no-session-persistence",
           # voice-chat-only setup: no MCP servers, no voicemode plugin (see ensure_claude_setup)
           "--strict-mcp-config", "--mcp-config", CLAUDE_MCP,
           "--settings", CLAUDE_SETTINGS]
    cwd = None
    if args.project:  # read-only access to one project folder
        system += " You can read files in the project folder to answer; never edit or run anything."
        cmd += ["--tools", "Read,Glob,Grep", "--add-dir", args.project]
        cwd = args.project
    else:
        cmd += ["--tools", ""]
    cmd += ["--system-prompt", system]

    proc = subprocess.run(cmd, input=prompt, capture_output=True, text=True, timeout=180, cwd=cwd)
    if proc.returncode != 0:
        raise RuntimeError(proc.stderr.strip() or "claude exited with an error")
    return proc.stdout.strip()


def capture(args: argparse.Namespace, watcher, wav_in: str) -> bool:
    """Record one utterance into wav_in. Returns False if the user asked to quit."""
    if watcher is None:  # --enter mode
        if input("Press Enter to talk (q to quit): ").strip().lower() == "q":
            return False
        proc = start_recording(wav_in, args.input)
        input("   ● recording... press Enter to stop ")
    else:  # hold-to-talk
        print("Hold Space to talk. Release to send. Ctrl+C to quit.")
        watcher.wait("down")
        proc = start_recording(wav_in, args.input)
        print("   ● recording... release Space to send", flush=True)
        watcher.wait("up")
    stop_recording(proc)
    return True


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--model", default="claude-haiku-5-5", help="Claude model id")
    ap.add_argument("--tts", choices=["kokoro", "edge", "openai"], default="kokoro",
                    help="speech engine: kokoro (local, no Arabic), edge (local Edge TTS server on :5050, "
                         "Arabic voices), openai (paid, OPENAI_API_KEY)")
    ap.add_argument("--voice", help="voice for the chosen --tts (default: af_heart / en-US-AriaNeural / alloy)")
    ap.add_argument("--lang", default="auto", help="input language for Whisper: auto, en, ar, ...")
    ap.add_argument("--replay-lang", dest="replay_lang", metavar="LANG",
                    help="language Claude replies in, e.g. Arabic; sent with the first message of a chat")
    ap.add_argument("--input", default="pulse", help="ffmpeg input device (pulse, or an ALSA device such as default)")
    ap.add_argument("--enter", action="store_true", help="Enter to start and stop, instead of holding Space")
    ap.add_argument("--project", help="folder Claude may read (read-only) while you talk about it")
    ap.add_argument("--name", help="name for this chat (default: date and time)")
    ap.add_argument("--resume", nargs="?", const="latest", default=None, metavar="NAME",
                    help="continue a saved chat; without NAME, the most recent one")
    ap.add_argument("--api", action="store_true",
                    help="use the Anthropic API (billed per token) instead of your Claude Code login")
    ap.add_argument("--no-speak", action="store_true", help="print replies only, do not read them aloud")
    ap.add_argument("--needs", action="store_true", help=argparse.SUPPRESS)  # used by ./chat: list services
    args = ap.parse_args()
    if not args.voice:
        # Edge needs a voice in the reply's language (an English voice cannot read Arabic text)
        if args.tts == "edge" and (args.lang or "").startswith("ar"):
            args.voice = "ar-SA-HamedNeural"
        else:
            args.voice = TTS_DEFAULT_VOICE[args.tts]
    if args.tts == "openai" and not os.environ.get("OPENAI_API_KEY"):
        ap.error("--tts openai needs OPENAI_API_KEY in the environment")
    if args.needs:  # ./chat asks which local services this chat needs
        needs = ["whisper"]
        if not args.no_speak and args.tts in ("kokoro", "edge"):
            needs.append(args.tts)
        print(" ".join(needs))
        return
    if args.project:
        args.project = os.path.abspath(os.path.expanduser(args.project))
        if not os.path.isdir(args.project):
            ap.error(f"--project: not a folder: {args.project}")
        if args.api:
            ap.error("--project works with your Claude Code login, not --api")

    history: list[dict] = []
    if args.resume is not None:
        name = latest_chat() if args.resume == "latest" else args.resume
        if not name or not os.path.exists(chat_path(name)):
            ap.error("no saved chat to resume" if not name else f"no saved chat named '{name}'")
        with open(chat_path(name), encoding="utf-8") as f:
            history = json.load(f).get("history", [])
        print(f"Resuming chat '{name}' ({len(history)} messages)")
    else:
        name = args.name or time.strftime("%Y%m%d-%H%M%S")

    # Hold Space works only on X11; Wayland blocks global key listening. Pick by session type.
    session = os.environ.get("XDG_SESSION_TYPE", "").lower()
    watcher = None
    if args.enter:
        pass
    elif session == "x11":
        try:
            watcher = SpaceWatcher()
        except Exception as e:  # pynput missing or no display
            print(f"Hold-to-talk unavailable ({e}). Using Enter mode.\n")
    else:
        print(f"Session '{session or 'unknown'}': hold-to-talk needs X11, so using Enter mode. "
              "Use --enter to choose it explicitly.\n")

    client = anthropic.Anthropic() if args.api else None
    if not args.api:
        ensure_claude_setup()
    workdir = tempfile.mkdtemp(prefix="voice_chat_")
    wav_in = os.path.join(workdir, "in.wav")
    wav_out = os.path.join(workdir, "out.wav")
    print(f"Voice chat with {args.model} · {args.tts} voice {args.voice} · "
          f"{'hold Space to talk' if watcher else 'Enter to talk'} · Ctrl+C to quit\n")

    try:
        while True:
            try:
                if not capture(args, watcher, wav_in):
                    break
            except (EOFError, KeyboardInterrupt):
                break

            try:
                text = transcribe(wav_in, args.lang)
                if not text:
                    print("   (nothing heard)\n")
                    continue
                print(f"You: {text}")

                content = text
                if args.replay_lang and not history:  # first message of a new chat
                    content = f"(Reply in {args.replay_lang}.) {text}"
                history.append({"role": "user", "content": content})
                history = history[-MAX_HISTORY:]
                reply = ask_claude(history, args, client)
                history.append({"role": "assistant", "content": reply})
                history = history[-MAX_HISTORY:]
                save_chat(name, history, args)
                print(f"Claude: {reply}\n")

                if not args.no_speak:
                    speak(reply, args.tts, args.voice, wav_out)
            except requests.ConnectionError as e:
                print(f"   Whisper or the speech service is not reachable ({e}). Check ./main status.\n")
            except RuntimeError as e:  # claude -p failed (e.g. not logged in)
                print(f"   Claude error: {e}\n")
                if history and history[-1]["role"] == "user":
                    history.pop()
            except TypeError as e:  # SDK raises this when no credentials are found
                if "authentication" not in str(e).lower():
                    raise
                print("   No Anthropic credentials found. Run `ant auth login` (browser sign-in),"
                      " or export ANTHROPIC_API_KEY, then try again.\n")
                if history and history[-1]["role"] == "user":
                    history.pop()
            except anthropic.APIError as e:
                print(f"   Claude API error: {e}\n")
                if history and history[-1]["role"] == "user":
                    history.pop()  # keep history alternating after a failed call
            except subprocess.TimeoutExpired:
                print("   Claude took too long (over 3 minutes). Try again.\n")
            except (subprocess.SubprocessError, OSError) as e:
                print(f"   Audio error ({e}). Is ffmpeg/ffplay installed and the mic available?\n")
    finally:
        if watcher:
            watcher.stop()
    if history:
        print(f"Saved chat '{name}'. Resume with: ./chat --resume {name}")
    print("Bye.")


if __name__ == "__main__":
    main()
