#!/usr/bin/env python3
"""把真机拍照采集整理为可比较的 HAL 时间序列、成片时间线和摘要。

输入是离线采集目录，不连接设备：
  - 旧布局：live/logcat-raw.log + live/hal-YYYYMMDD-HHMMSS-mmm-NNN.txt
  - 新布局：logcat-raw.log + hal/hal-<epoch_ms>-<seq>.txt

输出默认写到 <采集目录>/analysis/，也可以使用 --out。原始文件只读；TSV
只保留相机状态、流计数、耗时、文件名和白名单设备属性，不复制完整日志。
"""
from __future__ import annotations

import argparse
import csv
import json
import re
import statistics
import sys
from collections import Counter, defaultdict
from datetime import datetime
from pathlib import Path
from typing import Any, Iterable


SCHEMA_VERSION = 2

METADATA = [
    ("android.control.captureIntent", "intent"),
    ("android.control.aeState", "ae"),
    ("android.control.afState", "af"),
    ("android.control.awbState", "awb"),
    ("android.sensor.sensitivity", "iso"),
    ("android.sensor.exposureTime", "exposure_ns"),
    ("android.sensor.frameDuration", "frame_duration_ns"),
    ("android.lens.aperture", "aperture"),
    ("android.lens.focalLength", "focal_length"),
    ("android.jpeg.orientation", "orientation"),
]

STREAM_FIELDS = [
    "consumer",
    "dims",
    "format",
    "dataspace",
    "usage",
    "max_hal_buffers",
    "frames",
    "last_ns",
]

PHOTO_FIELDS = [
    "shot",
    "file",
    "dialect",
    "app_camera_id",
    "trigger_mode",
    "down_time_ms",
    "press_epoch_ms",
    "press_time",
    "capture_start_time",
    "capture_timestamp_ns",
    "frame_number",
    "jpeg_done_time",
    "onShutter_logged_time",
    "reported_logged_time",
    "press_to_start_log_ms",
    "start_to_finish_log_ms",
    "press_to_finish_log_ms",
    "reported_shutter_lag_ms",
    "reported_tail_ms",
    "reported_click_to_jpeg_ms",
    "reported_minus_log_ms",
    "fusion",
    "hal_camera_ids",
    "hal_evidence",
    "hal_window_ids",
    "hal_before_ids",
    "hal_after_ids",
    "hal_nearest_ids",
    "hal_nearest_delta_ms",
]

METRIC_KEYS = [
    "press_to_start_log_ms",
    "start_to_finish_log_ms",
    "press_to_finish_log_ms",
    "reported_shutter_lag_ms",
    "reported_tail_ms",
    "reported_click_to_jpeg_ms",
    "reported_minus_log_ms",
]

PROPERTY_KEYS = [
    "ro.product.device",
    "ro.product.model",
    "ro.board.platform",
    "ro.hardware",
    "ro.build.version.release",
    "ro.build.version.incremental",
    "camera.disable_zsl_mode",
    "persist.camera.module.info",
]

THREADTIME_RE = re.compile(
    r"^(\d\d)-(\d\d) (\d\d:\d\d:\d\d\.\d{3})\s+\d+\s+\d+\s+[VDIWEF]\s+([^:]+): (.*)$"
)
MC_CAPTURE_RE = re.compile(
    r"\[K_PROCESS\]\[CAPTURE-2\]\[([^\]\s]+\.jpg)\] onCaptureStarted:\s*timestamp:\s*(\d+), frameNumber:\s*(\d+)"
)
MC_FINISH_RE = re.compile(r"\[([^\]\s]+\.jpg)\] handleCaptureFinished: -> onPictureTakenFinished")
MC_CLICK_RE = re.compile(r"onShutterButtonClick trigger mode (\d+) downTime: (\d+)")
MC_SHUTTER_RE = re.compile(r"onShutter: shutterLag=(\d+)ms")
MC_TOTAL_RE = re.compile(
    r"mCaptureStartTime\(from onShutterButtonClick start to jpegCallback finished\) = (\d+)ms"
)
MC_FILE_RE = re.compile(r"\[([^\]\s]+\.jpg)\]")
MC_CAMERA_RE = re.compile(r"mCameraId=(\d+)")

ACTIVE_RE = re.compile(r"\(Camera ID: (\d+),")
DEVICE_HEADER_RE = re.compile(r"^== Camera device (\d+) dynamic info: ==\s*$", re.M)
STREAM_RE = re.compile(
    r"^    Stream\[(\d+)\]: Output[ \t]*\n(.*?)(?=^    (?:Stream\[\d+\]: Output|In-flight requests:|"
    r"ProcessCaptureRequest latency histogram:|Camera3 Buffer)|\Z)",
    re.M | re.S,
)
INFLIGHT_RE = re.compile(
    r"^    In-flight requests:\n(.*?)(?=^    (?:ProcessCaptureRequest latency histogram:|Camera3 Buffer)|\Z)",
    re.M | re.S,
)


class CaptureError(ValueError):
    """采集不完整或格式不符合已知方言。"""


def parse_tod_ms(value: str) -> int:
    try:
        h, m, rest = value.split(":")
        s, ms = rest.split(".")
        return ((int(h) * 60 + int(m)) * 60 + int(s)) * 1000 + int(ms)
    except (ValueError, AttributeError) as exc:
        raise CaptureError(f"时间格式不是 HH:MM:SS.mmm: {value!r}") from exc


def fmt_tod_ms(value: int) -> str:
    return f"{value // 3600000:02d}:{(value // 60000) % 60:02d}:{(value // 1000) % 60:02d}.{value % 1000:03d}"


def local_timezone() -> Any:
    return datetime.now().astimezone().tzinfo


def format_epoch_ms(epoch_ms: int, tz: Any) -> str:
    return datetime.fromtimestamp(epoch_ms / 1000, tz=tz).strftime("%H:%M:%S.%f")[:-3]


def snapshot_epoch_ms(name: str, tz: Any) -> int:
    if m := re.match(r"^hal-(\d{13})-", name):
        return int(m.group(1))
    if m := re.match(r"^hal-(\d{8})-(\d{6})-(\d{3})-", name):
        dt = datetime.strptime(m.group(1) + m.group(2), "%Y%m%d%H%M%S").replace(tzinfo=tz)
        return int(dt.timestamp() * 1000) + int(m.group(3))
    raise CaptureError(f"无法从 HAL 快照文件名解析时间: {name}")


def read_properties(path: Path) -> dict[str, str]:
    props: dict[str, str] = {}
    for lineno, raw in enumerate(path.read_text(encoding="utf-8-sig").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if "=" not in line:
            raise CaptureError(f"{path.name}:{lineno} 不是 KEY=VALUE")
        key, value = line.split("=", 1)
        props[key.strip()] = value.strip()
    return props


def discover_capture(capture_dir: Path) -> tuple[str, Path, Path, list[Path]]:
    if not capture_dir.is_dir():
        raise CaptureError(f"采集目录不存在: {capture_dir}")
    live = capture_dir / "live"
    if (live / "logcat-raw.log").is_file():
        layout, log_path, hal_dir = "legacy-live", live / "logcat-raw.log", live
    elif (capture_dir / "logcat-raw.log").is_file():
        layout, log_path = "flat", capture_dir / "logcat-raw.log"
        hal_dir = capture_dir / "hal" if (capture_dir / "hal").is_dir() else capture_dir
    else:
        raise CaptureError("未找到 logcat-raw.log（支持 <采集>/live/ 或直接放在根目录）")
    snapshots = sorted(
        (
            p
            for p in hal_dir.glob("hal-*.txt")
            if re.match(r"^hal-(?:\d{13}|\d{8}-\d{6}-\d{3})-\d+\.txt$", p.name)
        ),
        key=lambda p: p.name,
    )
    if not snapshots:
        raise CaptureError(f"未找到 HAL 快照: {hal_dir}/hal-*.txt")
    return layout, log_path, hal_dir, snapshots


def metadata(block: str, key: str) -> str:
    pattern = (
        r"^\s{8}"
        + re.escape(key)
        + r" \([0-9a-fA-Fx]+\):[^\n]*\n((?:^\s{10}[^\n]*(?:\n|\Z))+)"
    )
    match = re.search(pattern, block, re.M)
    if not match:
        return ""
    return " ".join(x.strip() for x in match.group(1).strip().splitlines()).strip("[] ")


def parse_hal_snapshot(path: Path, tz: Any) -> dict[str, Any]:
    text = path.read_text(encoding="utf-8-sig", errors="replace").replace("\r\n", "\n").replace("\r", "\n")
    epoch_ms = snapshot_epoch_ms(path.name, tz)
    active_match = re.search(
        r"^Active Camera Clients:[ \t]*\n(.*?)(?=^Allowed user IDs:)", text, re.M | re.S
    )
    if not active_match:
        raise CaptureError(f"{path.name} 缺少 Active Camera Clients 段")
    active_ids = sorted({int(x) for x in ACTIVE_RE.findall(active_match.group(1))})
    snapshot: dict[str, Any] = {
        "snapshot": path.name,
        "epoch_ms": epoch_ms,
        "time": format_epoch_ms(epoch_ms, tz),
        "active_ids": active_ids,
        "rows": [],
    }
    headers = list(DEVICE_HEADER_RE.finditer(text))
    for i, header in enumerate(headers):
        cid = int(header.group(1))
        end = headers[i + 1].start() if i + 1 < len(headers) else len(text)
        body = text[header.end() : end]
        if cid not in active_ids or f"Device {cid} is open." not in body:
            continue
        row: dict[str, Any] = {
            "snapshot": path.name,
            "epoch_ms": epoch_ms,
            "time": snapshot["time"],
            "active_ids": ",".join(str(x) for x in active_ids) or "-",
            "camera_id": cid,
        }
        pkg = re.search(r"Client package: ([^\n]+)", body)
        row["package"] = pkg.group(1).strip() if pkg else ""
        counter = re.search(r"Request ID counter: (\d+)", body)
        row["request_id"] = int(counter.group(1)) if counter else ""
        for stream in STREAM_RE.finditer(body):
            idx, chunk = stream.group(1), stream.group(2)
            prefix = f"s{idx}_"
            m = re.search(r"Consumer name: ([^\n]+)", chunk)
            row[prefix + "consumer"] = m.group(1).strip() if m else ""
            m = re.search(r"Dims: ([^,\n]+), format ([^,\n]+), dataspace ([^\n]+)", chunk)
            row[prefix + "dims"], row[prefix + "format"], row[prefix + "dataspace"] = (
                tuple(x.strip() for x in m.groups()) if m else ("", "", "")
            )
            m = re.search(r"Combined usage: ([^,\n]+), max HAL buffers: (\d+)", chunk)
            row[prefix + "usage"], row[prefix + "max_hal_buffers"] = (
                (m.group(1).strip(), m.group(2)) if m else ("", "")
            )
            m = re.search(r"Frames produced: (\d+)(?:, last timestamp: (\d+) ns)?", chunk)
            row[prefix + "frames"] = int(m.group(1)) if m else ""
            row[prefix + "last_ns"] = int(m.group(2)) if m and m.group(2) else ""
        inflight = INFLIGHT_RE.search(body)
        frames = (
            re.findall(
                r"^\s+Frame (\d+) \|[^\n]*metadata arrived: (\w+), buffers left: (\d+)",
                inflight.group(1),
                re.M,
            )
            if inflight
            else []
        )
        row["inflight_count"] = len(frames)
        row["inflight_frames"] = ",".join(x[0] for x in frames)
        row["inflight_metadata_arrived"] = ",".join(x[1] for x in frames)
        row["inflight_buffers_left"] = ",".join(x[2] for x in frames)
        hist = re.search(r"ProcessCaptureRequest latency histogram: \((\d+)\) samples", body)
        row["request_hist_samples"] = int(hist.group(1)) if hist else ""
        latest = body.split("Latest received frame:", 1)[1].split("Device dump:", 1)[0] if "Latest received frame:" in body else ""
        for key, tag in METADATA:
            row[tag] = metadata(latest, key)
        snapshot["rows"].append(row)
    return snapshot


def detect_dialect(path: Path) -> str:
    with path.open(encoding="utf-8", errors="replace") as fh:
        for raw in fh:
            if MC_CAPTURE_RE.search(raw) or "onShutter: shutterLag=" in raw:
                return "miui-multicam"
            if "CAM_MiCamera2: takePicture CaptureModule" in raw:
                return "miui-savepath"
            if "savePath =" in raw and "onCaptureStarted: timestamp" in raw:
                return "miui-savepath"
    raise CaptureError(f"无法识别日志方言: {path.name}")


def parse_miui_savepath(path: Path) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    presses: list[tuple[str, str]] = []
    starts: list[tuple[str, str]] = []
    finishes: list[tuple[str, str]] = []
    lags: list[tuple[str, int, str]] = []
    durations: list[tuple[str, int, str]] = []
    raw_lines = parsed_lines = 0
    with path.open(encoding="utf-8", errors="replace") as fh:
        for raw in fh:
            raw_lines += 1
            match = THREADTIME_RE.match(raw.rstrip("\r\n"))
            if not match:
                continue
            parsed_lines += 1
            _month, _day, t, tag, msg = match.groups()
            if tag == "CAM_MiCamera2" and "takePicture CaptureModule" in msg:
                presses.append((t, msg))
            if "onCaptureStarted: timestamp" in msg and "savePath" in msg:
                starts.append((t, msg))
            if "shutterLag =" in msg:
                if lag := re.search(r"shutterLag = (\d+)ms", msg):
                    lags.append((t, int(lag.group(1)), msg))
            if "onPictureTakenFinished: succeed" in msg:
                finishes.append((t, msg))
            if "jpegCallback finished)" in msg:
                if duration := re.search(r"jpegCallback finished\) = (\d+)ms", msg):
                    durations.append((t, int(duration.group(1)), msg))
    rows: list[dict[str, Any]] = []
    for i, (press, _msg) in enumerate(presses):
        end = presses[i + 1][0] if i + 1 < len(presses) else "99:99:99.999"

        def between(items: list[Any]) -> list[Any]:
            return [item for item in items if press <= item[0] < end]

        finish = between(finishes)
        start = between(starts)
        lag = between(lags)
        duration = between(durations)
        if not (finish and start):
            raise CaptureError(f"第 {i + 1} 张缺少开始或完成事件: {press}")
        start_line = start[0][1]
        ts = re.search(r"timestamp = (\d+)", start_line)
        save_path = re.search(r"savePath = ([^,\s]+)", start_line)
        if not ts or not save_path:
            raise CaptureError(f"第 {i + 1} 张 onCaptureStarted 缺少 timestamp/savePath")
        fusion = re.search(r"fusionType = (FusionType\([^)]*\))", start_line)
        press_ms = parse_tod_ms(press)
        start_time = start[0][0]
        finish_time = finish[0][0]
        start_ms = parse_tod_ms(start_time)
        finish_ms = parse_tod_ms(finish_time)
        lag_value = lag[0][1] if lag else ""
        reported_value = duration[0][1] if duration else ""
        row: dict[str, Any] = {
            "shot": i + 1,
            "file": Path(save_path.group(1)).name,
            "dialect": "miui-savepath",
            "app_camera_id": "",
            "trigger_mode": "",
            "down_time_ms": "",
            "press_epoch_ms": "",
            "press_time": press,
            "capture_start_time": start_time,
            "capture_timestamp_ns": int(ts.group(1)),
            "frame_number": "",
            "jpeg_done_time": finish_time,
            "onShutter_logged_time": fmt_tod_ms(parse_tod_ms(lag[0][0])) if lag else "",
            "reported_logged_time": fmt_tod_ms(parse_tod_ms(duration[0][0])) if duration else "",
            "press_to_start_log_ms": start_ms - press_ms,
            "start_to_finish_log_ms": finish_ms - start_ms,
            "press_to_finish_log_ms": finish_ms - press_ms,
            "reported_shutter_lag_ms": lag_value,
            "reported_tail_ms": reported_value - lag_value if lag_value != "" and reported_value != "" else "",
            "reported_click_to_jpeg_ms": reported_value,
            "reported_minus_log_ms": reported_value - (finish_ms - press_ms) if reported_value != "" else "",
            "fusion": fusion.group(1) if fusion else "",
        }
        rows.append(row)
    return rows, {
        "raw_lines": raw_lines,
        "parsed_lines": parsed_lines,
        "raw_press_log_lines": len(presses),
        "starts": len(starts),
        "finishes": len(finishes),
        "shutter_lags": len(lags),
        "durations": len(durations),
        "shots": len(rows),
    }


def parse_miui_multicam(path: Path) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    clicks: list[tuple[int, int, int]] = []
    shots: dict[str, dict[str, Any]] = {}
    shutter_logs: list[tuple[int, int]] = []
    durations: list[tuple[int, int]] = []
    app_cameras: dict[str, int] = {}
    mode_counts: Counter[str] = Counter()
    raw_lines = parsed_lines = 0
    with path.open(encoding="utf-8", errors="replace") as fh:
        for raw in fh:
            raw_lines += 1
            match = THREADTIME_RE.match(raw.rstrip("\r\n"))
            if not match:
                continue
            parsed_lines += 1
            _month, _day, time_text, _tag, msg = match.groups()
            t = parse_tod_ms(time_text)
            if click := MC_CLICK_RE.search(msg):
                clicks.append((t, int(click.group(1)), int(click.group(2))))
                mode_counts[click.group(1)] += 1
            if cap := MC_CAPTURE_RE.search(msg):
                shots.setdefault(cap.group(1), {}).update(
                    start=t, timestamp_ns=int(cap.group(2)), frame=int(cap.group(3))
                )
            if finish := MC_FINISH_RE.search(msg):
                shots.setdefault(finish.group(1), {})["finish"] = t
            if shutter := MC_SHUTTER_RE.search(msg):
                shutter_logs.append((t, int(shutter.group(1))))
            if total := MC_TOTAL_RE.search(msg):
                durations.append((t, int(total.group(1))))
            if "submitToList" in msg and "mCameraId=" in msg and (file := MC_FILE_RE.search(msg)) and (cam := MC_CAMERA_RE.search(msg)):
                app_cameras[file.group(1)] = int(cam.group(1))
    rows: list[dict[str, Any]] = []
    last_trigger_t = -1
    for i, (name, data) in enumerate(sorted(shots.items(), key=lambda kv: int(kv[1]["start"])), 1):
        start = int(data["start"])
        if "finish" not in data:
            raise CaptureError(f"{name} 缺少成片完成事件")
        finish = int(data["finish"])
        prior = [c for c in clicks if c[1] == 140 and last_trigger_t < c[0] <= start]
        if not prior:
            prior = [c for c in clicks if c[1] == 10 and c[2] == 0 and last_trigger_t < c[0] <= start]
        if not prior:
            raise CaptureError(f"no trigger before {name}")
        click_t, mode, down = max(prior, key=lambda c: c[0])
        last_trigger_t = click_t
        if not shutter_logs or not durations:
            raise CaptureError(f"缺少 shutterLag 或 jpegCallback finished 日志: {name}")
        lag_log = min(shutter_logs, key=lambda x: abs(x[0] - start))
        duration = min(durations, key=lambda x: abs(x[0] - finish))
        if abs(lag_log[0] - start) > 500 or abs(duration[0] - finish) > 100:
            raise CaptureError(f"未能按时间配对日志事件: {name}")
        total_reported = duration[1]
        shutter_lag = lag_log[1]
        row: dict[str, Any] = {
            "shot": i,
            "file": name,
            "dialect": "miui-multicam",
            "app_camera_id": app_cameras.get(name, ""),
            "trigger_mode": mode,
            "down_time_ms": down,
            "press_epoch_ms": down if mode == 140 else "",
            "press_time": fmt_tod_ms(click_t),
            "capture_start_time": fmt_tod_ms(start),
            "capture_timestamp_ns": data["timestamp_ns"],
            "frame_number": data["frame"],
            "jpeg_done_time": fmt_tod_ms(finish),
            "onShutter_logged_time": fmt_tod_ms(lag_log[0]),
            "reported_logged_time": fmt_tod_ms(duration[0]),
            "press_to_start_log_ms": start - click_t,
            "start_to_finish_log_ms": finish - start,
            "press_to_finish_log_ms": finish - click_t,
            "reported_shutter_lag_ms": shutter_lag,
            "reported_tail_ms": total_reported - shutter_lag,
            "reported_click_to_jpeg_ms": total_reported,
            "reported_minus_log_ms": total_reported - (finish - click_t),
            "fusion": "",
        }
        rows.append(row)
    return rows, {
        "raw_lines": raw_lines,
        "parsed_lines": parsed_lines,
        "raw_click_log_lines": len(clicks),
        "raw_click_modes": dict(sorted(mode_counts.items())),
        "effective_triggers": len(rows),
        "shots": len(shots),
        "durations": len(durations),
        "shutter_lags": len(shutter_logs),
    }


def parse_log(path: Path, dialect: str = "auto") -> tuple[list[dict[str, Any]], dict[str, Any], str]:
    if dialect == "auto":
        dialect = detect_dialect(path)
    if dialect == "miui-savepath":
        rows, meta = parse_miui_savepath(path)
    elif dialect == "miui-multicam":
        rows, meta = parse_miui_multicam(path)
    else:
        raise CaptureError(f"未知日志方言: {dialect}")
    meta = {"dialect": dialect, **meta}
    return rows, meta, dialect


def _ids_label(ids: Iterable[int]) -> str:
    return ",".join(str(x) for x in sorted(ids)) or "-"


def map_hal_to_photos(rows: list[dict[str, Any]], snapshots: list[dict[str, Any]], tz: Any) -> None:
    """仅用时间证据把成片关联到 HAL 活动集合，不按机型或时刻写死。"""
    timeline = sorted((int(s["epoch_ms"]), tuple(sorted(s["active_ids"])), s["snapshot"]) for s in snapshots)
    for row in rows:
        row.update(
            {
                "hal_camera_ids": "",
                "hal_evidence": "unobserved",
                "hal_window_ids": "",
                "hal_before_ids": "",
                "hal_after_ids": "",
                "hal_nearest_ids": "",
                "hal_nearest_delta_ms": "",
            }
        )
        match = re.search(r"IMG_(\d{4})(\d{2})(\d{2})_", str(row["file"]))
        if not match or not timeline:
            continue
        year, month, day = (int(x) for x in match.groups())
        midnight = datetime(year, month, day, tzinfo=tz)
        midnight_ms = int(midnight.timestamp() * 1000)
        start = midnight_ms + parse_tod_ms(row["capture_start_time"])
        finish = midnight_ms + parse_tod_ms(row["jpeg_done_time"])
        midpoint = (start + finish) / 2
        in_window = [x for x in timeline if start <= x[0] <= finish]
        before = [x for x in timeline if x[0] < start]
        after = [x for x in timeline if x[0] > finish]
        nearest = min(timeline, key=lambda x: (abs(x[0] - midpoint), x[0]))
        window_sets: list[tuple[int, ...]] = []
        for _t, ids, _name in in_window:
            if ids not in window_sets:
                window_sets.append(ids)
        row["hal_window_ids"] = "|".join(_ids_label(ids) for ids in window_sets)
        row["hal_before_ids"] = _ids_label(before[-1][1]) if before else ""
        row["hal_after_ids"] = _ids_label(after[0][1]) if after else ""
        row["hal_nearest_ids"] = _ids_label(nearest[1])
        row["hal_nearest_delta_ms"] = int(round(nearest[0] - midpoint))
        if len(window_sets) == 1:
            row["hal_camera_ids"] = _ids_label(window_sets[0])
            row["hal_evidence"] = "window"
        elif len(window_sets) > 1:
            row["hal_evidence"] = "ambiguous"
        elif before and after and before[-1][1] == after[0][1]:
            row["hal_camera_ids"] = _ids_label(before[-1][1])
            row["hal_evidence"] = "bracketed"
        else:
            row["hal_camera_ids"] = _ids_label(nearest[1])
            row["hal_evidence"] = "nearest"


def stats(values: list[float | int]) -> dict[str, Any]:
    return {
        "n": len(values),
        "mean": round(statistics.mean(values), 2),
        "median": round(statistics.median(values), 2),
        "min": min(values),
        "max": max(values),
        "stdev": round(statistics.stdev(values), 2) if len(values) > 1 else 0,
    }


def write_tsv(path: Path, rows: list[dict[str, Any]], fields: list[str]) -> None:
    with path.open("w", encoding="utf-8", newline="") as fh:
        writer = csv.DictWriter(
            fh, fieldnames=fields, delimiter="\t", extrasaction="ignore", lineterminator="\n"
        )
        writer.writeheader()
        writer.writerows(rows)


def build_hal_summary(hal_rows: list[dict[str, Any]]) -> dict[str, Any]:
    by_camera: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for row in hal_rows:
        by_camera[str(row["camera_id"])].append(row)
    summary: dict[str, Any] = {}
    for cid, grouped in sorted(by_camera.items(), key=lambda pair: int(pair[0])):
        first = grouped[0]
        stream_indices = sorted(
            {
                int(key[1:].split("_", 1)[0])
                for row in grouped
                for key in row
                if key.startswith("s") and "_" in key and key[1:].split("_", 1)[0].isdigit()
            }
        )
        streams: dict[str, Any] = {}
        for idx in stream_indices:
            prefix = f"s{idx}_"
            frames = [row[prefix + "frames"] for row in grouped if row.get(prefix + "frames", "") != ""]
            streams[f"s{idx}"] = {
                "consumer": first.get(prefix + "consumer", ""),
                "dims": first.get(prefix + "dims", ""),
                "format": first.get(prefix + "format", ""),
                "dataspace": first.get(prefix + "dataspace", ""),
                "usage": first.get(prefix + "usage", ""),
                "max_hal_buffers": first.get(prefix + "max_hal_buffers", ""),
                "frames_first_last": [frames[0], frames[-1]] if frames else [],
            }
        requests = [row["request_id"] for row in grouped if isinstance(row.get("request_id"), int)]
        hist = [row["request_hist_samples"] for row in grouped if isinstance(row.get("request_hist_samples"), int)]
        meta: dict[str, Counter[str]] = defaultdict(Counter)
        for row in grouped:
            for _key, tag in METADATA:
                if row.get(tag, "") != "":
                    meta[tag][str(row[tag])] += 1
        summary[cid] = {
            "device_snapshot_rows": len(grouped),
            "active_snapshots": len({row["snapshot"] for row in grouped}),
            "first": grouped[0]["time"],
            "last": grouped[-1]["time"],
            "request_counter_min": min(requests) if requests else None,
            "request_counter_max": max(requests) if requests else None,
            "request_counter_values": requests,
            "inflight_distribution": dict(sorted(Counter(str(row["inflight_count"]) for row in grouped).items())),
            "hist_samples_min_max": [min(hist), max(hist)] if hist else [],
            "streams": streams,
            "metadata_values": {tag: dict(counter.most_common(8)) for tag, counter in sorted(meta.items())},
        }
    return summary


def analyze_capture(
    capture_dir: Path,
    out_dir: Path | None = None,
    dialect: str = "auto",
    properties_path: Path | None = None,
    tz: Any = None,
    device_label: str | None = None,
) -> dict[str, Any]:
    tz = tz or local_timezone()
    capture_dir = Path(capture_dir)
    layout, log_path, hal_dir, snapshot_paths = discover_capture(capture_dir)
    rows, log_meta, detected_dialect = parse_log(log_path, dialect)
    snapshots = [parse_hal_snapshot(path, tz) for path in snapshot_paths]
    snapshots.sort(key=lambda s: (s["epoch_ms"], s["snapshot"]))
    hal_rows = [row for snapshot in snapshots for row in snapshot["rows"]]
    if not rows:
        raise CaptureError("日志中未解析出任何成片")
    if not hal_rows:
        raise CaptureError("未找到活动的 HAL 快照")
    map_hal_to_photos(rows, snapshots, tz)

    properties: dict[str, str] = {}
    if properties_path:
        properties = read_properties(properties_path)
    if device_label:
        device = device_label
    elif properties.get("ro.product.model"):
        model = properties["ro.product.model"]
        code = properties.get("ro.product.device", "")
        device = f"{model} ({code})" if code and code.lower() not in model.lower() else model
    else:
        device = capture_dir.name

    metrics = {
        key: stats([row[key] for row in rows if isinstance(row.get(key), (int, float)) and not isinstance(row.get(key), bool)])
        for key in METRIC_KEYS
    }
    max_stream = max(
        [
            int(key[1:].split("_", 1)[0])
            for row in hal_rows
            for key in row
            if key.startswith("s") and "_" in key and key[1:].split("_", 1)[0].isdigit()
        ]
        or [-1]
    )
    hal_fields = ["snapshot", "epoch_ms", "time", "active_ids", "camera_id", "package", "request_id"]
    for idx in range(max_stream + 1):
        hal_fields += [f"s{idx}_{suffix}" for suffix in STREAM_FIELDS]
    hal_fields += [
        "inflight_count",
        "inflight_frames",
        "inflight_metadata_arrived",
        "inflight_buffers_left",
        "request_hist_samples",
    ] + [tag for _key, tag in METADATA]

    summary: dict[str, Any] = {
        "schema_version": SCHEMA_VERSION,
        "device": device,
        "properties": {key: properties[key] for key in PROPERTY_KEYS if key in properties},
        "inputs": {"layout": layout, "log_file": log_path.name, "hal_dir": hal_dir.name},
        "dialect": detected_dialect,
        "raw": {
            "snapshot_files": len(snapshots),
            "active_snapshot_files": len({row["snapshot"] for row in hal_rows}),
            "active_device_snapshot_rows": len(hal_rows),
        },
        "log_counts": log_meta,
        "photos": rows,
        "metrics_ms": metrics,
        "app_camera_id_photo_counts": dict(
            Counter(str(row["app_camera_id"]) if row["app_camera_id"] != "" else "-" for row in rows)
        ),
        "hal_pairs_photo_counts": dict(Counter(row["hal_camera_ids"] or "?" for row in rows)),
        "hal_evidence_photo_counts": dict(Counter(row["hal_evidence"] for row in rows)),
        "hal": build_hal_summary(hal_rows),
    }
    out_dir = Path(out_dir) if out_dir else capture_dir / "analysis"
    out_dir.mkdir(parents=True, exist_ok=True)
    write_tsv(out_dir / "photo-timeline.tsv", rows, PHOTO_FIELDS)
    write_tsv(out_dir / "hal-time-series.tsv", hal_rows, hal_fields)
    with (out_dir / "summary.json").open("w", encoding="utf-8", newline="\n") as fh:
        json.dump(summary, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    return summary


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="离线分析 xcam 真机拍照采集（logcat + HAL 快照）")
    parser.add_argument("capture_dir", type=Path, help="采集目录（含 live/ 或根级 logcat-raw.log）")
    parser.add_argument("--out", type=Path, help="输出目录；默认 <capture_dir>/analysis")
    parser.add_argument(
        "--dialect",
        choices=["auto", "miui-savepath", "miui-multicam"],
        default="auto",
        help="日志方言；默认自动检测",
    )
    parser.add_argument("--properties", type=Path, help="脱敏 KEY=VALUE 属性夹具；只把白名单键写入摘要")
    parser.add_argument("--device-label", help="摘要中的设备标签；默认取属性型号或采集目录名")
    args = parser.parse_args(argv)
    try:
        summary = analyze_capture(
            args.capture_dir,
            args.out,
            args.dialect,
            args.properties,
            device_label=args.device_label,
        )
    except CaptureError as exc:
        print(f"分析失败: {exc}", file=sys.stderr)
        return 2
    brief = {
        "device": summary["device"],
        "dialect": summary["dialect"],
        "raw": summary["raw"],
        "log_counts": summary["log_counts"],
        "metrics_ms": summary["metrics_ms"],
        "app_camera_id_photo_counts": summary["app_camera_id_photo_counts"],
        "hal_pairs_photo_counts": summary["hal_pairs_photo_counts"],
        "hal_evidence_photo_counts": summary["hal_evidence_photo_counts"],
    }
    print(json.dumps(brief, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
