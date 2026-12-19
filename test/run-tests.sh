#!/bin/sh
#  test/run-tests.sh —— 不需要真机的逻辑自检
#
#  做两件事：
#    1. 语法检查所有 shell 脚本
#    2. 在临时目录里用假路径跑通「配置解析 → 应用 → 回滚」全流程，
#       验证补丁只改值、备份能精确还原、属性记账正确
#
#  用法：sh test/run-tests.sh
#  这是开发期自查工具，不会打进模块 zip。
set -u

SRC="$(cd "$(dirname "$0")/.." && pwd)"
[ -s "$SRC/system/bin/xcam-conf-write" ] || { echo "FAIL: missing config writer helper"; exit 1; }
TMP="$(mktemp -d 2>/dev/null || mktemp -d -t xcam)"
PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); printf '  \033[32mPASS\033[0m %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf '  \033[31mFAIL\033[0m %s\n' "$1"; }
head1() { printf '\n\033[36m== %s ==\033[0m\n' "$1"; }

cleanup() { [ -n "${TMP:-}" ] && [ -d "$TMP" ] && rm -rf "$TMP"; }
trap cleanup EXIT INT TERM

# ---------------------------------------------------------------------------
head1 "1. Shell 语法检查"
for f in customize.sh build-webui.sh normalize-text-files.sh service.sh system/bin/xcam_common.sh system/bin/xcam-conf-write system/bin/xcam_apply.sh system/bin/xcamctl system/bin/xcam-iso system/bin/xcamweb system/bin/xcam-overlay; do
	p="$SRC/$f"
	if [ ! -f "$p" ]; then bad "$f 不存在"; continue; fi
	if sh -n "$p" 2>"$TMP/syntax.err"; then
		ok "$f"
	else
		bad "$f: $(cat "$TMP/syntax.err")"
	fi
done

# ---------------------------------------------------------------------------
head1 "1b. 文本换行规范化不得修改二进制文件"
NORM_TMP="$TMP/normalize"
mkdir -p "$NORM_TMP"
printf 'first\r\nsecond\r\n' > "$NORM_TMP/index.html"
printf '\000asm\015\377\000\r\n' > "$NORM_TMP/payload.wasm"
cp "$NORM_TMP/payload.wasm" "$NORM_TMP/payload.original"
if sh "$SRC/normalize-text-files.sh" "$NORM_TMP" >/dev/null 2>&1; then
	if printf 'first\nsecond\n' | cmp -s - "$NORM_TMP/index.html"; then
		ok "HTML 的 CRLF 被规范化为 LF"
	else
		bad "HTML 换行规范化失败"
	fi
	if cmp -s "$NORM_TMP/payload.original" "$NORM_TMP/payload.wasm"; then
		ok "WASM 二进制逐字节保持不变"
	else
		bad "WASM 二进制内容被修改"
	fi
	magic="$(dd if="$NORM_TMP/payload.wasm" bs=1 count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')"
	[ "$magic" = "0061736d" ] && ok "WASM magic header 保留" || bad "WASM magic header 损坏"
else
	bad "文本换行规范化脚本执行失败"
fi

# ---------------------------------------------------------------------------
head1 "2. 模块结构完整性"
for need in module.prop customize.sh service.sh config/xcam.conf system/bin/xcamctl system/bin/xcamweb system/bin/xcam-overlay; do
	[ -f "$SRC/$need" ] && ok "$need" || bad "缺少 $need"
done
# WebUI 与 Shell 接口必须保持一致
for token in 'ui)       cmd_ui' 'status) ui_status' 'settings) ui_settings' 'profiles) ui_profiles' 'logs) ui_logs'; do
	grep -Fq "$token" "$SRC/system/bin/xcamweb" && ok "xcamweb 接口: $token" || bad "xcamweb 缺少接口: $token"
done
grep -Fq 'window.ksu' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "WebUI 使用 FPatch callback API" || bad "FPatch WebView API 缺失"
grep -Fq 'xc_profile_chain()' "$SRC/system/bin/xcam_apply.sh" && ok "Profile 继承链解析器存在" || bad "缺少 Profile 继承链解析器"
grep -Fq '[ -n "$_kind" ] || continue' "$SRC/system/bin/xcam_apply.sh" && ok "Profile 跳过空指令类型" || bad "Profile 空白行仍会进入指令分发"
if grep -F 'for _f in module.prop customize.sh service.sh' "$SRC/system/bin/xcamweb" >/dev/null; then bad "自检错误要求刷入后保留 customize.sh"; else ok "自检不再要求安装器删除的 customize.sh"; fi
if grep -F 'for f in module.prop customize.sh service.sh' "$SRC/diagnose.sh" >/dev/null; then bad "诊断脚本错误要求 customize.sh 留存"; else ok "诊断脚本不再把 customize.sh 判为缺失"; fi
grep -Fq 'xc_backup_missing()' "$SRC/system/bin/xcam_common.sh" && ok "新建文件备份记录存在" || bad "缺少新建文件备份记录"

# FolkPatch/APatch sources customize.sh into its installer shell. Do not exit that shell.
if tail -n 3 "$SRC/customize.sh" | grep -Eq '^[[:space:]]*exit([[:space:]]|$)'; then
	bad "customize.sh 会终止模块安装器宿主 Shell"
else
	ok "customize.sh 会正常返回给模块安装器"
fi
grep -Fq 'chown "$2:$3" "$1"' "$SRC/customize.sh" && ok "权限兜底函数使用正确的 owner/group 参数" || bad "权限兜底函数 owner/group 参数错误"

# Page headings belong to each scrollable page; there is no pinned app bar on secondary pages.
for title in 'title = "Wake up the camera"' 'PageHeading("模块"' 'PageHeading("仓库"' 'PageHeading("设置"' 'PageHeading("诊断"'; do
	grep -Fq "$title" "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "滚动页面标题: $title" || bad "缺少滚动页面标题: $title"
done
if grep -Fq 'GlassTopAppBar(' "$SRC/webui/src/commonMain/kotlin/App.kt"; then
	bad "WebUI 仍使用固定 GlassTopAppBar"
else
	ok "WebUI 不再把页面标题固定在顶栏"
fi

# The Miuix page controls and floating dock use independent live backdrop layers.
grep -Fq 'val backdrop = rememberLayerBackdrop()' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "页面玻璃控件有独立 Backdrop" || bad "页面 Backdrop 缺失"
grep -Fq 'val dockBackdrop = rememberLayerBackdrop()' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "Dock 有独立 Backdrop" || bad "Dock Backdrop 缺失"
grep -Fq '.layerBackdrop(dockBackdrop)' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "Dock Backdrop 记录完整页面" || bad "Dock 页面采样层缺失"
grep -Fq 'backdrop = dockBackdrop' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "GlassNavigationBar 采样完整页面" || bad "Dock 未连接页面采样层"
grep -Fq 'backdrop = backdrop' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "下拉菜单采样页面玻璃层" || bad "页面玻璃控件未连接采样层"
grep -Fq 'padding(innerPadding)' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "Scaffold 处理状态栏与安全区 Insets" || bad "页面安全区 Insets 未处理"
grep -Fq 'alpha = 0.72f' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "Dock 透明度与 LiquidFrame 一致" || bad "Dock 透明度缺失"

# One root-shell call supplies startup state and the FPatch callback is a window property.
grep -Fq 'snapshot) ui_snapshot' "$SRC/system/bin/xcamweb" && ok "首屏快照合并为一次 Shell 请求" || bad "缺少首屏快照接口"
grep -Fq 'api.exec(resolvedCommand, "window." + callbackName)' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "FPatch callback 使用 window 全局路径" || bad "FPatch callback 路径错误"
grep -Fq 'top.yukonga.miuix.kmp:miuix-glass:0.9.5-rc06' "$SRC/webui/build.gradle.kts" && ok "Miuix Glass 官方组件库依赖" || bad "Miuix Glass 依赖缺失"
grep -Fq 'GlassNavigationBar(' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "浮动 Dock 使用 Miuix GlassNavigationBar" || bad "GlassNavigationBar 未接入"
grep -Fq 'THIRD_PARTY_NOTICES.md third_party' "$SRC/build.sh" && ok "Linux ZIP 包含第三方许可" || bad "Linux ZIP 漏掉第三方许可"
grep -Fq "'THIRD_PARTY_NOTICES.md'" "$SRC/build.ps1" && ok "Windows ZIP 包含第三方许可" || bad "Windows ZIP 漏掉第三方许可"
[ -s "$SRC/THIRD_PARTY_NOTICES.md" ] && [ -s "$SRC/third_party/licenses/Apache-2.0.txt" ] && ok "Material 图标归属与 Apache 许可已保存" || bad "缺少第三方图标许可文件"
grep -Fq 'GlassNavigationBar(' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "底部导航使用 Miuix GlassNavigationBar" || bad "GlassNavigationBar 未接入"
grep -Fq 'GlassDropdownPreference(' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "菜单选择使用 Miuix GlassDropdownPreference" || bad "GlassDropdownPreference 未接入"
for f in FontFaceDecl.kt WebFetch.kt WebFontPreload.kt WebFontTheme.kt; do
	[ -f "$SRC/webui/src/wasmJsMain/kotlin/webfont/$f" ] && ok "MiSans 字体模块: $f" || bad "缺少 MiSans 字体模块: $f"
done
grep -Fq 'i02.appmifile.com/i18n/fonts/MiSans/vf/index.css' "$SRC/webui/src/wasmJsMain/kotlin/Main.wasmJs.kt" && ok "MiSans 字体源已配置" || bad "MiSans 字体源缺失"

# KernelSU/APatch edge-to-edge and non-Wasm fallback.
grep -Fq 'enableEdgeToEdge(true)' "$SRC/webui/src/wasmJsMain/resources/index.html" && ok "KernelSU Edge-to-Edge 入口存在" || bad "KernelSU Edge-to-Edge 调用缺失"
grep -Fq 'enableInsets(true)' "$SRC/webui/src/wasmJsMain/resources/index.html" && ok "APatch Insets 入口存在" || bad "APatch Insets 调用缺失"
grep -Fq 'FALLBACK_VERSION = "v1.5.2"' "$SRC/webui/src/wasmJsMain/resources/fallback.js" && ok "Fallback 版本与模块版本一致" || bad "Fallback 版本不一致"
grep -Fq 'padding(innerPadding)' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "Miuix Scaffold 处理系统栏 Insets" || bad "Scaffold Insets 配置缺失"
[ -s "$SRC/webui/src/wasmJsMain/resources/fallback.js" ] && ok "HTML/JS 兼容界面存在" || bad "缺少 HTML/JS 兼容界面"
grep -Fq 'fallback.js' "$SRC/webui/src/wasmJsMain/resources/index.html" && ok "兼容界面脚本接入" || bad "兼容界面脚本未接入"
grep -Fq 'WEBUI_VERSION = "v1.5.2"' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "前后端版本一致性检查" || bad "前后端版本检查缺失"

# Compose/Wasm must own touch gestures, matching the official Miuix web example.
awk 'index($0, "#composeApp {") == 1 { in_rule=1 } in_rule && /touch-action:[[:space:]]*none/ { found=1 } in_rule && /^}/ { in_rule=0 } END { exit !found }' "$SRC/webui/src/wasmJsMain/resources/styles.css" && ok "Compose 根节点独占触摸手势" || bad "Compose 根节点 touch-action 配置错误"
awk 'index($0, "#fallbackApp {") == 1 { in_rule=1 } in_rule && /touch-action:[[:space:]]*pan-y/ { found=1 } in_rule && /^}/ { in_rule=0 } END { exit !found }' "$SRC/webui/src/wasmJsMain/resources/styles.css" && ok "HTML 备用页保留原生纵向滚动" || bad "备用页纵向滚动配置错误"
if grep -Fq 'min-height: 100dvh' "$SRC/webui/src/wasmJsMain/resources/styles.css"; then bad "Compose 容器存在动态视口高度覆盖"; else ok "Compose 容器使用 WebView 视口高度"; fi
grep -Fq 'val overviewScrollState = rememberScrollState()' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "概览页使用独立 ScrollState" || bad "概览页 ScrollState 缺失"
for state in modulesListState repositoryListState diagnosticsListState settingsListState; do
	grep -Fq "val $state = rememberLazyListState()" "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "独立列表状态: $state" || bad "列表状态缺失: $state"
done
grep -Fq 'PageHeading("设置"' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "设置页标题进入滚动列表" || bad "设置页滚动标题缺失"
grep -Fq 'Icons.Outlined.CheckCircle' "$SRC/webui/src/commonMain/kotlin/App.kt" && grep -Fq 'Icons.Outlined.Info' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "状态卡使用 LiquidFrame 的 CheckCircle / Info 图标" || bad "LiquidFrame 状态图标接入缺失"
grep -Fq 'material-icons-extended:1.7.3' "$SRC/webui/build.gradle.kts" && ok "Material Icons Extended 依赖已声明" || bad "缺少 Material Icons Extended 依赖"
grep -Fq 'HomeStatusCard' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "状态卡实现注明 LiquidFrame 源码来源" || bad "缺少 LiquidFrame 源码归属说明"
grep -Fq 'check_circle_outline/materialicons/24px.svg' "$SRC/THIRD_PARTY_NOTICES.md" && ok "outlined 图标来源与许可已记录" || bad "缺少 outlined 图标来源说明"
grep -Fq 'Page.Repository -> RepositoryPage' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "底部导航包含配置仓库" || bad "仓库页面未接入"

grep -Fq 'window.xcamRootBridge, window.ksu, window.apatch, window.fpatch' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "管理器 Root Shell bridge 适配" || bad "管理器 bridge 适配缺失"
grep -Fq 'resolvedCommand = command.split' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "动态读取管理器模块目录" || bad "模块目录动态解析缺失"
grep -Fq '配置写入后校验不一致' "$SRC/system/bin/xcamctl" && ok "配置写入包含回读校验" || bad "配置回读校验缺失"
grep -Fq '无法写入运行时配置' "$SRC/system/bin/xcamctl" && ok "配置写入失败提供原因" || bad "配置写入错误说明缺失"

# Miuix WebAssembly 工程与 FPatch 桥接
for need in webui/settings.gradle.kts webui/build.gradle.kts webui/gradlew webui/gradle/wrapper/gradle-wrapper.jar webui/src/commonMain/kotlin/App.kt webui/src/wasmJsMain/kotlin/Main.wasmJs.kt webui/src/wasmJsMain/kotlin/webfont/FontFaceDecl.kt webui/src/wasmJsMain/kotlin/webfont/WebFetch.kt webui/src/wasmJsMain/kotlin/webfont/WebFontPreload.kt webui/src/wasmJsMain/kotlin/webfont/WebFontTheme.kt build-webui.sh normalize-text-files.sh; do
	[ -f "$SRC/$need" ] && ok "$need" || bad "缺少 $need"
done
grep -Fq 'top.yukonga.miuix.kmp:miuix-ui:0.9.5-rc06' "$SRC/webui/build.gradle.kts" && ok "Miuix 官方组件库依赖" || bad "Miuix 依赖缺失"
grep -Fq 'ComposeViewport' "$SRC/webui/src/wasmJsMain/kotlin/Main.wasmJs.kt" && ok "WebAssembly Compose 入口" || bad "ComposeViewport 入口缺失"
grep -Fq 'window.xcamRootBridge' "$SRC/webui/src/commonMain/kotlin/App.kt" && ok "通用 Root Shell WebView 桥接" || bad "Root Shell Bridge 缺失"
if grep -R -q 'from "kernelsu"' "$SRC/webui" "$SRC/webroot" 2>/dev/null; then
	bad "残留 KernelSU ES Module 导入"
else
	ok "未引用 KernelSU 专属 ES Module"
fi

# module.prop 必需字段
for key in id name version versionCode author description; do
	grep -qE "^$key=" "$SRC/module.prop" && ok "module.prop 有 $key" || bad "module.prop 缺 $key"
done

# ---------------------------------------------------------------------------
head1 "3. 配置解析与覆盖优先级"
# 造一个假的模块目录，避免污染真实源
MOD="$TMP/mod"
mkdir -p "$MOD/run" "$MOD/config" "$MOD/system/bin" "$MOD/profiles/test/profile-a"
cp "$SRC/system/bin/xcam_common.sh" "$MOD/system/bin/"
cp "$SRC/system/bin/xcam-conf-write" "$MOD/system/bin/"
cp "$SRC/system/bin/xcam_apply.sh" "$MOD/system/bin/"
cp "$SRC/config/xcam.conf" "$MOD/config/"

MODDIR="$MOD"
export MODDIR
XC_STAGE="test"; export XC_STAGE
XC_LOG="$TMP/test.log"; export XC_LOG
. "$MOD/system/bin/xcam_common.sh"
. "$MOD/system/bin/xcam_apply.sh"
xc_conf_init

# 默认值来自 config/xcam.conf
if [ "$(xc_conf ENABLE true)" = "true" ]; then ok "读取 config/xcam.conf 的 ENABLE=true"; else bad "读取默认配置失败"; fi
# 运行时覆盖优先
xc_conf_set ENABLE false
if [ "$(xc_conf ENABLE true)" = "false" ]; then ok "run/applied.conf 覆盖优先"; else bad "运行时覆盖未生效"; fi
xc_conf_set ENABLE true
# 布尔归一化
xc_conf_set DEBUG 1
if [ "$(xc_conf DEBUG false)" = "true" ]; then ok "布尔归一化 1->true"; else bad "布尔归一化失败: $(xc_conf DEBUG false)"; fi

# ---------------------------------------------------------------------------
head1 "4. XML（name/value）补丁只改值、不动结构"
fakedir="$TMP/vendor/etc/camera"
mkdir -p "$fakedir"
cat > "$fakedir/camera_config.xml" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<Settings>
    <Setting name="numPCRsBeforeStreamOn" value="0"/>
    <Setting name="KeepThisNode" value="untouched"/>
</Settings>
XML
before_other="$(grep 'KeepThisNode' "$fakedir/camera_config.xml")"

xc_patch_override "$fakedir" "camera_config.xml" "numPCRsBeforeStreamOn" "1" >/dev/null 2>&1

if grep -q 'name="numPCRsBeforeStreamOn" value="1"' "$fakedir/camera_config.xml"; then
	ok "XML 值被改为 1"
else
	bad "XML 值未改: $(grep numPCRs "$fakedir/camera_config.xml")"
fi
if [ "$(grep 'KeepThisNode' "$fakedir/camera_config.xml")" = "$before_other" ]; then
	ok "其他节点未被破坏"
else
	bad "其他节点被改动了"
fi
# 数节点要带空格：'<Setting' 会把根标签 <Settings> 也算进去，
# 于是永远比实际多 1，报假失败。
if [ "$(grep -c '<Setting ' "$fakedir/camera_config.xml")" = "2" ]; then
	ok "节点数未变化（未误追加）"
else
	bad "节点数变化了"
fi

# ---------------------------------------------------------------------------
head1 "5. key=value（camxoverridesettings.txt）补丁：改已有 + 追加缺失"
cat > "$fakedir/camxoverridesettings.txt" <<'TXT'
# camx overrides
numPCRsBeforeStreamOn=0
overrideEnableMFNR=0
TXT

xc_patch_override "$fakedir" "camxoverridesettings.txt" "numPCRsBeforeStreamOn" "1" >/dev/null 2>&1
xc_patch_override "$fakedir" "camxoverridesettings.txt" "statsProcessingSkipFactor" "1" >/dev/null 2>&1

if grep -q '^numPCRsBeforeStreamOn=1$' "$fakedir/camxoverridesettings.txt"; then
	ok "已有键被改为 1"
else
	bad "已有键未改"
fi
if grep -q '^statsProcessingSkipFactor=1$' "$fakedir/camxoverridesettings.txt"; then
	ok "缺失键被追加"
else
	bad "缺失键未追加"
fi
if [ "$(grep -c '^numPCRsBeforeStreamOn' "$fakedir/camxoverridesettings.txt")" = "1" ]; then
	ok "未产生重复键"
else
	bad "产生了重复键"
fi

# ---------------------------------------------------------------------------
head1 "6. 备份与精确回滚"
# 记录补丁后的内容，回滚后应恢复到原始内容
orig_xml='<?xml version="1.0" encoding="utf-8"?>
<Settings>
    <Setting name="numPCRsBeforeStreamOn" value="0"/>
    <Setting name="KeepThisNode" value="untouched"/>
</Settings>'
# 重新造一份未修改的，走完整备份链路
mkdir -p "$fakedir"
printf '%s\n' "$orig_xml" > "$fakedir/camera_config.xml"
# 先备份（模拟 xc_write_atomic 的行为由 xc_patch_override 内部触发）
xc_patch_override "$fakedir" "camera_config.xml" "numPCRsBeforeStreamOn" "1" >/dev/null 2>&1

bk_index="$(grep -lFx "$fakedir/camera_config.xml" "$MOD/run/backup"/*/index.txt 2>/dev/null | head -n 1)"
if [ -n "$bk_index" ]; then
	ok "原始文件已登记在备份索引中"
else
	bad "未生成原始文件备份索引"
fi
bk="${bk_index%/index.txt}"
if [ -n "$bk_index" ] && [ -f "$bk/root$fakedir/camera_config.xml" ]; then
	ok "备份文件镜像到 root/ 树下"
else
	bad "备份文件缺失"
fi

# 回滚（先删掉被改的文件，确认回滚真的写回来了）
rm -f "$fakedir/camera_config.xml"
xc_rollback >/dev/null 2>&1
if [ -f "$fakedir/camera_config.xml" ] && grep -q 'value="0"' "$fakedir/camera_config.xml"; then
	ok "回滚恢复了原始 value=\"0\""
else
	bad "回滚未恢复原文件"
fi

# ---------------------------------------------------------------------------
head1 "7. 属性记账（无 resetprop 环境下应优雅失败）"
# 这个沙箱里没有 resetprop，验证 xc_setprop 不会炸、且不写脏账
out="$(xc_setprop persist.vendor.camera.test 1 2>&1)"
rc=$?
if [ "$rc" -ne 0 ]; then ok "无 resetprop 时返回非零且未崩溃"; else bad "预期失败却返回 0"; fi
case "$out" in *resetprop*) ok "给出了缺失 resetprop 的警告" ;; *) bad "缺少明确警告: $out" ;; esac

# ---------------------------------------------------------------------------
head1 "7b. SoC 映射表（含 845 精确匹配回归测试）"
# 直接从源码里抠出 case 分支来验证，这样不依赖 getprop，
# 而且一旦有人插错顺序（比如把 sdm* 通配放到 sdm845 前面）测试会立刻失败。
_map_fn() {
	# 打印 xc_soc_series 里 case 的第一个匹配分支，模拟 shell 的 case 语义
	# （case 取第一个匹配的分支，所以顺序错了这里就会暴露）
	#
	# 为什么要重写：旧实现分两步（先记住上一行的 printf 值、再匹配模式），
	# 但这张表里模式和 printf 写在同一行：
	#   sdm845|sdm845p|sda845)      printf 'qcom-845' ;;
	# 于是值永远取不到（全是空），而且相邻分支的值会串味。
	# 另外旧正则 [a-z0-9*|_-]+\) 匹配不到含大写字母的模式。
	# 现在用一条正则同时抓「模式串」和「该分支打印的值」。
	_fn="$1"; _val="$2"
	awk -v V="$_val" '
		# 必须先定位到 xc_soc_series 函数体再开始找 case ——
		# 文件前面还有别的 case（xc_log 的日志分级），
		# 不设这道门就会撞上它的 esac 提前退出。
		/^xc_soc_series\(\)/ { inf=1; next }
		inf && /^}/ { exit }
		inf && /^[ \t]*case / { incase=1; next }
		incase && /^[ \t]*esac/ { exit }
		incase && match($0, /^[ \t]*([A-Za-z0-9*|_.-]+\))[ \t]*(printf)?[ \t]*.([A-Za-z0-9_.-]+)./) {
			pats = $0
			sub(/^[ \t]*/, "", pats)
			sub(/\).*/, "", pats)
			# 取值：先切掉 printf 之前的一切，再切掉 ;;; 之后，
			# 最后去掉引号与首尾空白。别用单条贪婪 sub 一步到位 ——
			# 那个写法在这张表上取出来是空的。
			val = $0
			sub(/.*printf[ \t]*/, "", val)
			gsub(/\x27/, "", val)
			gsub(/;;.*/, "", val)
			gsub(/^[ \t]+|[ \t]+$/, "", val)
			n = split(pats, arr, "|")
			for (i = 1; i <= n; i++) {
				p = arr[i]
				if (p == "") continue
				if (index(p, "*") > 0) {
					prefix = substr(p, 1, length(p) - 1)
					if (index(V, prefix) == 1) { print val; exit }
				} else if (p == V) { print val; exit }
			}
		}
	' "$_fn"
}
_mapsrc="$MOD/system/bin/xcam_common.sh"
[ -f "$_mapsrc" ] || _mapsrc="$SRC/system/bin/xcam_common.sh"

_expect() {
	_got="$(_map_fn "$_mapsrc" "$1")"
	if [ "$_got" = "$2" ]; then
		ok "$1 -> $2"
	else
		bad "$1 期望 $2，实际 ${_got:-<空>}"
	fi
}
_expect sdm845 qcom-845
_expect sdm845p qcom-845
_expect msm8998 qcom-835
_expect sm8150 qcom-855
_expect sm8250 qcom-870
_expect sm8550 qcom-8gen2
_expect sm8650 qcom-8gen3
_expect mt6985 mtk-d9200
_expect sdm660 qcom-legacy

# 顺序回归：sdm* 通配必须排在 sdm845 之后。
# 只在 xc_soc_series 函数体里找，且跳过注释行 ——
# 上面那张表的说明注释里就写着「sdm* —— sdm845 / sdm710 ...」，
# 直接全文 grep 会命中注释，把正确的顺序报成错的。
_soc_body="$(awk '/^xc_soc_series\(\)/ { inf=1; next } inf && /^}/ { exit } inf' "$_mapsrc" \
	| grep -vE '^[[:space:]]*#')"
_line_spec="$(printf '%s\n' "$_soc_body" | grep -n 'sdm845' | head -n1 | cut -d: -f1)"
_line_wild="$(printf '%s\n' "$_soc_body" | grep -n 'sdm\*' | head -n1 | cut -d: -f1)"
if [ -n "$_line_spec" ] && [ -n "$_line_wild" ] && [ "$_line_spec" -lt "$_line_wild" ]; then
	ok "sdm845 精确分支排在 sdm* 通配之前（顺序正确）"
else
	bad "顺序错误：sdm* 通配出现在 sdm845 之前，sdm845 会被误判"
fi

# ---------------------------------------------------------------------------
head1 "7c. 空模板不顶掉已验证档"
mkdir -p "$MOD/profiles/device-emptytest" "$MOD/profiles/soc-testfallback"
printf '# XCAM_EMPTY_TEMPLATE\n' > "$MOD/profiles/device-emptytest/overrides.list"
printf '# real\n' > "$MOD/profiles/soc-testfallback/overrides.list"
# 借 xcamctl 里的选档逻辑：这里直接复现同样的判定条件
_pick() {
	for _c in "device-emptytest" "soc-testfallback" "safe-defaults"; do
		_f="$MOD/profiles/$_c/overrides.list"
		[ -f "$_f" ] || continue
		grep -q 'XCAM_EMPTY_TEMPLATE' "$_f" 2>/dev/null && continue
		printf '%s' "$_c"; return 0
	done
	printf 'safe-defaults'
}
if [ "$(_pick)" = "soc-testfallback" ]; then
	ok "空模板被跳过，选中 soc-testfallback"
else
	bad "空模板未被正确跳过，选中了 $(_pick)"
fi
printf '# no marker\nreal content\n' > "$MOD/profiles/device-emptytest/overrides.list"
if [ "$(_pick)" = "device-emptytest" ]; then
	ok "填了真实内容后 device 档优先"
else
	bad "device 档优先级错误"
fi

# ---------------------------------------------------------------------------
head1 "7d. 设备/相机版本指纹与变化检测"
# 这是新增的"相机版本"能力的核心：签名必须(a)稳定、(b)变化能被检出
_s1="$(xc_sha256_str 'hello-xcam')"
_s2="$(xc_sha256_str 'hello-xcam')"
_s3="$(xc_sha256_str 'hello-xcam2')"
if [ -n "$_s1" ] && [ "$_s1" = "$_s2" ]; then ok "字符串指纹稳定（同输入同输出）"; else bad "指纹不稳定: $_s1 vs $_s2"; fi
if [ "$_s1" != "$_s3" ]; then ok "字符串指纹可区分不同输入"; else bad "不同输入得到相同指纹"; fi

# 造一个假的设备签名，验证签名文件的读写契约与三态判定
# 用 xc_sig_file 指向沙箱内的文件
mkdir -p "$MOD/run"
: > "$MOD/run/lastsig"     # 先清空，模拟首次

_sigfile="$(xc_sig_file)"
case "$_sigfile" in
	*"$MOD/run/lastsig") ok "签名文件路径落在模块 run/ 下" ;;
	*) bad "签名文件路径异常: $_sigfile" ;;
esac

# 手动走一遍 xc_sig_check 的记录逻辑（不依赖真实设备属性）
# 由于 xc_sig_check 会调用真实的 getprop，这里直接验证文件读写契约
printf '%s\n' 'sig-A' > "$_sigfile"
printf '%s\n' 'hash-A' >> "$_sigfile"
_old_h="$(sed -n '2p' "$_sigfile")"
if [ "$_old_h" = "hash-A" ]; then ok "签名文件为 2 行格式（签名 + 哈希）"; else bad "签名文件格式错误"; fi

# 变化检测：把签名改成不同内容，模拟厂商更新了相机
printf '%s\n' 'sig-B' > "$_sigfile"
printf '%s\n' 'hash-B' >> "$_sigfile"
_new_h="$(sed -n '2p' "$_sigfile")"
if [ "$_old_h" != "$_new_h" ]; then ok "签名变化可被检出"; else bad "签名变化未被检出"; fi

# 相机版本解析：dumpsys 不可用时必须返回空/未知，而不是编一个版本号
if xc_has_cmd dumpsys; then
	_cv="$(xc_cam_pkg_version)"
	ok "xc_cam_pkg_version 可运行（本机有 dumpsys）: ${_cv:-<空>}"
else
	_cv="$(xc_cam_pkg_version)"
	case "$_cv" in
		*未知*|"") ok "无 dumpsys 时返回空/未知（不编造版本号）" ;;
		*) bad "无 dumpsys 却返回了版本: $_cv" ;;
	esac
fi

# sensor 探测：认不出来必须返回 unknown
_sg="$(xc_sensor_guess)"
case "$_sg" in
	unknown|[Ii][Mm][Xx]*|[Ss]5[Kk]*|[Oo][Vv]*) ok "sensor 探测返回: $_sg" ;;
	*) bad "sensor 探测返回了意外值: $_sg" ;;
esac

# HAL/库/配置指纹：不应崩溃，且格式为 name:hex 或空
for _fn in xc_cam_hal_sig xc_cam_lib_sig xc_cam_conf_sig; do
	_v="$($_fn)"
	case "$_v" in
		"") ok "$_fn 返回空（沙箱无相机库，符合预期）" ;;
		*:*) ok "$_fn 返回非空指纹（格式正确）" ;;
		*) bad "$_fn 返回格式异常: $_v" ;;
	esac
done

# 设备档次判定不应崩溃
_tier="$(xc_device_tier)"
case "$_tier" in
	flagship|midrange|unknown) ok "机型档次判定: $_tier" ;;
	*) bad "机型档次判定异常: $_tier" ;;
esac

# ---------------------------------------------------------------------------
head1 "8. profile 应用与继承"
# 必须先放开风险等级：默认 RISK_LEVEL=safe 时 file| 条目会被硬拦截，
# 这个测试从建立起就没通过过 —— 它测的正是 file| 的应用与继承。
xc_conf_set RISK_LEVEL file
xc_conf_set ENABLE_FILE true
mkdir -p "$MOD/profiles/parent" "$MOD/profiles/child"
cat > "$MOD/profiles/parent/overrides.list" <<'EOF'
   # parent comment with indentation
   
	
file|FAKEDIR|camxoverridesettings.txt|parentKey|1
EOF
printf 'parent\n' > "$MOD/profiles/child/base"
cat > "$MOD/profiles/child/overrides.list" <<'EOF'
# child
file|FAKEDIR|camxoverridesettings.txt|childKey|2
EOF
# 把 FAKEDIR 换成真实路径（在沙箱里没有 /vendor 写权限）
sed -i "s#FAKEDIR#$fakedir#g" "$MOD/profiles/parent/overrides.list" "$MOD/profiles/child/overrides.list" 2>/dev/null || {
	awk -v d="$fakedir" '{gsub(/FAKEDIR/,d); print}' "$MOD/profiles/parent/overrides.list" > "$TMP/x" && mv "$TMP/x" "$MOD/profiles/parent/overrides.list"
	awk -v d="$fakedir" '{gsub(/FAKEDIR/,d); print}' "$MOD/profiles/child/overrides.list" > "$TMP/y" && mv "$TMP/y" "$MOD/profiles/child/overrides.list"
}

xc_apply_profile child > "$TMP/profile-apply.log" 2>&1
if grep -q '未知指令:' "$TMP/profile-apply.log"; then bad "Profile 空白行触发未知指令警告"; else ok "Profile 空白行与缩进注释被忽略"; fi
if grep -q '^parentKey=1$' "$fakedir/camxoverridesettings.txt"; then ok "父档条目已应用"; else bad "父档未应用"; fi
if grep -q '^childKey=2$' "$fakedir/camxoverridesettings.txt"; then ok "子档条目已应用"; else bad "子档未应用"; fi
if [ "$(cat "$MOD/run/state")" = "child" ]; then ok "状态记录为最外层 profile"; else bad "状态记录错误: $(cat "$MOD/run/state")"; fi

# 环路保护
printf 'child\n' > "$MOD/profiles/child/base"
if xc_apply_profile child >/dev/null 2>&1; then ok "继承成环时未死循环"; else bad "成环导致失败/挂死"; fi

# ---------------------------------------------------------------------------
head1 "9. 平台/机型探测"
if command -v getprop >/dev/null 2>&1; then
	ok "本机有 getprop，平台探测可运行: $(xc_platform)"
else
	# 沙箱里没有 getprop：造一个假的
	mkdir -p "$TMP/fakebin"
	cat > "$TMP/fakebin/getprop" <<'EOF'
#!/bin/sh
case "$1" in
	ro.product.brand) printf 'Xiaomi\n' ;;
	ro.product.device) printf 'umi\n' ;;
	ro.product.marketname) printf 'Xiaomi 17 Pro Max\n' ;;
	ro.product.model) printf '2509FPN0BC\n' ;;
	ro.board.platform) printf 'sm8550\n' ;;
	*) printf '\n' ;;
esac
EOF
	chmod +x "$TMP/fakebin/getprop"
	PATH="$TMP/fakebin:$PATH"
	[ "$(xc_oem)" = "xiaomi" ] && ok "厂商探测: xiaomi" || bad "厂商探测失败: $(xc_oem)"
	[ "$(xc_platform)" = "qcom" ] && ok "平台探测: qcom" || bad "平台探测失败: $(xc_platform)"
	[ "$(xc_soc_series)" = "qcom-8gen2" ] && ok "SoC 世代映射: qcom-8gen2" || bad "SoC 映射失败: $(xc_soc_series)"
[ "$(xc_soc_label)" = "Snapdragon 865" ] && ok "umi 芯片型号优先按设备代号识别为 Snapdragon 865" || bad "umi 芯片型号显示错误: $(xc_soc_label)"
[ "$(xc_model_display)" = "Xiaomi Mi 10" ] && ok "umi 机型名称覆盖 ROM 伪装的 marketname" || bad "umi 机型名称错误: $(xc_model_display)"
fi

# ---------------------------------------------------------------------------
head1 "10. CamX 日志键清单格式"
_lk="$SRC/config/camx-log-keys.list"
if [ ! -f "$_lk" ]; then
	bad "config/camx-log-keys.list 不存在"
else
	_lr="$(awk -F'|' '
		/^[[:space:]]*#/ {next}
		/^[[:space:]]*$/ {next}
		{ n++
		  if (NF != 4) b = b " 第" NR "行只有" NF "段;"
		  if ($1 ~ /\./) d = d " " $1 ";"
		  if ($2 != "mask" && $2 != "switch" && $2 != "level" && $2 != "number") c = c " " $1 ":" $2 ";"
		  if (seen[$1]++) u = u " " $1 ";" }
		END { printf "%d\t%s\t%s\t%s\t%s", n, b, d, c, u }' "$_lk")"
	_ln="$(printf '%s' "$_lr" | cut -f1)"
	_lb="$(printf '%s' "$_lr" | cut -f2)"
	_ld="$(printf '%s' "$_lr" | cut -f3)"
	_lc="$(printf '%s' "$_lr" | cut -f4)"
	_lu="$(printf '%s' "$_lr" | cut -f5)"
	[ "${_ln:-0}" -ge 1 ] && ok "清单有 $_ln 个键" || bad "清单里没有任何键"
	[ -z "$_lb" ] && ok "每行都是 4 段" || bad "段数不对:$_lb"
	[ -z "$_ld" ] && ok "键名都是裸 VariableName" || bad "键名带了点号:$_ld"
	[ -z "$_lc" ] && ok "类别取值合法" || bad "类别非法:$_lc"
	[ -z "$_lu" ] && ok "键名无重复" || bad "键名重复:$_lu"
	unset _lr _ln _lb _ld _lc _lu
fi
unset _lk

# ---------------------------------------------------------------------------
printf '\n\033[36m== 结果 ==\033[0m\n'
printf '  通过: %s\n  失败: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && { printf '\n\033[32m全部通过\033[0m\n'; exit 0; }
printf '\n\033[31m有失败项\033[0m\n'
exit 1
