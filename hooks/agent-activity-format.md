# Журнал активности агентов — формат (v1)

Пишет: `~/.claude/hooks/agent_activity.py` (хуки Claude Code).
Читает: Notchius, вкладка «Агенты» (только эту папку, только чтение).

## Где

`~/.claude/agent-activity/<session_id>.jsonl` — по файлу на сессию Claude Code, одна JSON-строка на событие, дописывается в конец (O_APPEND). Файлы старше 7 дней удаляет сам хук на `session_start`.

## Приватность — белый список

В журнал попадают ТОЛЬКО поля ниже. Никогда не пишутся: промпты, ответы моделей (`last_assistant_message`), содержимое файлов, `tool_input`/`tool_response` целиком, полные пути, команды Bash, тексты поисковых запросов, паттерны Grep/Glob, URL целиком, сообщения SendMessage.

## Общие поля каждой строки

| поле | тип | что |
|---|---|---|
| `v` | int | версия формата, сейчас `1` |
| `t` | string | время UTC, ISO 8601 с миллисекундами: `2026-11-15T21:04:05.123Z` |
| `e` | string | событие (см. ниже) |
| `s` | string | session_id |
| `p` | string | имя проекта = последний компонент `cwd` (не полный путь) |

## События

- `session_start` — `model`: string|null (если пришло в хук).
- `agent_start` — `a`: agent_id, `type`: agent_type, `title`: string|null (описание агента из `<transcript_dir>/<session_id>/subagents/agent-<a>.meta.json` → `description`, если файл уже есть), `model`: string|null (из `~/.claude/agents/<type>.md` frontmatter `model:` — алиас вроде `sonnet`/`haiku`, иначе null). Приходит и при запуске, и при возобновлении агента.
- `tool` — `a`: agent_id или `null` (вызов основной сессии/босса), `tool`: имя инструмента, `label`: короткая безопасная подпись (≤ 80 символов, см. ниже).
- `agent_stop` — `a`, `type`, `title` (как в agent_start, если найден), `model`: полный id модели из транскрипта агента (последний `message.model`, напр. `claude-sonnet-5-5`) или null, `tokens`: `{"in":int,"cw":int,"cr":int,"out":int}` — сумма usage по уникальным `message.id` транскрипта агента.
- `turn_end` — ход основной сессии закончен (хук `Stop`): `model` (последний `message.model` основного транскрипта) и `tokens` основной сессии (как выше, без агентов).
- `session_end` — `reason`.

## Подписи `label` для `tool`

| tool | label |
|---|---|
| Write / Edit / Read / NotebookEdit | имя файла без пути (`app.js`) |
| Bash | `tool_input.description` (короткое описание, которое пишет сама модель), иначе `«Команда в терминале»` |
| Grep / Glob | `«Поиск по файлам»` |
| WebSearch | `«Поиск в интернете»` |
| WebFetch | только домен (`api.open-meteo.com`) |
| Agent | `«Запуск: <description>»` (+ `subagent_type` в скобках) |
| SendMessage | `«Сообщение агенту»` |
| Skill | `«Скилл <skill>»` |
| SubagentHandback | `«Сдал отчёт»` |
| прочие (в т.ч. MCP) | имя инструмента |

## Как читать (для Notchius)

- Сессия «активна», если последнее событие < 60 с назад или есть работающий агент; после `turn_end` босс «ждёт».
- Агент «работает» между `agent_start` и `agent_stop`; новое `agent_start` после `agent_stop` = возобновлён. Без событий > 2 мин и без `agent_stop` = «не отвечает».
- Токены и полная модель агента известны только после `agent_stop`; до этого модель — алиас из `agent_start`.
- Незнакомые поля и события игнорировать (формат может расширяться).
