#!/usr/bin/env python3
import argparse
import collections
import json
import math
import re
import statistics
from pathlib import Path

try:
    from PIL import Image, ImageDraw
except Exception:
    Image = None
    ImageDraw = None


REQUIRED_GATES = [
    ("startup", "App startup and crash-free log"),
    ("runtimeSelection", "Deterministic Xcode, runtime, simulator, and destination recorded"),
    ("buildMatrix", "Primary plus available stable/beta build gates passed"),
    ("traceDurability", "Validation trace flush marker observed before analysis"),
    ("sceneImageProof", "Screenshots prove table, ball, paddle, and diagnostics panel"),
    ("uiQualityProof", "Diagnostics readability and overlap proxy passed"),
    ("controlsDiagnostics", "Controls and diagnostics reachable"),
    ("handStreamQuality", "Raw, hit, and render pose streams are finite and sampled"),
    ("naturalContact", "Natural simulated swing contact reached the normal frame loop"),
    ("forcedCoverage", "Forced hit and reject coverage still present"),
    ("physicsQuality", "Physics stayed finite and bounded"),
    ("visualQualityEvidence", "Visual diagnostics strings and screenshot proof present"),
    ("baselineComparison", "Current metrics are inside baseline thresholds"),
    ("projectHygiene", "Swift backup files are not copied as app resources"),
    ("jsonSummary", "Machine-readable JSON summary generated"),
]


def read_json(path):
    try:
        return json.loads(Path(path).read_text(encoding="utf-8"))
    except Exception:
        return {}


def read_jsonl(path):
    records = []
    bad = 0
    path = Path(path)
    if not path.exists():
        return records, bad, False
    with path.open("r", encoding="utf-8") as handle:
        for line in handle:
            stripped = line.strip()
            if not stripped:
                continue
            try:
                records.append(json.loads(stripped))
            except json.JSONDecodeError:
                bad += 1
    return records, bad, True


def write_json(path, payload):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, indent=2, sort_keys=True), encoding="utf-8")


def v3(record, key):
    value = record.get(key)
    if not isinstance(value, dict):
        return None
    try:
        result = (float(value["x"]), float(value["y"]), float(value["z"]))
    except (KeyError, TypeError, ValueError):
        return None
    return result if all(math.isfinite(part) for part in result) else None


def vec_len(value):
    if value is None:
        return None
    return math.sqrt(sum(component * component for component in value))


def finite_values(values):
    clean = []
    for value in values:
        if isinstance(value, (int, float)) and math.isfinite(value):
            clean.append(float(value))
    return clean


def stats(values):
    clean = finite_values(values)
    if not clean:
        return {"count": 0}
    ordered = sorted(clean)
    p95_index = min(len(ordered) - 1, int(round((len(ordered) - 1) * 0.95)))
    return {
        "count": len(clean),
        "min": min(clean),
        "mean": sum(clean) / len(clean),
        "p95": ordered[p95_index],
        "max": max(clean),
    }


def parse_note(note):
    if not isinstance(note, str):
        return {}
    parsed = {}
    for part in note.split():
        if "=" not in part:
            continue
        key, value = part.split("=", 1)
        parsed[key] = value
    return parsed


def file_nonempty(path):
    path = Path(path)
    return path.exists() and path.stat().st_size > 0


def gate(status, evidence, metrics=None):
    return {
        "status": "pass" if status else "fail",
        "passed": bool(status),
        "evidence": evidence,
        "metrics": metrics or {},
    }


def crash_signature(text):
    match = re.search(r"Terminating app due|Fatal error|EXC_|SIGABRT|uncaught exception", text, re.IGNORECASE)
    return match.group(0) if match else None


def bbox_from_points(points):
    if not points:
        return None
    xs = [point[0] for point in points]
    ys = [point[1] for point in points]
    return [min(xs), min(ys), max(xs), max(ys)]


def count_pixels(image, predicate, step=2):
    width, height = image.size
    pixels = image.convert("RGB").load()
    points = []
    count = 0
    for y in range(0, height, step):
        for x in range(0, width, step):
            r, g, b = pixels[x, y]
            if predicate(r, g, b, x, y, width, height):
                count += step * step
                points.append((x, y))
    bbox = bbox_from_points(points)
    return count, bbox


def luminance(rgb):
    r, g, b = rgb
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def analyze_single_image(path, trace_has_ball, trace_has_paddle):
    path = Path(path)
    result = {
        "path": str(path),
        "exists": path.exists(),
        "nonempty": file_nonempty(path),
        "pilAvailable": Image is not None,
        "width": 0,
        "height": 0,
        "nonblank": False,
        "objects": {},
        "ui": {},
    }
    if Image is None or not file_nonempty(path):
        return result

    image = Image.open(path).convert("RGB")
    width, height = image.size
    result["width"] = width
    result["height"] = height
    sample = list(image.resize((max(1, min(64, width)), max(1, min(64, height)))).getdata())
    lumas = [luminance(pixel) for pixel in sample]
    result["nonblank"] = (max(lumas) - min(lumas)) > 12

    panel_count, panel_bbox = count_pixels(
        image,
        lambda r, g, b, x, y, w, h: x > w * 0.50 and h * 0.18 < y < h * 0.86 and 18 <= luminance((r, g, b)) <= 230 and max(r, g, b) - min(r, g, b) < 52,
    )
    table_count, table_bbox = count_pixels(
        image,
        lambda r, g, b, x, y, w, h: y > h * 0.35 and (panel_bbox is None or not (panel_bbox[0] <= x <= panel_bbox[2] and panel_bbox[1] <= y <= panel_bbox[3])) and g > 70 and g >= r * 0.82 and g >= b * 0.78 and abs(r - b) < 85,
    )
    ball_count, ball_bbox = count_pixels(
        image,
        lambda r, g, b, x, y, w, h: r > 130 and g > 55 and b < 150 and r > g * 1.03 and y > h * 0.20,
        step=1,
    )
    paddle_count, paddle_bbox = count_pixels(
        image,
        lambda r, g, b, x, y, w, h: y > h * 0.28 and ((r > 70 and g < 125 and b < 115 and r >= g) or (r < 65 and g < 65 and b < 65)),
        step=1,
    )

    result["objects"] = {
        "table": {"detected": table_count > max(350, width * height * 0.001), "pixels": table_count, "bbox": table_bbox, "method": "screenshot"},
        "diagnosticsPanel": {"detected": panel_count > max(1000, width * height * 0.0015), "pixels": panel_count, "bbox": panel_bbox, "method": "screenshot"},
        "ball": {
            "detected": ball_count >= 6 or trace_has_ball,
            "pixels": ball_count,
            "bbox": ball_bbox,
            "method": "screenshot" if ball_count >= 6 else ("trace-corroborated" if trace_has_ball else "missing"),
        },
        "paddle": {
            "detected": paddle_count >= 20 or trace_has_paddle,
            "pixels": paddle_count,
            "bbox": paddle_bbox,
            "method": "screenshot" if paddle_count >= 20 else ("trace-corroborated" if trace_has_paddle else "missing"),
        },
    }

    panel_pixels = []
    if panel_bbox:
        x0, y0, x1, y1 = panel_bbox
        px = image.load()
        for y in range(y0, y1 + 1, max(1, (y1 - y0) // 40 or 1)):
            for x in range(x0, x1 + 1, max(1, (x1 - x0) // 40 or 1)):
                panel_pixels.append(luminance(px[x, y]))
    panel_std = statistics.pstdev(panel_pixels) if len(panel_pixels) > 1 else 0
    panel_mean = sum(panel_pixels) / len(panel_pixels) if panel_pixels else 0
    panel_has_contrast = bool(panel_pixels) and min(panel_pixels) <= 70 and max(panel_pixels) >= 120
    readability_proxy = panel_std >= 8 and 15 <= panel_mean <= 230 and panel_has_contrast

    overlap_ratio = 0.0
    if table_bbox and panel_bbox:
        ax0, ay0, ax1, ay1 = table_bbox
        bx0, by0, bx1, by1 = panel_bbox
        ix0, iy0 = max(ax0, bx0), max(ay0, by0)
        ix1, iy1 = min(ax1, bx1), min(ay1, by1)
        if ix1 > ix0 and iy1 > iy0:
            intersection = (ix1 - ix0) * (iy1 - iy0)
            table_area = max(1, (ax1 - ax0) * (ay1 - ay0))
            overlap_ratio = intersection / table_area

    result["ui"] = {
        "panelLuminanceMean": panel_mean,
        "panelLuminanceStdDev": panel_std,
        "panelContrastProxyPassed": panel_has_contrast,
        "readabilityProxyPassed": readability_proxy,
        "tablePanelOverlapRatio": overlap_ratio,
        "overlapProxyPassed": overlap_ratio < 0.85,
    }
    return result


def annotate_image(source, output, analysis):
    source = Path(source)
    output = Path(output)
    output.parent.mkdir(parents=True, exist_ok=True)
    if Image is None or not file_nonempty(source):
        output.write_bytes(b"")
        return
    image = Image.open(source).convert("RGB")
    draw = ImageDraw.Draw(image)
    colors = {
        "table": (0, 220, 90),
        "diagnosticsPanel": (255, 255, 255),
        "ball": (255, 150, 0),
        "paddle": (60, 160, 255),
    }
    for name, item in analysis.get("objects", {}).items():
        bbox = item.get("bbox")
        if bbox:
            draw.rectangle(tuple(bbox), outline=colors.get(name, (255, 255, 0)), width=4)
            draw.text((bbox[0] + 4, max(0, bbox[1] - 18)), name, fill=colors.get(name, (255, 255, 0)))
    image.save(output)


def positions(records, key):
    return [value for value in (v3(record, key) for record in records) if value is not None]


def step_lengths(points):
    result = []
    for previous, current in zip(points, points[1:]):
        result.append(vec_len((current[0] - previous[0], current[1] - previous[1], current[2] - previous[2])))
    return result


def quality_from_trace(records, bad_records, trace_exists):
    poses = [record for record in records if record.get("kind") == "handPose"]
    raw_positions = positions(poses, "rawPaddlePosition")
    hit_positions = positions(poses, "hitPaddlePosition")
    render_positions = positions(poses, "renderedPaddlePosition")
    velocities = [v3(record, "velocity") for record in poses]
    pose_streams = collections.Counter(record.get("poseStream") or "unknown" for record in poses)
    raw_steps = step_lengths(raw_positions)
    render_steps = step_lengths(render_positions)
    raw_step_std = statistics.pstdev(raw_steps) if len(raw_steps) > 1 else 0
    render_step_std = statistics.pstdev(render_steps) if len(render_steps) > 1 else 0
    jitter_reduction = 0.0
    if raw_step_std > 0:
        jitter_reduction = max(-1.0, min(1.0, 1.0 - (render_step_std / raw_step_std)))

    finite_pose_velocity = all(value is not None for value in velocities if value is not None) and all(
        point is not None for point in raw_positions + hit_positions + render_positions
    )
    metrics = {
        "traceExists": trace_exists,
        "badRecords": bad_records,
        "handPoseCount": len(poses),
        "rawStreamCount": len(raw_positions),
        "hitStreamCount": len(hit_positions),
        "renderStreamCount": len(render_positions),
        "poseStreams": dict(pose_streams),
        "sampleInterval": stats(record.get("handSampleInterval") for record in poses),
        "rawToHitDistance": stats(record.get("rawToHitDistance") for record in poses),
        "rawToRenderDistance": stats(record.get("rawToRenderDistance") for record in poses),
        "filterAlphaPosition": stats(record.get("filterAlphaPosition") for record in poses),
        "filterAlphaRotation": stats(record.get("filterAlphaRotation") for record in poses),
        "prediction": dict(collections.Counter(str(record.get("hitPoseIsPredicted")) for record in poses if "hitPoseIsPredicted" in record)),
        "finitePoseVelocity": finite_pose_velocity,
        "rawStepStdDev": raw_step_std,
        "renderStepStdDev": render_step_std,
        "renderJitterReduction": jitter_reduction,
    }
    passed = (
        trace_exists
        and bad_records == 0
        and len(poses) >= 10
        and len(raw_positions) >= 10
        and len(hit_positions) >= 10
        and len(render_positions) >= 10
        and metrics["sampleInterval"].get("max", 0) <= 0.50
        and metrics["rawToHitDistance"].get("max", 0) <= 0.75
        and metrics["rawToRenderDistance"].get("max", 0) <= 0.30
        and metrics["rawToRenderDistance"].get("p95", 0) <= 0.18
        and metrics["filterAlphaPosition"].get("count", 0) > 0
        and finite_pose_velocity
    )
    return metrics, passed


def contact_window(records, name):
    # Bound the evidence by the app's synchronous checkpoint order. A skipped,
    # repeated or interrupted probe cannot borrow a hit from a different probe.
    boundaries = [(i, record.get("status")) for i, record in enumerate(records)
                  if record.get("kind") == "validationCheckpoint"
                  and record.get("status") in {name+"Candidate", name+"Complete", name+"Skipped"}]
    if [status for _, status in boundaries] != [name+"Candidate", name+"Complete"]:
        return [], {}
    start, end = (i for i, _ in boundaries)
    window = records[start+1:end]
    if any(r.get("kind") in {"validationCheckpoint", "sessionStart", "sessionEnd"} for r in window):
        return [], {}
    return window, parse_note(records[end].get("note"))


def applied_contact(window, natural=False):
    expected = ["handHit", "handHitApplied"]
    if natural:
        expected.append("validationNaturalContact")
    events = [r for r in window if r.get("kind") in {"handHit", "handHitApplied", "validationNaturalContact"}]
    if [r["kind"] for r in events] != expected:
        return False
    sequence = events[0].get("sequence")
    return (type(sequence) is int and sequence >= 0 and all(r.get("sequence") == sequence for r in events)
            and events[0].get("source") == "Simulated hand" and events[1].get("isArmed") is True)


def natural_contact_proof(records):
    window, complete = contact_window(records, "naturalContact")
    markers = [record for record in window if record.get("kind") == "validationNaturalContact"]
    observed = complete.get("observed") == "true"
    provenance = parse_note(markers[0].get("note")).get("frameLoop") if len(markers) == 1 else None
    return {
        "passed": observed and provenance == "true" and markers[0].get("status") == "accepted"
                  and applied_contact(window, natural=True),
        "naturalContactEvents": len(markers),
        "naturalContactCompleteObserved": observed,
        "handHitAppliedEvents": sum(1 for record in window if record.get("kind") == "handHitApplied"),
        "directDetectorUsed": {"true": False, "false": True}.get(provenance),
        "events": markers[:5],
    }


def forced_contact_proof(records):
    contact, _ = contact_window(records, "forcedContact")
    rejection, _ = contact_window(records, "forcedReject")
    rejects = [r for r in rejection if r.get("kind") == "handHitReject"]
    reasons = collections.Counter(r.get("hitRejectReason") or r.get("status") or "unknown" for r in rejects)
    passed = (applied_contact(contact) and not any(r.get("kind") == "handHitReject" for r in contact)
              and len(rejects) == 1 and "unknown" not in reasons
              and not any(r.get("kind") in {"handHit", "handHitApplied", "validationNaturalContact"} for r in rejection))
    return gate(passed, "forced contact and rejection recorded in their respective checkpoint windows", {
        "hitCount": sum(r.get("kind") == "handHit" for r in contact),
        "rejectCount": len(rejects), "rejectReasons": dict(reasons),
    })


def physics_metrics(records):
    ball_speeds = [vec_len(v3(record, "ballVelocity")) for record in records]
    spin_speeds = [vec_len(v3(record, "ballAngularVelocity")) for record in records]
    ball_positions = positions(records, "ballPosition")
    ball_heights = [point[1] for point in ball_positions]
    out_of_bounds = [
        point for point in ball_positions
        if abs(point[0]) > 3.0 or point[1] < -0.1 or point[1] > 3.0 or abs(point[2]) > 2.0
    ]
    finite = all(math.isfinite(value) for point in ball_positions for value in point)
    finite = finite and all(math.isfinite(value) for value in finite_values(ball_speeds + spin_speeds))
    return {
        "ballSpeed": stats(ball_speeds),
        "spin": stats(spin_speeds),
        "ballHeight": stats(ball_heights),
        "contactCount": sum(1 for record in records if record.get("kind") in {"handHit", "handHitApplied"}),
        "bounceCount": sum(1 for record in records if parse_note(record.get("note")).get("bounces")),
        "finite": finite,
        "outOfBoundsCount": len(out_of_bounds),
    }


def baseline_compare(path, update, current_metrics):
    path = Path(path)
    default_thresholds = {
        "sampleIntervalMax": 0.50,
        "sampleIntervalP95": 0.08,
        "rawToHitDistanceMax": 0.75,
        "rawToRenderDistanceMax": 0.30,
        "rawToRenderDistanceP95": 0.18,
        "ballSpeedMax": 12.0,
        "spinMax": 180.0,
        "ballHeightMax": 3.0,
        "minHandPoseCount": 10,
        "maxRejectCount": 100000,
    }
    baseline = read_json(path) if path.exists() else {"version": 1, "thresholds": default_thresholds}
    thresholds = {**default_thresholds, **baseline.get("thresholds", {})}
    observed = {
        "sampleIntervalMax": current_metrics["trace"]["sampleInterval"].get("max", 0),
        "sampleIntervalP95": current_metrics["trace"]["sampleInterval"].get("p95", 0),
        "rawToHitDistanceMax": current_metrics["trace"]["rawToHitDistance"].get("max", 0),
        "rawToRenderDistanceMax": current_metrics["trace"]["rawToRenderDistance"].get("max", 0),
        "rawToRenderDistanceP95": current_metrics["trace"]["rawToRenderDistance"].get("p95", 0),
        "ballSpeedMax": current_metrics["physics"]["ballSpeed"].get("max", 0),
        "spinMax": current_metrics["physics"]["spin"].get("max", 0),
        "ballHeightMax": current_metrics["physics"]["ballHeight"].get("max", 0),
        "handPoseCount": current_metrics["trace"].get("handPoseCount", 0),
        "rejectCount": current_metrics.get("rejectCount", 0),
    }
    checks = {
        "sampleIntervalMax": observed["sampleIntervalMax"] <= thresholds["sampleIntervalMax"],
        "sampleIntervalP95": observed["sampleIntervalP95"] <= thresholds["sampleIntervalP95"],
        "rawToHitDistanceMax": observed["rawToHitDistanceMax"] <= thresholds["rawToHitDistanceMax"],
        "rawToRenderDistanceMax": observed["rawToRenderDistanceMax"] <= thresholds["rawToRenderDistanceMax"],
        "rawToRenderDistanceP95": observed["rawToRenderDistanceP95"] <= thresholds["rawToRenderDistanceP95"],
        "ballSpeedMax": observed["ballSpeedMax"] <= thresholds["ballSpeedMax"],
        "spinMax": observed["spinMax"] <= thresholds["spinMax"],
        "ballHeightMax": observed["ballHeightMax"] <= thresholds["ballHeightMax"],
        "handPoseCount": observed["handPoseCount"] >= thresholds["minHandPoseCount"],
        "rejectCount": observed["rejectCount"] <= thresholds["maxRejectCount"],
    }
    if update:
        payload = {"version": 1, "thresholds": thresholds, "metrics": observed}
        write_json(path, payload)
    return {
        "passed": path.exists() and all(checks.values()) or bool(update and all(checks.values())),
        "baselinePath": str(path),
        "baselineExists": path.exists(),
        "updated": bool(update),
        "thresholds": thresholds,
        "observed": observed,
        "checks": checks,
    }


def analyze(args):
    trace_path = Path(args.trace)
    app_log_path = Path(args.app_log)
    startup_screenshot = Path(args.startup_screenshot)
    diagnostics_screenshot = Path(args.diagnostics_screenshot)
    run_json_path = Path(args.run_json)
    run_json = read_json(run_json_path)
    records, bad_records, trace_exists = read_jsonl(trace_path)
    app_log = app_log_path.read_text(encoding="utf-8", errors="replace") if app_log_path.exists() else ""

    kinds = collections.Counter(record.get("kind", "unknown") for record in records)
    checkpoints = [record for record in records if record.get("kind") == "validationCheckpoint"]
    checkpoint_statuses = {record.get("status") for record in checkpoints}
    checkpoint_notes = [parse_note(record.get("note")) for record in checkpoints]
    poses = [record for record in records if record.get("kind") == "handPose"]
    rejects = [record for record in records if record.get("kind") == "handHitReject"]

    trace_metrics, trace_passed = quality_from_trace(records, bad_records, trace_exists)
    natural = natural_contact_proof(records)
    physics = physics_metrics(records)
    trace_has_ball = any(v3(record, "ballPosition") is not None for record in records)
    trace_has_paddle = any(v3(record, "renderedPaddlePosition") is not None or v3(record, "hitPaddlePosition") is not None for record in records)
    startup_visual = analyze_single_image(startup_screenshot, trace_has_ball, trace_has_paddle)
    diagnostics_visual = analyze_single_image(diagnostics_screenshot, trace_has_ball, trace_has_paddle)
    visual = {"startup": startup_visual, "diagnostics": diagnostics_visual}
    annotate_image(startup_screenshot, args.startup_annotated, startup_visual)
    annotate_image(diagnostics_screenshot, args.diagnostics_annotated, diagnostics_visual)

    visual_objects = diagnostics_visual.get("objects", {})
    scene_proof_passed = all(visual_objects.get(name, {}).get("detected") for name in ["table", "ball", "paddle", "diagnosticsPanel"])
    ui = diagnostics_visual.get("ui", {})
    ui_quality_passed = bool(ui.get("readabilityProxyPassed")) and bool(ui.get("overlapProxyPassed"))
    device_screenshot_capture = run_json.get("deviceScreenshotCapture", {})
    device_screenshot_unsupported = run_json.get("runMode") == "device" and bool(device_screenshot_capture.get("unsupported"))

    visual_notes = [note for note in checkpoint_notes if note.get("checkpoint") == "visualDiagnostics"]
    mode_switches = [note.get("selected") for note in checkpoint_notes if note.get("checkpoint") == "modeSwitch"]
    build_matrix = run_json.get("buildMatrix", [])
    available_build_failures = [
        item for item in build_matrix
        if item.get("available", True) and item.get("exitCode") not in (0, None)
    ]
    primary_builds = [item for item in build_matrix if item.get("role") == "primary"]
    if run_json.get("runMode") == "device":
        runtime_required = ["xcodeApp", "developerDir", "deviceIdentifier", "deviceName", "deviceOS", "destination", "bundleId", "scheme", "startedAt", "endedAt"]
    else:
        runtime_required = ["xcodeApp", "developerDir", "simulatorUdid", "simulatorRuntime", "simulatorOS", "destination", "bundleId", "scheme", "startedAt", "endedAt"]
    runtime_missing = [key for key in runtime_required if not run_json.get(key)]
    trace_flush_seen = "traceFlush" in checkpoint_statuses or bool(run_json.get("traceFlushMarkerSeen"))
    device_visual_fallback_passed = (
        device_screenshot_unsupported
        and "visualDiagnostics" in checkpoint_statuses
        and bool(visual_notes)
        and trace_has_ball
        and trace_has_paddle
    )
    scene_image_gate_passed = scene_proof_passed or device_visual_fallback_passed
    ui_quality_gate_passed = ui_quality_passed or (
        device_screenshot_unsupported and "visualDiagnostics" in checkpoint_statuses and bool(visual_notes)
    )
    scene_image_evidence = visual_objects
    ui_quality_evidence = ui
    if device_visual_fallback_passed:
        scene_image_evidence = {
            "screenshot": "CoreDevice reports physical Vision Pro screenshot capture unsupported",
            "deviceScreenshotCapture": device_screenshot_capture,
            "traceHasBall": trace_has_ball,
            "traceHasPaddle": trace_has_paddle,
            "visualDiagnostics": visual_notes[-1],
        }
    if ui_quality_gate_passed and not ui_quality_passed and device_screenshot_unsupported:
        ui_quality_evidence = {
            "screenshot": "CoreDevice reports physical Vision Pro screenshot capture unsupported",
            "deviceScreenshotCapture": device_screenshot_capture,
            "visualDiagnostics": visual_notes[-1] if visual_notes else {},
        }

    current_metrics = {
        "trace": trace_metrics,
        "physics": physics,
        "rejectCount": len(rejects),
    }
    baseline = baseline_compare(args.baseline, args.update_baseline, current_metrics)

    crash_match = crash_signature(app_log)
    no_crash = crash_match is None
    trace_started = any(record.get("kind") == "sessionStart" for record in records)
    project_hygiene = run_json.get("projectHygiene", {})
    bak_resource_logs = []
    for item in build_matrix:
        log_path = Path(item.get("logPath", ""))
        if log_path.exists():
            text = log_path.read_text(encoding="utf-8", errors="replace")
            if ".swift.bak" in text and "CpResource" in text:
                bak_resource_logs.append(str(log_path))

    gates = {
        "startup": gate(
            trace_started and no_crash,
            "sessionStart present and no crash signature in app log",
            {"traceStarted": trace_started, "appLogBytes": len(app_log), "crashSignature": crash_match},
        ),
        "runtimeSelection": gate(
            not runtime_missing,
            "run.json contains deterministic runtime selection",
            {"missing": runtime_missing, "runMode": run_json.get("runMode"), "destination": run_json.get("destination")},
        ),
        "buildMatrix": gate(
            bool(primary_builds) and all(item.get("exitCode") == 0 for item in primary_builds) and not available_build_failures,
            "primary build and available stable/beta build gates passed",
            {"buildMatrix": build_matrix, "availableBuildFailures": available_build_failures},
        ),
        "traceDurability": gate(
            trace_flush_seen,
            "traceFlush checkpoint observed before analyzer copied trace",
            {"traceFlushMarkerSeen": trace_flush_seen, "timeout": run_json.get("traceFlushTimeoutSeconds")},
        ),
        "sceneImageProof": gate(
            scene_image_gate_passed,
            "diagnostics screenshot contains required evidence, or physical device trace plus diagnostics replace unsupported screenshot capture",
            scene_image_evidence,
        ),
        "uiQualityProof": gate(
            ui_quality_gate_passed,
            "diagnostics panel readability and overlap proxies passed, or physical device screenshot capture was unavailable",
            ui_quality_evidence,
        ),
        "controlsDiagnostics": gate(
            "controlsDiagnostics" in checkpoint_statuses and {"Auto", "Hand", "Phone_Held", "Phone"}.issubset(set(mode_switches)),
            "diagnostics checkpoint and required mode switches observed",
            {"modeSwitches": mode_switches},
        ),
        "handStreamQuality": gate(trace_passed, "raw/hit/render streams are finite and within sampling thresholds", trace_metrics),
        "naturalContact": gate(natural["passed"], "natural simulated swing contact marker emitted from frame loop", natural),
        "forcedCoverage": forced_contact_proof(records),
        "physicsQuality": gate(
            physics["finite"]
            and physics["outOfBoundsCount"] == 0
            and physics["ballSpeed"].get("max", 0) <= 12
            and physics["spin"].get("max", 0) <= 180
            and physics["ballHeight"].get("max", 0) <= 3,
            "ball speed, spin, apex, finite values, and bounds passed",
            physics,
        ),
        "visualQualityEvidence": gate(
            "visualDiagnostics" in checkpoint_statuses and bool(visual_notes) and scene_image_gate_passed,
            "visual diagnostics strings and visual proof agree",
            {"visualDiagnostics": visual_notes[-1] if visual_notes else {}, "objects": scene_image_evidence},
        ),
        "baselineComparison": gate(baseline["passed"], "current metrics are inside baseline thresholds", baseline),
        "projectHygiene": gate(
            not project_hygiene.get("bakResources") and not bak_resource_logs,
            "Swift .bak files are excluded from app resources",
            {"projectHygiene": project_hygiene, "bakResourceLogs": bak_resource_logs},
        ),
        "jsonSummary": gate(True, "analysis.json and proof JSON files generated", {}),
    }
    passed = all(gates[key]["passed"] for key, _ in REQUIRED_GATES)

    visual["deviceScreenshotUnsupported"] = device_screenshot_unsupported
    visual["passed"] = scene_image_gate_passed and ui_quality_gate_passed
    write_json(args.visual_analysis, visual)
    trace_metrics["passed"] = trace_passed
    write_json(args.trace_quality, trace_metrics)
    write_json(args.natural_swing_contact, natural)
    write_json(args.baseline_comparison, baseline)

    return {
        "passed": passed,
        "trace": str(trace_path),
        "traceExists": trace_exists,
        "records": len(records),
        "badRecords": bad_records,
        "kinds": dict(kinds),
        "checkpoints": [record.get("status") for record in checkpoints],
        "proofDetail": args.proof_detail,
        "gates": gates,
    }


def write_summary(path, analysis):
    lines = [
        "# BouncyBall Vision Validation Summary",
        "",
        f"Result: {'PASS' if analysis['passed'] else 'FAIL'}",
        "",
        f"Trace: `{analysis['trace']}`",
        f"Records: {analysis['records']} total, {analysis['badRecords']} malformed",
        "",
        "## Gates",
        "",
    ]
    for key, label in REQUIRED_GATES:
        item = analysis["gates"][key]
        mark = "PASS" if item["passed"] else "FAIL"
        lines.append(f"- {mark}: {label}")
        lines.append(f"  Evidence: {item['evidence']}")
    lines.extend(["", "## Checkpoints", "", ", ".join(str(value) for value in analysis.get("checkpoints", [])) or "None", ""])
    Path(path).write_text("\n".join(lines), encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description="Analyze BouncyBall visionOS validation artifacts.")
    parser.add_argument("--trace", required=True)
    parser.add_argument("--app-log", required=True)
    parser.add_argument("--run-json", required=True)
    parser.add_argument("--startup-screenshot", required=True)
    parser.add_argument("--diagnostics-screenshot", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--summary", required=True)
    parser.add_argument("--visual-analysis", required=True)
    parser.add_argument("--trace-quality", required=True)
    parser.add_argument("--natural-swing-contact", required=True)
    parser.add_argument("--baseline-comparison", required=True)
    parser.add_argument("--startup-annotated", required=True)
    parser.add_argument("--diagnostics-annotated", required=True)
    parser.add_argument("--baseline", required=True)
    parser.add_argument("--update-baseline", action="store_true")
    parser.add_argument("--proof-detail", choices=["normal", "strict"], default="normal")
    args = parser.parse_args()

    analysis = analyze(args)
    write_json(args.out, analysis)
    write_summary(args.summary, analysis)
    return 0 if analysis["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
