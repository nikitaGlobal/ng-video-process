#!/usr/bin/env bash
# process_video.sh – полный конвейер: аудио→транскрипция→субтитры→видео
# Использование: process_video.sh <input_video> [output_video]

set -euo pipefail

INPUT="${1:-/app/input/video.mp4}"
OUTPUT="${2:-/app/output/video_telegram.mp4}"
SUBTITLES_SRT="/app/subtitles/subtitles.srt"

WHISP_BIN="${WHISPER_BIN:-/usr/local/bin/whisper-cli}"
MODEL="${WHISPER_MODEL:-/app/models/ggml-base.bin}"
LANG="${WHISPER_LANG:-ru}"

STEPS=4
# Если есть AI API-ключ — добавляем шаг пост-обработки
AI_KEY_FILE="${AI_API_KEY_FILE:-/run/secrets/ai_api_key}"
AI_PROVIDER="${AI_PROVIDER:-openrouter}"
if [[ -f "$AI_KEY_FILE" ]]; then
  STEPS=5
fi

echo "[1/$STEPS] Извлекаю аудио (16кГц моно)..."
TMP_WAV=$(mktemp --suffix=.wav)
ffmpeg -y -i "$INPUT" -ac 1 -ar 16000 "$TMP_WAV" -loglevel error

echo "[2/$STEPS] Распознаю речь (whisper.cpp)..."
mkdir -p /app/subtitles
"$WHISP_BIN" -m "$MODEL" -f "$TMP_WAV" -l "$LANG" -osrt -of /app/subtitles/subtitles 2>/dev/null

if [[ ! -f "$SUBTITLES_SRT" ]]; then
  echo "[ERROR] Субтитры не созданы"
  rm -f "$TMP_WAV"; exit 1
fi

CURRENT_STEP=3
if [[ -f "$AI_KEY_FILE" ]]; then
  echo "[3/$STEPS] Исправляю орфографию и контекст ($AI_PROVIDER)..."
  FIXED_SRT="/app/subtitles/subtitles_fixed.srt"
  AI_API_KEY_FILE="$AI_KEY_FILE" AI_PROVIDER="$AI_PROVIDER" \
    python3 /app/scripts/fix_srt.py "$SUBTITLES_SRT" "$FIXED_SRT" || {
    echo "[WARN] Исправление не удалось, использую исходные субтитры"
  }
  if [[ -f "$FIXED_SRT" ]]; then
    SUBTITLES_SRT="$FIXED_SRT"
  fi
  CURRENT_STEP=4
fi

echo "[$CURRENT_STEP/$STEPS] Конвертирую SRT в ASS..."
TMP_ASS=$(mktemp --suffix=.ass)
ffmpeg -y -i "$SUBTITLES_SRT" "$TMP_ASS" -loglevel error 2>/dev/null || {
  echo "[WARN] Конвертация SRT→ASS не удалась. Рендерю напрямую с SRT."
  rm -f "$TMP_ASS"
  TMP_ASS=""
}

FINAL_STEP=$((CURRENT_STEP + 1))
echo "[$FINAL_STEP/$STEPS] Рендерю видео с субтитрами (Telegram-формат)..."
if [[ -n "$TMP_ASS" ]]; then
  ffmpeg -y -i "$INPUT" -vf "ass=$TMP_ASS" \
    -c:v libx264 -preset medium -crf 23 \
    -c:a aac -b:a 128k \
    -pix_fmt yuv420p \
    -movflags +faststart \
    "$OUTPUT" -loglevel error
else
  ffmpeg -y -i "$INPUT" -vf "subtitles=$SUBTITLES_SRT" \
    -c:v libx264 -preset medium -crf 23 \
    -c:a aac -b:a 128k \
    -pix_fmt yuv420p \
    -movflags +faststart \
    "$OUTPUT" -loglevel error
fi

rm -f "$TMP_WAV" "$TMP_ASS"
echo "[DONE] Готово: $OUTPUT"
echo "Размер: $(du -h "$OUTPUT" | cut -f1)"
