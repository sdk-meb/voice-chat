#!/usr/bin/env bash
# Control VoiceMode local services.
# Usage: ./voice.sh {start|stop|restart|status|logs [whisper|kokoro]|test|update|uninstall}
#        ./voice.sh whisper [on|off]   (flip if omitted)  — speech input for /talk-*
#        ./voice.sh kokoro  [on|off]   (flip if omitted)  — voice output for /talk-*
# Switch state: ~/.voicemode/talk.state. These run in the shell: no model tokens.
set -uo pipefail
export PATH="$HOME/.local/bin:$PATH"
SERVICES=(whisper kokoro)

check_port() {  # name port path
  if curl -s -m 3 -o /dev/null "http://127.0.0.1:$2$3"; then
    printf '  \033[32m●\033[0m %-8s http://127.0.0.1:%s  up\n' "$1" "$2"
  else
    printf '  \033[31m●\033[0m %-8s http://127.0.0.1:%s  DOWN\n' "$1" "$2"; return 1
  fi
}

case "${1:-status}" in
  start|stop|restart)
    for s in "${SERVICES[@]}"; do voicemode service "$1" "$s"; done ;;
  status)
    rc=0
    check_port whisper 2022 /       || rc=1
    check_port kokoro  8880 /v1/models || rc=1
    for s in "${SERVICES[@]}"; do voicemode service status "$s" 2>&1 | tail -n +1; done
    exit $rc ;;
  logs)
    s="${2:-kokoro}"
    journalctl --user -u "voicemode-$s" -n 80 --no-pager 2>/dev/null \
      || voicemode service logs "$s" ;;
  test)
    voicemode diag info 2>/dev/null || true
    curl -s -m 30 http://127.0.0.1:8880/v1/audio/speech \
      -H 'Content-Type: application/json' \
      -d '{"model":"kokoro","input":"Voice mode is working.","voice":"af_sky"}' \
      -o /tmp/voicemode-test.mp3 && ffplay -nodisp -autoexit -loglevel quiet /tmp/voicemode-test.mp3 ;;
  update)
    uv tool upgrade voice-mode
    command -v claude >/dev/null && claude plugin update voicemode@voicemode || true ;;
  uninstall)
    read -rp "Remove VoiceMode services, CLI and plugin? [y/N] " a; [[ $a == [yY] ]] || exit 0
    for s in "${SERVICES[@]}"; do voicemode service stop "$s"; voicemode service disable "$s"; done
    rm -rf "$HOME/.voicemode/services"
    command -v claude >/dev/null && claude plugin uninstall voicemode@voicemode || true
    uv tool uninstall voice-mode ;;
  whisper|kokoro)
    key=$(echo "$1" | tr a-z A-Z); f="$HOME/.voicemode/talk.state"
    mkdir -p "$(dirname "$f")"; [ -f "$f" ] || printf 'WHISPER=off\nKOKORO=on\n' > "$f"
    cur=$(sed -n "s/^${key}=//p" "$f"); new="${2:-}"
    if [[ "$new" != on && "$new" != off ]]; then [[ "$cur" == on ]] && new=off || new=on; fi
    sed -i "s/^${key}=.*/${key}=${new}/" "$f"
    if [[ "$key" == WHISPER ]]; then
      [[ $new == on ]] && echo "Whisper is on. Turn /voice off. /talk-* runs speech to speech." \
                       || echo "Whisper is off. Turn /voice on. /talk-* uses built-in /voice."
    else
      [[ $new == on ]] && echo "Kokoro is on. Replies will be read aloud." \
                       || echo "Kokoro is off. Replies will be text only."
    fi ;;
  *) sed -n 2,6p "$0"; exit 1 ;;
esac
