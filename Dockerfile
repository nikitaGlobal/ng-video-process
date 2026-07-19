FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential cmake git ca-certificates curl ffmpeg bash python3 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /opt
RUN git clone --depth 1 --branch v1.7.5 https://github.com/ggml-org/whisper.cpp.git && \
    cd whisper.cpp && \
    cmake -B build -DGGML_NATIVE=OFF && \
    cmake --build build --config Release -j$(nproc) && \
    cp build/bin/whisper-cli /usr/local/bin/

WORKDIR /app
COPY scripts/ /app/scripts/
RUN chmod +x /app/scripts/*.sh /app/scripts/*.py

RUN mkdir -p /app/models /app/subtitles /app/input /app/output /app/cache

# Whisper model
ENV WHISPER_MODEL=/app/models/ggml-base.bin
RUN curl -L -o "$WHISPER_MODEL" "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin"

# AI provider selection: openrouter (default) or deepseek
ARG AI_PROVIDER=openrouter
ENV AI_PROVIDER=${AI_PROVIDER}

ENTRYPOINT ["/app/scripts/process_video.sh"]
