#!/usr/bin/env bash
set -euo pipefail

GODOT_BIN="${GODOT_BIN:-/opt/homebrew/bin/godot}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"

WEB_ONLY=0
if [[ "${1:-}" == "--web-only" ]]; then
  WEB_ONLY=1
fi

echo "==> Running Godot headless import..."
"$GODOT_BIN" --headless --path . --import

echo "==> Preparing build directories..."
mkdir -p build/web build/macos build/windows
touch build/.gdignore
if [[ "$WEB_ONLY" -eq 1 ]]; then
  rm -rf build/web/*
else
  rm -rf build/web/* build/macos/* build/windows/*
fi

echo "==> Exporting Web release..."
"$GODOT_BIN" --headless --path . --export-release "Web" build/web/index.html
rm -f build/web/*.import

echo "==> Patching build/web/index.service.worker.js (skipWaiting + clients.claim + network-first)..."
python3 - <<'PY'
from pathlib import Path
import re

sw_path = Path("build/web/index.service.worker.js")
text = sw_path.read_text(encoding="utf-8")

# Preserve Godot's generated constants while making install/activate take over immediately.
install_pat = r"self\.addEventListener\('install',\s*\(event\)\s*=>\s*\{[\s\S]*?\n\}\);"
install_rep = """self.addEventListener('install', (event) => {
	self.skipWaiting();
	event.waitUntil(caches.open(CACHE_NAME).then((cache) => cache.addAll(CACHED_FILES.map((f) => new Request(f, { cache: 'reload' })))));
});"""
text, n_install = re.subn(install_pat, install_rep, text, count=1)
assert n_install == 1, f"Expected 1 install listener, matched {n_install}"

activate_pat = r"self\.addEventListener\('activate',\s*\(event\)\s*=>\s*\{[\s\S]*?\n\}\);"
activate_rep = """self.addEventListener('activate', (event) => {
	event.waitUntil(caches.keys().then(
		function (keys) {
			// Remove old caches.
			return Promise.all(keys.filter((key) => key.startsWith(CACHE_PREFIX) && key !== CACHE_NAME).map((key) => caches.delete(key)));
		}
	).then(function () {
		// Enable navigation preload if available.
		return ('navigationPreload' in self.registration) ? self.registration.navigationPreload.enable() : Promise.resolve();
	}).then(function () {
		return self.clients.claim();
	}));
});"""
text, n_activate = re.subn(activate_pat, activate_rep, text, count=1)
assert n_activate == 1, f"Expected 1 activate listener, matched {n_activate}"

# Replace fetch handler body with network-first + cache fallback so online players always get the latest build.
fetch_pat = r"if \(isNavigate \|\| isCacheable\) \{[\s\S]*?\n\t\t\} else if \(ENSURE_CROSSORIGIN_ISOLATION_HEADERS\)"
fetch_rep = """if (isNavigate || isCacheable) {
			event.respondWith((async () => {
				const cache = await caches.open(CACHE_NAME);
				try {
					let response = await event.preloadResponse;
					if (response == null) {
						const netReq = isNavigate
							? new Request(event.request.url, { cache: 'no-cache', credentials: 'same-origin' })
							: new Request(event.request, { cache: 'no-cache' });
						response = await self.fetch(netReq);
					}
					if (ENSURE_CROSSORIGIN_ISOLATION_HEADERS) {
						response = ensureCrossOriginIsolationHeaders(response);
					}
					if (response && response.ok && isCacheable) {
						cache.put(event.request, response.clone());
					}
					return response;
				} catch (e) {
					let cached = await cache.match(event.request);
					if (cached != null) {
						if (ENSURE_CROSSORIGIN_ISOLATION_HEADERS) {
							cached = ensureCrossOriginIsolationHeaders(cached);
						}
						return cached;
					}
					if (isNavigate) {
						return caches.match(OFFLINE_URL);
					}
					throw e;
				}
			})());
		} else if (ENSURE_CROSSORIGIN_ISOLATION_HEADERS)"""
text, n_fetch = re.subn(fetch_pat, fetch_rep, text, count=1)
assert n_fetch == 1, f"Expected 1 fetch branch, matched {n_fetch}"

sw_path.write_text(text, encoding="utf-8")
print("Patched index.service.worker.js OK")
PY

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
        { "key": "Cache-Control", "value": "public, max-age=0, must-revalidate" }
      ]
    },
    {
      "source": "/(.*)\\.pck",
      "headers": [
        { "key": "Content-Type", "value": "application/octet-stream" },
        { "key": "Cache-Control", "value": "public, max-age=0, must-revalidate" }
      ]
    },
    {
      "source": "/(.*)\\.js",
      "headers": [
        { "key": "Cache-Control", "value": "public, max-age=0, must-revalidate" }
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

if [[ "$WEB_ONLY" -eq 0 ]]; then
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
fi

echo "==> Export summary:"
ls -lh build/web
if [[ "$WEB_ONLY" -eq 0 ]]; then
  ls -lh build/macos
  du -sh build/macos/CaptureTheFlag.app
  ls -lh build/windows
fi
