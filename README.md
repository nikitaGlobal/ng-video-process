# ng-video-process

Docker-конвейер для обработки видео и генерации субтитров для Telegram.  
Использует whisper.cpp для распознавания речи, AI (OpenRouter / DeepSeek) для исправления орфографии и контекста, ffmpeg для работы с видео.

## Как устроен конвейер

1. **Вход** — любой видеофайл (например, скачанный с YouTube).  
2. **Шаг 1** — извлечение аудио → whisper.cpp → субтитры SRT.  
3. **Шаг 2** (опционально) — исправление орфографии и имён через AI.  
4. **Шаг 3** — конвертация SRT → ASS (либо рендер напрямую из SRT).  
5. **Шаг 4** — финальный рендер видео с субтитрами, опциональным текстом-предупреждением и логотипом (Telegram-формат).

## Требования

- Docker Engine (>= 20.10)  
- API-ключ AI-провайдера (OpenRouter или DeepSeek)

## Быстрый старт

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

# Запуск с AI-исправлением (файловый ключ)
docker run --rm \
  -v "$(pwd)/input:/app/input:ro" \
  -v "$(pwd)/output:/app/output" \
  -v "$(pwd)/.ai_api_key:/run/secrets/ai_api_key:ro" \
  ng-video-process /app/input/video.mp4 /app/output/video_telegram.mp4

# Запуск с AI + текстом-предупреждением + логотипом + кэшем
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

## Аргументы командной строки

| Аргумент | Описание |
|----------|----------|
| `<input>` | Входной видеофайл (обязательный) |
| `<output>` | Выходной видеофайл (по умолчанию: `/app/output/video_telegram.mp4`) |
| `--pretext "текст"` | Предупреждение, показывается первые 6 секунд в начале видео |
| `--logo <путь\|url>` | Наложение логотипа — правый верхний угол. Поддерживает png, svg, jpg, gif. URL скачивается автоматически. |

## Выходные файлы

После обработки в выходной директории создаются три файла:

| Файл | Описание |
|------|----------|
| `video_telegram.mp4` | Видео с субтитрами и логотипом (если задан) |
| `video_telegram_clean.mp4` | Чистое видео без субтитров (Telegram-формат) |
| `video_telegram.srt` | Файл субтитров |

## Кэширование

Кэш хранится по MD5-хешу аудиопотока. При повторном запуске того же видео whisper и извлечение аудио пропускаются.

Чтобы кэш сохранялся между запусками, подключите volume:

```bash
docker volume create ng-video-cache
docker run ... -v ng-video-cache:/app/cache ...
```

## Docker Secrets (API-ключ)

API-ключ читается из `/run/secrets/ai_api_key` внутри контейнера.  
Два способа передачи:

### Способ 1: Файловый ключ (разработка)

```bash
# Создать файл ключа (исключён из git через .gitignore)
echo "sk-or-v1-..." > .ai_api_key

# Подключить как read-only том
docker run --rm \
  -v "$(pwd)/.ai_api_key:/run/secrets/ai_api_key:ro" \
  ... \
  ng-video-process ...
```

### Способ 2: Docker Swarm secret (продакшен)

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

**Или через `docker run` (одноузловой Swarm):**

```bash
docker run --rm \
  --secret ai_api_key \
  -v /path/to/input:/app/input:ro \
  -v /path/to/output:/app/output \
  -v ng-video-cache:/app/cache \
  ng-video-process /app/input/video.mp4 /app/output/video_telegram.mp4
```

> **Примечание:** `--secret` работает только в Swarm-режиме. Для обычного Docker используйте файловый ключ (Способ 1).

**Управление секретами:**

```bash
docker secret ls                    # список секретов
docker secret inspect ai_api_key    # метаданные (не значение)
docker secret rm ai_api_key         # удалить секрет
```

## AI-провайдеры

| Провайдер | Аргумент сборки | Модель | Расположение ключа |
|-----------|-----------------|-------|-------------------|
| OpenRouter | `openrouter` _(по умолчанию)_ | `google/gemini-2.5-flash` | `/run/secrets/ai_api_key` |
| DeepSeek | `deepseek` | `deepseek-chat` | `/run/secrets/ai_api_key` |

Переопределение модели через переменную `AI_MODEL`:

```bash
docker run ... -e AI_MODEL=openai/gpt-5.1 ...
```

## Скрипты (внутри Docker)

- `process_video.sh` — оркестратор полного конвейера.  
- `fix_srt.py` — оркестратор AI-исправления (импортирует модуль провайдера).  
- `ai_openrouter.py` — провайдер OpenRouter.  
- `ai_deepseek.py` — провайдер DeepSeek.

## Настройка

- **Язык:** переменная `WHISPER_LANG` (по умолчанию: `ru`).  
- **Модель whisper:** `ggml-base.bin` (~140 МБ) — мультиязычная.  
- **Стиль субтитров:** правка ffmpeg-фильтров в `process_video.sh`.

## Лицензия

MIT — свободное использование, форк и коммерческое применение.

---

<img src="https://nikita.global/wp-content/themes/ngtheme/img/logo.svg" width="120" alt="nikita.global">

Автор: [nikita.global](https://t.me/nikitaglobalru/674)
