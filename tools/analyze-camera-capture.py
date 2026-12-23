#!/usr/bin/env python3
"""把一次真机拍照采集整理为可比较的 HAL 时间序列与成片时间线。

输入目录包含 live/hal-*.txt（dumpsys media.camera 快照）和
live/logcat-raw.log（threadtime 日志）。原始数据可能含设备标识，只读本地；
输出 TSV 只保留相机状态、流帧数、耗时与文件名，不含传感器 fuseID。
"""
from __future__ import annotations

import argparse
import csv
import re
from pathlib import Path


def parse_time(name: str) -> str:
    m = re.search(r"hal-\d{8}-(\d{2})(\d{2})(\d{2})-(\d{3})-", name)
    return f"{m.group(1)}:{m.group(2)}:{m.group(3)}.{m.group(4)}" if m else ""


def metadata(block: str, key: str) -> str:
    m = re.search(
        r"^\s{8}" + re.escape(key) + r" \(([0-9a-f]+)\): [^\n]*\n((?:^\s{10}.*\n)+)",
        block,
        re.M,
    )
    if not m:
        return ""
    return " ".join(x.strip() for x in m.group(2).strip().splitlines()).strip("[] ")


def parse_hal(path: Path) -> dict[str, object] | None:
    text = path.read_text(encoding="utf-8-sig")
    dyn = text.split("== Camera device 1 dynamic info", 1)[0]
    if "Device 0 is open." not in dyn:
        return None
    row: dict[str, object] = {"snapshot": path.name, "time": parse_time(path.name)}
    row["request_id"] = int(re.search(r"Request ID counter: (\d+)", dyn).group(1))
    pkg = re.search(r"Client package: ([^\n]+)", dyn)
    row["package"] = pkg.group(1).strip() if pkg else ""
    for sm in re.finditer(
        r"^    Stream\[(\d+)\]: Output\n(.*?)(?=^    Stream\[|^    Camera3 Buffer|^    In-flight)",
        dyn,
        re.M | re.S,
    ):
        body = sm.group(2)
        fp = re.search(r"Frames produced: (\d+), last timestamp: (\d+) ns", body)
        dims = re.search(r"Dims: ([^,]+), format ([^,]+), dataspace ([^\n]+)", body)
        idx = sm.group(1)
        row[f"s{idx}_frames"] = int(fp.group(1))
        row[f"s{idx}_last_ns"] = int(fp.group(2))
        row[f"s{idx}_dims"] = dims.group(1)
        row[f"s{idx}_format"] = dims.group(2)
    inflight = re.search(r"In-flight requests:\n(.*?)ProcessCaptureRequest", dyn, re.S)
    frames = re.findall(r"Frame (\d+) \|.*?metadata arrived: (\w+), buffers left: (\d+)", inflight.group(1)) if inflight else []
    row["inflight_count"] = len(frames)
    row["inflight_frames"] = ",".join(x[0] for x in frames)
    row["inflight_buffers_left"] = ",".join(x[2] for x in frames)
    latest = dyn.split("Latest received frame:", 1)[1].split("Device dump:", 1)[0] if "Latest received frame:" in dyn else ""
    for key, tag in [
        ("android.control.captureIntent", "intent"),
        ("android.control.aeState", "ae"),
        ("android.control.afState", "af"),
        ("android.control.awbState", "awb"),
        ("android.sensor.sensitivity", "iso"),
        ("android.sensor.exposureTime", "exposure_ns"),
        ("android.sensor.frameDuration", "frame_duration_ns"),
    ]:
        row[tag] = metadata(latest, key)
    return row


def parse_log(path: Path) -> list[dict[str, object]]:
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    times = lambda line: line[6:18]
    presses = [(times(l), l) for l in lines if "CAM_MiCamera2: takePicture CaptureModule" in l]
    starts = [(times(l), l) for l in lines if "onCaptureStarted: timestamp" in l and "savePath" in l]
    lags = [(times(l), int(re.search(r"shutterLag = (\d+)ms", l).group(1))) for l in lines if "shutterLag =" in l]
    finishes = [(times(l), l) for l in lines if "onPictureTakenFinished: succeed" in l]
    durations = [(times(l), int(re.search(r"jpegCallback finished\) = (\d+)ms", l).group(1))) for l in lines if "jpegCallback finished)" in l]
    rows: list[dict[str, object]] = []
    for i, (press, _) in enumerate(presses):
        end = presses[i + 1][0] if i + 1 < len(presses) else "99:99:99.999"
        def between(items):
            return [(t, v) for t, v in items if press <= t < end]
        finish = between(finishes)
        start = between(starts)
        lag = between(lags)
        dur = between(durations)
        if not (finish and start):
            raise ValueError(f"第 {i + 1} 张缺少开始或完成事件: {press}")
        line = start[0][1]
        ts = re.search(r"timestamp = (\d+)", line).group(1)
        save_path = re.search(r"savePath = ([^,]+)", line).group(1)
        fusion = re.search(r"fusionType = (FusionType\([^)]*\))", line)
        rows.append(
            {
                "shot": i + 1,
                "press_time": press,
                "first_frame_time": start[0][0],
                "jpeg_done_time": finish[0][0],
                "press_to_jpeg_ms": dur[0][1] if dur else "",
                "shutter_lag_ms": lag[0][1] if lag else "",
                "capture_timestamp_ns": ts,
                "file": Path(save_path).name,
                "fusion": fusion.group(1) if fusion else "",
            }
        )
    return rows


def write_tsv(path: Path, rows: list[dict[str, object]], fields: list[str]) -> None:
    with path.open("w", encoding="utf-8", newline="") as fh:
        writer = csv.DictWriter(fh, fieldnames=fields, delimiter="\t", extrasaction="ignore")
        writer.writeheader()
        writer.writerows(rows)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("capture_dir", type=Path)
    args = ap.parse_args()
    live = args.capture_dir / "live"
    hal = [r for p in sorted(live.glob("hal-*.txt")) if (r := parse_hal(p))]
    if not hal:
        raise SystemExit("未找到活动的 HAL 快照")
    hal_fields = ["snapshot", "time", "request_id", "package", "inflight_count", "inflight_frames", "inflight_buffers_left"]
    for i in range(6):
        hal_fields += [f"s{i}_frames", f"s{i}_last_ns", f"s{i}_dims", f"s{i}_format"]
    hal_fields += ["intent", "ae", "af", "awb", "iso", "exposure_ns", "frame_duration_ns"]
    write_tsv(args.capture_dir / "hal-timeseries.tsv", hal, hal_fields)
    photos = parse_log(live / "logcat-raw.log")
    write_tsv(args.capture_dir / "photo-timeline.tsv", photos, list(photos[0]))
    print(f"HAL 活动快照 {len(hal)} 张: {hal[0]['time']} .. {hal[-1]['time']}; 成片 {len(photos)} 张")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
