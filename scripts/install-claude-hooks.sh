#!/bin/sh
# Подключает Coddy к Claude Code: добавляет хуки и строку состояния в ~/.claude/settings.json.
# Хуки вызывают /Applications/Coddy.app/Contents/MacOS/coddy-event — чёлка узнаёт,
# что Claude работает, закончил или ждёт ответа. Работают в фоне (async): Claude не ждёт Coddy.
# Строка состояния (если своей нет) передаёт Coddy лимиты подписки: 5-часовое окно и неделя.
#
#   ./scripts/install-claude-hooks.sh           — подключить (повторный запуск ничего не дублирует)
#   ./scripts/install-claude-hooks.sh --remove  — отключить
#
# Чужие хуки не трогаются. Перед изменением — копия: ~/.claude/settings.json.coddy-backup
set -eu

SETTINGS="$HOME/.claude/settings.json"
EVENT="${CODDY_EVENT:-/Applications/Coddy.app/Contents/MacOS/coddy-event}"
MODE="${1:-install}"

if [ "$MODE" != "install" ] && [ "$MODE" != "--remove" ]; then
    echo "Использование: $0 [--remove]" >&2
    exit 1
fi
if [ "$MODE" = "install" ] && [ ! -x "$EVENT" ]; then
    echo "Нет $EVENT — сначала установи Coddy: ./scripts/install.sh" >&2
    exit 1
fi

mkdir -p "$HOME/.claude"
[ -f "$SETTINGS" ] && cp "$SETTINGS" "$SETTINGS.coddy-backup"

python3 - "$SETTINGS" "$EVENT" "$MODE" <<'PY'
import json, os, sys

path, event, mode = sys.argv[1], sys.argv[2], sys.argv[3]
data = {}
if os.path.exists(path):
    with open(path, encoding="utf-8") as f:
        text = f.read().strip()
    if text:
        data = json.loads(text)  # битый JSON — падаем, файл не трогаем

# Нет Coddy — хук молча ничего не делает и не выдаёт Claude ошибку.
command = f'[ -x "{event}" ] && "{event}" claude; exit 0'

# Событие → matcher (None — все случаи).
wanted = {
    "SessionStart": None,
    "UserPromptSubmit": None,
    "PreToolUse": "AskUserQuestion|ExitPlanMode",
    "PostToolUse": None,
    "Notification": None,
    "Stop": None,
    "StopFailure": None,
    "SessionEnd": None,
}

def ours(handler):
    return isinstance(handler, dict) and "coddy-event" in str(handler.get("command", ""))

hooks = data.get("hooks") or {}
# Убрать прежние хуки Coddy (повторная установка не дублирует, --remove — удаляет).
for name in list(hooks):
    groups = []
    for group in hooks[name] or []:
        if isinstance(group, dict) and isinstance(group.get("hooks"), list):
            group = dict(group, hooks=[h for h in group["hooks"] if not ours(h)])
            if not group["hooks"]:
                continue
        groups.append(group)
    if groups:
        hooks[name] = groups
    else:
        del hooks[name]

if mode == "install":
    for name, matcher in wanted.items():
        group = {"hooks": [{"type": "command", "command": command, "async": True, "timeout": 5}]}
        if matcher:
            group = {"matcher": matcher, **group}
        hooks.setdefault(name, []).append(group)

if hooks:
    data["hooks"] = hooks
else:
    data.pop("hooks", None)

# Строка состояния: передаёт Coddy лимиты подписки (5 ч и неделя). Чужую не трогаем.
status = data.get("statusLine")
status_ours = isinstance(status, dict) and "coddy-event" in str(status.get("command", ""))
if mode == "install":
    if status is None or status_ours:
        data["statusLine"] = {"type": "command",
                              "command": f'[ -x "{event}" ] && "{event}" status; exit 0'}
    else:
        print("Внимание: у тебя уже своя строка состояния (statusLine) — оставил её; "
              "лимиты Claude в Coddy без неё не появятся.", file=sys.stderr)
elif status_ours:
    del data["statusLine"]

tmp = path + ".coddy-tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(data, f, ensure_ascii=False, indent=2)
    f.write("\n")
os.replace(tmp, path)
PY

if [ "$MODE" = "install" ]; then
    echo "Готово: Claude Code подключён к Coddy. Новые сессии Claude сразу шлют события в чёлку."
else
    echo "Готово: хуки Coddy удалены из $SETTINGS"
fi
