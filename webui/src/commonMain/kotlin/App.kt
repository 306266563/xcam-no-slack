@file:OptIn(kotlin.js.ExperimentalWasmJsInterop::class)

import androidx.compose.foundation.layout.Arrangement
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
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.js.ExperimentalWasmJsInterop
import kotlin.js.JsFun
import top.yukonga.miuix.kmp.basic.BasicComponent
import top.yukonga.miuix.kmp.basic.Card
import top.yukonga.miuix.kmp.basic.NavigationBar
import top.yukonga.miuix.kmp.basic.NavigationBarDisplayMode
import top.yukonga.miuix.kmp.basic.NavigationBarItem
import top.yukonga.miuix.kmp.basic.Scaffold
import top.yukonga.miuix.kmp.basic.SmallTitle
import top.yukonga.miuix.kmp.basic.Text
import top.yukonga.miuix.kmp.basic.TopAppBar
import top.yukonga.miuix.kmp.icon.MiuixIcons
import top.yukonga.miuix.kmp.icon.symbol.GridView
import top.yukonga.miuix.kmp.icon.symbol.HomeScreen
import top.yukonga.miuix.kmp.icon.symbol.Info
import top.yukonga.miuix.kmp.icon.symbol.Settings
import top.yukonga.miuix.kmp.preference.ArrowPreference
import top.yukonga.miuix.kmp.preference.OverlayDropdownPreference
import top.yukonga.miuix.kmp.preference.SwitchPreference
import top.yukonga.miuix.kmp.symbol.toImageVector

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
            api.exec(command, callbackName);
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
        "status",
        onSuccess = { status ->
            request(
                "settings",
                onSuccess = { settingsResponse ->
                    request(
                        "profiles",
                        onSuccess = { profilesResponse ->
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
                },
                onFailure = onFailure,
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
                            if (actionSucceeded(applied)) errorMessage = "" else errorMessage = output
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

    val version = snapshot?.status?.string("version").orEmpty()
    val subtitle = when {
        isLoading -> "正在连接模块"
        version.isNotBlank() -> version
        else -> "模块状态不可用"
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = "相机不摆烂",
                largeTitle = page.title,
                subtitle = subtitle,
                expandable = true,
            )
        },
        bottomBar = {
            NavigationBar(
                mode = NavigationBarDisplayMode.IconAndText,
                showDivider = false,
            ) {
                NavigationBarItem(
                    selected = page == Page.Overview,
                    onClick = { page = Page.Overview },
                    icon = MiuixIcons.Symbol.HomeScreen.toImageVector(),
                    label = Page.Overview.title,
                )
                NavigationBarItem(
                    selected = page == Page.Modules,
                    onClick = { page = Page.Modules },
                    icon = MiuixIcons.Symbol.GridView.toImageVector(),
                    label = Page.Modules.title,
                )
                NavigationBarItem(
                    selected = page == Page.Diagnostics,
                    onClick = { page = Page.Diagnostics },
                    icon = MiuixIcons.Symbol.Info.toImageVector(),
                    label = Page.Diagnostics.title,
                )
                NavigationBarItem(
                    selected = page == Page.Settings,
                    onClick = { page = Page.Settings },
                    icon = MiuixIcons.Symbol.Settings.toImageVector(),
                    label = Page.Settings.title,
                )
            }
        },
    ) { innerPadding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
        ) {
            when (page) {
                Page.Overview -> OverviewPage(
                    snapshot = snapshot,
                    isLoading = isLoading,
                    errorMessage = errorMessage,
                    output = output,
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
                    onProfileChange = { selectedProfile = it },
                    onAction = ::performAction,
                    onToggle = { key, value -> saveSetting(key, value.toString(), apply = true) },
                )
                Page.Diagnostics -> DiagnosticsPage(
                    output = output,
                    errorMessage = errorMessage,
                    isBusy = isBusy,
                    onAction = ::performAction,
                    onLogs = ::loadLogs,
                )
                Page.Settings -> SettingsPage(
                    snapshot = snapshot,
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
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .padding(bottom = 12.dp),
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
    onRetry: () -> Unit,
    onOpenLogs: () -> Unit,
    onAction: (String, List<String>, Boolean) -> Unit,
) {
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (isLoading) {
            item {
                Card(modifier = Modifier.fillMaxWidth()) {
                    BasicComponent(
                        title = "正在读取模块状态",
                        summary = "正在通过 FPatch Root Shell 读取设备与配置",
                    )
                }
            }
        } else if (snapshot == null) {
            item {
                Card(modifier = Modifier.fillMaxWidth()) {
                    BasicComponent(
                        title = "无法连接模块",
                        summary = errorMessage.ifBlank { "请检查模块是否安装完整" },
                        onClick = onRetry,
                    )
                }
            }
        } else {
            item {
                Card(modifier = Modifier.fillMaxWidth()) {
                    BasicComponent(
                        title = if (snapshot.status.flag("enabled")) "已启用" else "已停用",
                        summary = snapshot.status.string("version"),
                        endActions = {
                            Text(
                                text = if (snapshot.status.flag("enabled")) "✓" else "—",
                                color = if (snapshot.status.flag("enabled")) Color(0xFF27B36A) else Color.Gray,
                            )
                        },
                    )
                    BasicComponent(
                        title = "API",
                        summary = "风险等级：" + snapshot.status.string("risk", "safe"),
                    )
                }
            }
            item { SmallTitle("设备") }
            item {
                Card(modifier = Modifier.fillMaxWidth()) {
                    BasicComponent(title = "设备", summary = snapshot.status.string("model", "未知"))
                    BasicComponent(title = "设备代号", summary = snapshot.status.string("device", "未知"))
                    BasicComponent(
                        title = "系统版本",
                        summary = snapshot.status.string("android", "未知") + " · " + snapshot.status.string("abi", "未知"),
                    )
                    BasicComponent(
                        title = "芯片平台",
                        summary = snapshot.status.string("platform", "未知") + " · " + snapshot.status.string("soc", "未知"),
                    )
                    BasicComponent(title = "当前档位", summary = snapshot.status.string("profile", "未应用"))
                    BasicComponent(title = "相机 HAL", summary = snapshot.status.string("hal", "未知"))
                }
            }
            item { SmallTitle("管理") }
            item {
                Card(modifier = Modifier.fillMaxWidth()) {
                    ArrowPreference(
                        title = "运行日志",
                        summary = "查看最近的模块执行记录",
                        onClick = onOpenLogs,
                    )
                    ArrowPreference(
                        title = "导出诊断包",
                        summary = "保存运行信息与相机配置快照",
                        onClick = { onAction("export-logs", emptyList(), false) },
                    )
                    ArrowPreference(
                        title = "重新读取状态",
                        summary = "刷新设备信息与功能开关",
                        onClick = onRetry,
                    )
                }
            }
        }
        if (errorMessage.isNotBlank() && snapshot != null) {
            item {
                Card(modifier = Modifier.fillMaxWidth()) {
                    BasicComponent(title = "操作未完成", summary = errorMessage)
                }
            }
        }
        if (output.isNotBlank()) {
            item {
                Card(modifier = Modifier.fillMaxWidth()) {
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
    onProfileChange: (String) -> Unit,
    onAction: (String, List<String>, Boolean) -> Unit,
    onToggle: (String, Boolean) -> Unit,
) {
    val settings = snapshot?.settings ?: JsonObject(emptyMap())
    val profiles = snapshot?.profiles.orEmpty()
    val selectedIndex = profiles.indexOfFirst { it.id == selectedProfile }.coerceAtLeast(0)
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        item { SmallTitle("基础配置") }
        item {
            Card(modifier = Modifier.fillMaxWidth()) {
                if (profiles.isNotEmpty()) {
                    OverlayDropdownPreference(
                        title = "基础档位",
                        summary = profiles.getOrNull(selectedIndex)?.description.orEmpty(),
                        items = profiles.map { it.id },
                        selectedIndex = selectedIndex,
                        onSelectedIndexChange = { index -> profiles.getOrNull(index)?.let { onProfileChange(it.id) } },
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
                OverlayDropdownPreference(
                    title = "风险等级",
                    summary = "safe 仅写运行时属性；file 允许修改厂商配置",
                    items = riskItems,
                    selectedIndex = riskItems.indexOf(settings.string("RISK_LEVEL", "safe")).coerceAtLeast(0),
                    onSelectedIndexChange = { index -> riskItems.getOrNull(index)?.let(onRiskChange) },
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
                OverlayDropdownPreference(
                    title = "备份保留",
                    summary = "回滚所需的原始文件备份",
                    items = backupItems,
                    selectedIndex = backupItems.indexOf(settings.string("BACKUP_KEEP", "5")).coerceAtLeast(0),
                    onSelectedIndexChange = { index -> backupItems.getOrNull(index)?.let(onBackupChange) },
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
