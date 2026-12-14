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
_attempt=1
while :; do
	if ./gradlew --no-daemon wasmJsBrowserDistribution; then
		break
	fi
	if [ "$_attempt" -ge 3 ]; then
		echo "Miuix WebUI build failed after 3 attempts"
		exit 1
	fi
	echo "Gradle dependency request failed; retrying ($_attempt/3)"
	sleep $((_attempt * 20))
	_attempt=$((_attempt + 1))
done

[ -s "$DIST/index.html" ] || { echo "Miuix WebUI index.html missing: $DIST"; exit 1; }
[ -s "$DIST/xcam-webui.js" ] || { echo "Miuix WebUI JavaScript bundle missing: $DIST"; exit 1; }
set -- $(find "$DIST" -type f -name '*.wasm')
[ "$#" -gt 0 ] || { echo "Miuix WebAssembly binary missing: $DIST"; exit 1; }

# WebAssembly files must retain their binary magic bytes after compilation.
for wasm do
	magic="$(dd if="$wasm" bs=1 count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')"
	[ "$magic" = "0061736d" ] || {
		echo "Invalid WebAssembly binary header: $wasm ($magic)"
		exit 1
	}
done

rm -rf "$WEBROOT"
mkdir -p "$WEBROOT"
cp -a "$DIST/." "$WEBROOT/"
find "$WEBROOT" -type f -name '*.map' -delete

echo "Miuix WebUI built: $WEBROOT"
