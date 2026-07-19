#!/usr/bin/env bash
# process_video.sh – полный конвейер: аудио→транскрипция→субтитры→видео
# Использование:
#   process_video.sh <input_video> [output_video] [--pretext "текст"] [--logo logo.png]

set -euo pipefail

INPUT=""
OUTPUT=""
PRETEXT=""
LOGO=""

# Парсинг аргументов
while [[ $# -gt 0 ]]; do
  case "$1" in
    --pretext)
      PRETEXT="$2"; shift 2 ;;
    --logo)
      LOGO="$2"; shift 2 ;;
    -*)
      echo "Unknown option: $1" >&2; exit 1 ;;
    *)
      if [[ -z "$INPUT" ]]; then
        INPUT="$1"
      elif [[ -z "$OUTPUT" ]]; then
        OUTPUT="$1"
      else
        echo "Too many arguments" >&2; exit 1
      fi
      shift ;;
  esac
done

INPUT="${INPUT:-/app/input/video.mp4}"
OUTPUT="${OUTPUT:-/app/output/video_telegram.mp4}"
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

# --- Подготовка логотипа ---
LOGO_PATH=""
if [[ -n "$LOGO" ]]; then
  # Если лого — URL, скачиваем
  if [[ "$LOGO" =~ ^https?:// ]]; then
    LOGO_PATH=$(mktemp --suffix=.png)
    echo "[*] Скачиваю логотип..."
    curl -sL -o "$LOGO_PATH" "$LOGO" || {
      echo "[WARN] Не удалось скачать логотип: $LOGO"
      LOGO_PATH=""
    }
  else
    LOGO_PATH="$LOGO"
  fi
fi

# Собираем filter_complex
VIDEO_FILTER=""
NEED_FILTER_COMPLEX=false

# Базовая цепочка: субтитры
if [[ -n "$TMP_ASS" ]]; then
  SUB_FILTER="ass=$TMP_ASS"
else
  SUB_FILTER="subtitles=$SUBTITLES_SRT"
fi

# Если есть pretext или logo — используем filter_complex для слоёв
if [[ -n "$PRETEXT" || -n "$LOGO_PATH" ]]; then
  NEED_FILTER_COMPLEX=true

  # Получаем размеры видео
  W=$(ffprobe -v error -select_streams v:0 -show_entries stream=width -of csv=p=0 "$INPUT")
  H=$(ffprobe -v error -select_streams v:0 -show_entries stream=height -of csv=p=0 "$INPUT")
  LOGO_W=$((W * 15 / 100))  # 15% ширины

  FILTERS="[0:v]${SUB_FILTER}[subbed]"

  if [[ -n "$LOGO_PATH" ]]; then
    FILTERS="${FILTERS};[subbed][1:v]overlay=${W}-${LOGO_W}-20:20[withlogo]"
    LAST_STREAM="[withlogo]"
  else
    LAST_STREAM="[subbed]"
  fi

  if [[ -n "$PRETEXT" ]]; then
    # Экранируем кавычки и двоеточия для drawtext
    SAFE_TEXT=$(echo "$PRETEXT" | sed "s/:/\\\\:/g; s/'/\\\\\\\\\\'/g")
    FILTERS="${FILTERS};${LAST_STREAM}drawtext=text='${SAFE_TEXT}':fontcolor=white@0.8:fontsize=h/20:box=1:boxcolor=black@0.5:boxborderw=10:x=(w-text_w)/2:y=h-th-60:enable='between(t,0,6)'[out]"
    LAST_STREAM="[out]"
  else
    FILTERS="${FILTERS};${LAST_STREAM}copy[out]"
  fi
else
  # Только субтитры, без фильтр-комплекса
  VIDEO_FILTER="$SUB_FILTER"
fi

FINAL_STEP=$((CURRENT_STEP + 1))
echo "[$FINAL_STEP/$STEPS] Рендерю видео с субтитрами (Telegram-формат)..."

FFMPEG_INPUTS=(-i "$INPUT")
if [[ -n "$LOGO_PATH" ]]; then
  FFMPEG_INPUTS+=(-i "$LOGO_PATH")
fi

FFMPEG_ARGS=(
  -c:v libx264 -preset medium -crf 23
  -c:a aac -b:a 128k
  -pix_fmt yuv420p
  -movflags +faststart
)

if $NEED_FILTER_COMPLEX; then
  ffmpeg -y "${FFMPEG_INPUTS[@]}" \
    -filter_complex "$FILTERS" -map "[out]" -map 0:a \
    "${FFMPEG_ARGS[@]}" \
    "$OUTPUT" -loglevel error
else
  ffmpeg -y -i "$INPUT" -vf "$VIDEO_FILTER" \
    "${FFMPEG_ARGS[@]}" \
    "$OUTPUT" -loglevel error
fi

rm -f "$TMP_WAV" "$TMP_ASS" ${LOGO_PATH:+""}
# Удаляем скачанный логотип, если он временный
if [[ "$LOGO" =~ ^https?:// && -n "${LOGO_PATH:-}" ]]; then
  rm -f "$LOGO_PATH"
fi

echo "[DONE] Готово: $OUTPUT"
echo "Размер: $(du -h "$OUTPUT" | cut -f1)"
