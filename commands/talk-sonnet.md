---
description: Talk with Claude (Sonnet) — input via Whisper if WHISPER=on (`./chat whisper`), else built-in /voice; output via Kokoro if KOKORO=on (`./chat kokoro`)
argument-hint: "[voice] [message]"
model: sonnet
allowed-tools: Read, mcp__plugin_voicemode_voicemode__converse
---

# /talk-sonnet (Sonnet)

Arguments: `$ARGUMENTS`

## Step 0: read the switches

Read `~/.voicemode/talk.state` (expand `~` to the user's home folder). Keys:
- `WHISPER=on|off`
- `KOKORO=on|off`

If the file is missing, use WHISPER=off and KOKORO=on.

## Step 1: arguments

- If the first word looks like a voice id (lowercase `xx_name`, e.g. `af_sky`,
  `bm_george`, or an OpenAI voice like `nova`), use it as `voice` on every converse call.
- Other words are the opening message. With none, open with a short greeting.

## Mode A: WHISPER=on (speech to speech)

- Requires KOKORO=on. If KOKORO=off, print one line: "Whisper needs Kokoro on. Run `./chat kokoro on` in a terminal." and stop.
- Speak and listen only: no text in, no text out.
- Each reply: call `converse` with `message` = your reply (1–2 short sentences, plain speech)
  and `wait_for_response: true`. The result is the user's next words; treat it as their
  message and call `converse` again with your answer. Keep looping in this same turn.
- If a result is empty or garbled, ask once to repeat. If it's garbled twice in a row, say goodbye.
- End when the user says "stop talk", "end talk", "exit" or goodbye: speak one short goodbye
  with `wait_for_response: false` and stop.

## Mode B: WHISPER=off (built-in /voice)

- The user types by speaking through /voice (hold Space, release to send). Each message is a new turn.
- Start: reply with one or two short sentences, then print: `Talk mode on — hold Space to speak (turn /voice on first). Say "stop talk" to end.`
- Each reply: write 1–2 short sentences of plain speech in the terminal.
  - If KOKORO=on: also call `converse` with `wait_for_response: false` and the same text.
  - If KOKORO=off: text only, no voice call.
- Never set `wait_for_response: true` in this mode.
- End when the user says "stop talk", "end talk", "exit" or goodbye: print one short goodbye and stop.

## Rules (both modes)

- Plain speech: no lists, code, markdown, URLs or symbols.
- Ask at most one question per turn.
- Do not use other tools. If the user asks for real work, tell them to end talk mode first.
