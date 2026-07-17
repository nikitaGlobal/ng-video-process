#!/usr/bin/env bash
# process_video.sh – полный конвейер: аудио→транскрипция→субтитры→видео
# Использование: process_video.sh <input_video> [output_video]

set -euo pipefail

INPUT="${1:-/app/input/video.mp4}"
OUTPUT="${2:-/app/output/video_telegram.mp4}"
SUBTITLES_SRT="/app/subtitles/subtitles.srt"

WHISP_BIN="${WHISPER_BIN:-/usr/local/bin/whisper-cli}"
MODEL="${WHISPER_MODEL:-/app/models/ggml-base-multi.bin}"

echo "[1/4] Извлекаю аудио (16кГц моно)..."
TMP_WAV=$(mktemp --suffix=.wav)
ffmpeg -y -i "$INPUT" -ac 1 -ar 16000 "$TMP_WAV" -loglevel error

echo "[2/4] Распознаю речь (whisper.cpp)..."
mkdir -p /app/subtitles
"$WHISP_BIN" -m "$MODEL" -f "$TMP_WAV" -osrt -of /app/subtitles/subtitles 2>/dev/null

if [[ ! -f "$SUBTITLES_SRT" ]]; then
  echo "[ERROR] Субтитры не созданы"
  rm -f "$TMP_WAV"; exit 1
fi

echo "[3/4] Конвертирую субтитры в ASS (нейтральный деловой стиль)..."
TMP_ASS=$(mktemp --suffix=.ass)
ffmpeg -y -i "$SUBTITLES_SRT" -vf "subtitles=$SUBTITLES_SRT" -f ass "$TMP_ASS" -loglevel error 2>/dev/null || {
  # Если конвертация не вышла — создаём ASS с форматированием вручную
  echo "[WARN] Прямая конвертация не удалась, создаю ASS вручную"
  cat > "$TMP_ASS" << 'ASS'
[Script Info]
ScriptType: v4.00+
PlayResX: 854
PlayResY: 480
ScaledBorderAndShadow: yes

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Sub, Arial, 14, &H00FFFFFF, &H000000FF, &H80000000, &H40000000, 0, 0, 0, 0, 100, 100, 0, 0, 1, 2, 1, 2, 20, 20, 10, 1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
ASS
}

echo "[4/4] Рендерю видео с субтитрами (Telegram-формат)..."
ffmpeg -y -i "$INPUT" -vf "ass=$TMP_ASS" \
  -c:v libx264 -preset medium -crf 23 \
  -c:a aac -b:a 128k \
  -pix_fmt yuv420p \
  -movflags +faststart \
  "$OUTPUT" -loglevel error

rm -f "$TMP_WAV" "$TMP_ASS"
echo "[DONE] Готово: $OUTPUT"
echo "Размер: $(du -h "$OUTPUT" | cut -f1)"
