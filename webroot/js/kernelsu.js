import { exec as ksuExec, toast as ksuToast } from "kernelsu";

export async function exec(command, options = {}) {
  const result = await ksuExec(command, options);
  return {
    errno: Number(result.errno || 0),
    stdout: String(result.stdout || ""),
    stderr: String(result.stderr || "")
  };
}

export function toast(message) {
  ksuToast(String(message));
}