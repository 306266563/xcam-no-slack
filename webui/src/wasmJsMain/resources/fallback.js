(function () {
    "use strict";

    var root = document.getElementById("fallbackApp");
    var composeRoot = document.getElementById("composeApp");
    var FALLBACK_VERSION = "v1.5.2";
    var FALLBACK_DIR = "/data/adb/modules/xcam_no_slack";
    var api = [window.xcamRootBridge, window.ksu, window.apatch, window.fpatch].find(function (candidate) {
        return candidate && typeof candidate.exec === "function";
    }) || null;
    var state = null;
    var page = "overview";
    var output = "";
    var error = "";
    var busy = false;
    var sequence = 0;
    var started = false;

    function escapeHtml(value) {
        return String(value == null ? "" : value).replace(/[&<>"']/g, function (c) {
            return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
        });
    }

    function quote(value) {
        return "'" + String(value).replace(/'/g, "'\\''") + "'";
    }

    function moduleDir() {
        if (!api || typeof api.moduleInfo !== "function") return FALLBACK_DIR;
        var rawInfo = api.moduleInfo();
        var info = typeof rawInfo === "string" ? JSON.parse(rawInfo) : rawInfo;
        if (!info || info.moduleDir == null) return FALLBACK_DIR;
        if (typeof info.moduleDir !== "string" ||
            !/^[/]data[/]adb[/]modules[/][A-Za-z0-9._-]+$/.test(info.moduleDir)) {
            throw new Error("管理器返回了不安全或不受支持的模块目录");
        }
        return info.moduleDir;
    }

    function showError(message) {
        error = String(message || "操作失败");
        busy = false;
        render();
    }

    function run(args, callback) {
        if (!api || typeof api.exec !== "function") {
            callback(new Error("当前管理器没有提供兼容的 Root Shell WebUI API"), null);
            return;
        }
        var dir;
        try {
            dir = moduleDir();
        } catch (error) {
            callback(error, null);
            return;
        }
        var executable = dir + "/system/bin/xcamweb";
        var command = "MODDIR=" + quote(dir) + " sh " + quote(executable) + " ui";
        args.forEach(function (arg) { command += " " + quote(arg); });
        command += " 2>&1";
        sequence += 1;
        var callbackName = "__xcamFallbackExec" + sequence;
        var completed = false;
        var timeout = window.setTimeout(function () {
            if (completed) return;
            completed = true;
            delete window[callbackName];
            callback(new Error("管理器 Root Shell 请求超时"), null);
        }, 35000);
        window[callbackName] = function (code, stdout, stderr) {
            if (completed) return;
            completed = true;
            window.clearTimeout(timeout);
            delete window[callbackName];
            var raw = String(stdout || "");
            var parsed = null;
            try { parsed = JSON.parse(raw.trim()); } catch (_) {}
            if (parsed) {
                callback(null, parsed);
            } else if (Number(code) === 0) {
                callback(new Error("模块返回的数据无法解析：" + raw), null);
            } else {
                callback(new Error(String(stderr || raw || ("Shell 退出码：" + code))), null);
            }
        };
        try {
            api.exec(command, "window." + callbackName);
        } catch (e) {
            completed = true;
            window.clearTimeout(timeout);
            delete window[callbackName];
            callback(e, null);
        }
    }

    function refresh() {
        busy = true;
        render();
        run(["snapshot"], function (err, value) {
            busy = false;
            if (err) {
                error = err.message || String(err);
                render();
                return;
            }
            state = value;
            error = "";
            render();
        });
    }

    function setValue(key, value) {
        busy = true;
        error = "";
        render();
        run(["action", "set", key, value], function (err, result) {
            busy = false;
            if (err) {
                showError(err.message || String(err));
                return;
            }
            if (!result || result.ok !== true) {
                showError(result && result.output ? result.output : "设置写入失败");
                return;
            }
            output = result.output || "设置已保存";
            refresh();
        });
    }

    function applyProfile(profile) {
        if (!profile) return;
        busy = true;
        render();
        run(["action", "apply", profile], function (err, result) {
            busy = false;
            if (err) {
                showError(err.message || String(err));
                return;
            }
            if (!result || result.ok !== true) {
                showError(result && result.output ? result.output : "档位应用失败");
                return;
            }
            output = result.output || "档位已应用";
            refresh();
        });
    }

    function invoke(action) {
        busy = true;
        render();
        run(["action", action], function (err, result) {
            busy = false;
            if (err) {
                showError(err.message || String(err));
                return;
            }
            if (!result || result.ok !== true) {
                showError(result && result.output ? result.output : "操作失败");
                return;
            }
            output = result.output || "完成";
            refresh();
        });
    }

    function loadLogs() {
        busy = true;
        render();
        run(["logs"], function (err, result) {
            busy = false;
            if (err) {
                showError(err.message || String(err));
                return;
            }
            output = result && result.log ? result.log : "暂无日志";
            page = "diagnostics";
            error = "";
            render();
        });
    }

    function row(title, summary, checked, key) {
        return '<div class="fallback-row"><div class="fallback-row-main"><div class="fallback-row-title">' +
            escapeHtml(title) + '</div><div class="fallback-row-summary">' + escapeHtml(summary) +
            '</div></div><button class="fallback-switch" data-action="toggle" data-key="' +
            escapeHtml(key) + '" data-value="' + (checked ? "false" : "true") +
            '" aria-checked="' + (checked ? "true" : "false") + '" ' + (busy ? "disabled" : "") +
            '>' + (checked ? "已开启" : "已关闭") + '</button></div>';
    }

    function info(label, value) {
        return '<div class="fallback-item"><small>' + escapeHtml(label) + '</small><strong>' +
            escapeHtml(value || "未知") + '</strong></div>';
    }

    function card(content, className) {
        return '<section class="fallback-card ' + (className || "") + '">' + content + '</section>';
    }

    function statusView(s) {
        var enabled = !!(s && s.enabled);
        return '<section class="fallback-card fallback-status ' + (enabled ? "" : "is-disabled") + '">' +
            '<div class="fallback-status-copy"><div class="fallback-status-title">' + (enabled ? "已启用" : "已停用") +
            '</div><div class="fallback-status-sub">软件版本：' + escapeHtml(s && s.version ? s.version : "未知") +
            '</div></div><svg class="fallback-status-mark" viewBox="0 0 24 24" aria-hidden="true">' +
            (enabled
                ? '<path d="M16.59 7.58L10 14.17l-3.59-3.58L5 12l5 5 8-8zM12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm0 18c-4.42 0-8-3.58-8-8s3.58-8 8-8 8 3.58 8 8-3.58 8-8 8z" fill="currentColor" fill-rule="evenodd"/>'
                : '<path d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm1 15h-2v-6h2v6zm0-8h-2V7h2v2z" fill="currentColor"/>') +
            '</svg></section>';
    }

    function metricView(title, value) {
        return card('<div class="fallback-metric-label">' + escapeHtml(title) + '</div>' +
            '<div class="fallback-metric-value">' + escapeHtml(value) + '</div>', 'fallback-metric');
    }

    function renderOverview() {
        var s = state && state.status ? state.status : {};
        var html = '<div class="fallback-stack">';
        if (state) {
            var settings = state.settings ? (state.settings.settings || state.settings) : {};
            var enabledKeys = [
                "ENABLE_FAST_CAMERA", "ENABLE_NIGHT_MULTIFRAME", "ENABLE_PERF_THREAD",
                "ENABLE_PERF_CAMERA", "ENABLE_PERF_THERMAL", "ENABLE_VIDEO_STABLE",
                "ENABLE_MTK_LIVEVIEW"
            ];
            var enabledCount = enabledKeys.filter(function (key) { return !!settings[key]; }).length;
            var profiles = state.profiles ? (state.profiles.profiles || []) : [];
            html += '<div class="fallback-overview-grid">' + statusView(s) +
                '<div class="fallback-metrics">' +
                metricView("已启用选项", String(enabledCount)) +
                metricView("可用档位", String(profiles.length)) +
                '</div></div>';
            if (s.version && s.version !== FALLBACK_VERSION) {
                html += card('<strong>模块文件版本不一致</strong><p>当前界面 ' + FALLBACK_VERSION + '，模块后端 ' +
                    escapeHtml(s.version) + '。请安装完整 ZIP，不要只替换 webroot。</p>', 'fallback-warning');
            }
            if (s.hal === "warning" || String(s.fuse || "0") !== "0") {
                html += card('<strong>需要检查</strong><p>' +
                    (s.hal === "warning" ? "相机健康检查未通过。" : "") +
                    (String(s.fuse || "0") !== "0" ? "累计熔断 " + escapeHtml(s.fuse) + " 次。" : "") +
                    '请查看诊断日志。</p>', 'fallback-warning');
            }
            html += '<div class="fallback-label">设备信息</div>' + card(
                info("模块版本", s.version) + info("模块版本代码", s.versionCode) +
                info("系统版本", "Android " + (s.android || "未知")) +
                info("设备", s.model) + info("设备代号", s.device) +
                info("系统架构", s.abi) + info("芯片平台", (s.platform || "未知") + " · " + (s.soc || "未知")) +
                info("当前档位", s.profile) + info("配置叠加文件", s.overlayFiles)
            );
        } else {
            html += card("正在读取模块状态…");
        }
        html += '<div class="fallback-label">管理</div>' + card(
            '<div class="fallback-row"><div class="fallback-row-main"><div class="fallback-row-title">运行日志</div><div class="fallback-row-summary">查看模块最近的执行记录</div></div><button class="fallback-action" data-action="logs">打开</button></div>' +
            '<div class="fallback-row"><div class="fallback-row-main"><div class="fallback-row-title">设备自检</div><div class="fallback-row-summary">检查模块文件与运行环境</div></div><button class="fallback-action" data-action="selftest">执行</button></div>' +
            '<div class="fallback-row"><div class="fallback-row-main"><div class="fallback-row-title">重新读取状态</div><div class="fallback-row-summary">刷新模块与设备信息</div></div><button class="fallback-action" data-action="refresh">刷新</button></div>'
        );
        html += '</div>';
        return html;
    }

    function renderModules() {
        var settings = state && state.settings ? (state.settings.settings || state.settings) : {};
        var profiles = state && state.profiles ? state.profiles.profiles || [] : [];
        var selected = state && state.status ? state.status.profile || "" : "";
        var html = '<div class="fallback-stack"><div class="fallback-label">基础配置</div>';
        var options = profiles.map(function (p) {
            return '<option value="' + escapeHtml(p.id) + '" ' + (p.id === selected ? "selected" : "") +
                '>' + escapeHtml(p.id) + ' · ' + escapeHtml(p.description || "") + '</option>';
        }).join("");
        html += card('<div class="fallback-row-title">基础档位</div><select id="fallbackProfile" class="fallback-select">' +
            options + '</select><div style="margin-top:12px"><button class="fallback-action primary" data-action="apply-profile" ' +
            (busy ? "disabled" : "") + '>应用档位</button></div>');
        html += '<div class="fallback-label">成像</div>' + card(
            row("快速启动", "减少相机启动链路额外开销", !!settings.ENABLE_FAST_CAMERA, "ENABLE_FAST_CAMERA") +
            row("夜景多帧", "调整夜景多帧合成与降噪参数", !!settings.ENABLE_NIGHT_MULTIFRAME, "ENABLE_NIGHT_MULTIFRAME")
        );
        html += '<div class="fallback-label">性能</div>' + card(
            row("线程调度", "调整相机处理线程的调度优先级", !!settings.ENABLE_PERF_THREAD, "ENABLE_PERF_THREAD") +
            row("相机性能", "使用设备对应的相机性能档", !!settings.ENABLE_PERF_CAMERA, "ENABLE_PERF_CAMERA")
        );
        html += '<div class="fallback-label">温控</div>' + card(
            row("拍照温控", "调整拍照场景的 CPU 降频点", !!settings.ENABLE_PERF_THERMAL, "ENABLE_PERF_THERMAL") +
            row("录像稳定", "调整录像期间的降频策略", !!settings.ENABLE_VIDEO_STABLE, "ENABLE_VIDEO_STABLE")
        );
        return html + '</div>';
    }

    function renderRepository() {
        var profiles = state && state.profiles ? state.profiles.profiles || [] : [];
        var selected = state && state.status ? state.status.profile || "" : "";
        var html = '<div class="fallback-stack"><div class="fallback-label">配置仓库</div>';
        if (!profiles.length) html += card("没有读取到本地配置档案。");
        profiles.forEach(function (p) {
            html += card('<div class="fallback-row-title">' + escapeHtml(p.id) + '</div>' +
                '<div class="fallback-row-summary">' + escapeHtml(p.description || "模块内置配置档案") + '</div>' +
                '<div style="margin-top:12px"><button class="fallback-action ' + (p.id === selected ? "" : "primary") +
                '" data-action="apply-profile" data-profile="' + escapeHtml(p.id) + '" ' +
                (busy || p.id === selected ? "disabled" : "") + '>' +
                (p.id === selected ? "当前使用中" : "应用此档案") + '</button></div>');
        });
        html += card('<button class="fallback-action" data-action="refresh">重新读取仓库</button>');
        return html + '</div>';
    }

    function renderSettings() {
        var s = state && state.settings ? (state.settings.settings || state.settings) : {};
        var risk = s.RISK_LEVEL || "safe";
        var keep = String(s.BACKUP_KEEP || "5");
        var html = '<div class="fallback-stack"><div class="fallback-label">运行</div>' + card(
            row("开机自动应用", "启动完成后应用当前档位", !!s.ENABLE_AUTO_CHECK, "ENABLE_AUTO_CHECK") +
            row("版本监控", "系统或相机版本变化时记录提醒", !!s.ENABLE_VERSION_WATCH, "ENABLE_VERSION_WATCH") +
            row("异常熔断", "相机健康检查失败时自动停用并回滚", !!s.ENABLE_FUSE, "ENABLE_FUSE")
        );
        html += '<div class="fallback-label">写入权限</div>' + card(
            '<div class="fallback-row-title">风险等级</div><select id="fallbackRisk" class="fallback-select">' +
            '<option value="safe" ' + (risk === "safe" ? "selected" : "") + '>safe · 仅运行时属性</option>' +
            '<option value="file" ' + (risk === "file" ? "selected" : "") + '>file · 允许修改厂商配置</option>' +
            '<option value="lib" ' + (risk === "lib" ? "selected" : "") + '>lib · 库级操作</option></select>' +
            row("属性调整", "允许写入相机运行时属性", !!s.ENABLE_PROPS, "ENABLE_PROPS") +
            row("配置文件调整", "允许修改厂商相机配置文件", !!s.ENABLE_XML, "ENABLE_XML")
        );
        html += '<div class="fallback-label">日志与备份</div>' + card(
            row("调试日志", "记录更详细的执行过程", !!s.DEBUG, "DEBUG") +
            '<div class="fallback-row-title">备份保留</div><select id="fallbackBackup" class="fallback-select">' +
            ["3","5","10","15","20"].map(function (n) {
                return '<option value="' + n + '" ' + (keep === n ? "selected" : "") + '>' + n + ' 份</option>';
            }).join("") + '</select>' +
            '<div style="margin-top:12px"><button class="fallback-action" data-action="save-backup">保存备份设置</button></div>'
        );
        html += '<div class="fallback-label">维护</div>' + card(
            '<button class="fallback-action" data-action="rollback">恢复原始配置</button>'
        );
        return html + '</div>';
    }

    function renderDiagnostics() {
        return '<div class="fallback-stack"><div class="fallback-label">诊断</div>' +
            card('<div class="fallback-row"><div class="fallback-row-main"><div class="fallback-row-title">设备自检</div></div><button class="fallback-action" data-action="selftest">执行</button></div>' +
            '<div class="fallback-row"><div class="fallback-row-main"><div class="fallback-row-title">相机检查</div></div><button class="fallback-action" data-action="check">执行</button></div>' +
            '<div class="fallback-row"><div class="fallback-row-main"><div class="fallback-row-title">相机配置扫描</div></div><button class="fallback-action" data-action="scan">执行</button></div>' +
            '<div class="fallback-row"><div class="fallback-row-main"><div class="fallback-row-title">叠加层</div></div><button class="fallback-action" data-action="overlay">查看</button></div>' +
            '<div class="fallback-row"><div class="fallback-row-main"><div class="fallback-row-title">运行日志</div></div><button class="fallback-action" data-action="logs">查看</button></div>') +
            card('<div class="fallback-output">' + escapeHtml(output || error || "尚无诊断输出") + '</div>') +
            '</div>';
    }

    function render() {
        if (!started || !root) return;
        var title = page === "overview" ? "Wake up the camera" :
            page === "modules" ? "模块" :
            page === "repository" ? "仓库" :
            page === "settings" ? "设置" : "诊断";
        var sub = page === "overview"
            ? (state && state.status ? state.status.version || FALLBACK_VERSION : FALLBACK_VERSION)
            : page === "modules" ? "相机功能与性能档位"
            : page === "repository" ? "本地设备与平台配置"
            : page === "settings" ? "模块运行与写入策略" : "设备与相机状态检查";
        var body = page === "overview" ? renderOverview() :
            page === "modules" ? renderModules() :
            page === "repository" ? renderRepository() :
            page === "settings" ? renderSettings() : renderDiagnostics();
        root.innerHTML =
            '<header class="fallback-header"><h1>' + escapeHtml(title) + '</h1><p>' +
            escapeHtml(sub) + (busy ? " · 正在执行" : "") + '</p></header>' +
            (error ? card('<strong>操作未完成</strong><p>' + escapeHtml(error) + '</p>', 'fallback-warning') : '') +
            body +
            '<nav class="fallback-dock">' +
            '<button data-page="overview" ' + (page === "overview" ? 'aria-current="page"' : "") + '><span>⌂</span>概览</button>' +
            '<button data-page="modules" ' + (page === "modules" ? 'aria-current="page"' : "") + '><span>▦</span>模块</button>' +
            '<button data-page="repository" ' + (page === "repository" ? 'aria-current="page"' : "") + '><span>⇩</span>仓库</button>' +
            '<button data-page="settings" ' + (page === "settings" ? 'aria-current="page"' : "") + '><span>⚙</span>设置</button>' +
            '</nav>';
    }

    function onClick(event) {
        var target = event.target;
        while (target && target !== root && !target.getAttribute("data-page") && !target.getAttribute("data-action")) {
            target = target.parentNode;
        }
        if (!target || target === root) return;
        var nextPage = target.getAttribute("data-page");
        if (nextPage) {
            page = nextPage;
            error = "";
            render();
            return;
        }
        var action = target.getAttribute("data-action");
        if (!action || busy) return;
        if (action === "refresh") { refresh(); return; }
        if (action === "logs") { loadLogs(); return; }
        if (action === "selftest" || action === "check" || action === "scan" || action === "overlay" || action === "rollback") {
            invoke(action);
            return;
        }
        if (action === "toggle") {
            setValue(target.getAttribute("data-key"), target.getAttribute("data-value"));
            return;
        }
        if (action === "apply-profile") {
            var profile = target.getAttribute("data-profile");
            var selector = root.querySelector("#fallbackProfile");
            applyProfile(profile || (selector ? selector.value : ""));
            return;
        }
        if (action === "save-backup") {
            var backup = root.querySelector("#fallbackBackup");
            if (backup) setValue("BACKUP_KEEP", backup.value);
            return;
        }
    }

    function onChange(event) {
        var target = event.target;
        if (!target || busy) return;
        if (target.id === "fallbackRisk") setValue("RISK_LEVEL", target.value);
    }

    function showFallback(reason) {
        if (window.__xcamComposeReady || started || !root) return;
        started = true;
        if (composeRoot) composeRoot.style.display = "none";
        root.hidden = false;
        page = "overview";
        output = "";
        error = reason || "当前 WebView 未能启动 Kotlin/Wasm 界面，已切换到兼容模式。";
        render();
        refresh();
    }

    window.__xcamShowFallback = showFallback;
    if (root) {
        root.addEventListener("click", onClick);
        root.addEventListener("change", onChange);
    }
    window.addEventListener("error", function (event) {
        var message = String(event && event.message || "");
        var filename = String(event && event.filename || "");
        if (/wasm|WebAssembly|CompileError|xcam-webui/i.test(message + " " + filename)) {
            window.setTimeout(function () { showFallback("当前管理器的 WebAssembly 运行时不兼容，已切换到 HTML 兼容界面。"); }, 500);
        }
    });
    window.addEventListener("unhandledrejection", function (event) {
        var reason = String(event && event.reason || "");
        if (/wasm|WebAssembly|CompileError|instantiate/i.test(reason)) {
            showFallback("当前管理器的 WebAssembly 运行时不兼容，已切换到 HTML 兼容界面。");
        }
    });
    window.setTimeout(function () {
        if (!window.__xcamComposeReady) showFallback("Kotlin/Wasm 页面未能启动，已切换到 HTML 兼容界面。");
    }, 12000);
})();
