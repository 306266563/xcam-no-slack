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
_build_log="$(mktemp)"
trap 'rm -f "$_build_log"' 0 HUP INT TERM
_attempt=1
while :; do
	if ./gradlew --no-daemon wasmJsBrowserDistribution >"$_build_log" 2>&1; then
		cat "$_build_log"
		break
	else
		_build_status=$?
	fi

	cat "$_build_log"
	if ! grep -Eiq 'Could not (GET|HEAD|resolve|download)|UnknownHostException|ConnectException|SocketTimeoutException|Read timed out|Connection reset|Temporary failure in name resolution|429 Too Many Requests|502 Bad Gateway|503 Service Unavailable|504 Gateway Timeout' "$_build_log"; then
		echo "Miuix WebUI build failed with exit code $_build_status; retry skipped" >&2
		exit "$_build_status"
	fi
	if [ "$_attempt" -ge 3 ]; then
		echo "Miuix WebUI dependency resolution failed after 3 attempts" >&2
		exit "$_build_status"
	fi
	echo "Transient Gradle dependency/network failure; retrying ($_attempt/3)"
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
