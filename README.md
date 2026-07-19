# ng-video-process

A Dockerized toolchain for processing videos and generating subtitles for Telegram.  
Uses whisper.cpp for speech‑to‑text, AI (OpenRouter / DeepSeek) for spelling/context correction, and ffmpeg for video handling.

## Overview
1. **Input** – any video file (e.g. downloaded from YouTube).  
2. **Step 1** – extract audio → run whisper.cpp → SRT subtitles.  
3. **Step 2** (optional) – fix spelling & context via AI.  
4. **Step 3** – convert SRT → ASS (or render directly with SRT).  
5. **Step 4** – render final video with subtitles, optional disclaimer text and logo (Telegram‑optimized format).

## Requirements
- Docker Engine (>= 20.10)  
- API key for AI provider (OpenRouter or DeepSeek)

## Quick Start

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

# Run with AI correction (file mount)
docker run --rm \
  -v "$(pwd)/input:/app/input:ro" \
  -v "$(pwd)/output:/app/output" \
  -v "$(pwd)/.ai_api_key:/run/secrets/ai_api_key:ro" \
  ng-video-process /app/input/video.mp4 /app/output/video_telegram.mp4

# Run with AI + disclaimer text + logo overlay
LOGO_URL="https://camo.githubusercontent.com/.../logo.svg"
docker run --rm \
  -v "$(pwd)/input:/app/input:ro" \
  -v "$(pwd)/output:/app/output" \
  -v "$(pwd)/.ai_api_key:/run/secrets/ai_api_key:ro" \
  ng-video-process /app/input/video.mp4 /app/output/video_telegram.mp4 \
  --pretext "Используются автоматические субтитры" \
  --logo "$LOGO_URL"
```

### CLI Arguments

| Argument | Description |
|----------|-------------|
| `<input>` | Input video file (required) |
| `<output>` | Output video file (default: `/app/output/video_telegram.mp4`) |
| `--pretext "text"` | Disclaimer text shown for first 6 seconds at bottom |
| `--logo <path\|url>` | Logo overlay — top-right, 15% width. Supports png, svg, jpg, gif. URL will be downloaded automatically. |

## Docker Secrets (API Key)

The AI API key is read from `/run/secrets/ai_api_key` inside the container.  
You can provide it in two ways:

### Option 1: File mount (development)

```bash
# Create key file (excluded from git via .gitignore)
echo "sk-or-v1-..." > .ai_api_key

# Mount as read-only volume
docker run --rm \
  -v "$(pwd)/.ai_api_key:/run/secrets/ai_api_key:ro" \
  ... \
  ng-video-process ...
```

### Option 2: Docker Swarm secret (production)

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
  ng-video-process /app/input/video.mp4 /app/output/video_telegram.mp4
```

**Or run with `docker run` (single-node Swarm):**

```bash
docker run --rm \
  --secret ai_api_key \
  -v /path/to/input:/app/input:ro \
  -v /path/to/output:/app/output \
  ng-video-process /app/input/video.mp4 /app/output/video_telegram.mp4
```

> **Note:** `--secret` only works in Swarm mode. For plain Docker, use the file mount (Option 1).

**Manage secrets:**

```bash
docker secret ls                    # list secrets
docker secret inspect ai_api_key    # inspect metadata (not value)
docker secret rm ai_api_key         # remove secret
```

## AI Providers

| Provider | Build arg | Model | Key location |
|----------|-----------|-------|-------------|
| OpenRouter | `openrouter` _(default)_ | `google/gemini-2.5-flash` | `/run/secrets/ai_api_key` |
| DeepSeek | `deepseek` | `deepseek-chat` | `/run/secrets/ai_api_key` |

Override model via `AI_MODEL` env var:

```bash
docker run ... -e AI_MODEL=openai/gpt-5.1 ...
```

## Scripts (inside Docker)
- `process_video.sh` – orchestrates the full pipeline.  
- `fix_srt.py` – AI correction orchestrator (imports provider module).  
- `ai_openrouter.py` – OpenRouter provider.  
- `ai_deepseek.py` – DeepSeek provider.

## Customisation
- **Language:** set `WHISPER_LANG` env var (default: `ru`).  
- **Whisper model:** `ggml-base.bin` (~140 MB) – supports multilingual recognition.  
- **Subtitle style:** edit ffmpeg filters in `process_video.sh`.

## License
MIT – feel free to fork, modify, and use commercially.

---

<img src="https://nikita.global/wp-content/themes/ngtheme/img/logo.svg" width="120" alt="nikita.global">

Автор: [nikita.global](https://t.me/nikitaglobalru/674)
