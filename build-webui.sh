#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")" && pwd)"
WEBUI="$ROOT/webui"
DIST="$WEBUI/build/dist/wasmJs/productionExecutable"
WEBROOT="$ROOT/webroot"

if [ ! -x "$WEBUI/gradlew" ]; then
	chmod 0755 "$WEBUI/gradlew"
fi

cd "$WEBUI"
./gradlew --no-daemon wasmJsBrowserDistribution

[ -s "$DIST/index.html" ] || { echo "Miuix WebUI index.html missing: $DIST"; exit 1; }
[ -s "$DIST/xcam-webui.js" ] || { echo "Miuix WebUI JavaScript bundle missing: $DIST"; exit 1; }
find "$DIST" -type f -name '*.wasm' | grep -q . || { echo "Miuix WebAssembly binary missing: $DIST"; exit 1; }

rm -rf "$WEBROOT"
mkdir -p "$WEBROOT"
cp -a "$DIST/." "$WEBROOT/"

echo "Miuix WebUI built: $WEBROOT"
