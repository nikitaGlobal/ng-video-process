#!/usr/bin/env python3
"""Исправление SRT-субтитров через DeepSeek API (OpenAI-совместимый)."""
import json
import os
import sys
import urllib.request


def _ask(api_key: str, prompt: str, model: str = "deepseek-chat") -> str:
    url = os.environ.get("AI_API_URL", "https://api.deepseek.com/v1/chat/completions")
    body = json.dumps({
        "model": model,
        "messages": [{"role": "user", "content": prompt}],
        "temperature": 0.1,
        "max_tokens": 8192,
    }).encode()

    req = urllib.request.Request(url, data=body)
    req.add_header("Authorization", f"Bearer {api_key}")
    req.add_header("Content-Type", "application/json")

    with urllib.request.urlopen(req, timeout=120) as resp:
        data = json.loads(resp.read())

    return data["choices"][0]["message"]["content"].strip()


def fix(api_key: str, srt_text: str, model: str = "deepseek-chat") -> str:
    prompt = (
        "Ты — редактор субтитров. Ниже SRT-файл, полученный через автоматическое "
        "распознавание речи (whisper). В тексте возможны ошибки распознавания: "
        "искажённые имена собственные, опечатки, орфографические ошибки, "
        "несогласованные окончания, неправильно распознанные термины.\n\n"
        "Исправь ВСЕ ошибки, опираясь на контекст и здравый смысл. "
        "НЕ меняй таймкоды. НЕ меняй нумерацию блоков. "
        "НЕ удаляй и НЕ добавляй блоки. "
        "Верни ИСПРАВЛЕННЫЙ SRT целиком, в точно таком же формате. "
        "Никаких пояснений до или после.\n\n"
        + srt_text
    )
    return _ask(api_key, prompt, model)


def translate(api_key: str, prompt: str, model: str = "deepseek-chat") -> str:
    return _ask(api_key, prompt, model)
