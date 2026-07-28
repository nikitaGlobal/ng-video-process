#!/usr/bin/env bash
# run.sh — обёртка для запуска ng-video-process
# Использование:
#   ./run.sh <input_video> [output_video] [--pretext "текст"] [--logo путь|url] [--no-ai] [--no-cache]
#
# Примеры:
#   ./run.sh video.mp4
#   ./run.sh video.mp4 output.mp4 --pretext "Авто-субтитры" --logo logo.png
#   ./run.sh video.mp4 --no-ai --no-cache

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
IMAGE="ng-video-process"
CACHE_VOLUME="ng-video-cache"

# Убедимся, что образ собран
if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  echo "Образ '$IMAGE' не найден. Собираю..."
  docker build -t "$IMAGE" "$SCRIPT_DIR"
fi

# Убедимся, что кэш-том существует
docker volume create "$CACHE_VOLUME" >/dev/null 2>&1 || true

# Разбираем аргументы: всё, что не флаги — позиционные (input, output),
# флаги пробрасываем в контейнер как есть
USE_AI=true
USE_CACHE=true
POSITIONAL=()
DOCKER_ARGS=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-ai)
      USE_AI=false; shift ;;
    --no-cache)
      USE_CACHE=false; shift ;;
    --pretext|--logo|--lang-in|--lang-out)
      DOCKER_ARGS+=("$1" "$2"); shift 2 ;;
    -*)
      echo "Неизвестный флаг: $1" >&2; exit 1 ;;
    *)
      POSITIONAL+=("$1"); shift ;;
  esac
done

INPUT="${POSITIONAL[0]:-}"
OUTPUT="${POSITIONAL[1]:-/app/output/video_telegram.mp4}"

if [[ -z "$INPUT" ]]; then
  echo "Использование: $0 <input_video> [output_video] [--pretext текст] [--logo путь|url] [--no-ai] [--no-cache]"
  exit 1
fi

# Абсолютный путь для входного файла
INPUT_REAL=$(realpath "$INPUT")
INPUT_DIR=$(dirname "$INPUT_REAL")
INPUT_NAME=$(basename "$INPUT_REAL")

# Выходная директория: та же, что у output, либо рядом с input
if [[ "${POSITIONAL[1]:-}" != "" ]]; then
  OUTPUT_REAL=$(realpath "${POSITIONAL[1]}")
  OUTPUT_DIR=$(dirname "$OUTPUT_REAL")
  OUTPUT_NAME=$(basename "$OUTPUT_REAL")
else
  OUTPUT_DIR="$INPUT_DIR"
  OUTPUT_NAME="video_telegram.mp4"
fi

# Аргументы контейнера
CONTAINER_INPUT="/app/input/$INPUT_NAME"
CONTAINER_OUTPUT="/app/output/$OUTPUT_NAME"

DOCKER_CMD=(docker run --rm
  -e AI_PROVIDER=deepseek
  -v "$INPUT_DIR:/app/input:ro"
  -v "$OUTPUT_DIR:/app/output"
)

# AI-ключ
if $USE_AI; then
  KEY_FILE="$SCRIPT_DIR/.ai_api_key"
  if [[ -f "$KEY_FILE" ]]; then
    DOCKER_CMD+=(-v "$KEY_FILE:/run/secrets/ai_api_key:ro")
  else
    echo "[*] AI-ключ не найден ($KEY_FILE), обработка без AI-исправления"
    USE_AI=false
  fi
fi

# Кэш
if $USE_CACHE; then
  DOCKER_CMD+=(-v "$CACHE_VOLUME:/app/cache")
fi

# Собираем команду
set -x
"${DOCKER_CMD[@]}" \
  "$IMAGE" \
  "$CONTAINER_INPUT" "$CONTAINER_OUTPUT" \
  "${DOCKER_ARGS[@]}"
