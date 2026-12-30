#!/bin/bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$DIR"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

swift build -c release --arch arm64 --disable-sandbox
BIN_DIR="$(swift build -c release --arch arm64 --disable-sandbox --show-bin-path)"

APP="$DIR/dist/Tumio.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/Tumio" "$APP/Contents/MacOS/Tumio"
chmod +x "$APP/Contents/MacOS/Tumio"
cp "$DIR/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$DIR/Assets/logo.png" "$APP/Contents/Resources/logo.png"
cp "$DIR/Assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$DIR/Backend/tumio_backend.py" "$APP/Contents/Resources/tumio_backend.py"
cp "$DIR/Backend/tumio_model_manager.py" "$APP/Contents/Resources/tumio_model_manager.py"
cp "$DIR/Backend/tumio_prompt_audit.py" "$APP/Contents/Resources/tumio_prompt_audit.py"
cp "$DIR/Backend/tumio_model_updates.py" "$APP/Contents/Resources/tumio_model_updates.py"
printf 'APPL????' > "$APP/Contents/PkgInfo"

codesign --force --deep --sign - "$APP" >/dev/null

echo "Built: $APP"
