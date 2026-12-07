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

# Сначала вложенная программа, потом всё приложение (иначе подпись приложения не проходит).
codesign --force --sign - "$APP/Contents/MacOS/coddy-event" >/dev/null
codesign --force --sign - "$APP" >/dev/null
echo "Готово: $APP"
