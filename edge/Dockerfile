# Edge TTS wrapper: the published image ships an old edge-tts that Microsoft
# now rejects (HTTP 403). Upgrade it at build time.
FROM travisvn/openai-edge-tts:latest
RUN python -m pip install --no-cache-dir -U edge-tts
