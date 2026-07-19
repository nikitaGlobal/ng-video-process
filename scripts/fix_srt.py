#!/usr/bin/env python3
"""Исправляет орфографию и контекст SRT-субтитров через AI-провайдера.
Провайдер выбирается через AI_PROVIDER (deepseek / openrouter, по умолчанию openrouter).
"""
import importlib
import os
import re
import sys

API_KEY_FILE = "/run/secrets/ai_api_key"


def load_api_key() -> str:
    path = os.environ.get("AI_API_KEY_FILE", API_KEY_FILE)
    try:
        with open(path) as f:
            return f.read().strip()
    except FileNotFoundError:
        print(f"[ERROR] API key file not found: {path}", file=sys.stderr)
        sys.exit(1)


def main():
    if len(sys.argv) != 3:
        print(f"Usage: {sys.argv[0]} <input.srt> <output.srt>", file=sys.stderr)
        sys.exit(1)

    input_path = sys.argv[1]
    output_path = sys.argv[2]

    with open(input_path, encoding="utf-8") as f:
        srt_text = f.read().strip()

    if not srt_text:
        print("[WARN] Empty SRT, copying as-is", file=sys.stderr)
        with open(output_path, "w", encoding="utf-8") as dst:
            dst.write("")
        return

    api_key = load_api_key()
    provider_name = os.environ.get("AI_PROVIDER", "openrouter")
    provider = importlib.import_module(f"ai_{provider_name}")

    max_chars = 60000
    if len(srt_text) <= max_chars:
        print(f"[fix_srt] Sending SRT ({len(srt_text)} chars) to {provider_name}...",
              file=sys.stderr)
        fixed = provider.fix(api_key, srt_text)
    else:
        blocks = re.split(r"\n\s*\n", srt_text)
        fixed_blocks = []
        batch = []
        batch_size = 0
        part = 1
        for block in blocks:
            block = block.strip()
            if not block:
                continue
            if batch_size + len(block) > max_chars and batch:
                batch_text = "\n\n".join(batch)
                print(f"[fix_srt] Sending part {part} "
                      f"({batch_size} chars, {len(batch)} blocks) to {provider_name}...",
                      file=sys.stderr)
                fixed_blocks.append(provider.fix(api_key, batch_text))
                batch = []
                batch_size = 0
                part += 1
            batch.append(block)
            batch_size += len(block) + 2
        if batch:
            batch_text = "\n\n".join(batch)
            print(f"[fix_srt] Sending last part "
                  f"({batch_size} chars, {len(batch)} blocks) to {provider_name}...",
                  file=sys.stderr)
            fixed_blocks.append(provider.fix(api_key, batch_text))
        fixed = "\n\n".join(fixed_blocks)

    has_timestamps = bool(re.search(
        r"\d{2}:\d{2}:\d{2}[.,]\d{3}\s*-->\s*\d{2}:\d{2}:\d{2}[.,]\d{3}", fixed))

    if not has_timestamps:
        print(f"[WARN] {provider_name} returned response without timestamps, using original.",
              file=sys.stderr)
        print(f"[DEBUG] First 300 chars: {repr(fixed[:300])}", file=sys.stderr)
        fixed = srt_text

    with open(output_path, "w", encoding="utf-8") as f:
        f.write(fixed + "\n")

    print(f"[fix_srt] Done: {output_path} (timestamps: {has_timestamps})", file=sys.stderr)


if __name__ == "__main__":
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    main()
