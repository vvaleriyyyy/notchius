#!/bin/bash
# Подключает хук журнала агентов для вкладки «Агенты».
#
#   ./tools/install-agent-hook.sh              установить
#   ./tools/install-agent-hook.sh --uninstall  убрать
#
# Что делает:
#   - копирует hooks/agent_activity.py и описание формата в ~/.claude/hooks/;
#   - дописывает записи хука в ~/.claude/settings.json (перед этим сохраняет копию
#     settings.json.bak-<дата>); остальные настройки и чужие хуки не трогает;
#   - повторный запуск ничего не дублирует.
# В интернет ничего не отправляет. Хук пишет только в ~/.claude/agent-activity.
set -euo pipefail
cd "$(dirname "$0")/.."

HOOKS="$HOME/.claude/hooks"
SETTINGS="$HOME/.claude/settings.json"
MODE="${1:-install}"

if [ "$MODE" != "install" ] && [ "$MODE" != "--uninstall" ]; then
    echo "Использование: $0 [--uninstall]" >&2
    exit 1
fi

if [ ! -x /usr/bin/python3 ]; then
    echo "Нужен /usr/bin/python3 — поставьте Command Line Tools: xcode-select --install" >&2
    exit 1
fi

if [ -f "$SETTINGS" ]; then
    cp -p "$SETTINGS" "$SETTINGS.bak-$(date +%Y%m%d-%H%M%S)"
fi

if [ "$MODE" = "install" ]; then
    mkdir -p "$HOOKS"
    # Папка журнала нужна сразу: её выбирают в Notchius ещё до первого запуска Claude Code.
    mkdir -p -m 700 "$HOME/.claude/agent-activity"
    for f in agent_activity.py agent-activity-format.md; do
        if ! cmp -s "hooks/$f" "$HOOKS/$f"; then
            install -m 644 "hooks/$f" "$HOOKS/$f"
        fi
    done
fi

/usr/bin/python3 -I - "$SETTINGS" "$MODE" <<'PY'
import json, os, sys

path, mode = sys.argv[1], sys.argv[2]
command = "/usr/bin/python3 -I ~/.claude/hooks/agent_activity.py"
events = {
    "SessionStart": None,
    "SubagentStart": "*",
    "PreToolUse": "*",
    "SubagentStop": "*",
    "Stop": None,
    "SessionEnd": None,
}

settings = {}
if os.path.exists(path):
    with open(path, encoding="utf-8") as f:
        text = f.read().strip()
    if text:
        settings = json.loads(text)
if not isinstance(settings, dict):
    sys.exit("settings.json не похож на объект JSON — ничего не меняю")

hooks = settings.setdefault("hooks", {})

def is_ours(group):
    return any("agent_activity.py" in h.get("command", "")
               for h in group.get("hooks", []) if isinstance(h, dict))

for event, matcher in events.items():
    groups = [g for g in hooks.get(event, []) if not (isinstance(g, dict) and is_ours(g))]
    if mode == "install":
        # На SessionEnd Claude Code не ждёт фоновые хуки, поэтому там синхронно и с коротким таймаутом.
        hook = {"type": "command", "command": command, "timeout": 2 if event == "SessionEnd" else 10}
        if event != "SessionEnd":
            hook["async"] = True
        group = {"hooks": [hook]}
        if matcher:
            group = {"matcher": matcher, **group}
        groups.append(group)
    if groups:
        hooks[event] = groups
    else:
        hooks.pop(event, None)

if not hooks:
    settings.pop("hooks", None)

os.makedirs(os.path.dirname(path), exist_ok=True)
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(settings, f, ensure_ascii=False, indent=2)
    f.write("\n")
os.replace(tmp, path)
PY

if [ "$MODE" = "--uninstall" ]; then
    rm -f "$HOOKS/agent_activity.py" "$HOOKS/agent-activity-format.md"
    echo "Хук убран. Журнал ~/.claude/agent-activity можно удалить вручную."
else
    echo "Готово. Перезапустите Claude Code, затем в Notchius на вкладке «Агенты»"
    echo "нажмите «Дать доступ к журналу агентов» и выберите папку ~/.claude/agent-activity"
fi
