#!/usr/bin/env bash
set -euo pipefail

GODOT_BIN="${GODOT_BIN:-/opt/homebrew/bin/godot}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"

echo "==> Running Godot headless import..."
"$GODOT_BIN" --headless --path . --import

echo "==> Preparing build directories..."
mkdir -p build/web build/macos build/windows
touch build/.gdignore
rm -rf build/web/* build/macos/* build/windows/*

echo "==> Exporting Web release..."
"$GODOT_BIN" --headless --path . --export-release "Web" build/web/index.html
rm -f build/web/*.import

echo "==> Writing build/web/vercel.json..."
cat > build/web/vercel.json <<'EOF'
{
  "version": 2,
  "cleanUrls": false,
  "trailingSlash": false,
  "headers": [
    {
      "source": "/(.*)\\.wasm",
      "headers": [
        { "key": "Content-Type", "value": "application/wasm" },
        { "key": "Cache-Control", "value": "public, max-age=31536000, immutable" }
      ]
    },
    {
      "source": "/(.*)\\.pck",
      "headers": [
        { "key": "Content-Type", "value": "application/octet-stream" },
        { "key": "Cache-Control", "value": "public, max-age=31536000, immutable" }
      ]
    },
    {
      "source": "/(.*)\\.js",
      "headers": [
        { "key": "Cache-Control", "value": "public, max-age=3600" }
      ]
    },
    {
      "source": "/index.html",
      "headers": [
        { "key": "Cache-Control", "value": "no-cache" }
      ]
    },
    {
      "source": "/(.*)manifest\\.json",
      "headers": [
        { "key": "Content-Type", "value": "application/manifest+json" },
        { "key": "Cache-Control", "value": "no-cache" }
      ]
    },
    {
      "source": "/index\\.service\\.worker\\.js",
      "headers": [
        { "key": "Cache-Control", "value": "no-cache" }
      ]
    }
  ]
}
EOF

echo "==> Exporting macOS universal release..."
"$GODOT_BIN" --headless --path . --export-release "macOS" build/macos/CaptureTheFlag.app

echo "==> Packaging macOS .zip and .dmg..."
ditto -c -k --sequesterRsrc --keepParent build/macos/CaptureTheFlag.app build/macos/CaptureTheFlag-macOS.zip
hdiutil create -volname "Capture the Flag" -srcfolder build/macos/CaptureTheFlag.app -ov -format UDZO build/macos/CaptureTheFlag-macOS.dmg

echo "==> Exporting Windows Desktop x86_64 release..."
"$GODOT_BIN" --headless --path . --export-release "Windows Desktop" build/windows/CaptureTheFlag.exe

echo "==> Packaging Windows .zip..."
(
  cd build/windows
  zip -r -9 CaptureTheFlag-Windows-x64.zip CaptureTheFlag.exe
)

echo "==> Export summary:"
ls -lh build/web
ls -lh build/macos
du -sh build/macos/CaptureTheFlag.app
ls -lh build/windows
