import { exec, toast } from "./kernelsu.js";
const moduleDir = "/data/adb/modules/xcam_no_slack";
const executable = moduleDir + "/system/bin/xcamweb";
function quote(value) {
  return "'" + String(value).replace(/'/g, "'\\''") + "'";
}
async function request(command, args = []) {
  const parts = [
    "MODDIR=" + quote(moduleDir),
    "sh",
    quote(executable),
    "ui",
    quote(command),
    ...args.map(quote)
  ];
  const result = await exec(parts.join(" "));
  if (result.errno !== 0) throw new Error(result.stderr || result.stdout || "命令执行失败");
  try {
    return JSON.parse(result.stdout);
  } catch (error) {
    throw new Error("模块返回的数据格式不正确：" + (result.stdout || result.stderr));
  }
}
export const api = {
  status: () => request("status"),
  settings: () => request("settings"),
  profiles: () => request("profiles"),
  logs: () => request("logs"),
  action: (name, ...args) => request("action", [name, ...args])
};
export function showToast(message) {
  toast(message);
}