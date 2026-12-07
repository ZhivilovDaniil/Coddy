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

# Модуль «Сейчас играет» для Яндекс Музыки (R-007): грузится внутрь /usr/bin/perl, обе архитектуры.
clang -dynamiclib -fobjc-arc -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 -framework Foundation \
    Sources/NowPlayingAdapter/adapter.m -o "$APP/Contents/Resources/CoddyNowPlaying.dylib"

# Сначала вложенные программы, потом всё приложение (иначе подпись приложения не проходит).
codesign --force --sign - "$APP/Contents/MacOS/coddy-event" >/dev/null
codesign --force --sign - "$APP/Contents/Resources/CoddyNowPlaying.dylib" >/dev/null
codesign --force --sign - "$APP" >/dev/null
echo "Готово: $APP"
