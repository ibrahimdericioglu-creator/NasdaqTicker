#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Hata: NasdaqTicker yalnızca macOS (Darwin) üzerinde derlenebilir."
    exit 1
fi

if ! command -v swift >/dev/null 2>&1; then
    echo "Hata: 'swift' komutu bulunamadı."
    echo "Kurmak için Terminal'de şunu çalıştırın: xcode-select --install"
    exit 1
fi

APP_NAME="NasdaqTicker"
APP_BUNDLE="${SCRIPT_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "==> Release derlemesi başlatılıyor..."
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
BIN_PATH="${BIN_DIR}/${APP_NAME}"

if [[ ! -f "$BIN_PATH" ]]; then
    echo "Hata: Derlenen ikili dosya bulunamadı: $BIN_PATH"
    exit 1
fi

echo "==> ${APP_NAME}.app paketi hazırlanıyor..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"
cp "${SCRIPT_DIR}/Resources/Info.plist" "${CONTENTS_DIR}/Info.plist"
cp "${SCRIPT_DIR}/Resources/nasdaq100.json" "${RESOURCES_DIR}/nasdaq100.json"

ICON_SRC="${SCRIPT_DIR}/Resources/AppIcon.png"
if [[ -f "$ICON_SRC" ]] && command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
    echo "==> Uygulama ikonu (AppIcon.icns) oluşturuluyor..."
    TMP_ICON_DIR="$(mktemp -d)"
    ICONSET_DIR="${TMP_ICON_DIR}/AppIcon.iconset"
    mkdir -p "$ICONSET_DIR"
    sips -s format png -z 16 16     "$ICON_SRC" --out "${ICONSET_DIR}/icon_16x16.png"      >/dev/null
    sips -s format png -z 32 32     "$ICON_SRC" --out "${ICONSET_DIR}/icon_16x16@2x.png"   >/dev/null
    sips -s format png -z 32 32     "$ICON_SRC" --out "${ICONSET_DIR}/icon_32x32.png"      >/dev/null
    sips -s format png -z 64 64     "$ICON_SRC" --out "${ICONSET_DIR}/icon_32x32@2x.png"   >/dev/null
    sips -s format png -z 128 128   "$ICON_SRC" --out "${ICONSET_DIR}/icon_128x128.png"    >/dev/null
    sips -s format png -z 256 256   "$ICON_SRC" --out "${ICONSET_DIR}/icon_128x128@2x.png" >/dev/null
    sips -s format png -z 256 256   "$ICON_SRC" --out "${ICONSET_DIR}/icon_256x256.png"    >/dev/null
    sips -s format png -z 512 512   "$ICON_SRC" --out "${ICONSET_DIR}/icon_256x256@2x.png" >/dev/null
    sips -s format png -z 512 512   "$ICON_SRC" --out "${ICONSET_DIR}/icon_512x512.png"    >/dev/null
    sips -s format png -z 1024 1024 "$ICON_SRC" --out "${ICONSET_DIR}/icon_512x512@2x.png" >/dev/null
    iconutil -c icns "$ICONSET_DIR" -o "${RESOURCES_DIR}/AppIcon.icns"
    rm -rf "$TMP_ICON_DIR"
fi

echo "==> Ad-hoc kod imzalama yapılıyor..."
codesign --force --deep -s - "$APP_BUNDLE"
codesign --verify --verbose "$APP_BUNDLE"
touch "$APP_BUNDLE"

echo ""
echo "Başarılı: ${APP_BUNDLE}"
echo "Başlatmak için: open \"${APP_BUNDLE}\""
