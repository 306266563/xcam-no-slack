#!/usr/bin/env python3
"""离线采集分析器的合成单测与两套真机采集回归。"""
from __future__ import annotations

import csv
import importlib.util
import json
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
TOOL = ROOT / "tools" / "analyze-camera-capture.py"
SPEC = importlib.util.spec_from_file_location("capture_analyzer", TOOL)
analyzer = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(analyzer)

RAW_XAGA = ROOT / "tmp" / "device-xaga-20261223"
RAW_POLARIS = ROOT / "tmp" / "device-polaris-20261223" / "ondevice-run1"


def log_line(time_text: str, message: str, tag: str = "TEST_TAG") -> str:
    return f"12-23 {time_text} 10205 10757 I {tag}: {message}\n"


def epoch_ms(hour: int, minute: int, second: int, ms: int = 0) -> int:
    dt = datetime(2026, 12, 23, hour, minute, second, ms * 1000, tzinfo=timezone.utc)
    return int(dt.timestamp() * 1000)


def hal_text(active: list[int], open_devices: list[int], streams: dict[int, int] | None = None) -> str:
    lines = ["Active Camera Clients:"]
    lines += [f"  (Camera ID: {cid}, Cost: 1)" for cid in active]
    lines += ["Allowed user IDs: 0", ""]
    streams = streams or {}
    for cid in [0, 2, 5, 1]:
        lines.append(f"== Camera device {cid} dynamic info: ==")
        if cid not in open_devices:
            lines.append(f"  Device {cid} is closed.")
            continue
        lines += [
            f"  Device {cid} is open. Client instance dump:",
            "    Client package: com.example.camera",
            f"    Request ID counter: {cid + 5}",
            "    Stream[0]: Output",
            f"      Consumer name: Surface-{cid}",
            "      Dims: 1920 x 1080, format 0x23, dataspace 0x8c20000",
            "      Combined usage: 0x20033, max HAL buffers: 8",
            f"      Frames produced: {streams.get(cid, 1)}, last timestamp: 123456789 ns",
            "    Stream[3]: Output",
            "      Consumer name: ImageReader-B",
            "      Dims: 4000 x 3000, format 0x23, dataspace 0x8c20000",
            "      Combined usage: 0x20033, max HAL buffers: 4",
            "      Frames produced: 1",
            "    In-flight requests:",
            "      Frame 9 |  Timestamp: 123, metadata arrived: true, buffers left: 1",
            "      Frame 10 |  Timestamp: 0, metadata arrived: false, buffers left: 2",
            "    ProcessCaptureRequest latency histogram: (2) samples",
            "    Latest received frame:",
            "        android.control.captureIntent (1000d): byte[1]",
            "          [STILL_CAPTURE]",
            "        android.sensor.sensitivity (10010): int[3]",
            "          [100, 200, 0]",
            "    Device dump:",
            "",
        ]
    return "\n".join(lines)


def savepath_text() -> str:
    return "".join(
        [
            log_line(
                "10:00:00.000",
                "takePicture CaptureModule@1: mid = 1, cid = 0, created = true",
                "CAM_MiCamera2",
            ),
            log_line(
                "10:00:00.100",
                "onCaptureStarted: timestamp = 111, savePath = /storage/emulated/0/DCIM/Camera/IMG_20261223_100000.jpg, "
                "fusionType = FusionType(type: 0, algo: 0, mcnt: 0, scnt: 0)",
                "CAM_PostProcessor",
            ),
            log_line("10:00:00.200", "shutterLag = 120ms", "CAM_PostProcessor"),
            log_line("10:00:00.500", "onPictureTakenFinished: succeed", "CAM_PostProcessor"),
            log_line("10:00:00.700", "jpegCallback finished) = 600ms", "CAM_PostProcessor"),
            log_line(
                "10:00:01.000",
                "takePicture CaptureModule@2: mid = 2, cid = 0, created = true",
                "CAM_MiCamera2",
            ),
            log_line(
                "10:00:01.200",
                "onCaptureStarted: timestamp = 222, savePath = /storage/emulated/0/DCIM/Camera/IMG_20261223_100001.jpg, "
                "fusionType = FusionType(type: 1, algo: 0, mcnt: 0, scnt: 0)",
                "CAM_PostProcessor",
            ),
            log_line("10:00:01.250", "shutterLag = 50ms", "CAM_PostProcessor"),
            log_line("10:00:01.600", "onPictureTakenFinished: succeed", "CAM_PostProcessor"),
            log_line("10:00:01.800", "jpegCallback finished) = 700ms", "CAM_PostProcessor"),
        ]
    )


def multicam_text() -> str:
    lines: list[str] = []

    def click(t: str, mode: int, down: int) -> None:
        lines.append(log_line(t, f"onShutterButtonClick trigger mode {mode} downTime: {down}", "MCAM_ImageActionImpl"))

    def shot(file: str, start: str, finish: str, ts: int, frame: int, lag: int, total: int, camera: int, camera_line: str) -> None:
        lines.append(log_line(start, f"[K_PROCESS][CAPTURE-2][{file}] onCaptureStarted:timestamp: {ts}, frameNumber: {frame}, mCaptureFinishCallbackState: 0"))
        h, m, rest = start.split(":")
        s, ms = rest.split(".")
        lag_ms = (int(ms) + 10) % 1000
        lag_s = int(s) + (10 + int(ms)) // 1000
        lines.append(log_line(f"{h}:{m}:{lag_s:02d}.{lag_ms:03d}", f"onShutter: shutterLag={lag}ms"))
        lines.append(log_line(finish, f"[K_PROCESS][CAPTURE-4][{file}] handleCaptureFinished: -> onPictureTakenFinished(shot2shot)"))
        fh, fm, frest = finish.split(":")
        fs, fms = frest.split(".")
        total_ms = (int(fms) + 10) % 1000
        total_s = int(fs) + (10 + int(fms)) // 1000
        total_time = f"{fh}:{fm}:{total_s:02d}.{total_ms:03d}"
        lines.append(log_line(total_time, f"[P_PERFORM]: mCaptureStartTime(from onShutterButtonClick start to jpegCallback finished) = {total}ms"))
        lines.append(log_line(total_time, f"[{file}] submitToList: size > 1, mCameraId={camera}, mMetadata='imageName|{file}'"))

    click("10:00:00.000", 140, 1000)
    click("10:00:00.010", 10, 1000)
    shot("IMG_20261223_100000.jpg", "10:00:00.300", "10:00:00.800", 111, 1, 250, 750, 0, "10:00:00.000")
    click("10:00:02.000", 10, 0)
    shot("IMG_20261223_100002.jpg", "10:00:02.200", "10:00:02.700", 222, 2, 200, 500, 2, "10:00:02.000")
    click("10:00:04.000", 140, 4000)
    click("10:00:04.010", 10, 4000)
    shot("IMG_20261223_100004.jpg", "10:00:04.300", "10:00:04.800", 333, 3, 300, 800, 0, "10:00:04.000")
    return "".join(lines)


class FixtureAndParserTests(unittest.TestCase):
    def test_sanitized_property_fixtures_are_readable(self) -> None:
        xaga = analyzer.read_properties(ROOT / "test" / "fixtures" / "device-xaga.properties")
        polaris = analyzer.read_properties(ROOT / "test" / "fixtures" / "device-polaris.properties")
        self.assertEqual(len(xaga), 51)
        self.assertEqual(len(polaris), 80)
        self.assertEqual((xaga["ro.product.device"], xaga["ro.product.model"]), ("xaga", "22041216C"))
        self.assertEqual((xaga["ro.hardware"], xaga["ro.build.version.release"]), ("mt6895", "14"))
        self.assertEqual(xaga["camera.disable_zsl_mode"], "1")
        self.assertEqual(polaris["ro.product.device"], "polaris")
        self.assertEqual(polaris["ro.board.platform"], "sdm845")
        self.assertEqual(polaris["camera.disable_zsl_mode"], "true")
        self.assertIn("Sony_imx363_I", polaris["persist.camera.module.info"])
        self.assertTrue(set(analyzer.PROPERTY_KEYS).issuperset({"ro.product.device", "ro.product.model"}))

    def test_hal_dynamic_active_devices_streams_and_inflight(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            p = root / "hal-20261223-100000-250-001.txt"
            p.write_text(hal_text([5, 2, 5], [2, 5], {2: 3, 5: 2}), encoding="utf-8")
            snap = analyzer.parse_hal_snapshot(p, timezone.utc)
            self.assertEqual(snap["active_ids"], [2, 5])
            self.assertEqual(snap["time"], "10:00:00.250")
            self.assertEqual([row["camera_id"] for row in snap["rows"]], [2, 5])
            self.assertNotIn(1, [row["camera_id"] for row in snap["rows"]])
            row = snap["rows"][0]
            self.assertEqual((row["package"], row["request_id"]), ("com.example.camera", 7))
            self.assertEqual(row["s0_consumer"], "Surface-2")
            self.assertEqual((row["s0_frames"], row["s0_last_ns"]), (3, 123456789))
            self.assertEqual(row["s0_dims"], "1920 x 1080")
            self.assertEqual((row["s0_max_hal_buffers"], row["s0_dataspace"]), ("8", "0x8c20000"))
            self.assertEqual(row["s3_frames"], 1)
            self.assertEqual(row["s3_last_ns"], "")
            self.assertEqual(row["inflight_count"], 2)
            self.assertEqual((row["inflight_frames"], row["inflight_buffers_left"]), ("9,10", "1,2"))
            self.assertEqual(row["inflight_metadata_arrived"], "true,false")
            self.assertEqual(row["request_hist_samples"], 2)
            self.assertEqual((row["intent"], row["iso"]), ("STILL_CAPTURE", "100, 200, 0"))
            self.assertEqual(row["orientation"], "")
            summary = analyzer.build_hal_summary(snap["rows"])
            self.assertEqual(set(summary), {"2", "5"})
            self.assertEqual(set(summary["2"]["streams"]), {"s0", "s3"})
            self.assertEqual(summary["2"]["streams"]["s0"]["frames_first_last"], [3, 3])
            self.assertEqual(summary["2"]["inflight_distribution"], {"2": 1})

            idle = root / "hal-20261223-100001-000-002.txt"
            idle.write_text(hal_text([], [], {}), encoding="utf-8")
            self.assertEqual(analyzer.parse_hal_snapshot(idle, timezone.utc)["rows"], [])

    def test_epoch_and_legacy_snapshot_filenames(self) -> None:
        self.assertEqual(analyzer.snapshot_epoch_ms("hal-1798030000123-007.txt", timezone.utc), 1798030000123)
        self.assertEqual(
            analyzer.snapshot_epoch_ms("hal-20261223-100000-250-001.txt", timezone.utc), epoch_ms(10, 0, 0, 250)
        )
        with self.assertRaises(analyzer.CaptureError):
            analyzer.snapshot_epoch_ms("hal-status.txt", timezone.utc)

    def test_savepath_dialect_metrics(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            log = Path(td) / "logcat-raw.log"
            log.write_text(savepath_text(), encoding="utf-8")
            self.assertEqual(analyzer.detect_dialect(log), "miui-savepath")
            rows, meta, dialect = analyzer.parse_log(log)
            self.assertEqual(dialect, "miui-savepath")
            self.assertEqual(len(rows), 2)
            self.assertEqual((meta["raw_press_log_lines"], meta["starts"], meta["finishes"], meta["durations"]), (2, 2, 2, 2))
            first, second = rows
            self.assertEqual(first["file"], "IMG_20261223_100000.jpg")
            self.assertEqual((first["press_to_start_log_ms"], first["start_to_finish_log_ms"], first["press_to_finish_log_ms"]), (100, 400, 500))
            self.assertEqual((first["reported_shutter_lag_ms"], first["reported_tail_ms"], first["reported_click_to_jpeg_ms"], first["reported_minus_log_ms"]), (120, 480, 600, 100))
            self.assertEqual(first["fusion"], "FusionType(type: 0, algo: 0, mcnt: 0, scnt: 0)")
            self.assertEqual((second["press_to_start_log_ms"], second["start_to_finish_log_ms"], second["press_to_finish_log_ms"]), (200, 400, 600))
            self.assertEqual((second["reported_shutter_lag_ms"], second["reported_tail_ms"], second["reported_click_to_jpeg_ms"], second["reported_minus_log_ms"]), (50, 650, 700, 100))
            self.assertEqual(second["capture_timestamp_ns"], 222)

    def test_multicam_dialect_trigger_selection_and_pairing(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            log = Path(td) / "logcat-raw.log"
            log.write_text(multicam_text(), encoding="utf-8")
            self.assertEqual(analyzer.detect_dialect(log), "miui-multicam")
            rows, meta, dialect = analyzer.parse_log(log)
            self.assertEqual(dialect, "miui-multicam")
            self.assertEqual(len(rows), 3)
            self.assertEqual((meta["raw_click_log_lines"], meta["raw_click_modes"], meta["effective_triggers"]), (5, {"10": 3, "140": 2}, 3))
            self.assertEqual([row["trigger_mode"] for row in rows], [140, 10, 140])
            self.assertEqual([row["app_camera_id"] for row in rows], [0, 2, 0])
            self.assertEqual([row["press_epoch_ms"] for row in rows], [1000, "", 4000])
            self.assertEqual([row["press_to_finish_log_ms"] for row in rows], [800, 700, 800])
            self.assertEqual([row["reported_shutter_lag_ms"] for row in rows], [250, 200, 300])
            self.assertEqual([row["reported_tail_ms"] for row in rows], [500, 300, 500])
            self.assertEqual([row["reported_minus_log_ms"] for row in rows], [-50, -200, 0])
            self.assertEqual(rows[0]["onShutter_logged_time"], "10:00:00.310")
            self.assertEqual(rows[0]["reported_logged_time"], "10:00:00.810")
            self.assertEqual(rows[0]["frame_number"], 1)

    def test_hal_evidence_window_bracketed_nearest_ambiguous_unobserved(self) -> None:
        snapshots = [
            {"epoch_ms": epoch_ms(1, 0, 1, 200), "active_ids": [0], "snapshot": "a"},
            {"epoch_ms": epoch_ms(1, 0, 2, 200), "active_ids": [0, 5], "snapshot": "b"},
            {"epoch_ms": epoch_ms(1, 0, 4, 0), "active_ids": [0, 5], "snapshot": "c"},
            {"epoch_ms": epoch_ms(1, 0, 7, 0), "active_ids": [0, 5], "snapshot": "d"},
            {"epoch_ms": epoch_ms(1, 0, 9, 500), "active_ids": [2, 5], "snapshot": "e"},
            {"epoch_ms": epoch_ms(1, 0, 10, 500), "active_ids": [0], "snapshot": "f"},
            {"epoch_ms": epoch_ms(1, 0, 11, 0), "active_ids": [0, 5], "snapshot": "g"},
        ]
        rows = [
            {"file": "IMG_20261223_100001.jpg", "capture_start_time": "01:00:01.000", "jpeg_done_time": "01:00:02.100"},
            {"file": "IMG_20261223_100005.jpg", "capture_start_time": "01:00:05.000", "jpeg_done_time": "01:00:06.000"},
            {"file": "IMG_20261223_100008.jpg", "capture_start_time": "01:00:08.000", "jpeg_done_time": "01:00:09.000"},
            {"file": "IMG_20261223_100010.jpg", "capture_start_time": "01:00:10.000", "jpeg_done_time": "01:00:12.000"},
            {"file": "bad.jpg", "capture_start_time": "01:00:10.000", "jpeg_done_time": "01:00:12.000"},
        ]
        analyzer.map_hal_to_photos(rows, snapshots, timezone.utc)
        self.assertEqual((rows[0]["hal_camera_ids"], rows[0]["hal_evidence"], rows[0]["hal_window_ids"]), ("0", "window", "0"))
        self.assertEqual((rows[0]["hal_nearest_ids"], rows[0]["hal_nearest_delta_ms"]), ("0", -350))
        self.assertEqual((rows[1]["hal_camera_ids"], rows[1]["hal_evidence"]), ("0,5", "bracketed"))
        self.assertEqual((rows[1]["hal_before_ids"], rows[1]["hal_after_ids"], rows[1]["hal_window_ids"]), ("0,5", "0,5", ""))
        self.assertEqual((rows[2]["hal_camera_ids"], rows[2]["hal_evidence"], rows[2]["hal_nearest_ids"]), ("2,5", "nearest", "2,5"))
        self.assertEqual(rows[2]["hal_nearest_delta_ms"], 1000)
        self.assertEqual((rows[3]["hal_camera_ids"], rows[3]["hal_evidence"], rows[3]["hal_window_ids"]), ("", "ambiguous", "0|0,5"))
        self.assertEqual(rows[3]["hal_nearest_ids"], "0,5")
        self.assertEqual((rows[4]["hal_camera_ids"], rows[4]["hal_evidence"], rows[4]["hal_nearest_ids"]), ("", "unobserved", ""))


class SyntheticPipelineTests(unittest.TestCase):
    def test_legacy_layout_default_output_and_xaga_properties(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            live = root / "live"
            live.mkdir()
            (live / "logcat-raw.log").write_text(savepath_text(), encoding="utf-8")
            (live / "hal-20261223-100000-250-001.txt").write_text(hal_text([0], [0], {0: 1}), encoding="utf-8")
            (live / "hal-20261223-100002-000-002.txt").write_text(hal_text([0], [0], {0: 2}), encoding="utf-8")
            (live / "hal-status.txt").write_text("not a snapshot", encoding="utf-8")
            props = ROOT / "test" / "fixtures" / "device-xaga.properties"
            summary = analyzer.analyze_capture(root, properties_path=props, tz=timezone.utc)
            out = root / "analysis"
            self.assertEqual(summary["device"], "22041216C (xaga)")
            self.assertEqual(summary["inputs"], {"layout": "legacy-live", "log_file": "logcat-raw.log", "hal_dir": "live"})
            self.assertEqual(summary["dialect"], "miui-savepath")
            self.assertEqual(summary["raw"], {"snapshot_files": 2, "active_snapshot_files": 2, "active_device_snapshot_rows": 2})
            self.assertEqual(summary["properties"]["ro.product.model"], "22041216C")
            self.assertNotIn("ro.serialno", summary["properties"])
            self.assertEqual(summary["hal_pairs_photo_counts"], {"0": 2})
            self.assertEqual(summary["hal_evidence_photo_counts"], {"window": 1, "bracketed": 1})
            self.assertEqual(summary["metrics_ms"]["reported_click_to_jpeg_ms"]["mean"], 650)
            self.assertTrue(all((out / name).is_file() for name in ("photo-timeline.tsv", "hal-time-series.tsv", "summary.json")))
            with (out / "photo-timeline.tsv").open(encoding="utf-8", newline="") as fh:
                photo_rows = list(csv.DictReader(fh, delimiter="\t"))
            self.assertEqual(len(photo_rows), 2)
            self.assertEqual(photo_rows[0]["hal_camera_ids"], "0")
            with (out / "hal-time-series.tsv").open(encoding="utf-8", newline="") as fh:
                hal_rows = list(csv.DictReader(fh, delimiter="\t"))
            self.assertEqual(len(hal_rows), 2)
            self.assertEqual((hal_rows[0]["inflight_count"], hal_rows[0]["s0_frames"]), ("2", "1"))
            self.assertEqual(json.loads((out / "summary.json").read_text(encoding="utf-8"))["device"], "22041216C (xaga)")

    def test_flat_hal_directory_layout_and_polaris_properties(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            (root / "hal").mkdir()
            (root / "logcat-raw.log").write_text(multicam_text(), encoding="utf-8")
            (root / "hal" / "hal-20261223-100000-450-001.txt").write_text(hal_text([0], [0], {0: 3}), encoding="utf-8")
            props = ROOT / "test" / "fixtures" / "device-polaris.properties"
            summary = analyzer.analyze_capture(root, properties_path=props, tz=timezone.utc)
            self.assertEqual(summary["device"], "MIX 2S Emerald Edition (polaris)")
            self.assertEqual(summary["inputs"], {"layout": "flat", "log_file": "logcat-raw.log", "hal_dir": "hal"})
            self.assertEqual(summary["dialect"], "miui-multicam")
            self.assertEqual(summary["app_camera_id_photo_counts"], {"0": 2, "2": 1})
            self.assertEqual(summary["hal_pairs_photo_counts"], {"0": 3})
            self.assertEqual(summary["hal_evidence_photo_counts"], {"window": 1, "nearest": 2})
            self.assertEqual(summary["properties"]["ro.board.platform"], "sdm845")
            self.assertEqual(summary["hal"]["0"]["streams"]["s0"]["frames_first_last"], [3, 3])


class RealCaptureRegressionTests(unittest.TestCase):
    @unittest.skipUnless(RAW_XAGA.is_dir(), "xaga 原始采集不在本地 tmp/")
    def test_xaga_ten_shots_and_hal_history(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            summary = analyzer.analyze_capture(
                RAW_XAGA, Path(td), properties_path=ROOT / "test" / "fixtures" / "device-xaga.properties"
            )
            self.assertEqual(summary["device"], "22041216C (xaga)")
            self.assertEqual(summary["dialect"], "miui-savepath")
            self.assertEqual(summary["raw"], {"snapshot_files": 105, "active_snapshot_files": 47, "active_device_snapshot_rows": 47})
            self.assertEqual(
                summary["log_counts"],
                {
                    "dialect": "miui-savepath",
                    "raw_lines": 64123,
                    "parsed_lines": 63094,
                    "raw_press_log_lines": 10,
                    "starts": 10,
                    "finishes": 10,
                    "shutter_lags": 13,
                    "durations": 10,
                    "shots": 10,
                },
            )
            metrics = summary["metrics_ms"]
            self.assertEqual(metrics["reported_click_to_jpeg_ms"], {"n": 10, "mean": 1220.5, "median": 897.5, "min": 520, "max": 3556, "stdev": 922.01})
            self.assertEqual(metrics["reported_shutter_lag_ms"]["mean"], 442.2)
            self.assertEqual(metrics["reported_tail_ms"]["mean"], 778.3)
            self.assertEqual(metrics["press_to_finish_log_ms"]["mean"], 1201.4)
            self.assertEqual(metrics["reported_minus_log_ms"]["mean"], 19.1)
            self.assertEqual(summary["app_camera_id_photo_counts"], {"-": 10})
            self.assertEqual(summary["hal_pairs_photo_counts"], {"0": 10})
            self.assertEqual(summary["hal_evidence_photo_counts"], {"bracketed": 6, "window": 4})
            hal = summary["hal"]["0"]
            self.assertEqual((hal["device_snapshot_rows"], hal["active_snapshots"], hal["request_counter_max"]), (47, 47, 84))
            self.assertEqual(hal["inflight_distribution"], {"0": 2, "2": 1, "4": 1, "5": 18, "6": 16, "7": 4, "8": 5})
            self.assertEqual(set(hal["streams"]), {"s0", "s1", "s2", "s3", "s4", "s5"})
            self.assertEqual(hal["streams"]["s0"]["frames_first_last"], [0, 812])
            self.assertEqual(hal["streams"]["s5"]["frames_first_last"], [0, 805])

    @unittest.skipUnless(RAW_POLARIS.is_dir(), "polaris 原始采集不在本地 tmp/")
    def test_polaris_fifteen_shots_and_corrected_camera_pairing(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            summary = analyzer.analyze_capture(
                RAW_POLARIS, Path(td), properties_path=ROOT / "test" / "fixtures" / "device-polaris.properties"
            )
            self.assertEqual(summary["device"], "MIX 2S Emerald Edition (polaris)")
            self.assertEqual(summary["dialect"], "miui-multicam")
            self.assertEqual(summary["raw"], {"snapshot_files": 280, "active_snapshot_files": 60, "active_device_snapshot_rows": 117})
            self.assertEqual(summary["log_counts"]["raw_lines"], 234283)
            self.assertEqual(summary["log_counts"]["raw_click_modes"], {"10": 15, "140": 14})
            self.assertEqual(summary["log_counts"]["effective_triggers"], 15)
            self.assertEqual(summary["log_counts"]["shots"], 15)
            metrics = summary["metrics_ms"]
            self.assertEqual(metrics["press_to_finish_log_ms"], {"n": 15, "mean": 1264.53, "median": 1219, "min": 936, "max": 1726, "stdev": 265.69})
            self.assertEqual(metrics["reported_click_to_jpeg_ms"], {"n": 15, "mean": 1233.67, "median": 1123, "min": 917, "max": 1718, "stdev": 284.73})
            self.assertEqual(metrics["reported_shutter_lag_ms"]["mean"], 383.47)
            self.assertEqual(metrics["reported_tail_ms"]["mean"], 850.2)
            self.assertEqual(metrics["reported_minus_log_ms"], {"n": 15, "mean": -30.87, "median": -7, "min": -302, "max": -2, "stdev": 77.47})
            self.assertEqual(summary["app_camera_id_photo_counts"], {"0": 11, "2": 4})
            self.assertEqual(summary["hal_pairs_photo_counts"], {"0": 1, "0,5": 10, "2,5": 4})
            self.assertEqual(summary["hal_evidence_photo_counts"], {"window": 5, "bracketed": 10})
            photos = summary["photos"]
            self.assertEqual(len(photos), 15)
            self.assertTrue(all(row["hal_camera_ids"] and row["hal_evidence"] in {"window", "bracketed"} for row in photos))
            self.assertEqual((photos[0]["file"], photos[0]["hal_camera_ids"], photos[0]["hal_evidence"]), ("IMG_20261223_204754.jpg", "0", "window"))
            self.assertEqual(photos[0]["hal_window_ids"], "0")
            self.assertEqual(photos[0]["hal_after_ids"], "0,5")
            self.assertEqual([row["hal_camera_ids"] for row in photos[9:13]], ["2,5", "2,5", "2,5", "2,5"])
            self.assertEqual([row["app_camera_id"] for row in photos[9:13]], [2, 2, 2, 2])
            self.assertEqual([row["app_camera_id"] for row in photos[:9]], [0] * 9)
            hal = summary["hal"]
            self.assertEqual({cid: row["device_snapshot_rows"] for cid, row in hal.items()}, {"0": 42, "2": 18, "5": 57})
            self.assertEqual({cid: row["active_snapshots"] for cid, row in hal.items()}, {"0": 42, "2": 18, "5": 57})
            self.assertEqual(hal["0"]["inflight_distribution"], {"0": 1, "3": 2, "5": 4, "6": 35})
            self.assertEqual(hal["2"]["inflight_distribution"], {"0": 1, "5": 1, "6": 16})
            self.assertEqual(hal["5"]["inflight_distribution"], {"0": 56, "1": 1})
            self.assertEqual(hal["0"]["streams"]["s0"]["frames_first_last"], [0, 291])
            self.assertEqual(hal["5"]["streams"]["s0"]["frames_first_last"], [1, 15])


if __name__ == "__main__":
    unittest.main()
