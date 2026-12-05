#!/bin/sh
# Перерисовывает иконку: Resources/AppIcon.icns (+ превью Resources/AppIcon.png).
set -eu
cd "$(dirname "$0")/.."
TMP="$(mktemp -d)/AppIcon.iconset"
swift scripts/make-icon.swift "$TMP"
iconutil -c icns "$TMP" -o Resources/AppIcon.icns
cp "$TMP/icon_512x512@2x.png" Resources/AppIcon.png
echo "Готово: Resources/AppIcon.icns"
