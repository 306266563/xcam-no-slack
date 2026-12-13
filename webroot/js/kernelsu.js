let callbackId = 0;
export function exec(command, options = {}) {
  const bridge = window.ksu;
  if (!bridge || typeof bridge.exec !== "function") {
    return Promise.reject(new Error("当前管理器没有提供 KernelSU WebUI 接口"));
  }
  return new Promise((resolve, reject) => {
    const name = "xcam_exec_" + Date.now() + "_" + callbackId++;
    window[name] = (errno, stdout, stderr) => {
      delete window[name];
      resolve({ errno: Number(errno), stdout: String(stdout || ""), stderr: String(stderr || "") });
    };
    try {
      bridge.exec(command, JSON.stringify(options), name);
    } catch (error) {
      delete window[name];
      reject(error);
    }
  });
}
export function toast(message) {
  if (window.ksu && typeof window.ksu.toast === "function") window.ksu.toast(String(message));
}