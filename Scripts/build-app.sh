#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
DIST="$ROOT/dist"
APP="$DIST/剑星修改器.app"
EXECUTABLE="$ROOT/.build/arm64-apple-macosx/release/EVETrainer"

if [[ -e "$APP" ]]; then
    print -u2 "构建目标已存在：$APP"
    print -u2 "请先移走旧应用后重试。"
    exit 1
fi

swift build --package-path "$ROOT" -c release
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$EXECUTABLE" "$APP/Contents/MacOS/EVETrainer"
cp "$ROOT/Packaging/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Packaging/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

print "已构建：$APP"
