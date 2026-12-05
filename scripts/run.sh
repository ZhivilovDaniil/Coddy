#!/bin/sh
# Закрывает запущенный Coddy, собирает новый и открывает.
# ./scripts/run.sh --debug — подсветить границы чёлки, чтобы проверить положение.
set -eu
cd "$(dirname "$0")/.."

pkill -x Coddy 2>/dev/null || true; sleep 0.5
./scripts/build-app.sh
if [ "${1:-}" = "--debug" ]; then
    open build/Coddy.app --args --debug
else
    open build/Coddy.app
fi
echo "Coddy запущен"
