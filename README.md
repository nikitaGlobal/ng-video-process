# ng-video-process

A Dockerized toolchain for processing videos and generating subtitles for Telegram.  
Uses whisper.cpp for speech‑to‑text and ffmpeg for video handling.

## Overview
1. **Input** – any video file (e.g. downloaded from YouTube).  
2. **Step 1** – extract audio → run whisper.cpp → plain transcript.  
3. **Step 2** – convert transcript → SRT/VTT subtitles.  
4. **Step 3** – render final video with subtitles (Telegram‑optimized format).

## Requirements
- Docker Engine (>= 20.10)  
- `git` (for cloning whisper.cpp)  
- `ffmpeg` (bundled inside the Docker image)  

## Quick Start

```bash
# Build the image
docker build -t ng-video-process .

# Run on a video (replace paths as needed)
docker run --rm \
  -v "$(pwd)/input:/app/input:ro" \
  -v "$(pwd)/output:/app/output" \
  ng-video-process /app/input/video.mp4 /app/output/video_telegram.mp4
```

The resulting `output/video_telegram.mp4` is ready for upload to Telegram with embedded subtitles.

## Scripts (inside Docker)
- `process_video.sh` – orchestrates the full pipeline.  
- `transcribe.sh` – extracts audio and runs whisper.cpp.  
- `transcribe.sh` → produces plain text; `subrip.py` (optional) converts to SRT.  

## Customisation
- Model file: `ggml-base-multi.bin` (~140 MB) – supports Russian & English.  
- Subtitle style can be edited in `transcribe.sh` (font, size, colour).  
- For other languages replace the model with an appropriate `ggml‑*.bin`.

## License
MIT – feel free to fork, modify, and use commercially.

