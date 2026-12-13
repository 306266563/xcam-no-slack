import { api, showToast } from "./bridge.js";
import { escapeHtml, group, preferenceRow, toggleRow, selectRow, actionRow, outputCard } from "./components.js";

const state = {
  page: "overview", status: null, settings: null, profiles: [], selectedProfile: "",
  logText: "", output: "", outputTitle: "执行结果", search: "", busy: false, hostError: ""
};
const pageInfo = {
  overview: ["相机不摆烂", ""], modules: ["模块", ""],
  diagnostics: ["诊断", "相机状态与运行记录"], settings: ["设置", ""]
};
const featureGroups = [
  { title: "成像", items: [
    ["ENABLE_FAST_CAMERA", "快速启动", "减少相机启动与拍摄链路的额外开销", "启动"],
    ["ENABLE_NIGHT_MULTIFRAME", "夜景多帧", "调整夜景多帧合成与降噪参数", "夜景"]
  ]},
  { title: "性能", items: [
    ["ENABLE_PERF_THREAD", "线程调度", "调整相机处理线程的调度优先级", "线程"],
    ["ENABLE_PERF_CAMERA", "相机性能", "使用设备对应的相机性能档", "性能"]
  ]},
  { title: "温控", items: [
    ["ENABLE_PERF_THERMAL", "拍照温控", "调整拍照场景的 CPU 降频点，可能增加发热", "温控"],
    ["ENABLE_VIDEO_STABLE", "录像稳定", "调整录像期间的降频策略，可能增加发热", "录像"]
  ]},
  { title: "平台功能", items: [
    ["ENABLE_MTK_LIVEVIEW", "取景参数", "仅适用于具有对应调试接口的联发科平台", "MTK"]
  ]}
];
const settingRows = [
  ["ENABLE_AUTO_CHECK", "开机自动应用", "启动完成后应用当前档位"],
  ["ENABLE_VERSION_WATCH", "版本监控", "系统或相机版本变化时记录提醒"],
  ["ENABLE_FUSE", "异常熔断", "相机健康检查失败时自动停用并回滚"],
  ["ENABLE_PROPS", "属性调整", "允许写入相机运行时属性"],
  ["ENABLE_XML", "配置文件调整", "允许修改厂商相机配置文件"],
  ["DEBUG", "调试日志", "记录更详细的执行过程"]
];

const pageRoot = document.getElementById("page-root");
const titleNode = document.getElementById("page-title");
const subtitleNode = document.getElementById("page-subtitle");
const toastNode = document.getElementById("toast");

function notify(message) {
  toastNode.textContent = message;
  toastNode.classList.add("is-visible");
  clearTimeout(notify.timer);
  notify.timer = setTimeout(() => toastNode.classList.remove("is-visible"), 2200);
  showToast(message);
}
function bool(value) {
  return value === true || value === "true" || value === 1 || value === "1";
}
function currentProfile() {
  return state.selectedProfile || (state.status && state.status.profile) || "";
}
function navUpdate() {
  document.querySelectorAll(".nav-item").forEach((item) => {
    item.classList.toggle("is-active", item.dataset.page === state.page);
  });
}
function headerUpdate() {
  const info = pageInfo[state.page] || pageInfo.overview;
  titleNode.textContent = info[0];
  subtitleNode.textContent = state.page === "settings"
    ? (state.status ? state.status.version + " · 设置" : "模块设置")
    : (state.page === "overview" && state.status ? state.status.version : info[1]);
}
function renderOverview() {
  if (!state.status) return '<div class="loading-state">正在读取设备信息</div>';
  const s = state.status;
  const enabled = bool(s.enabled);
  const status = '<div class="section"><div class="status-card ' + (enabled ? "" : "is-off") +
    '"><div><div class="status-title">' + (enabled ? "已启用" : "已停用") +
    '</div><div class="status-subtitle">' + escapeHtml(s.version) + '</div>' +
    '<div class="status-meta">HAL 状态：' + escapeHtml(s.hal || "未知") +
    '</div></div><div class="status-mark" aria-hidden="true">' + (enabled ? "✓" : "–") + '</div></div></div>';
  const details = [
    ["设备", s.model || "未知"], ["设备代号", s.device || "未知"],
    ["系统版本", (s.android || "未知") + (s.os ? " · " + s.os : "")],
    ["芯片平台", (s.platform || "未知") + (s.soc ? " · " + s.soc : "")],
    ["当前档位", s.profile || "未应用"], ["风险等级", s.risk || "safe"]
  ].map((item) => preferenceRow(item[0], "", '<span class="info-value">' + escapeHtml(item[1]) + '</span>')).join("");
  const actions = preferenceRow("日志", "查看模块运行记录", '<span class="chevron">›</span>', { action: "open-logs" }) +
    preferenceRow("导出诊断包", "保存运行信息与相机配置快照", '<span class="chevron">›</span>', { action: "export-logs" }) +
    preferenceRow(enabled ? "停用模块" : "启用模块", enabled ? "停用并撤销模块所做的修改" : "启用模块并恢复当前配置", '<span class="chevron">›</span>', { action: enabled ? "disable" : "enable" });
  return status + group("设备", details) + group("管理", actions);
}
function renderModules() {
  const search = '<div class="search-box"><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="10.8" cy="10.8" r="6.8"></circle><path d="m16 16 5 5"></path></svg><input id="module-search" type="search" placeholder="搜索模块" value="' + escapeHtml(state.search) + '"></div>';
  const options = state.profiles.map((profile) => ({ value: profile.id, label: profile.id }));
  const profileSelect = '<div class="profile-panel"><label class="profile-label" for="profile-select">基础档位</label><select class="profile-select" id="profile-select">' +
    options.map((option) => '<option value="' + escapeHtml(option.value) + '"' +
      (option.value === currentProfile() ? " selected" : "") + '>' + escapeHtml(option.label) + '</option>').join("") +
    '</select><div class="button-line"><button class="primary-button" type="button" data-action="apply-profile">应用档位</button><button class="secondary-button" type="button" data-action="auto">自动选择</button></div></div>';
  let groups = group("基础配置", profileSelect);
  featureGroups.forEach((section) => {
    const rows = section.items.map((item) => {
      const key = item[0];
      const active = state.settings && bool(state.settings[key]);
      const tag = '<span class="module-tag">' + escapeHtml(item[3]) + '</span>';
      const switchHtml = '<button class="switch" type="button" role="switch" aria-checked="' +
        (active ? "true" : "false") + '" data-toggle="' + key + '" data-apply="true" aria-label="' + escapeHtml(item[1]) + '"></button>';
      return '<div class="module-row" data-search="' + escapeHtml((item[1] + " " + item[2] + " " + key).toLowerCase()) +
        '"><div class="module-icon">' + escapeHtml(item[3]) + '</div><div class="module-copy"><div class="module-title-line"><span class="module-title">' +
        escapeHtml(item[1]) + '</span>' + tag + '</div><div class="module-description">' +
        escapeHtml(item[2]) + '</div></div>' + switchHtml + '</div>';
    }).join("");
    groups += group(section.title, rows);
  });
  if (!state.profiles.length) groups += group("基础配置", '<div class="empty-state">未找到可用档位</div>');
  return search + groups;
}
function renderDiagnostics() {
  const rows = actionRow("设备自检", "检查模块文件、执行权限和运行环境", "selftest") +
    actionRow("相机检查", "查看相机 HAL 与配置状态", "check") +
    actionRow("相机配置扫描", "扫描厂商配置、属性与可用键", "scan") +
    actionRow("叠加层", "查看只读分区配置叠加层", "overlay") +
    actionRow("刷新日志", "读取最近的模块运行日志", "refresh-logs") +
    actionRow("导出诊断包", "将诊断信息保存到 Download", "export-logs");
  return group("诊断工具", rows) + outputCard(state.outputTitle, state.output || state.logText);
}
function renderSettings() {
  const settings = state.settings || {};
  const runtime = settingRows.slice(0, 3).map((item) =>
    toggleRow(item[0], item[1], item[2], bool(settings[item[0]]))).join("");
  const write = settingRows.slice(3, 5).map((item) =>
    toggleRow(item[0], item[1], item[2], bool(settings[item[0]]))).join("");
  const risk = selectRow("risk-select", "风险等级", "safe 仅写运行时属性；file 允许修改厂商配置",
    [{ value: "safe", label: "安全" }, { value: "file", label: "文件" }], settings.RISK_LEVEL || "safe");
  const backup = selectRow("backup-select", "备份保留", "回滚所需的原始文件备份",
    [{ value: "3", label: "3 份" }, { value: "5", label: "5 份" }, { value: "10", label: "10 份" }], settings.BACKUP_KEEP || "5");
  const about = preferenceRow("模块版本", "", '<span class="info-value">' + escapeHtml((state.status && state.status.version) || "未知") + '</span>') +
    preferenceRow("设备 ABI", "", '<span class="info-value">' + escapeHtml((state.status && state.status.abi) || "未知") + '</span>');
  return group("运行", runtime) +
    group("写入权限", risk + write, "库文件替换不在 WebUI 中提供开关；需要手动配置 RISK_LEVEL=lib。") +
    group("日志与备份", toggleRow("DEBUG", "调试日志", "记录更详细的执行过程", bool(settings.DEBUG)) + backup) +
    group("维护", actionRow("恢复原始配置", "撤销模块修改并停用模块", "rollback", true)) +
    group("关于", about);
}
function render() {
  headerUpdate();
  navUpdate();
  if (state.page === "overview") pageRoot.innerHTML = renderOverview();
  else if (state.page === "modules") pageRoot.innerHTML = renderModules();
  else if (state.page === "diagnostics") pageRoot.innerHTML = renderDiagnostics();
  else pageRoot.innerHTML = renderSettings();
}
async function refresh() {
  try {
    const results = await Promise.all([api.status(), api.settings(), api.profiles()]);
    if (!results[0].ok || !results[1].ok || !results[2].ok) throw new Error("模块接口返回异常");
    state.status = results[0];
    state.settings = results[1].settings || {};
    state.profiles = results[2].profiles || [];
    if (!state.selectedProfile) state.selectedProfile = state.status.profile || (state.profiles[0] && state.profiles[0].id) || "";
    state.hostError = "";
  } catch (error) {
    state.hostError = error.message || String(error);
    state.outputTitle = "连接状态";
    state.output = state.hostError;
  }
  render();
  if (state.hostError) pageRoot.insertAdjacentHTML("beforeend", outputCard("WebUI 不可用", "请在支持 KernelSU WebUI 的管理器中打开模块页面。"));
}
async function runAction(name, ...args) {
  if (state.busy) return;
  state.busy = true;
  try {
    const result = await api.action(name, ...args);
    state.outputTitle = "执行结果";
    state.output = result.output || (result.ok ? "完成" : "执行失败");
    if (!result.ok) throw new Error(state.output);
    notify("已完成");
    if (name === "refresh-logs" || name === "logs") {
      const log = await api.logs();
      state.logText = log.log || "";
      state.outputTitle = "模块日志";
      state.output = state.logText;
    }
    await refresh();
    if (state.page === "diagnostics") render();
  } catch (error) {
    state.outputTitle = "执行失败";
    state.output = error.message || String(error);
    notify("操作失败");
    render();
  } finally {
    state.busy = false;
  }
}
async function saveSetting(key, value, apply = false) {
  const oldValue = state.settings ? state.settings[key] : undefined;
  try {
    const result = await api.action("set", key, String(value));
    if (!result.ok) throw new Error(result.output || "设置保存失败");
    if (apply) {
      const applied = await api.action("apply", currentProfile());
      if (!applied.ok) {
        await api.action("set", key, String(bool(oldValue)));
        throw new Error(applied.output || "应用设置失败，已恢复原值");
      }
    }
    notify("设置已保存");
    await refresh();
  } catch (error) {
    notify(error.message || "设置失败");
    await refresh();
  }
}
document.addEventListener("click", async (event) => {
  const nav = event.target.closest("[data-page]");
  if (nav) {
    state.page = nav.dataset.page;
    if (state.page === "diagnostics") {
      try {
        const data = await api.logs();
        state.logText = data.log || "";
      } catch (_) {}
    }
    render();
    return;
  }
  const toggle = event.target.closest("[data-toggle]");
  if (toggle) {
    const key = toggle.dataset.toggle;
    const next = toggle.getAttribute("aria-checked") !== "true";
    await saveSetting(key, next, toggle.dataset.apply === "true");
    return;
  }
  const action = event.target.closest("[data-action]");
  if (!action) return;
  const name = action.dataset.action;
  if (name === "open-logs") {
    state.page = "diagnostics";
    try {
      const data = await api.logs();
      state.logText = data.log || "";
      state.output = state.logText;
      state.outputTitle = "模块日志";
    } catch (error) {
      state.output = error.message || String(error);
    }
    render();
  } else if (name === "apply-profile") {
    await runAction("apply", currentProfile());
  } else if (name === "refresh-logs") {
    try {
      const data = await api.logs();
      state.logText = data.log || "";
      state.output = state.logText;
      state.outputTitle = "模块日志";
      render();
    } catch (error) {
      notify(error.message || "读取失败");
    }
  } else if (name === "rollback") {
    if (window.confirm("将恢复已备份的原始配置，并停用模块。继续吗？")) await runAction("rollback");
  } else if (name === "disable") {
    if (window.confirm("停用模块并撤销已应用的修改？")) await runAction("disable");
  } else {
    await runAction(name);
  }
});
document.addEventListener("change", async (event) => {
  if (event.target.id === "profile-select") {
    state.selectedProfile = event.target.value;
    return;
  }
  if (event.target.id === "risk-select") {
    await saveSetting("RISK_LEVEL", event.target.value, true);
    return;
  }
  if (event.target.id === "backup-select") await saveSetting("BACKUP_KEEP", event.target.value, false);
});
document.addEventListener("input", (event) => {
  if (event.target.id !== "module-search") return;
  state.search = event.target.value.toLowerCase();
  document.querySelectorAll("[data-search]").forEach((row) => {
    row.hidden = !row.dataset.search.includes(state.search);
  });
});
refresh();