@file:OptIn(kotlin.js.ExperimentalWasmJsInterop::class)

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.input.nestedscroll.nestedScroll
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
import top.yukonga.miuix.kmp.basic.Icon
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
import top.yukonga.miuix.kmp.icon.symbol.HomeScreen
import top.yukonga.miuix.kmp.icon.symbol.Info
import top.yukonga.miuix.kmp.icon.symbol.Settings
import top.yukonga.miuix.kmp.icon.symbol.AuthenticityCheck
import top.yukonga.miuix.kmp.preference.ArrowPreference
import top.yukonga.miuix.kmp.preference.SwitchPreference
import top.yukonga.miuix.kmp.symbol.toImageVector
import top.yukonga.miuix.kmp.theme.MiuixTheme

private const val MODULE_DIR = "/data/adb/modules/xcam_no_slack"

private enum class Page(val title: String) {
    Overview("概览"),
    Modules("模块"),
    Diagnostics("诊断"),
    Settings("设置"),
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

@JsFun(
    """(command, onSuccess, onFailure) => {
        const api = window.ksu;
        if (!api || typeof api.exec !== "function") {
            onFailure("FPatch WebView 接口 window.ksu.exec 不可用");
            return;
        }
        window.__xcamExecSequence = (window.__xcamExecSequence || 0) + 1;
        const callbackName = "__xcam_exec_" + window.__xcamExecSequence;
        let finished = false;
        const timer = window.setTimeout(() => {
            if (finished) return;
            finished = true;
            delete window[callbackName];
            onFailure("模块命令执行超时。请检查 FPatch Root Shell 和模块安装状态。");
        }, 15000);
        window[callbackName] = (code, stdout, stderr) => {
            if (finished) return;
            finished = true;
            window.clearTimeout(timer);
            delete window[callbackName];
            if (Number(code) === 0) {
                onSuccess(String(stdout || ""));
            } else {
                onFailure(String(stderr || stdout || ("Shell 退出码：" + code)));
            }
        };
        try {
            api.exec(command, "window." + callbackName);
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
    val listState = rememberLazyListState()
    val scrollBehavior = MiuixScrollBehavior()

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
                    output = errorMessage
                    reload()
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
                            reload()
                        },
                        onFailure = { error ->
                            isBusy = false
                            errorMessage = error
                            output = error
                            reload()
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
                output = error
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
        reload()
    }
    LaunchedEffect(page) {
        listState.scrollToItem(0)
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
            GlassNavigationItem(MiuixIcons.Symbol.Info.toImageVector(), "诊断", "诊断"),
            GlassNavigationItem(MiuixIcons.Symbol.Settings.toImageVector(), "设置", "设置"),
        )
    }

    Scaffold(
        containerColor = MiuixTheme.colorScheme.surface,
        topBar = {
            GlassTopAppBar(
                title = if (page == Page.Overview) "Wake up the camera" else page.title,
                largeTitle = if (page == Page.Overview) "Wake up the camera" else page.title,
                subtitle = subtitle,
                isContentScrolled = listState.canScrollBackward,
                scrollBehavior = scrollBehavior,
                backdrop = backdrop,
                bandBrush = GlassTopAppBarDefaults.bandBrush(MiuixTheme.colorScheme.surface),
                defaultWindowInsetsPadding = false,
            )
        },
        bottomBar = {
            GlassNavigationBar(
                items = navItems,
                selectedIndex = page.ordinal,
                onSelect = { index -> page = Page.values().getOrElse(index) { Page.Overview } },
                backdrop = backdrop,
                modifier = Modifier.padding(horizontal = 16.dp).fillMaxWidth(),
                defaultWindowInsetsPadding = true,
            )
        },
    ) { innerPadding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .nestedScroll(scrollBehavior.nestedScrollConnection)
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
                    listState = listState,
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
                    listState = listState,
                    backdrop = backdrop,
                    onProfileChange = { selectedProfile = it },
                    onAction = ::performAction,
                    onToggle = { key, value -> saveSetting(key, value.toString(), apply = true) },
                )
                Page.Diagnostics -> DiagnosticsPage(
                    output = output,
                    errorMessage = errorMessage,
                    isBusy = isBusy,
                    listState = listState,
                    onAction = ::performAction,
                    onLogs = ::loadLogs,
                )
                Page.Settings -> SettingsPage(
                    snapshot = snapshot,
                    listState = listState,
                    backdrop = backdrop,
                    onToggle = { key, value -> saveSetting(key, value.toString()) },
                    onRiskChange = { value -> saveSetting("RISK_LEVEL", value, apply = true) },
                    onBackupChange = { value -> saveSetting("BACKUP_KEEP", value) },
                    onRollback = { performAction("rollback") },
                    errorMessage = errorMessage,
                )
            }
            if (isBusy) {
                Text(
                    text = "正在执行…",
                    modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 12.dp),
                    color = Color.Gray,
                )
            }
        }
    }
}

private val features = listOf(
    Feature("ENABLE_FAST_CAMERA", "快速启动", "减少相机启动与拍摄链路的额外开销"),
    Feature("ENABLE_NIGHT_MULTIFRAME", "夜景多帧", "调整夜景多帧合成与降噪参数"),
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
    listState: LazyListState,
    onRetry: () -> Unit,
    onOpenLogs: () -> Unit,
    onAction: (String, List<String>, Boolean) -> Unit,
) {
    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(horizontal = 20.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (isLoading) {
            item {
                Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 24.dp) {
                    BasicComponent(title = "正在读取模块状态", summary = "正在通过 FPatch Root Shell 连接模块")
                }
            }
        } else if (snapshot == null) {
            item {
                Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 24.dp) {
                    BasicComponent(
                        title = "无法连接模块",
                        summary = errorMessage.ifBlank { "请检查模块是否安装完整" },
                        onClick = onRetry,
                    )
                }
            }
        } else {
            val enabled = snapshot.status.flag("enabled")
            val statusColor = if (enabled) Color(0xFF1B6A3A) else Color(0xFF8B302A)
            val statusFill = if (enabled) Color(0xFFDDF7E5) else Color(0xFFFFE8E5)
            item {
                Card(
                    modifier = Modifier.fillMaxWidth(),
                    cornerRadius = 24.dp,
                    insideMargin = PaddingValues(20.dp),
                    colors = CardDefaults.defaultColors(color = statusFill, contentColor = statusColor),
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                            Text(
                                text = if (enabled) "已启用" else "已停用",
                                fontSize = 22.sp,
                                fontWeight = FontWeight.Bold,
                                color = statusColor,
                            )
                            Text(text = snapshot.status.string("version"), fontSize = 15.sp, color = statusColor)
                            Text(
                                text = "当前档位  " + snapshot.status.string("profile", "未应用"),
                                fontSize = 14.sp,
                                color = statusColor,
                            )
                        }
                        Box(
                            modifier = Modifier.size(72.dp).background(statusColor.copy(alpha = 0.10f), CircleShape),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(
                                imageVector = MiuixIcons.Symbol.AuthenticityCheck.toImageVector(),
                                contentDescription = null,
                                tint = statusColor,
                                modifier = Modifier.size(54.dp),
                            )
                        }
                    }
                }
            }
            item { SmallTitle("设备") }
            item {
                Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 22.dp) {
                    BasicComponent(title = "设备", summary = snapshot.status.string("model", "未知"))
                    BasicComponent(title = "设备代号", summary = snapshot.status.string("device", "未知"))
                    BasicComponent(title = "系统版本", summary = "Android " + snapshot.status.string("android", "未知"))
                    BasicComponent(title = "系统架构", summary = snapshot.status.string("abi", "未知"))
                    BasicComponent(
                        title = "芯片平台",
                        summary = snapshot.status.string("platform", "未知") + " · " + snapshot.status.string("soc", "未知"),
                    )
                    BasicComponent(
                        title = "相机服务",
                        summary = when (snapshot.status.string("hal")) {
                            "ok" -> "运行正常"
                            "warning" -> "需要检查"
                            else -> "尚未检查"
                        },
                    )
                }
            }
            item { SmallTitle("管理") }
            item {
                Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 22.dp) {
                    ArrowPreference(title = "运行日志", summary = "查看最近的模块执行记录", onClick = onOpenLogs)
                    ArrowPreference(
                        title = "设备自检",
                        summary = "检查模块文件和运行环境",
                        onClick = { onAction("selftest", emptyList(), false) },
                    )
                    ArrowPreference(title = "重新读取状态", summary = "刷新设备信息与功能开关", onClick = onRetry)
                }
            }
        }
        if (errorMessage.isNotBlank() && snapshot != null) {
            item {
                Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 20.dp) {
                    BasicComponent(title = "操作未完成", summary = errorMessage)
                }
            }
        }
        if (output.isNotBlank()) {
            item {
                Card(modifier = Modifier.fillMaxWidth(), cornerRadius = 20.dp) {
                    Text(text = output)
                }
            }
        }
    }
}

@Composable
private fun ModulesPage(
    snapshot: Snapshot?,
    selectedProfile: String,
    isBusy: Boolean,
    listState: LazyListState,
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
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 16.dp),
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
private fun DiagnosticsPage(
    output: String,
    errorMessage: String,
    isBusy: Boolean,
    listState: LazyListState,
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
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 16.dp),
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
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 16.dp),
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
