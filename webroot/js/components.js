export function escapeHtml(value) {
  return String(value ?? "").replace(/[&<>"']/g, (char) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
  })[char]);
}
export function group(title, content, note = "") {
  return '<section class="section"><div class="section-label">' + escapeHtml(title) +
    '</div><div class="group-card">' + content +
    (note ? '<div class="setting-note">' + escapeHtml(note) + '</div>' : "") +
    '</div></section>';
}
export function preferenceRow(title, summary, trailing = "", options = {}) {
  const cls = options.action ? "pref-row action-row" : "pref-row";
  const attr = options.action ? ' data-action="' + escapeHtml(options.action) + '"' : "";
  return '<div class="' + cls + '"' + attr + '><div class="pref-main"><div class="pref-title">' +
    escapeHtml(title) + '</div>' +
    (summary ? '<div class="pref-summary">' + escapeHtml(summary) + '</div>' : "") +
    '</div><div class="pref-trailing">' + trailing +
    (options.chevron ? '<span class="chevron" aria-hidden="true">›</span>' : "") +
    '</div></div>';
}
export function toggleRow(key, title, summary, checked) {
  return '<div class="pref-row"><div class="pref-main"><div class="pref-title">' +
    escapeHtml(title) + '</div><div class="pref-summary">' + escapeHtml(summary) +
    '</div></div><button class="switch" type="button" role="switch" aria-checked="' +
    (checked ? "true" : "false") + '" data-toggle="' + escapeHtml(key) +
    '" data-apply="false" aria-label="' + escapeHtml(title) + '"></button></div>';
}
export function selectRow(id, title, summary, options, selected) {
  const optionHtml = options.map((option) => '<option value="' + escapeHtml(option.value) + '"' +
    (String(option.value) === String(selected) ? " selected" : "") + '>' +
    escapeHtml(option.label) + '</option>').join("");
  return '<div class="pref-row"><div class="pref-main"><div class="pref-title">' +
    escapeHtml(title) + '</div>' + (summary ? '<div class="pref-summary">' +
    escapeHtml(summary) + '</div>' : "") + '</div><div class="pref-trailing">' +
    '<select class="value-select" id="' + escapeHtml(id) + '">' + optionHtml +
    '</select></div></div>';
}
export function actionRow(title, summary, action, danger = false) {
  return '<button class="pref-row action-row" type="button" data-action="' +
    escapeHtml(action) + '"><span class="pref-main"><span class="pref-title">' +
    escapeHtml(title) + '</span>' + (summary ? '<span class="pref-summary">' +
    escapeHtml(summary) + '</span>' : "") + '</span><span class="' +
    (danger ? "danger-trailing" : "chevron") + '">›</span></button>';
}
export function outputCard(title, text) {
  return '<div class="output-card"><div class="output-heading">' + escapeHtml(title) +
    '</div><pre class="output-text">' + escapeHtml(text || "暂无内容") + '</pre></div>';
}