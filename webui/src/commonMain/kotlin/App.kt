@file:OptIn(kotlin.js.ExperimentalWasmJsInterop::class)

import androidx.compose.foundation.background
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.text.font.FontWeight
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.js.ExperimentalWasmJsInterop
import kotlin.JsFun
import top.yukonga.miuix.kmp.basic.BasicComponent
import top.yukonga.miuix.kmp.basic.Card
import top.yukonga.miuix.kmp.basic.CardDefaults
import top.yukonga.miuix.kmp.basic.MiuixScrollBehavior
import top.yukonga.miuix.kmp.blur.layerBackdrop
import top.yukonga.miuix.kmp.blur.rememberLayerBackdrop
import top.yukonga.miuix.kmp.glass.GlassDropdownPreference
import top.yukonga.miuix.kmp.glass.GlassNavigationBar
import top.yukonga.miuix.kmp.glass.GlassNavigationItem
import top.yukonga.miuix.kmp.glass.GlassTopAppBar
import top.yukonga.miuix.kmp.glass.GlassTopAppBarDefaults
import top.yukonga.miuix.kmp.basic.Scaffold
import top.yukonga.miuix.kmp.basic.SmallTitle
import top.yukonga.miuix.kmp.basic.Text
import top.yukonga.miuix.kmp.icon.MiuixIcons
import top.yukonga.miuix.kmp.icon.symbol.GridView
import top.yukonga.miuix.kmp.icon.symbol.FileDownloads
import top.yukonga.miuix.kmp.icon.symbol.HomeScreen
import top.yukonga.miuix.kmp.icon.symbol.Info
import top.yukonga.miuix.kmp.icon.symbol.Settings
import top.yukonga.miuix.kmp.preference.ArrowPreference
import top.yukonga.miuix.kmp.preference.SwitchPreference
import top.yukonga.miuix.kmp.symbol.toImageVector
import top.yukonga.miuix.kmp.theme.MiuixTheme

private const val MODULE_DIR = "/data/adb/modules/xcam_no_slack"
private const val WEBUI_VERSION = "v1.5.1"

private enum class Page(val title: String) {
    Overview("概览"),
    Modules("模块"),
    Repository("仓库"),
    Settings("设置"),
    Diagnostics("诊断"),
}

private data class Profile(val id: String, val description: String)

private data class Snapshot(
    val status: JsonObject,
    val settings: JsonObject,
    val profiles: List<Profile>,
)

private data class Feature(
    val key: String,
    val title: String,
    val summary: String,
)

@JsFun("() => { window.__xcamComposeReady = true; }")
private external fun markComposeReady()

@JsFun(
    """(command, onSuccess, onFailure) => {
        const api = [window.xcamRootBridge, window.ksu, window.apatch, window.fpatch]
            .find(candidate => candidate && typeof candidate.exec === "function");
        if (!api) {
            onFailure("当前管理器未提供 Root Shell WebUI Bridge；模块操作仍可通过管理器操作入口或 xcamctl 执行");
            return;
        }
        let resolvedCommand = command;
        if (typeof api.moduleInfo === "function") {
            let rawInfo;
            let info;
            try {
                rawInfo = api.moduleInfo();
                info = typeof rawInfo === "string" ? JSON.parse(rawInfo) : rawInfo;
            } catch (error) {
                onFailure("管理器返回的模块信息无法读取：" + String(error && error.message ? error.message : error));
                return;
            }
            if (info && info.moduleDir != null) {
                if (typeof info.moduleDir !== "string" ||
                    !/^[/]data[/]adb[/]modules[/][A-Za-z0-9._-]+$/.test(info.moduleDir)) {
                    onFailure("管理器返回了不安全或不受支持的模块目录");
                    return;
                }
                resolvedCommand = command.split("/data/adb/modules/xcam_no_slack").join(info.moduleDir);
            }
        }
        window.__xcamExecSequence = (window.__xcamExecSequence || 0) + 1;
        const callbackName = "__xcam_exec_" + window.__xcamExecSequence;
        let finished = false;
        const timer = window.setTimeout(() => {
            if (finished) return;
            finished = true;
            delete window[callbackName];
            onFailure("模块命令执行超时。请检查管理器 Root Shell Bridge 和模块安装状态。");
        }, 35000);
        window[callbackName] = (code, stdout, stderr) => {
            if (finished) return;
            finished = true;
            window.clearTimeout(timer);
            delete window[callbackName];
            const output = String(stdout || "");
            if (Number(code) === 0 || /^\s*\{[\s\S]*\}\s*$/.test(output)) {
                onSuccess(output);
            } else {
                onFailure(String(stderr || output || ("Shell 退出码：" + code)));
            }
        };
        try {
            api.exec(resolvedCommand, "window." + callbackName);
        } catch (error) {
            if (finished) return;
            finished = true;
            window.clearTimeout(timer);
            delete window[callbackName];
            onFailure(String(error && error.message ? error.message : error));
        }
    }""",
)
private external fun executeRootCommand(
    command: String,
    onSuccess: (String) -> Unit,
    onFailure: (String) -> Unit,
)
private fun shellQuote(value: String): String =
    "'" + value.replace("'", "'\\''") + "'"

private fun commandFor(route: String, args: List<String> = emptyList()): String {
    val executable = MODULE_DIR + "/system/bin/xcamweb"
    val arguments = (listOf("ui", route) + args).joinToString(" ", transform = ::shellQuote)
    return "MODDIR=" + shellQuote(MODULE_DIR) + " sh " + shellQuote(executable) + " " + arguments + " 2>&1"
}

private fun request(
    route: String,
    args: List<String> = emptyList(),
    onSuccess: (JsonObject) -> Unit,
    onFailure: (String) -> Unit,
) {
    executeRootCommand(
        command = commandFor(route, args),
        onSuccess = { raw ->
            runCatching { Json.parseToJsonElement(raw.trim()).jsonObject }
                .onSuccess(onSuccess)
                .onFailure { onFailure("模块返回的数据无法解析：" + (it.message ?: "未知错误")) }
        },
        onFailure = onFailure,
    )
}

private fun loadSnapshot(
    onSuccess: (Snapshot) -> Unit,
    onFailure: (String) -> Unit,
) {
    request(
        "snapshot",
        onSuccess = { response ->
            val status = response["status"] as? JsonObject
            val settingsResponse = response["settings"] as? JsonObject
            val profilesResponse = response["profiles"] as? JsonObject
            if (status == null || settingsResponse == null || profilesResponse == null) {
                onFailure("模块快照缺少必要字段")
                return@request
            }
            val profiles = profilesResponse["profiles"]?.jsonArray
                ?.mapNotNull { entry ->
                    val obj = entry as? JsonObject ?: return@mapNotNull null
                    val id = obj.string("id")
                    if (id.isBlank()) null else Profile(id, obj.string("description"))
                }
                .orEmpty()
            onSuccess(
                Snapshot(
                    status = status,
                    settings = settingsResponse["settings"] as? JsonObject ?: JsonObject(emptyMap()),
                    profiles = profiles,
                ),
            )
        },
        onFailure = onFailure,
    )
}

private fun JsonObject.string(key: String, fallback: String = ""): String =
    this[key]?.jsonPrimitive?.contentOrNull ?: fallback

private fun JsonObject.flag(key: String): Boolean {
    val value = this[key]?.jsonPrimitive ?: return false
    return value.booleanOrNull ?: (value.contentOrNull == "1")
}

private fun actionSucceeded(response: JsonObject): Boolean =
    response["ok"]?.jsonPrimitive?.booleanOrNull == true

private fun actionOutput(response: JsonObject): String =
    response.string("output").ifBlank { if (actionSucceeded(response)) "完成" else "操作失败" }

@Composable
fun XCamApp() {
    val backdrop = rememberLayerBackdrop()
    val overviewScrollState = rememberScrollState()
    val modulesListState = rememberLazyListState()
    val repositoryListState = rememberLazyListState()
    val diagnosticsListState = rememberLazyListState()
    val settingsListState = rememberLazyListState()
    val scrollBehavior = MiuixScrollBehavior()
    val pageScrollModifier = Modifier.nestedScroll(scrollBehavior.nestedScrollConnection)

    var page by remember { mutableStateOf(Page.Overview) }
    var snapshot by remember { mutableStateOf<Snapshot?>(null) }
    var isLoading by remember { mutableStateOf(true) }
    var isBusy by remember { mutableStateOf(false) }
    var errorMessage by remember { mutableStateOf("") }
    var output by remember { mutableStateOf("") }
    var selectedProfile by remember { mutableStateOf("") }

    fun reload() {
        isLoading = true
        errorMessage = ""
        loadSnapshot(
            onSuccess = { data ->
                snapshot = data
                if (selectedProfile.isBlank() || data.profiles.none { it.id == selectedProfile }) {
                    selectedProfile = data.status.string("profile")
                        .ifBlank { data.profiles.firstOrNull()?.id.orEmpty() }
                }
                isLoading = false
            },
            onFailure = { error ->
                errorMessage = error
                isLoading = false
            },
        )
    }

    fun performAction(action: String, args: List<String> = emptyList(), refreshAfter: Boolean = true) {
        if (isBusy) return
        isBusy = true
        request(
            route = "action",
            args = listOf(action) + args,
            onSuccess = { response ->
                isBusy = false
                output = actionOutput(response)
                if (!actionSucceeded(response)) {
                    errorMessage = output
                } else {
                    errorMessage = ""
                    if (refreshAfter) reload()
                }
            },
            onFailure = { error ->
                isBusy = false
                errorMessage = error
                output = error
            },
        )
    }

    fun saveSetting(key: String, value: String, apply: Boolean = false) {
        if (isBusy) return
        isBusy = true
        request(
            route = "action",
            args = listOf("set", key, value),
            onSuccess = { response ->
                if (!actionSucceeded(response)) {
                    isBusy = false
                    errorMessage = actionOutput(response)
                    output = ""
                    isBusy = false
                    return@request
                }
                if (apply) {
                    val profile = selectedProfile.ifBlank { snapshot?.status?.string("profile").orEmpty() }
                    request(
                        route = "action",
                        args = listOf("apply", profile),
                        onSuccess = { applied ->
                            isBusy = false
                            output = actionOutput(applied)
                            errorMessage = if (actionSucceeded(applied)) "" else output
                            if (actionSucceeded(applied)) reload()
                        },
                        onFailure = { error ->
                            isBusy = false
                            errorMessage = error
                            output = ""
                        },
                    )
                } else {
                    isBusy = false
                    output = actionOutput(response)
                    reload()
                }
            },
            onFailure = { error ->
                isBusy = false
                errorMessage = error
                output = ""
            },
        )
    }

    fun loadLogs() {
        request(
            route = "logs",
            onSuccess = { response ->
                output = response.string("log").ifBlank { "暂无日志" }
                errorMessage = ""
            },
            onFailure = { error ->
                errorMessage = error
                output = error
            },
        )
    }

    LaunchedEffect(Unit) {
        markComposeReady()
        reload()
    }

    val currentContentScrolled = when (page) {
        Page.Overview -> overviewScrollState.value > 0
        Page.Modules -> modulesListState.canScrollBackward
        Page.Repository -> repositoryListState.canScrollBackward
        Page.Settings -> settingsListState.canScrollBackward
        Page.Diagnostics -> diagnosticsListState.canScrollBackward
    }
    val version = snapshot?.status?.string("version").orEmpty()
    val subtitle = when {
        isLoading -> "正在连接模块"
        version.isNotBlank() -> version
        else -> "模块状态不可用"
    }
    val navItems = remember {
        listOf(
            GlassNavigationItem(MiuixIcons.Symbol.HomeScreen.toImageVector(), "概览", "概览"),
            GlassNavigationItem(MiuixIcons.Symbol.GridView.toImageVector(), "模块", "模块"),
            GlassNavigationItem(MiuixIcons.Symbol.FileDownloads.toImageVector(), "仓库", "仓库"),
            GlassNavigationItem(MiuixIcons.Symbol.Settings.toImageVector(), "设置", "设置"),
        )
    }
    val selectedNavIndex = when (page) {
        Page.Overview, Page.Diagnostics -> 0
        Page.Modules -> 1
        Page.Repository -> 2
        Page.Settings -> 3
    }

    Scaffold(
        containerColor = MiuixTheme.colorScheme.surface,
        topBar = {
            GlassTopAppBar(
                title = if (page == Page.Overview) "Wake up the camera" else page.title,
                largeTitle = if (page == Page.Overview) "Wake up the camera" else page.title,
                subtitle = subtitle,
                isContentScrolled = currentContentScrolled,
                expandable = page == Page.Overview,
                scrollBehavior = scrollBehavior,
                backdrop = backdrop,
                bandBrush = GlassTopAppBarDefaults.bandBrush(MiuixTheme.colorScheme.surface),
                defaultWindowInsetsPadding = true,
            )
        },
    ) { innerPadding ->
        Box(modifier = Modifier.fillMaxSize()) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .layerBackdrop(backdrop)
                    .background(MiuixTheme.colorScheme.surface)
                    .padding(innerPadding),
            ) {
                when (page) {
                    Page.Overview -> OverviewPage(
                        snapshot = snapshot,
                        isLoading = isLoading,
                        errorMessage = errorMessage,
                        output = output,
                        scrollState = overviewScrollState,
                        scrollModifier = pageScrollModifier,
                        onRetry = ::reload,
                        onOpenLogs = {
                            page = Page.Diagnostics
                            loadLogs()
                        },
                        onAction = ::performAction,
                    )
                    Page.Modules -> ModulesPage(
                        snapshot = snapshot,
                        selectedProfile = selectedProfile,
                        isBusy = isBusy,
                        listState = modulesListState,
                        scrollModifier = pageScrollModifier,
                        backdrop = backdrop,
                        onProfileChange = { selectedProfile = it },
                        onAction = ::performAction,
                        onToggle = { key, value -> saveSetting(key, value.toString(), apply = true) },
                    )
                    Page.Repository -> RepositoryPage(
                        snapshot = snapshot,
                        selectedProfile = selectedProfile,
                        isBusy = isBusy,
                        listState = repositoryListState,
                        scrollModifier = pageScrollModifier,
                        onApply = { profile -> performAction("apply", listOf(profile), true) },
                        onRefresh = ::reload,
                    )
                    Page.Diagnostics -> DiagnosticsPage(
                        output = output,
                        errorMessage = errorMessage,
                        isBusy = isBusy,
                        listState = diagnosticsListState,
                        scrollModifier = pageScrollModifier,
                        onAction = ::performAction,
                        onLogs = ::loadLogs,
                    )
                    Page.Settings -> SettingsPage(
                        snapshot = snapshot,
                        listState = settingsListState,
                        scrollModifier = pageScrollModifier,
                        backdrop = backdrop,
                        onToggle = { key, value -> saveSetting(key, value.toString()) },
                        onRiskChange = { value -> saveSetting("RISK_LEVEL", value, apply = true) },
                        onBackupChange = { value -> saveSetting("BACKUP_KEEP", value) },
                        onRollback = { performAction("rollback") },
                        errorMessage = errorMessage,
                    )
                }
            }
            if (isBusy) {
                Text(
                    text = "正在执行…",
                    modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 112.dp),
                    color = Color.Gray,
                )
            }
            GlassNavigationBar(
                items = navItems,
                selectedIndex = selectedNavIndex,
                onSelect = { index ->
                    page = when (index) {
                        1 -> Page.Modules
                        2 -> Page.Repository
                        3 -> Page.Settings
                        else -> Page.Overview
                    }
                },
                backdrop = backdrop,
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .padding(horizontal = 16.dp)
                    .fillMaxWidth(),
                defaultWindowInsetsPadding = true,
            )
        }
    }
}

private val features = listOf(
    Feature("ENABLE_FAST_CAMERA", "快速启动", "减少相机启动与拍摄链路的额外开销"),
    Feature("ENABLE_NIGHT_MULTIFRAME", "夜景多帧", "启用额外的 Morpho 夜景参数；不关闭基础档的 MFNR 属性请求"),
    Feature("ENABLE_PERF_THREAD", "线程调度", "调整相机处理线程的调度优先级"),
    Feature("ENABLE_PERF_CAMERA", "相机性能", "使用设备对应的相机性能档"),
    Feature("ENABLE_PERF_THERMAL", "拍照温控", "调整拍照场景的 CPU 降频点，可能增加发热"),
    Feature("ENABLE_VIDEO_STABLE", "录像稳定", "调整录像期间的降频策略，可能增加发热"),
    Feature("ENABLE_MTK_LIVEVIEW", "取景参数", "仅适用于具有对应调试接口的联发科平台"),
)

@Composable
private fun OverviewPage(
    snapshot: Snapshot?,
    isLoading: Boolean,
    errorMessage: String,
    output: String,
    scrollState: ScrollState,
    scrollModifier: Modifier,
    onRetry: () -> Unit,
    onOpenLogs: () -> Unit,
    onAction: (String, List<String>, Boolean) -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .then(scrollModifier)
            .verticalScroll(scrollState)
            .padding(horizontal = 20.dp, vertical = 16.dp)
            .padding(bottom = 112.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        when {
            isLoading -> {
                Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 24.dp) {
                    BasicComponent(
                        title = "正在读取模块状态",
                        summary = "正在通过 FPatch Root Shell 连接模块",
                    )
                }
            }
            snapshot == null -> {
                Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 24.dp) {
                    BasicComponent(
                        title = "无法连接模块",
                        summary = errorMessage.ifBlank { "请检查模块是否安装完整" },
                        onClick = onRetry,
                    )
                }
            }
            else -> {
                val enabled = snapshot.status.flag("enabled")
                val hal = snapshot.status.string("hal")
                val fuseCount = snapshot.status.string("fuse", "0")
                val statusColor = if (enabled) Color(0xFF236B43) else Color(0xFF686868)
                val statusFill = if (enabled) Color(0xFFDDF7E5) else Color(0xFFECEDEF)
                val profile = snapshot.status.string("profile").ifBlank { "未应用" }
                val installedVersion = snapshot.status.string("version")
                val versionCode = snapshot.status.string("versionCode", "0")
                val versionLine = "$installedVersion ($versionCode)"

                Card(
                    modifier = Modifier.fillMaxWidth(),
                    cornerRadius = 22.dp,
                    insideMargin = PaddingValues(20.dp),
                    colors = CardDefaults.defaultColors(
                        color = statusFill,
                        contentColor = statusColor,
                    ),
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 112.dp),
                    ) {
                        Column(
                            modifier = Modifier.align(Alignment.CenterStart),
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            Text(
                                text = if (enabled) "已启用" else "已停用",
                                fontSize = 22.sp,
                                fontWeight = FontWeight.Medium,
                                color = statusColor,
                            )
                            Text(
                                text = versionLine,
                                fontSize = 15.sp,
                                color = statusColor,
                            )
                            Text(
                                text = "当前档位  $profile",
                                fontSize = 14.sp,
                                color = statusColor,
                            )
                        }
                        Canvas(
                            modifier = Modifier
                                .align(Alignment.CenterEnd)
                                .offset(x = 24.dp)
                                .size(116.dp),
                        ) {
                            val unit = size.minDimension / 100f
                            val center = Offset(size.width / 2f, size.height / 2f)
                            val iconColor = statusColor.copy(alpha = 0.55f)
                            drawCircle(
                                color = iconColor,
                                radius = 41.667f * unit,
                                center = center,
                            )
                            val cutout = Path().apply {
                                moveTo(41.667f * unit, 70.833f * unit)
                                lineTo(20.833f * unit, 50f * unit)
                                lineTo(26.708f * unit, 44.125f * unit)
                                lineTo(41.667f * unit, 59.042f * unit)
                                lineTo(73.292f * unit, 27.417f * unit)
                                lineTo(79.167f * unit, 33.333f * unit)
                                close()
                            }
                            drawPath(path = cutout, color = statusFill)
                        }
                    }
                }

                if (installedVersion != WEBUI_VERSION) {
                    Card(
                        modifier = Modifier.fillMaxWidth(),
                        cornerRadius = 20.dp,
                        insideMargin = PaddingValues(16.dp),
                        colors = CardDefaults.defaultColors(
                            color = Color(0xFFFFE8E5),
                            contentColor = Color(0xFF8B302A),
                        ),
                    ) {
                        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text(
                                text = "模块文件版本不一致",
                                fontSize = 16.sp,
                                fontWeight = FontWeight.Medium,
                                color = Color(0xFF8B302A),
                            )
                            Text(
                                text = "当前 WebUI $WEBUI_VERSION，模块后端 $installedVersion。请安装完整 ZIP，不要只替换 webroot。",
                                fontSize = 14.sp,
                                color = Color(0xFF8B302A),
                            )
                        }
                    }
                }

                val warningTitle = when {
                    fuseCount != "0" -> "保护熔断记录"
                    hal == "warning" -> "相机服务检查异常"
                    else -> ""
                }
                val warningSummary = when {
                    fuseCount != "0" -> "当前记录到 $fuseCount 次熔断。请先查看诊断日志，再决定是否重新启用。"
                    hal == "warning" -> "相机健康检查未通过或无法确认状态。请查看相机检查与运行日志。"
                    else -> ""
                }
                if (warningTitle.isNotBlank()) {
                    Card(
                        modifier = Modifier.fillMaxWidth(),
                        cornerRadius = 20.dp,
                        insideMargin = PaddingValues(16.dp),
                        colors = CardDefaults.defaultColors(
                            color = Color(0xFFFFE8E5),
                            contentColor = Color(0xFF8B302A),
                        ),
                    ) {
                        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text(text = warningTitle, fontSize = 16.sp, fontWeight = FontWeight.Medium, color = Color(0xFF8B302A))
                            Text(text = warningSummary, fontSize = 14.sp, color = Color(0xFF8B302A))
                        }
                    }
                }

                SmallTitle("设备信息")
                Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 22.dp, insideMargin = PaddingValues(16.dp)) {
                    InfoItem("模块版本", snapshot.status.string("version"))
                    InfoItem("模块版本代码", snapshot.status.string("versionCode", "未知"))
                    InfoItem("运行环境", "管理器 WebUI Bridge")
                    InfoItem("系统版本", "Android ${snapshot.status.string("android", "未知")}")
                    InfoItem("设备", snapshot.status.string("model", "未知"))
                    InfoItem("设备代号", snapshot.status.string("device", "未知"))
                    InfoItem("系统架构", snapshot.status.string("abi", "未知"))
                    InfoItem(
                        "芯片平台",
                        "${snapshot.status.string("platform", "未知")} · ${snapshot.status.string("soc", "未知")}",
                    )
                    InfoItem("当前档位", profile)
                    InfoItem("配置叠加文件", snapshot.status.string("overlayFiles", "0"))
                }

                SmallTitle("管理")
                Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 22.dp) {
                    ArrowPreference(
                        title = "运行日志",
                        summary = "查看模块最近的执行记录",
                        onClick = onOpenLogs,
                    )
                    ArrowPreference(
                        title = "设备自检",
                        summary = "检查模块文件、执行权限和运行环境",
                        onClick = { onAction("selftest", emptyList(), false) },
                    )
                    ArrowPreference(
                        title = "重新读取状态",
                        summary = "刷新模块与设备信息",
                        onClick = onRetry,
                    )
                }
            }
        }

        if (errorMessage.isNotBlank() && snapshot != null) {
            Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 20.dp) {
                BasicComponent(title = "操作未完成", summary = errorMessage)
            }
        }
        if (output.isNotBlank()) {
            Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 20.dp) {
                Text(text = output)
            }
        }
    }
}

@Composable
private fun InfoItem(label: String, value: String) {
    Column(
        modifier = Modifier.fillMaxWidth().padding(vertical = 5.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Text(text = label, fontSize = 12.sp, color = Color(0xFF858585))
        Text(text = value.ifBlank { "未知" }, fontSize = 15.sp, color = Color(0xFF292929))
    }
}

@Composable
private fun ModulesPage(
    snapshot: Snapshot?,
    selectedProfile: String,
    isBusy: Boolean,
    listState: LazyListState,
    scrollModifier: Modifier,
    backdrop: top.yukonga.miuix.kmp.blur.Backdrop,
    onProfileChange: (String) -> Unit,
    onAction: (String, List<String>, Boolean) -> Unit,
    onToggle: (String, Boolean) -> Unit,
) {
    val settings = snapshot?.settings ?: JsonObject(emptyMap())
    val profiles = snapshot?.profiles.orEmpty()
    val selectedIndex = profiles.indexOfFirst { it.id == selectedProfile }.coerceAtLeast(0)
    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize().then(scrollModifier),
        contentPadding = PaddingValues(start = 16.dp, top = 16.dp, end = 16.dp, bottom = 112.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        item { SmallTitle("基础配置") }
        item {
            Card(modifier = Modifier.fillMaxWidth()) {
                if (profiles.isNotEmpty()) {
                    GlassDropdownPreference(
                        title = "基础档位",
                        summary = profiles.getOrNull(selectedIndex)?.description.orEmpty(),
                        items = profiles.map { it.id },
                        selectedIndex = selectedIndex,
                        onSelectedIndexChange = { index -> profiles.getOrNull(index)?.let { onProfileChange(it.id) } },
                        backdrop = backdrop,
                        enabled = !isBusy,
                    )
                } else {
                    BasicComponent(title = "基础档位", summary = "尚未读取到可用档位")
                }
                ArrowPreference(
                    title = "应用档位",
                    summary = if (selectedProfile.isBlank()) "请先选择档位" else "应用 " + selectedProfile,
                    onClick = if (selectedProfile.isBlank() || isBusy) null else {
                        { onAction("apply", listOf(selectedProfile), true) }
                    },
                    enabled = selectedProfile.isNotBlank() && !isBusy,
                )
                ArrowPreference(
                    title = "自动选择",
                    summary = "根据设备与平台匹配推荐档位",
                    onClick = if (isBusy) null else { { onAction("auto", emptyList(), true) } },
                    enabled = !isBusy,
                )
            }
        }
        listOf(
            "成像" to features.take(2),
            "性能" to features.slice(2..3),
            "温控" to features.slice(4..5),
            "平台功能" to features.drop(6),
        ).forEach { (title, items) ->
            item { SmallTitle(title) }
            item {
                Card(modifier = Modifier.fillMaxWidth()) {
                    items.forEach { feature ->
                        SwitchPreference(
                            title = feature.title,
                            summary = feature.summary,
                            checked = settings.flag(feature.key),
                            onCheckedChange = { onToggle(feature.key, it) },
                            enabled = !isBusy,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun RepositoryPage(
    snapshot: Snapshot?,
    selectedProfile: String,
    isBusy: Boolean,
    listState: LazyListState,
    scrollModifier: Modifier,
    onApply: (String) -> Unit,
    onRefresh: () -> Unit,
) {
    val profiles = snapshot?.profiles.orEmpty()
    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize().then(scrollModifier),
        contentPadding = PaddingValues(start = 16.dp, top = 16.dp, end = 16.dp, bottom = 112.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        item { SmallTitle("配置仓库") }
        item {
            Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 22.dp) {
                BasicComponent(
                    title = "本地配置档案",
                    summary = "随模块安装的设备与平台配置",
                )
                ArrowPreference(
                    title = "重新读取仓库",
                    summary = "重新扫描当前可用的配置档案",
                    onClick = onRefresh,
                    enabled = !isBusy,
                )
            }
        }
        if (profiles.isEmpty()) {
            item {
                Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 20.dp) {
                    BasicComponent(title = "没有可用档案", summary = "请检查模块 profiles 目录")
                }
            }
        } else {
            profiles.forEach { profile ->
                item {
                    Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 22.dp) {
                        BasicComponent(
                            title = profile.id,
                            summary = profile.description.ifBlank { "模块内置配置档案" },
                        )
                        ArrowPreference(
                            title = if (profile.id == selectedProfile) "当前使用中" else "应用此档案",
                            summary = if (profile.id == selectedProfile) "此档案已经处于选中状态" else "切换到 " + profile.id,
                            onClick = if (isBusy || profile.id == selectedProfile) null else {
                                { onApply(profile.id) }
                            },
                            enabled = !isBusy && profile.id != selectedProfile,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun DiagnosticsPage(
    output: String,
    errorMessage: String,
    isBusy: Boolean,
    listState: LazyListState,
    scrollModifier: Modifier,
    onAction: (String, List<String>, Boolean) -> Unit,
    onLogs: () -> Unit,
) {
    val tools = listOf(
        Triple("设备自检", "检查模块文件、执行权限和运行环境", "selftest"),
        Triple("相机检查", "查看相机 HAL 与配置状态", "check"),
        Triple("相机配置扫描", "扫描厂商配置、属性与可用键", "scan"),
        Triple("叠加层", "查看只读分区配置叠加层", "overlay"),
        Triple("导出诊断包", "将诊断信息保存到 Download", "export-logs"),
    )
    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize().then(scrollModifier),
        contentPadding = PaddingValues(start = 16.dp, top = 16.dp, end = 16.dp, bottom = 112.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        item { SmallTitle("诊断工具") }
        item {
            Card(modifier = Modifier.fillMaxWidth()) {
                tools.forEach { tool ->
                    ArrowPreference(
                        title = tool.first,
                        summary = tool.second,
                        onClick = if (isBusy) null else { { onAction(tool.third, emptyList(), false) } },
                        enabled = !isBusy,
                    )
                }
                ArrowPreference(
                    title = "刷新日志",
                    summary = "读取最近的模块运行日志",
                    onClick = onLogs,
                    enabled = !isBusy,
                )
            }
        }
        if (errorMessage.isNotBlank()) {
            item {
                Card(modifier = Modifier.fillMaxWidth()) {
                    BasicComponent(title = "执行失败", summary = errorMessage)
                }
            }
        }
        item { SmallTitle("输出") }
        item {
            Card(modifier = Modifier.fillMaxWidth()) {
                Text(text = output.ifBlank { "尚无诊断输出" })
            }
        }
    }
}

@Composable
private fun SettingsPage(
    snapshot: Snapshot?,
    listState: LazyListState,
    scrollModifier: Modifier,
    backdrop: top.yukonga.miuix.kmp.blur.Backdrop,
    onToggle: (String, Boolean) -> Unit,
    onRiskChange: (String) -> Unit,
    onBackupChange: (String) -> Unit,
    onRollback: () -> Unit,
    errorMessage: String,
) {
    val settings = snapshot?.settings ?: JsonObject(emptyMap())
    val riskItems = listOf("safe", "file", "lib")
    val backupItems = listOf("3", "5", "10")
    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize().then(scrollModifier),
        contentPadding = PaddingValues(start = 16.dp, top = 16.dp, end = 16.dp, bottom = 112.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        item { SmallTitle("运行") }
        item {
            Card(modifier = Modifier.fillMaxWidth()) {
                SwitchPreference(
                    title = "开机自动应用",
                    summary = "启动完成后应用当前档位",
                    checked = settings.flag("ENABLE_AUTO_CHECK"),
                    onCheckedChange = { onToggle("ENABLE_AUTO_CHECK", it) },
                )
                SwitchPreference(
                    title = "版本监控",
                    summary = "系统或相机版本变化时记录提醒",
                    checked = settings.flag("ENABLE_VERSION_WATCH"),
                    onCheckedChange = { onToggle("ENABLE_VERSION_WATCH", it) },
                )
                SwitchPreference(
                    title = "异常熔断",
                    summary = "相机健康检查失败时自动停用并回滚",
                    checked = settings.flag("ENABLE_FUSE"),
                    onCheckedChange = { onToggle("ENABLE_FUSE", it) },
                )
            }
        }
        item { SmallTitle("写入权限") }
        item {
            Card(modifier = Modifier.fillMaxWidth()) {
                GlassDropdownPreference(
                    title = "风险等级",
                    summary = "safe 仅写运行时属性；file 允许修改厂商配置",
                    items = riskItems,
                    selectedIndex = riskItems.indexOf(settings.string("RISK_LEVEL", "safe")).coerceAtLeast(0),
                    onSelectedIndexChange = { index -> riskItems.getOrNull(index)?.let(onRiskChange) },
                    backdrop = backdrop,
                )
                SwitchPreference(
                    title = "属性调整",
                    summary = "允许写入相机运行时属性",
                    checked = settings.flag("ENABLE_PROPS"),
                    onCheckedChange = { onToggle("ENABLE_PROPS", it) },
                )
                SwitchPreference(
                    title = "配置文件调整",
                    summary = "允许修改厂商相机配置文件",
                    checked = settings.flag("ENABLE_XML"),
                    onCheckedChange = { onToggle("ENABLE_XML", it) },
                )
            }
        }
        item { SmallTitle("日志与备份") }
        item {
            Card(modifier = Modifier.fillMaxWidth()) {
                SwitchPreference(
                    title = "调试日志",
                    summary = "记录更详细的执行过程",
                    checked = settings.flag("DEBUG"),
                    onCheckedChange = { onToggle("DEBUG", it) },
                )
                GlassDropdownPreference(
                    title = "备份保留",
                    summary = "回滚所需的原始文件备份",
                    items = backupItems,
                    selectedIndex = backupItems.indexOf(settings.string("BACKUP_KEEP", "5")).coerceAtLeast(0),
                    onSelectedIndexChange = { index -> backupItems.getOrNull(index)?.let(onBackupChange) },
                    backdrop = backdrop,
                )
            }
        }
        item { SmallTitle("维护") }
        item {
            Card(modifier = Modifier.fillMaxWidth()) {
                ArrowPreference(
                    title = "恢复原始配置",
                    summary = "撤销模块修改并停用模块",
                    onClick = onRollback,
                )
            }
        }
        if (errorMessage.isNotBlank()) {
            item {
                Card(modifier = Modifier.fillMaxWidth()) {
                    BasicComponent(title = "操作未完成", summary = errorMessage)
                }
            }
        }
    }
}
