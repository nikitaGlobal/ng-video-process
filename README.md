# ng-video-process

[🇷🇺 Русский](#русский) | [🇬🇧 English](#english)

---

## Русский

Docker-конвейер для обработки видео и генерации субтитров для Telegram.  
Использует whisper.cpp для распознавания речи, AI (OpenRouter / DeepSeek) для исправления орфографии и контекста, ffmpeg для работы с видео.

- [Как устроен конвейер](#как-устроен-конвейер)
- [Требования](#требования)
- [Быстрый старт](#быстрый-старт)
- [Аргументы run.sh](#аргументы-runsh)
- [Ручной запуск через docker](#ручной-запуск-через-docker)
- [Выходные файлы](#выходные-файлы)
- [Кэширование](#кэширование)
- [Docker Secrets (API-ключ)](#docker-secrets-api-ключ)
- [AI-провайдеры](#ai-провайдеры)
- [Скрипты](#скрипты)
- [Настройка](#настройка)

### Как устроен конвейер

1. **Вход** — любой видеофайл (например, скачанный с YouTube).  
2. **Шаг 1** — извлечение аудио → whisper.cpp → субтитры SRT.  
3. **Шаг 2** (опционально) — исправление орфографии и имён через AI.  
4. **Шаг 3** — конвертация SRT → ASS (либо рендер напрямую из SRT).  
5. **Шаг 4** — финальный рендер видео с субтитрами, опциональным текстом-предупреждением и логотипом (Telegram-формат).

### Требования

- Docker Engine (>= 20.10)  
- API-ключ AI-провайдера (OpenRouter или DeepSeek) — опционально

### Быстрый старт

```bash
# Сборка и запуск одной командой
./run.sh video.mp4

# С текстом-предупреждением и логотипом
./run.sh video.mp4 out.mp4 \
  --pretext "Используются автоматические субтитры" \
  --logo https://example.com/logo.svg

# Без AI-исправления
./run.sh video.mp4 --no-ai

# Без кэша (полная обработка с нуля)
./run.sh video.mp4 --no-cache
```

Скрипт `run.sh` автоматически соберёт образ, подключит AI-ключ из `.ai_api_key` и кэш-том `ng-video-cache`.

### Аргументы run.sh

| Аргумент | Описание |
|----------|----------|
| `<input>` | Входной видеофайл (обязательный) |
| `<output>` | Выходной видеофайл (по умолчанию: `<input_dir>/video_telegram.mp4`) |
| `--pretext "текст"` | Предупреждение, показывается первые 6 секунд в начале видео |
| `--logo <путь\|url>` | Наложение логотипа — правый верхний угол. Поддерживает png, svg, jpg, gif. URL скачивается автоматически. |
| `--no-ai` | Отключить AI-исправление субтитров |
| `--no-cache` | Отключить кэширование |

### Ручной запуск через docker

```bash
# Сборка с OpenRouter (по умолчанию)
docker build -t ng-video-process .

# Сборка с DeepSeek
docker build --build-arg AI_PROVIDER=deepseek -t ng-video-process .

# Запуск без AI-исправления
docker run --rm \
  -v "$(pwd)/input:/app/input:ro" \
  -v "$(pwd)/output:/app/output" \
  ng-video-process /app/input/video.mp4 /app/output/video_telegram.mp4

# Запуск с AI + текстом + логотипом + кэшем
LOGO_URL="https://camo.githubusercontent.com/.../logo.svg"
docker run --rm \
  -v "$(pwd)/input:/app/input:ro" \
  -v "$(pwd)/output:/app/output" \
  -v "$(pwd)/.ai_api_key:/run/secrets/ai_api_key:ro" \
  -v ng-video-cache:/app/cache \
  ng-video-process /app/input/video.mp4 /app/output/video_telegram.mp4 \
  --pretext "Используются автоматические субтитры" \
  --logo "$LOGO_URL"
```

### Выходные файлы

После обработки в выходной директории создаются три файла:

| Файл | Описание |
|------|----------|
| `<output>` | Видео с субтитрами и логотипом (если задан) |
| `<output>_clean.mp4` | Чистое видео без субтитров (Telegram-формат) |
| `<output>.srt` | Файл субтитров |

### Кэширование

Кэш хранится по MD5-хешу аудиопотока. При повторном запуске того же видео whisper и извлечение аудио пропускаются.

Кэш-том `ng-video-cache` создаётся и подключается автоматически при запуске через `run.sh`. Для ручного запуска:

```bash
docker volume create ng-video-cache
docker run ... -v ng-video-cache:/app/cache ...
```

### Docker Secrets (API-ключ)

API-ключ читается из `/run/secrets/ai_api_key` внутри контейнера.  
Два способа передачи:

#### Способ 1: Файловый ключ (разработка)

```bash
# Создать файл ключа (исключён из git через .gitignore)
echo "sk-or-v1-..." > .ai_api_key

# run.sh подхватит его автоматически
./run.sh video.mp4
```

#### Способ 2: Docker Swarm secret (продакшен)

**Инициализация Swarm** (если ещё не):

```bash
docker swarm init
```

**Создание секрета:**

```bash
echo "sk-or-v1-..." | docker secret create ai_api_key -
```

**Запуск как сервис:**

```bash
docker service create \
  --name ng-video-process \
  --secret ai_api_key \
  --mount type=bind,src=/path/to/input,dst=/app/input,ro \
  --mount type=bind,src=/path/to/output,dst=/app/output \
  --mount type=volume,src=ng-video-cache,dst=/app/cache \
  ng-video-process /app/input/video.mp4 /app/output/video_telegram.mp4
```

> **Примечание:** `--secret` работает только в Swarm-режиме. Для обычного Docker используйте файловый ключ (Способ 1).

**Управление секретами:**

```bash
docker secret ls                    # список секретов
docker secret inspect ai_api_key    # метаданные (не значение)
docker secret rm ai_api_key         # удалить секрет
```

### AI-провайдеры

| Провайдер | Аргумент сборки | Модель | Расположение ключа |
|-----------|-----------------|-------|-------------------|
| OpenRouter | `openrouter` _(по умолчанию)_ | `openrouter/free` | `/run/secrets/ai_api_key` |
| DeepSeek | `deepseek` | `deepseek-chat` | `/run/secrets/ai_api_key` |

Переопределение модели через переменную `AI_MODEL`:

```bash
docker run ... -e AI_MODEL=openai/gpt-5.1 ...
```

### Скрипты

- `run.sh` — обёртка для запуска (сборка + docker run).  
- `process_video.sh` — оркестратор полного конвейера (внутри Docker).  
- `fix_srt.py` — оркестратор AI-исправления (импортирует модуль провайдера).  
- `ai_openrouter.py` — провайдер OpenRouter.  
- `ai_deepseek.py` — провайдер DeepSeek.

### Настройка

- **Язык:** переменная `WHISPER_LANG` (по умолчанию: `ru`).  
- **Модель whisper:** `ggml-base.bin` (~140 МБ) — мультиязычная.  
- **Стиль субтитров:** правка ffmpeg-фильтров в `process_video.sh`.

---

## English

Docker pipeline for video processing and subtitle generation for Telegram.  
Uses whisper.cpp for speech-to-text, AI (OpenRouter / DeepSeek) for spelling and context correction, ffmpeg for video handling.

- [How It Works](#how-it-works)
- [Requirements](#requirements)
- [Quick Start](#quick-start)
- [run.sh Arguments](#runsh-arguments)
- [Manual Docker Run](#manual-docker-run)
- [Output Files](#output-files)
- [Caching](#caching)
- [Docker Secrets (API Key)](#docker-secrets-api-key)
- [AI Providers](#ai-providers)
- [Scripts](#scripts)
- [Configuration](#configuration)

### How It Works

1. **Input** — any video file (e.g. downloaded from YouTube).  
2. **Step 1** — extract audio → whisper.cpp → SRT subtitles.  
3. **Step 2** (optional) — fix spelling and proper nouns via AI.  
4. **Step 3** — convert SRT → ASS (or render directly from SRT).  
5. **Step 4** — render final video with subtitles, optional disclaimer text and logo (Telegram format).

### Requirements

- Docker Engine (>= 20.10)  
- AI provider API key (OpenRouter or DeepSeek) — optional

### Quick Start

```bash
# Build and run in one command
./run.sh video.mp4

# With disclaimer text and logo
./run.sh video.mp4 out.mp4 \
  --pretext "Auto-generated subtitles" \
  --logo https://example.com/logo.svg

# Without AI correction
./run.sh video.mp4 --no-ai

# Without cache (full processing from scratch)
./run.sh video.mp4 --no-cache
```

The `run.sh` script will automatically build the image, mount the AI key from `.ai_api_key`, and attach the `ng-video-cache` volume.

### run.sh Arguments

| Argument | Description |
|----------|-------------|
| `<input>` | Input video file (required) |
| `<output>` | Output video file (default: `<input_dir>/video_telegram.mp4`) |
| `--pretext "text"` | Disclaimer text shown for first 6 seconds |
| `--logo <path\|url>` | Logo overlay — top-right corner. Supports png, svg, jpg, gif. URLs are auto-downloaded. |
| `--no-ai` | Disable AI subtitle correction |
| `--no-cache` | Disable caching |

### Manual Docker Run

```bash
# Build with OpenRouter (default)
docker build -t ng-video-process .

# Build with DeepSeek
docker build --build-arg AI_PROVIDER=deepseek -t ng-video-process .

# Run without AI correction
docker run --rm \
  -v "$(pwd)/input:/app/input:ro" \
  -v "$(pwd)/output:/app/output" \
  ng-video-process /app/input/video.mp4 /app/output/video_telegram.mp4

# Run with AI + text + logo + cache
LOGO_URL="https://camo.githubusercontent.com/.../logo.svg"
docker run --rm \
  -v "$(pwd)/input:/app/input:ro" \
  -v "$(pwd)/output:/app/output" \
  -v "$(pwd)/.ai_api_key:/run/secrets/ai_api_key:ro" \
  -v ng-video-cache:/app/cache \
  ng-video-process /app/input/video.mp4 /app/output/video_telegram.mp4 \
  --pretext "Auto-generated subtitles" \
  --logo "$LOGO_URL"
```

### Output Files

Three files are created in the output directory:

| File | Description |
|------|-------------|
| `<output>` | Video with subtitles and logo (if specified) |
| `<output>_clean.mp4` | Clean video without subtitles (Telegram format) |
| `<output>.srt` | Subtitle file |

### Caching

Cache is keyed by MD5 hash of the audio stream. On reruns of the same video, whisper and audio extraction are skipped.

The `ng-video-cache` volume is created and attached automatically when using `run.sh`. For manual runs:

```bash
docker volume create ng-video-cache
docker run ... -v ng-video-cache:/app/cache ...
```

### Docker Secrets (API Key)

The API key is read from `/run/secrets/ai_api_key` inside the container.  
Two ways to provide it:

#### Option 1: File mount (development)

```bash
# Create key file (excluded from git via .gitignore)
echo "sk-or-v1-..." > .ai_api_key

# run.sh picks it up automatically
./run.sh video.mp4
```

#### Option 2: Docker Swarm secret (production)

**Init Swarm** (if not already):

```bash
docker swarm init
```

**Create the secret:**

```bash
echo "sk-or-v1-..." | docker secret create ai_api_key -
```

**Run as a service:**

```bash
docker service create \
  --name ng-video-process \
  --secret ai_api_key \
  --mount type=bind,src=/path/to/input,dst=/app/input,ro \
  --mount type=bind,src=/path/to/output,dst=/app/output \
  --mount type=volume,src=ng-video-cache,dst=/app/cache \
  ng-video-process /app/input/video.mp4 /app/output/video_telegram.mp4
```

> **Note:** `--secret` only works in Swarm mode. For plain Docker, use the file mount (Option 1).

**Manage secrets:**

```bash
docker secret ls                    # list secrets
docker secret inspect ai_api_key    # metadata (not value)
docker secret rm ai_api_key         # remove secret
```

### AI Providers

| Provider | Build arg | Model | Key location |
|----------|-----------|-------|--------------|
| OpenRouter | `openrouter` _(default)_ | `openrouter/free` | `/run/secrets/ai_api_key` |
| DeepSeek | `deepseek` | `deepseek-chat` | `/run/secrets/ai_api_key` |

Override model via `AI_MODEL` env var:

```bash
docker run ... -e AI_MODEL=openai/gpt-5.1 ...
```

### Scripts

- `run.sh` — launch wrapper (build + docker run).  
- `process_video.sh` — full pipeline orchestrator (inside Docker).  
- `fix_srt.py` — AI correction orchestrator (imports provider module).  
- `ai_openrouter.py` — OpenRouter provider.  
- `ai_deepseek.py` — DeepSeek provider.

### Configuration

- **Language:** `WHISPER_LANG` env var (default: `ru`).  
- **Whisper model:** `ggml-base.bin` (~140 MB) — multilingual.  
- **Subtitle style:** edit ffmpeg filters in `process_video.sh`.

## License

MIT — free to use, fork, and use commercially.

---

<img src="https://nikita.global/wp-content/themes/ngtheme/img/logo.svg" width="120" alt="nikita.global">

Автор: [nikita.global](https://t.me/nikitaglobalru/674)
