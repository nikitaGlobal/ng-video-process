#!/usr/bin/env bash
# process_video.sh – полный конвейер: аудио → транскрипция → исправление → перевод → субтитры → видео
# Использование:
#   process_video.sh <input_video> [output_video] [--pretext "текст"] [--logo logo.png]
#                    [--lang-in ru] [--lang-out ar]

set -euo pipefail

INPUT=""
OUTPUT=""
PRETEXT=""
LOGO=""
LANG_IN="${WHISPER_LANG:-ru}"
LANG_OUT=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --pretext)
      PRETEXT="$2"; shift 2 ;;
    --logo)
      LOGO="$2"; shift 2 ;;
    --lang-in)
      LANG_IN="$2"; shift 2 ;;
    --lang-out)
      LANG_OUT="$2"; shift 2 ;;
    -*)
      echo "Неизвестный аргумент: $1" >&2; exit 1 ;;
    *)
      if [[ -z "$INPUT" ]]; then
        INPUT="$1"
      elif [[ -z "$OUTPUT" ]]; then
        OUTPUT="$1"
      else
        echo "Слишком много аргументов" >&2; exit 1
      fi
      shift ;;
  esac
done

LANG_OUT="${LANG_OUT:-$LANG_IN}"

INPUT="${INPUT:-/app/input/video.mp4}"
OUTPUT="${OUTPUT:-/app/output/video_telegram.mp4}"
OUTPUT_DIR=$(dirname "$OUTPUT")
OUTPUT_BASE=$(basename "$OUTPUT" .mp4)

CACHE_DIR="${CACHE_DIR:-/app/cache}"
SUBTITLES_SRT="/app/subtitles/subtitles.srt"

WHISP_BIN="${WHISPER_BIN:-/usr/local/bin/whisper-cli}"
MODEL="${WHISPER_MODEL:-/app/models/ggml-base.bin}"
LANG="$LANG_IN"

STEPS=3
AI_KEY_FILE="${AI_API_KEY_FILE:-/run/secrets/ai_api_key}"
AI_PROVIDER="${AI_PROVIDER:-deepseek}"
if [[ -f "$AI_KEY_FILE" ]]; then
  STEPS=4
  if [[ "$LANG_IN" != "$LANG_OUT" ]]; then
    STEPS=5
  fi
fi

# --- Кэш по хешу аудиопотока ---
mkdir -p "$CACHE_DIR"
AUDIO_HASH=$(ffmpeg -i "$INPUT" -map 0:a:0 -f md5 - 2>/dev/null | tail -1 | awk '{print $NF}')
CACHED_WAV="$CACHE_DIR/${AUDIO_HASH}.wav"
CACHED_SRT="$CACHE_DIR/${AUDIO_HASH}_${LANG}.srt"

# Шаг 1: извлечение аудио (или из кэша)
if [[ -f "$CACHED_WAV" ]]; then
  echo "[1/$STEPS] Найдено кэшированное аудио ($CACHED_WAV)"
  TMP_WAV="$CACHED_WAV"
else
  echo "[1/$STEPS] Извлекаю аудио (16кГц моно)..."
  TMP_WAV=$(mktemp --suffix=.wav)
  ffmpeg -y -i "$INPUT" -ac 1 -ar 16000 "$TMP_WAV" -loglevel error
  cp "$TMP_WAV" "$CACHED_WAV"
fi

# Шаг 2: распознавание речи (или из кэша)
if [[ -f "$CACHED_SRT" ]]; then
  echo "[2/$STEPS] Найдены кэшированные субтитры ($CACHED_SRT)"
  cp "$CACHED_SRT" "$SUBTITLES_SRT"
else
  echo "[2/$STEPS] Распознаю речь (whisper.cpp, язык: $LANG)..."
  mkdir -p /app/subtitles
  "$WHISP_BIN" -m "$MODEL" -f "$TMP_WAV" -l "$LANG" -osrt -of /app/subtitles/subtitles 2>/dev/null

  if [[ ! -f "$SUBTITLES_SRT" ]]; then
    echo "[ERROR] Субтитры не созданы"
    exit 1
  fi
  cp "$SUBTITLES_SRT" "$CACHED_SRT"
fi

# --- Pretext: вставка первым блоком SRT ---
if [[ -n "$PRETEXT" ]]; then
  echo "[*] Добавляю предупреждение в начало субтитров..."
  TMP_SRT=$(mktemp --suffix=.srt)
  {
    echo "0"
    echo "00:00:00,000 --> 00:00:06,000"
    echo "$PRETEXT"
    echo ""
    awk -v RS= -v ORS='\n\n' '{
      split($0, lines, "\n")
      if (lines[1] ~ /^[0-9]+$/) lines[1] = lines[1] + 1
      for (i=1; i<=length(lines); i++) print lines[i]
      print ""
    }' "$SUBTITLES_SRT"
  } > "$TMP_SRT"
  SUBTITLES_SRT="$TMP_SRT"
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

  if [[ "$LANG_IN" != "$LANG_OUT" ]]; then
    echo "[4/$STEPS] Перевожу субтитры ($LANG_IN → $LANG_OUT) через $AI_PROVIDER..."
    TRANSLATED_SRT="/app/subtitles/subtitles_translated.srt"
    AI_API_KEY_FILE="$AI_KEY_FILE" AI_PROVIDER="$AI_PROVIDER" \
      python3 /app/scripts/translate_srt.py "$SUBTITLES_SRT" "$TRANSLATED_SRT" "$LANG_IN" "$LANG_OUT" || {
      echo "[WARN] Перевод не удался, использую непереведённые субтитры"
    }
    if [[ -f "$TRANSLATED_SRT" ]]; then
      SUBTITLES_SRT="$TRANSLATED_SRT"
    fi
    CURRENT_STEP=5
  fi
fi

echo "[$CURRENT_STEP/$STEPS] Конвертирую SRT в ASS..."
TMP_ASS=$(mktemp --suffix=.ass)
ffmpeg -y -i "$SUBTITLES_SRT" "$TMP_ASS" -loglevel error 2>/dev/null || {
  echo "[WARN] Конвертация SRT→ASS не удалась, использую SRT напрямую."
  rm -f "$TMP_ASS"
  TMP_ASS=""
}

# Подгоняем стиль ASS: шрифт 16 (на 20% меньше дефолтных ~20), серая полупрозрачная подложка
if [[ -n "$TMP_ASS" && -f "$TMP_ASS" ]]; then
  sed -i 's/Fontsize=[0-9]\+/Fontsize=16/' "$TMP_ASS"
  sed -i 's/Outline=[0-9]\+/Outline=1/' "$TMP_ASS"
  sed -i 's/Shadow=[0-9]\+/Shadow=0/' "$TMP_ASS"
  sed -i 's/BackColour=&H[0-9a-fA-F]\+/BackColour=\&H80000000/' "$TMP_ASS"
fi

# --- Подготовка логотипа ---
LOGO_PATH=""
if [[ -n "$LOGO" ]]; then
  TMP_LOGO=$(mktemp --suffix=.png)
  if [[ "$LOGO" =~ ^https?:// ]]; then
    echo "[*] Скачиваю логотип..."
    curl -sL -o "$TMP_LOGO" "$LOGO" || {
      echo "[WARN] Не удалось скачать логотип: $LOGO"
      rm -f "$TMP_LOGO"
      TMP_LOGO=""
    }
  else
    cp "$LOGO" "$TMP_LOGO" 2>/dev/null || {
      echo "[WARN] Файл логотипа не найден: $LOGO"
      rm -f "$TMP_LOGO"
      TMP_LOGO=""
    }
  fi

  if [[ -n "${TMP_LOGO:-}" && -f "$TMP_LOGO" ]]; then
    LOGO_PATH=$(mktemp --suffix=.png)
    echo "[*] Нормализую логотип (макс 200px ширина, пропорционально)..."
    ffmpeg -y -i "$TMP_LOGO" -vf "scale='min(200,iw)':-2" "$LOGO_PATH" -loglevel error 2>/dev/null || {
      echo "[WARN] Не удалось обработать логотип"
      rm -f "$LOGO_PATH"
      LOGO_PATH=""
    }
    rm -f "$TMP_LOGO"
  fi
fi

# --- Сборка ffmpeg-фильтров ---
VIDEO_FILTER=""
NEED_FILTER_COMPLEX=false

if [[ -n "$TMP_ASS" ]]; then
  SUB_FILTER="ass=$TMP_ASS"
else
  SUB_FILTER="subtitles=$SUBTITLES_SRT:force_style='FontSize=16,BackColour=&H80000000,Outline=0,Shadow=0'"
fi

if [[ -n "$LOGO_PATH" ]]; then
  NEED_FILTER_COMPLEX=true

  W=$(ffprobe -v error -select_streams v:0 -show_entries stream=width -of csv=p=0 "$INPUT")
  H=$(ffprobe -v error -select_streams v:0 -show_entries stream=height -of csv=p=0 "$INPUT")

  LOGO_SIZE=$((W * 15 / 100))
  if [[ $LOGO_SIZE -gt 200 ]]; then
    LOGO_SIZE=200
  fi

  X_OFFSET=$((W - LOGO_SIZE - 20))
  Y_OFFSET=20

  FILTERS="[0:v]${SUB_FILTER}[subbed];"
  FILTERS="${FILTERS}[subbed][1:v]overlay=${X_OFFSET}:${Y_OFFSET}[out]"
else
  VIDEO_FILTER="$SUB_FILTER"
fi

# Fix step display: when AI is disabled, CURRENT_STEP may not increment properly
# Show actual step number over total steps
if [[ "$CURRENT_STEP" -gt "$STEPS" ]]; then
  FINAL_STEP=$STEPS
else
  FINAL_STEP="$CURRENT_STEP"
fi
echo "[$FINAL_STEP/$STEPS] Рендеринг видео с субтитрами (Telegram-формат)..."

FFMPEG_INPUTS=(-i "$INPUT")
if [[ -n "$LOGO_PATH" ]]; then
  FFMPEG_INPUTS+=(-i "$LOGO_PATH")
fi

FFMPEG_ARGS=(
  -c:v libx264 -preset slower -crf 18 -profile:v high -level 4.1
  -bf 2 -g 50
  -c:a aac -b:a 192k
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

# Очистка временных файлов (кэш не трогаем)
rm -f "$TMP_ASS"
[[ -n "${LOGO_PATH:-}" && -f "$LOGO_PATH" ]] && rm -f "$LOGO_PATH"

# --- Сохранение файла субтитров ---
SRT_OUT="$OUTPUT_DIR/${OUTPUT_BASE}.srt"
cp "$SUBTITLES_SRT" "$SRT_OUT"
echo "[*] Субтитры сохранены: $SRT_OUT"

# --- Чистое видео без субтитров (Telegram-формат) ---
CLEAN_OUT="$OUTPUT_DIR/${OUTPUT_BASE}_clean.mp4"
echo "[*] Рендерю чистое видео (без субтитров, Telegram-формат)..."
ffmpeg -y -i "$INPUT" \
  -c:v libx264 -preset slower -crf 18 -profile:v high -level 4.1 \
  -bf 2 -g 50 \
  -c:a aac -b:a 192k \
  -pix_fmt yuv420p \
  -movflags +faststart \
  "$CLEAN_OUT" -loglevel error
echo "[*] Чистое видео сохранено: $CLEAN_OUT"

echo "[DONE] Готово: $OUTPUT"
echo "Размер: $(du -h "$OUTPUT" | cut -f1)"
echo "Кэш: $(du -sh "$CACHE_DIR" 2>/dev/null | cut -f1 || echo "пусто")"
