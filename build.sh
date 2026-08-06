#!/bin/bash
# Сборка НАТИВНОГО .app без Xcode — универсальный бинарник (arm64 + Intel x86_64),
# прицел на macOS 13, ad-hoc подпись. Работает и на MacBook M2, и на iMac 2017 Intel.
set -e
APP="MacMonitor"
DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD="$DIR/build"
BUNDLE="$BUILD/$APP.app"
BIN="$BUILD/bin"

FRAMEWORKS=(-framework AppKit -framework ScreenCaptureKit -framework VideoToolbox \
            -framework AVFoundation -framework CoreMedia -framework Network -framework CoreGraphics \
            -framework WebKit)

echo "→ Чищу старую сборку…"
rm -rf "$BUNDLE" "$BIN"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources" "$BIN"

echo "→ Копирую Info.plist, иконку и инструкцию…"
cp "$DIR/Info.plist" "$BUNDLE/Contents/Info.plist"
[ -f "$DIR/AppIcon.icns" ] && cp "$DIR/AppIcon.icns" "$BUNDLE/Contents/Resources/AppIcon.icns"
[ -f "$DIR/instruction.html" ] && cp "$DIR/instruction.html" "$BUNDLE/Contents/Resources/instruction.html"

for ARCH in arm64 x86_64; do
  echo "→ Компилирую Objective-C модуль (виртуальный дисплей) для $ARCH…"
  clang -c -fobjc-arc -arch ${ARCH} -mmacosx-version-min=13.0 \
    -o "$BIN/vd-$ARCH.o" "$DIR/Sources/VirtualDisplay.m"

  echo "→ Компилирую Swift для $ARCH…"
  swiftc -O -swift-version 5 \
    -target ${ARCH}-apple-macosx13.0 \
    -import-objc-header "$DIR/Sources/VirtualDisplay.h" \
    -o "$BIN/$APP-$ARCH" \
    "$DIR/Sources/"*.swift \
    "$BIN/vd-$ARCH.o" \
    "${FRAMEWORKS[@]}"
done

echo "→ Склеиваю в универсальный бинарник…"
lipo -create "$BIN/$APP-arm64" "$BIN/$APP-x86_64" -output "$BUNDLE/Contents/MacOS/$APP"

echo "→ Подписываю (ad-hoc)…"
codesign --force --sign - "$BUNDLE"

echo "→ Архитектуры внутри:"
lipo -archs "$BUNDLE/Contents/MacOS/$APP"
echo "✅ Готово: $BUNDLE"
