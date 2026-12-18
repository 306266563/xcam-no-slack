#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HTML="$ROOT/webui/src/wasmJsMain/resources/index.html"
APP="$ROOT/webui/src/commonMain/kotlin/App.kt"
FALLBACK="$ROOT/webui/src/wasmJsMain/resources/fallback.js"
CSS="$ROOT/webui/src/wasmJsMain/resources/styles.css"
README="$ROOT/README.md"
SUPPORTED="$ROOT/project-docs/SUPPORTED.md"

fail() { printf "FAIL: %s\n" "$1" >&2; exit 1; }
pass() { printf "PASS: %s\n" "$1"; }
has() { grep -Fq "$2" "$1" || fail "$3"; pass "$3"; }

has "$HTML" "window.xcamRootBridge, window.ksu, window.apatch, window.fpatch" "HTML detects all supported root bridges"
has "$HTML" "api.enableEdgeToEdge(true)" "KernelSU edge-to-edge capability is optional"
has "$HTML" "api.enableInsets(true)" "APatch insets capability is optional"
has "$APP" "window.xcamRootBridge, window.ksu, window.apatch, window.fpatch" "Compose uses capability-based manager discovery"
has "$APP" "api.exec(resolvedCommand, \"window.\" + callbackName)" "Compose uses the manager callback contract"
has "$APP" "info.moduleDir" "Compose reads the manager module directory"
has "$APP" "WEBUI_VERSION = \"v1.5.1\"" "Compose UI version is synchronized"
has "$FALLBACK" "window.xcamRootBridge, window.ksu, window.apatch, window.fpatch" "Fallback uses capability-based manager discovery"
has "$FALLBACK" "api.exec(command, \"window.\" + callbackName)" "Fallback uses the manager callback contract"
has "$FALLBACK" "info.moduleDir" "Fallback reads the manager module directory"
has "$FALLBACK" "FALLBACK_VERSION = \"v1.5.1\"" "Fallback UI version is synchronized"
has "$FALLBACK" "35000" "Fallback timeout covers the root command lock wait"
has "$FALLBACK" "unhandledrejection" "WASM promise failures can enter fallback UI"
has "$FALLBACK" "WebAssembly" "Fallback handles unavailable WebAssembly"

has "$APP" "expandable = page == Page.Overview" "Only overview uses the collapsing large title"
has "$APP" "modifier = Modifier.fillMaxSize().then(scrollModifier)" "Settings and diagnostics join nested scroll"
has "$APP" "GlassNavigationBar(" "Navigation dock uses Miuix glass component"
has "$APP" "Icons.Outlined.CheckCircle" "Overview enabled mark uses LiquidFrame CheckCircle"
has "$APP" "Icons.Outlined.Info" "Overview disabled mark uses LiquidFrame Info"
has "$APP" "align(Alignment.BottomEnd)" "Status mark follows LiquidFrame bottom-end placement"
has "$APP" ".offset(x = 20.dp, y = 22.dp)" "Status mark follows LiquidFrame offset"
has "$APP" ".size(112.dp)" "Status mark follows LiquidFrame size"
has "$FALLBACK" "check_circle_outline/info vectors mirror LiquidFrame HomeStatusCard" "Fallback uses LiquidFrame-matched outlined Material glyphs"
has "$FALLBACK" "fill-rule=\\"evenodd\\"" "Fallback status glyph preserves the outlined ring"
has "$CSS" "opacity: .82;" "Fallback icon tint matches LiquidFrame"
has "$ROOT/THIRD_PARTY_NOTICES.md" "LiquidFrame — HomeStatusCard source adaptation" "LiquidFrame code attribution is packaged"
has "$APP" ".align(Alignment.BottomCenter)" "Navigation dock floats above page content"
has "$APP" "bottom = 112.dp" "Scrollable content reserves space below dock"
has "$APP" ".layerBackdrop(backdrop)" "Page creates the opaque backdrop sampling source"

has "$CSS" "position: sticky" "HTML fallback header stays visible while scrolling"
has "$CSS" "backdrop-filter: blur(28px)" "HTML fallback header uses live blur"
has "$CSS" "backdrop-filter: blur(30px)" "HTML fallback dock samples the live backdrop"
has "$CSS" "env(safe-area-inset-top" "HTML fallback accounts for top safe area"
has "$CSS" "env(safe-area-inset-bottom" "HTML fallback accounts for bottom safe area"

has "$README" "SukiSU-Zako" "SukiSU-Zako compatibility is documented"
has "$SUPPORTED" "SukiSU-Zako" "SukiSU-Zako bridge source is in the support matrix"
has "$README" "window.xcamRootBridge" "Generic manager bridge contract is documented"
has "$README" "没有模块内置的 Magisk WebUI Root Shell Bridge" "Magisk WebUI limitation is explicit"
has "$ROOT/THIRD_PARTY_NOTICES.md" "Google Material Design Icons" "Status icon attribution is present"
has "$ROOT/third_party/licenses/Apache-2.0.txt" "Apache License" "Material icon license text is present"

pass "manager bridge, scroll, glass backdrop, insets and third-party notice checks"
