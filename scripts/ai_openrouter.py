#!/usr/bin/env python3
"""Исправление SRT-субтитров через OpenRouter API (OpenAI-совместимый)."""
import json
import os
import sys
import urllib.request


def fix(api_key: str, srt_text: str, model: str = "google/gemini-2.5-flash") -> str:
    prompt = (
        "Ты — редактор русских субтитров. Ниже SRT-файл, полученный через распознавание речи (whisper). "
        "В тексте есть ошибки: искажённые имена собственные (например, «Грибальди» → «Гарибальди», "
        "«гипецкий зал» → «Египетский зал», «секстинская капелла» → «Сикстинская капелла», "
        "«раметаж» → «Эрмитаж», «третяковка» → «Третьяковка», "
        "«и труско» → «этруски», «музееватика» → «музей Ватикана»), "
        "орфографические ошибки, опечатки, несогласованные окончания.\n\n"
        "Исправь ВСЕ ошибки, опираясь на контекст. НЕ меняй таймкоды, НЕ меняй нумерацию блоков, "
        "НЕ удаляй и НЕ добавляй блоки. Верни ИСПРАВЛЕННЫЙ SRT целиком, "
        "в точно таком же формате. Никаких пояснений до или после.\n\n"
        + srt_text
    )

    url = "https://openrouter.ai/api/v1/chat/completions"
    body = json.dumps({
        "model": model,
        "messages": [{"role": "user", "content": prompt}],
        "temperature": 0.1,
        "max_tokens": 8192,
    }).encode()

    req = urllib.request.Request(url, data=body)
    req.add_header("Authorization", f"Bearer {api_key}")
    req.add_header("Content-Type", "application/json")
    req.add_header("HTTP-Referer", "https://github.com/ng-video-process")
    req.add_header("X-Title", "ng-video-process")

    with urllib.request.urlopen(req, timeout=120) as resp:
        data = json.loads(resp.read())

    return data["choices"][0]["message"]["content"].strip()
