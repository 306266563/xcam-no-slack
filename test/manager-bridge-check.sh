#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HTML="$ROOT/webui/src/wasmJsMain/resources/index.html"
APP="$ROOT/webui/src/commonMain/kotlin/App.kt"
FALLBACK="$ROOT/webui/src/wasmJsMain/resources/fallback.js"
CSS="$ROOT/webui/src/wasmJsMain/resources/styles.css"
README="$ROOT/README.md"

fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$1"; }
has() { grep -Fq "$2" "$1" || fail "$3"; }

has "$HTML" 'api.enableEdgeToEdge(true)' "KernelSU edge-to-edge call"
has "$HTML" 'api.enableInsets(true)' "APatch insets call"
has "$APP" 'expandable = page == Page.Overview' "secondary-page pinned app bar"
has "$APP" 'modifier = Modifier.fillMaxSize().then(scrollModifier)' "settings nested-scroll connection"
has "$APP" 'GlassNavigationBar(' "floating glass navigation component"
has "$APP" 'bottom = 112.dp' "content scroll padding under floating dock"
has "$HTML" 'window.xcamRootBridge' "custom manager bridge hook"
has "$README" 'window.xcamRootBridge' "custom manager bridge contract"
has "$APP" 'window.xcamRootBridge, window.ksu, window.apatch, window.fpatch' "Compose manager bridge discovery"
has "$APP" 'api.exec(resolvedCommand, "window." + callbackName)' "Compose root shell callback path"
has "$APP" 'WEBUI_VERSION = "v1.5.1"' "Compose UI version"
has "$FALLBACK" 'window.xcamRootBridge, window.ksu, window.apatch, window.fpatch' "fallback manager bridge discovery"
has "$FALLBACK" 'api.exec(command, "window." + callbackName)' "fallback root shell callback path"
has "$FALLBACK" 'FALLBACK_VERSION = "v1.5.1"' "fallback UI version"
has "$FALLBACK" 'unhandledrejection' "WASM promise failure fallback"
has "$FALLBACK" 'WebAssembly' "WASM runtime fallback"
has "$HTML" 'fallback.js' "HTML fallback script"
has "$CSS" 'env(safe-area-inset-top' "fallback top safe area"
has "$CSS" 'env(safe-area-inset-bottom' "fallback bottom safe area"
has "$README" 'Magisk' "manager compatibility documentation"
has "$README" 'SukiSU-Zako' "SukiSU-Zako compatibility documentation"
has "$APP" 'window.xcamRootBridge, window.ksu, window.apatch, window.fpatch' "SukiSU-Zako KSU bridge adapter"
has "$README" '当前模块没有 Magisk 专属 WebUI Root Shell Bridge' "Magisk UI limitation documented"

pass "KernelSU/APatch/Fallback bridge and safe-area checks"
