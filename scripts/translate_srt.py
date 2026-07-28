#!/usr/bin/env python3
"""Переводит SRT-субтитры через AI-провайдера.
Провайдер выбирается через AI_PROVIDER (deepseek / openrouter, по умолчанию deepseek).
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
        print(f"[ERROR] Файл API-ключа не найден: {path}", file=sys.stderr)
        sys.exit(1)


def main():
    if len(sys.argv) != 5:
        print(f"Использование: {sys.argv[0]} <input.srt> <output.srt> <lang_in> <lang_out>",
              file=sys.stderr)
        sys.exit(1)

    input_path = sys.argv[1]
    output_path = sys.argv[2]
    lang_in = sys.argv[3]
    lang_out = sys.argv[4]

    with open(input_path, encoding="utf-8") as f:
        srt_text = f.read().strip()

    if not srt_text:
        print("[WARN] Пустой SRT, копирую как есть", file=sys.stderr)
        with open(output_path, "w", encoding="utf-8") as dst:
            dst.write("")
        return

    api_key = load_api_key()
    provider_name = os.environ.get("AI_PROVIDER", "deepseek")
    provider = importlib.import_module(f"ai_{provider_name}")

    lang_names = {
        "ru": "русский",
        "en": "английский",
        "ar": "арабский",
        "de": "немецкий",
        "fr": "французский",
        "es": "испанский",
        "zh": "китайский",
        "ja": "японский",
        "ko": "корейский",
        "tr": "турецкий",
        "kk": "казахский",
    }
    src_lang = lang_names.get(lang_in, lang_in)
    dst_lang = lang_names.get(lang_out, lang_out)

    prompt = (
        f"Переведи следующие SRT-субтитры с {src_lang} на {dst_lang}.\n"
        "НЕ меняй таймкоды. НЕ меняй нумерацию блоков. "
        "НЕ удаляй и НЕ добавляй блоки. "
        "Верни ПЕРЕВЕДЁННЫЙ SRT целиком, в точно таком же формате. "
        "Никаких пояснений до или после.\n\n"
        + srt_text
    )

    max_chars = 60000
    if len(srt_text) <= max_chars:
        print(f"[translate_srt] Отправляю SRT ({len(srt_text)} символов) "
              f"на перевод {src_lang}→{dst_lang} ({provider_name})...",
              file=sys.stderr)
        translated = provider.translate(api_key, prompt)
    else:
        blocks = re.split(r"\n\s*\n", srt_text)
        translated_blocks = []
        batch = []
        batch_size = 0
        part = 1
        for block in blocks:
            block = block.strip()
            if not block:
                continue
            if batch_size + len(block) > max_chars and batch:
                batch_text = "\n\n".join(batch)
                print(f"[translate_srt] Отправляю часть {part} "
                      f"({batch_size} символов, {len(batch)} блоков) "
                      f"на перевод {src_lang}→{dst_lang} ({provider_name})...",
                      file=sys.stderr)
                translated_blocks.append(provider.translate(api_key, batch_text))
                batch = []
                batch_size = 0
                part += 1
            batch.append(block)
            batch_size += len(block) + 2
        if batch:
            batch_text = "\n\n".join(batch)
            print(f"[translate_srt] Отправляю последнюю часть "
                  f"({batch_size} символов, {len(batch)} блоков) "
                  f"на перевод {src_lang}→{dst_lang} ({provider_name})...",
                  file=sys.stderr)
            translated_blocks.append(provider.translate(api_key, batch_text))
        translated = "\n\n".join(translated_blocks)

    has_timestamps = bool(re.search(
        r"\d{2}:\d{2}:\d{2}[.,]\d{3}\s*-->\s*\d{2}:\d{2}:\d{2}[.,]\d{3}", translated))

    if not has_timestamps:
        print(f"[WARN] {provider_name} вернул ответ без таймкодов, использую исходный текст.",
              file=sys.stderr)
        print(f"[DEBUG] Первые 300 символов ответа: {repr(translated[:300])}", file=sys.stderr)
        translated = srt_text

    with open(output_path, "w", encoding="utf-8") as f:
        f.write(translated + "\n")

    print(f"[translate_srt] Готово: {output_path} (таймкоды: {has_timestamps})", file=sys.stderr)


if __name__ == "__main__":
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    main()
