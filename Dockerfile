FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential cmake git ca-certificates curl ffmpeg bash \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /opt
RUN git clone https://github.com/ggml-org/whisper.cpp.git && \
    cd whisper.cpp && \
    cmake -B build && \
    cmake --build build --config Release -j$(nproc)

WORKDIR /app
COPY scripts/ /app/scripts/
RUN chmod +x /app/scripts/*.sh

RUN mkdir -p /app/models /app/subtitles /app/input /app/output

# Правильные модели для whisper.cpp
ENV WHISPER_MODEL=/app/models/ggml-base.bin
RUN curl -L -o "$WHISPER_MODEL" "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin"

ENTRYPOINT ["/app/scripts/process_video.sh"]
