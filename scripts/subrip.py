#!/usr/bin/env python3
"""whisper.cpp raw text → SRT файл с разбивкой на блоки."""
import sys, textwrap

def build_srt(segments, max_lines=2, max_chars=80):
    lines = []
    for i, seg in enumerate(segments, 1):
        text = seg["text"].strip()
        if not text:
            continue
        # Соединяем в читаемые блоки
        lines.append(str(i))
        lines.append(f"{seg['start']} --> {seg['end']}")
        lines.append(text)
        lines.append("")
    return "\n".join(lines)

def main():
    raw = sys.stdin.read().strip()
    if not raw:
        print("[WARN] Empty input", file=sys.stderr); sys.exit(0)
    # Простой парсер: каждая строка = один сегмент
    segments = []
    for line in raw.split("\n"):
        line = line.strip()
        if not line:
            continue
        # Имитируем таймкоды — в реальном use def, используем флаг -osrt
        segments.append({"start":"00:00:00,000","end":"00:00:99,999","text":line})
    print(build_srt(segments))

if __name__ == "__main__":
    main()
