#!/bin/sh
# Собирает Coddy и ставит в /Applications: дальше запуск через Spotlight или Launchpad.
set -eu
cd "$(dirname "$0")/.."

./scripts/build-app.sh
pkill -x Coddy 2>/dev/null || true; sleep 0.5
rm -rf /Applications/Coddy.app
cp -R build/Coddy.app /Applications/Coddy.app
open /Applications/Coddy.app
echo "Coddy установлен в /Applications и запущен"
