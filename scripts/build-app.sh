#!/bin/sh
# Собирает build/Coddy.app (release) и подписывает локально (ad-hoc).
set -eu
cd "$(dirname "$0")/.."

# Universal: один файл для Apple Silicon и Intel.
ARCHS="--arch arm64 --arch x86_64"
swift build -c release $ARCHS
BINDIR="$(swift build -c release $ARCHS --show-bin-path)"
BIN="$BINDIR/Coddy"

APP="build/Coddy.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Coddy"
# Программа для хуков Claude Code (scripts/install-claude-hooks.sh).
cp "$BINDIR/coddy-event" "$APP/Contents/MacOS/coddy-event"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Быстрая команда для кнопки энергорежима. Подпись — локальная (Apple ID этого Мака),
# поэтому файл не хранится в git, а создаётся при сборке. Не получилось — Coddy откроет настройки батареи.
SC="build/Coddy Энергорежим.shortcut"
if python3 scripts/make-shortcut.py build/unsigned.shortcut 2>/dev/null &&
   shortcuts sign --mode people-who-know-me --input build/unsigned.shortcut --output "$SC" >/dev/null 2>&1; then
    cp "$SC" "$APP/Contents/Resources/"
else
    echo "Внимание: быструю команду подписать не удалось — кнопка энергорежима откроет настройки"
fi
rm -f build/unsigned.shortcut

# Сначала вложенная программа, потом всё приложение (иначе подпись приложения не проходит).
codesign --force --sign - "$APP/Contents/MacOS/coddy-event" >/dev/null
codesign --force --sign - "$APP" >/dev/null
echo "Готово: $APP"
