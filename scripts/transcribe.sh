#!/usr/bin/env bash
# transcribe.sh – извлекает аудио → распознаёт whisper.cpp → пишет сырой текст
# Использование: transcribe.sh <input_video> <output_txt>

set -euo pipefail
VIDEO="$1"; OUT_TXT="$2"
WHISP_BIN="${WHISPER_BIN:-/usr/local/bin/whisper-cli}"
MODEL="${WHISPER_MODEL:-/app/models/ggml-base-multi.bin}"

TMP_WAV=$(mktemp -u --suffix=.wav)
ffmpeg -y -i "$VIDEO" -ac 1 -ar 16000 "$TMP_WAV" -loglevel error

"$WHISP_BIN" -m "$MODEL" -f "$TMP_WAV" -otxt -of "$(dirname "$OUT_TXT")/$(basename "$OUT_TXT" .txt)" 2>/dev/null

rm -f "$TMP_WAV"
echo "[OK] Transcript: $OUT_TXT"
