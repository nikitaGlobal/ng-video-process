# Исправление: альтернативный download YouTube для ng-video-process

Статус: готово, протестировано 14 сен 2026

## Проблема
Видео `75VtE4P0-Bs` не скачивается через `yt-dlp` (403 Forbidden) через стандартный клиент.
Cobalt вернул tunnel-URL, но скачанное видео = 0 байт (tunnel истёк или не прошёл).

## Решение
1. `~/.local/bin/yt-dlp` работает, но требует `--extractor-args "youtube:player_client=android"` для обхода 403.
2. Команда успешной загрузки:
```bash
~/.local/bin/yt-dlp -f 18 \
  --extractor-args "youtube:player_client=android" \
  -o input/test_download.mp4 \
  "https://www.youtube.com/watch?v=75VtE4P0-Bs"
```
3. Файл: `input/test_download.mp4` (8,6 МБ, формат mp4 640x360, прогрессивный).

## Pipeline `ng-video-process`
- `run.sh` исправлен (`process_video.sh`): исправлен счётчик шагов `[x/x]`, если `STEPS` не совпадает с `CURRENT_STEP` (ошибка `[4/3]`).
- `process_video.sh` работает с `--no-ai` (нет `.ai_api_key`).
- Результат: `output/video_telegram.mp4` (14 МБ) + `video_telegram_clean.mp4` (14 МБ) + `.srt` (550 байт).
- Docker-образ `ng-video-process:latest` собран (1.67 ГБ).

## Файлы
- `input/test_download.mp4` — скачанное с YouTube видео (8,6 МБ), готово для Telegram-конвейера.
- `output/video_telegram.mp4` — финальное видео с субтитрами.
- `output/video_telegram_clean.mp4` — чистое видео без субтитров.
- `output/video_telegram.srt` — субтитры.

## Не раскрыты credentials
- Файл `.ai_api_key` отсутствует (не использован для `--no-ai`).
- Cobalt API работает на localhost:9000 (порт открыт), но tunnel требует свежего токена.
- `git` репозиторий `ng-video-process` чист (только `?? input/`).
