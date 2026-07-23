#!/bin/zsh
set -euo pipefail

cd "${0:A:h}"
swift build -c release

APP_DIR="${PWD}/Build/PrintPeek.app"
mkdir -p "${APP_DIR}/Contents/MacOS"
mkdir -p "${APP_DIR}/Contents/Resources"
cp ".build/release/PrintPeek" "${APP_DIR}/Contents/MacOS/PrintPeek"
cp "Resources/Info.plist" "${APP_DIR}/Contents/Info.plist"
chmod +x "${APP_DIR}/Contents/MacOS/PrintPeek"
/usr/bin/codesign --force --deep --sign - "${APP_DIR}"

echo "Hazır: ${APP_DIR}"
