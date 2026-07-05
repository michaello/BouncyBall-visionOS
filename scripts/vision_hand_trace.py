#!/usr/bin/env python3
import argparse
import collections
import datetime as dt
import json
import math
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


DEFAULT_BUNDLE_ID = "com.test.BouncyBall"
LEGACY_BUNDLE_ID = "com.MP.BouncyBall"
TRACE_SUBDIR = "Documents/VisionHandTraces"


def run(cmd, check=True):
    result = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if check and result.returncode != 0:
        joined = " ".join(cmd)
        raise RuntimeError(f"{joined}\n{result.stderr.strip() or result.stdout.strip()}")
    return result


def timestamp():
    return dt.datetime.now().strftime("%y-%m-%d-%H-%M-%S")


def v3(record, key):
    value = record.get(key)
    if not isinstance(value, dict):
        return None
    try:
        return (float(value["x"]), float(value["y"]), float(value["z"]))
    except (KeyError, TypeError, ValueError):
        return None


def quat(record, key):
    value = record.get(key)
    if not isinstance(value, dict):
        return None
    try:
        return (float(value["x"]), float(value["y"]), float(value["z"]), float(value["w"]))
    except (KeyError, TypeError, ValueError):
        return None


def dist(a, b):
    return math.sqrt(sum((a[i] - b[i]) ** 2 for i in range(3)))


def vec_len(a):
    return math.sqrt(sum(v * v for v in a))


def vec_add(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def vec_sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def vec_mul(a, scalar):
    return (a[0] * scalar, a[1] * scalar, a[2] * scalar)


def vec_dot(a, b):
    return sum(a[i] * b[i] for i in range(3))


def vec_cross(a, b):
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def vec_norm(a):
    length = vec_len(a)
    if length <= 1e-9:
        return (0.0, 0.0, 0.0)
    return (a[0] / length, a[1] / length, a[2] / length)


def clamp(value, lower, upper):
    return max(lower, min(upper, value))


def mix_float(a, b, t):
    t = clamp(t, 0.0, 1.0)
    return a + (b - a) * t


def distance_to_segment(point, start, end):
    segment = vec_sub(end, start)
    length_squared = vec_dot(segment, segment)
    if length_squared <= 1e-9:
        return dist(point, end)
    t = clamp(vec_dot(vec_sub(point, start), segment) / length_squared, 0.0, 1.0)
    closest = vec_add(start, vec_mul(segment, t))
    return dist(point, closest)


def pct(values, q):
    if not values:
        return None
    ordered = sorted(values)
    index = min(len(ordered) - 1, max(0, int(round((len(ordered) - 1) * q))))
    return ordered[index]


def fmt(value, digits=3, suffix=""):
    if value is None:
        return "--"
    return f"{value:.{digits}f}{suffix}"


def stats_line(label, values, suffix="", digits=3):
    values = [v for v in values if v is not None and math.isfinite(v)]
    if not values:
        return f"{label}: no data"
    mean = sum(values) / len(values)
    return (
        f"{label}: n={len(values)} min={fmt(min(values), digits, suffix)} "
        f"mean={fmt(mean, digits, suffix)} p50={fmt(pct(values, 0.50), digits, suffix)} "
        f"p95={fmt(pct(values, 0.95), digits, suffix)} max={fmt(max(values), digits, suffix)}"
    )


def axis_ranges(label, points):
    points = [p for p in points if p is not None]
    if not points:
        return [f"{label}: no data"]
    lines = [f"{label}: n={len(points)}"]
    for axis_index, axis_name in enumerate(("x", "y", "z")):
        values = [p[axis_index] for p in points]
        lo = min(values)
        hi = max(values)
        lines.append(
            f"  {axis_name}: min={lo:.3f} max={hi:.3f} range={hi - lo:.3f} m"
        )
    return lines


def v3_any(record, keys):
    for key in keys:
        value = v3(record, key)
        if value is not None:
            return value
    return None


def axis_summary(points):
    points = [p for p in points if p is not None]
    if not points:
        return None
    ranges = []
    for axis_index in range(3):
        values = [point[axis_index] for point in points]
        ranges.append(max(values) - min(values))
    dominant_index = max(range(3), key=lambda index: ranges[index])
    return {
        "count": len(points),
        "ranges": ranges,
        "dominantAxis": ("x", "y", "z")[dominant_index],
        "dominantRange": ranges[dominant_index],
    }


def signed_axis_excursion(points, axis_index):
    points = [p for p in points if p is not None]
    if len(points) < 2:
        return (0.0, 0.0)
    start = points[0][axis_index]
    positive = max(point[axis_index] - start for point in points)
    negative = min(point[axis_index] - start for point in points)
    return positive, negative


def quat_delta_degrees(a, b):
    if a is None or b is None:
        return None
    dot = abs(sum(a[i] * b[i] for i in range(4)))
    dot = min(1.0, max(-1.0, dot))
    return math.degrees(2.0 * math.acos(dot))


def quat_delta_radians(a, b):
    if a is None or b is None:
        return 0.0
    dot = abs(sum(a[i] * b[i] for i in range(4)))
    dot = min(1.0, max(-1.0, dot))
    return 2.0 * math.acos(dot)


def quat_act(q, v):
    if q is None:
        return v
    x, y, z, w = q
    t = (
        2.0 * (y * v[2] - z * v[1]),
        2.0 * (z * v[0] - x * v[2]),
        2.0 * (x * v[1] - y * v[0]),
    )
    return (
        v[0] + w * t[0] + (y * t[2] - z * t[1]),
        v[1] + w * t[1] + (z * t[0] - x * t[2]),
        v[2] + w * t[2] + (x * t[1] - y * t[0]),
    )


def read_records(path):
    records = []
    bad = 0
    with path.open("r", encoding="utf-8") as handle:
        for line_number, line in enumerate(handle, 1):
            stripped = line.strip()
            if not stripped:
                continue
            try:
                records.append(json.loads(stripped))
            except json.JSONDecodeError:
                bad += 1
                print(f"warning: {path}:{line_number} is not JSON", file=sys.stderr)
    return records, bad


class OfflineTableTennisSim:
    table_length = 2.74
    table_width = 1.525
    table_height = 0.76
    net_height = 0.1525
    ball_radius = 0.02

    def __init__(self):
        self.position = (-0.92, self.table_height + self.ball_radius + 0.18, 0.0)
        self.velocity = (0.0, 0.0, 0.0)
        self.angular_velocity = (0.0, 0.0, 0.0)
        self.paused = True
        self.last_hitter = None
        self.receiver_ready = None
        self.expected_landing = None
        self.crossed_net = False
        self.events = []
        self.max_speed = 0.0
        self.last_bot_return_time = -999.0

    def reset_ready(self, now, reason):
        self.position = (-0.92, self.table_height + self.ball_radius + 0.18, 0.0)
        self.velocity = (0.0, 0.0, 0.0)
        self.angular_velocity = (0.0, 0.0, 0.0)
        self.paused = True
        self.last_hitter = None
        self.receiver_ready = None
        self.expected_landing = None
        self.crossed_net = False
        self.events.append({"time": now, "kind": "reset", "reason": reason, "ball": self.position})

    def apply_user_hit(self, now, velocity, spin, distance, energy):
        self.velocity = velocity
        self.angular_velocity = spin
        self.paused = False
        self.last_hitter = "left"
        self.receiver_ready = None
        self.expected_landing = "right"
        self.crossed_net = False
        self.events.append({
            "time": now,
            "kind": "user_hit",
            "speed": vec_len(velocity),
            "distance": distance,
            "energy": energy,
            "ball": self.position,
            "velocity": velocity,
        })

    def apply_bot_return(self, now):
        target = (
            -0.88,
            self.table_height + self.ball_radius,
            clamp(-self.position[2] * 0.38, -0.48, 0.48),
        )
        velocity = table_clearing_velocity(self.position, target, 0.45, 0.045)
        self.velocity = velocity
        self.angular_velocity = (-26.0, 0.0, -9.0)
        self.paused = False
        self.last_hitter = "right"
        self.receiver_ready = None
        self.expected_landing = "left"
        self.crossed_net = False
        self.last_bot_return_time = now
        self.events.append({
            "time": now,
            "kind": "bot_return",
            "speed": vec_len(velocity),
            "target": target,
            "ball": self.position,
            "velocity": velocity,
        })

    def step_to(self, now, previous_time):
        if self.paused:
            return
        remaining = max(0.0, min(now - previous_time, 0.25))
        while remaining > 1e-6:
            dt_step = min(1.0 / 120.0, remaining)
            self._step(dt_step, now - remaining)
            remaining -= dt_step

    def _step(self, dt_step, now):
        start = self.position
        vx, vy, vz = self.velocity
        speed = vec_len(self.velocity)
        self.max_speed = max(self.max_speed, speed)
        drag = vec_mul(self.velocity, -0.134 * speed) if speed > 0 else (0.0, 0.0, 0.0)
        acceleration = (drag[0], -9.8 + drag[1], drag[2])
        end = (
            start[0] + vx * dt_step + 0.5 * acceleration[0] * dt_step * dt_step,
            start[1] + vy * dt_step + 0.5 * acceleration[1] * dt_step * dt_step,
            start[2] + vz * dt_step + 0.5 * acceleration[2] * dt_step * dt_step,
        )
        self.velocity = (
            vx + acceleration[0] * dt_step,
            vy + acceleration[1] * dt_step,
            vz + acceleration[2] * dt_step,
        )

        if (start[0] < 0 <= end[0]) or (start[0] > 0 >= end[0]):
            self.crossed_net = True
            self.events.append({"time": now, "kind": "net_cross", "ball": end})
            if self._hits_net(start, end):
                self.velocity = (-self.velocity[0] * 0.24, self.velocity[1] * 0.74, self.velocity[2] * 0.55)
                self.events.append({"time": now, "kind": "net_contact", "ball": end})

        self.position = end
        table_y = self.table_height + self.ball_radius
        if self.position[1] <= table_y and self.velocity[1] < 0 and self._over_table(self.position):
            side = "left" if self.position[0] < 0 else "right"
            self.position = (self.position[0], table_y, self.position[2])
            self.velocity = (self.velocity[0] * 0.93, -self.velocity[1] * 0.93, self.velocity[2] * 0.93)
            self.events.append({"time": now, "kind": "table_bounce", "side": side, "ball": self.position})
            if self.expected_landing == side:
                self.receiver_ready = side
                self.events.append({"time": now, "kind": "legal_landing", "side": side, "ball": self.position})
            else:
                self.events.append({"time": now, "kind": "wrong_landing", "side": side, "expected": self.expected_landing, "ball": self.position})

        if self.position[1] <= self.ball_radius and self.velocity[1] < 0:
            self.position = (self.position[0], self.ball_radius, self.position[2])
            self.velocity = (self.velocity[0] * 0.82, -self.velocity[1] * 0.78, self.velocity[2] * 0.82)
            self.events.append({"time": now, "kind": "floor", "ball": self.position})
            if vec_len(self.velocity) < 0.16:
                self.reset_ready(now, "floor")

        out_long = abs(self.position[0]) > self.table_length * 0.5 + 0.70
        out_wide = abs(self.position[2]) > self.table_width * 0.5 + 0.45
        if out_long or out_wide:
            self.events.append({"time": now, "kind": "out", "reason": "long" if out_long else "wide", "ball": self.position})
            self.reset_ready(now, "out")

    def maybe_bot_return(self, now):
        if self.paused or self.receiver_ready != "right":
            return
        if now - self.last_bot_return_time < 0.35:
            return
        x, y, _z = self.position
        vx, vy, _vz = self.velocity
        playable_height = self.table_height + 0.025 < y < self.table_height + 0.39
        if vx > 0.12 and x > 0.58 and vy < 0.82 and playable_height:
            self.apply_bot_return(now)

    def _over_table(self, point):
        return abs(point[0]) <= self.table_length * 0.5 + self.ball_radius and abs(point[2]) <= self.table_width * 0.5 + self.ball_radius

    def _hits_net(self, start, end):
        dx = end[0] - start[0]
        if abs(dx) < 1e-9:
            return False
        t = clamp((0.0 - start[0]) / dx, 0.0, 1.0)
        y = start[1] + (end[1] - start[1]) * t
        z = start[2] + (end[2] - start[2]) * t
        net_bottom = self.table_height - self.ball_radius
        net_top = self.table_height + self.net_height + self.ball_radius
        return net_bottom <= y <= net_top and abs(z) <= self.table_width * 0.5 + self.ball_radius


def ballistic_velocity(position, target, flight_time):
    flight_time = max(flight_time, 0.12)
    delta = vec_sub(target, position)
    return (
        delta[0] / flight_time,
        (delta[1] + 0.5 * 9.8 * flight_time * flight_time) / flight_time,
        delta[2] / flight_time,
    )


def table_clearing_velocity(position, target, flight_time, net_clearance):
    velocity = ballistic_velocity(position, target, flight_time)
    needed_y = (
        OfflineTableTennisSim.table_height
        + OfflineTableTennisSim.net_height
        + OfflineTableTennisSim.ball_radius
        + net_clearance
    )
    time_to_net = abs(position[0]) / max(abs(velocity[0]), 1e-6)
    if 0 < time_to_net < flight_time:
        predicted_y = position[1] + velocity[1] * time_to_net - 0.5 * 9.8 * time_to_net * time_to_net
        if predicted_y < needed_y:
            velocity = (
                velocity[0],
                (needed_y - position[1] + 0.5 * 9.8 * time_to_net * time_to_net) / time_to_net,
                velocity[2],
            )
    return velocity


def replay_trace(records):
    poses = [record for record in records if record.get("kind") == "handPose"]
    if not poses:
        return {"summary": {"frames": 0}, "events": []}

    sim = OfflineTableTennisSim()
    previous_time = float(poses[0].get("appTime", 0.0))
    last_hit_time = -999.0
    armed_at = previous_time + 0.70
    pose_count = 0
    previous_paddle = None
    previous_orientation = None
    rejects = collections.Counter()
    near_frames = 0
    accepted = 0
    explosions = 0

    for record in poses:
        now = float(record.get("appTime", previous_time))
        sim.step_to(now, previous_time)
        sim.maybe_bot_return(now)
        previous_time = now

        paddle = (
            v3(record, "mappedPaddlePosition")
            or v3(record, "renderedPaddlePosition")
            or v3(record, "rawPaddlePosition")
        )
        if paddle is None:
            continue
        orientation = quat(record, "mappedPaddleOrientation") or quat(record, "renderedPaddleOrientation") or quat(record, "rawPaddleOrientation")
        dt_value = max(float(record.get("wallTime", now)) - float(poses[max(0, pose_count - 1)].get("wallTime", now)) if pose_count > 0 else 0.0, 0.001)
        if previous_paddle is not None:
            velocity = vec_mul(vec_sub(paddle, previous_paddle), 1.0 / dt_value)
            step = dist(paddle, previous_paddle)
        else:
            velocity = (0.0, 0.0, 0.0)
            step = 0.0
        speed = float(record.get("speed")) if isinstance(record.get("speed"), (int, float)) else vec_len(velocity)
        angular = float(record.get("paddleAngularSpeed")) if isinstance(record.get("paddleAngularSpeed"), (int, float)) else quat_delta_radians(previous_orientation, orientation) / dt_value
        face_speed = angular * 0.115
        energy = speed + min(face_speed, 2.8) * 0.62
        point_delta = vec_sub(sim.position, paddle)
        point_distance = vec_len((point_delta[0] * 0.85, point_delta[1] * 0.92, point_delta[2] * 0.92))
        swept = distance_to_segment(sim.position, previous_paddle or paddle, paddle)
        distance = min(point_distance, swept)
        if distance < 0.55:
            near_frames += 1

        pose_count += 1
        reason = None
        if pose_count < 12 or now < armed_at:
            reason = "arming"
        elif now - last_hit_time <= 0.30:
            reason = "cooldown"
        elif distance >= 0.42:
            reason = "distance"
        elif not (energy > 0.62 and (step > 0.006 or angular > 1.15)):
            reason = "energy"

        if reason is not None:
            rejects[reason] += 1
        else:
            direction_x = 1.0 if sim.position[0] <= 0 else -1.0
            energy01 = clamp((energy - 0.62) / 3.4, 0.0, 1.0)
            target_x = mix_float(0.58, 1.12, energy01) if direction_x > 0 else mix_float(-0.58, -1.12, energy01)
            target_z = clamp(paddle[2] * 0.55 + velocity[2] * 0.035, -0.62, 0.62)
            target = (target_x, OfflineTableTennisSim.table_height + OfflineTableTennisSim.ball_radius, target_z)
            hit_velocity = table_clearing_velocity(sim.position, target, mix_float(0.56, 0.34, energy01), mix_float(0.040, 0.070, energy01))
            hit_speed = vec_len(hit_velocity)
            if hit_speed > 8.0:
                explosions += 1
            sim.apply_user_hit(now, hit_velocity, (-15.0 - energy * 5.5, velocity[2] * 2.8, direction_x * (7.0 + energy * 1.4)), distance, energy)
            last_hit_time = now
            accepted += 1

        previous_paddle = paddle
        previous_orientation = orientation

    kinds = collections.Counter(event["kind"] for event in sim.events)
    return {
        "summary": {
            "frames": len(poses),
            "acceptedUserHits": accepted,
            "botReturns": kinds.get("bot_return", 0),
            "legalLandings": kinds.get("legal_landing", 0),
            "tableBounces": kinds.get("table_bounce", 0),
            "netContacts": kinds.get("net_contact", 0),
            "outEvents": kinds.get("out", 0),
            "nearFrames": near_frames,
            "rejects": dict(rejects),
            "maxBallSpeed": sim.max_speed,
            "explosiveHitsOver8mps": explosions,
        },
        "events": sim.events,
    }


def print_replay_summary(replay):
    summary = replay.get("summary", {})
    print("offline replay:")
    print(
        "  "
        f"frames={summary.get('frames', 0)} "
        f"userHits={summary.get('acceptedUserHits', 0)} "
        f"botReturns={summary.get('botReturns', 0)} "
        f"legalLandings={summary.get('legalLandings', 0)} "
        f"tableBounces={summary.get('tableBounces', 0)} "
        f"netContacts={summary.get('netContacts', 0)} "
        f"nearFrames={summary.get('nearFrames', 0)} "
        f"maxBallSpeed={fmt(summary.get('maxBallSpeed'), 2, ' m/s')} "
        f"explosions={summary.get('explosiveHitsOver8mps', 0)}"
    )
    print(f"  rejects={summary.get('rejects', {})}")
    for event in replay.get("events", [])[:14]:
        print(
            "  event "
            f"t={event.get('time', 0):.3f} kind={event.get('kind')} "
            f"speed={fmt(event.get('speed'), 2, ' m/s')} "
            f"side={event.get('side', '--')} reason={event.get('reason', '--')}"
        )


def analyze_guided_capture(records):
    grouped = collections.OrderedDict()
    for record in records:
        step_id = record.get("guidedStepId")
        if not step_id:
            continue
        if record.get("guidedPhase") != "recording":
            continue
        if record.get("kind") not in ("handPose", "cameraFrame"):
            continue
        grouped.setdefault(step_id, []).append(record)

    if not grouped:
        print("guided capture: no recording frames")
        return {"steps": [], "summary": {"stepCount": 0}}

    axis_map = {"tableX": 0, "tableY": 1, "tableZ": 2}
    steps = []
    print("guided capture:")
    for step_id, step_records in grouped.items():
        first = step_records[0]
        expected_axis = first.get("guidedExpectedPrimaryAxis") or "none"
        expected_direction = int(first.get("guidedExpectedDirection") or 0)
        behavior = first.get("guidedExpectedBehavior") or "unknown"
        raw_points = [v3_any(record, ("rawPaddlePosition", "rawPoint")) for record in step_records]
        mapped_points = [v3_any(record, ("mappedPaddlePosition", "targetPaddle", "limitedPoint")) for record in step_records]
        rendered_points = [v3_any(record, ("renderedPaddlePosition", "renderedPaddle")) for record in step_records]
        raw_summary = axis_summary(raw_points)
        mapped_summary = axis_summary(mapped_points)
        rendered_summary = axis_summary(rendered_points)
        wall_times = [float(record.get("wallTime", 0.0)) for record in step_records]
        gaps = [
            max(0.0, wall_times[index] - wall_times[index - 1])
            for index in range(1, len(wall_times))
        ]
        rendered_steps = [
            dist(rendered_points[index], rendered_points[index - 1])
            for index in range(1, len(rendered_points))
            if rendered_points[index] is not None and rendered_points[index - 1] is not None
        ]
        lag_values = [
            dist(mapped, rendered)
            for mapped, rendered in zip(mapped_points, rendered_points)
            if mapped is not None and rendered is not None
        ]
        normal_flips = 0
        normals = [v3(record, "paddleFaceNormal") for record in step_records]
        for index in range(1, len(normals)):
            if normals[index - 1] is None or normals[index] is None:
                continue
            if vec_dot(vec_norm(normals[index - 1]), vec_norm(normals[index])) < 0.0:
                normal_flips += 1

        issues = []
        axis_match = None
        sign_match = None
        expected_range = None
        if expected_axis in axis_map and mapped_summary is not None:
            axis_index = axis_map[expected_axis]
            expected_range = mapped_summary["ranges"][axis_index]
            dominant_range = max(mapped_summary["ranges"])
            axis_match = expected_range >= dominant_range * 0.72 if dominant_range > 0 else False
            if not axis_match:
                issues.append("axis_mapping")
            if expected_range < 0.055 and behavior in ("move", "sweep", "smash"):
                issues.append("low_gain")
            if expected_direction != 0:
                positive, negative = signed_axis_excursion(mapped_points, axis_index)
                directed = positive if expected_direction > 0 else abs(negative)
                opposite = abs(negative) if expected_direction > 0 else positive
                sign_match = directed >= max(0.025, opposite * 1.15)
                if not sign_match:
                    issues.append("sign_inversion")

        if pct(lag_values, 0.95) is not None and pct(lag_values, 0.95) > 0.18:
            issues.append("render_lag")
        if pct(rendered_steps, 0.95) is not None and pct(rendered_steps, 0.95) > 0.075:
            issues.append("jitter")
        if normal_flips > 0:
            issues.append("normal_flip")
        if behavior == "rotate" and rendered_summary is not None and rendered_summary["dominantRange"] > 0.32:
            issues.append("orientation_position_coupling")

        status = "PASS"
        if any(issue in issues for issue in ("axis_mapping", "sign_inversion", "normal_flip")):
            status = "FAIL"
        elif issues:
            status = "WARN"

        step_summary = {
            "stepId": step_id,
            "stepName": first.get("guidedStepName") or step_id,
            "status": status,
            "frames": len(step_records),
            "expectedAxis": expected_axis,
            "expectedDirection": expected_direction,
            "behavior": behavior,
            "raw": raw_summary,
            "mapped": mapped_summary,
            "rendered": rendered_summary,
            "axisMatch": axis_match,
            "signMatch": sign_match,
            "expectedAxisRange": expected_range,
            "renderLagP95": pct(lag_values, 0.95),
            "renderedStepP95": pct(rendered_steps, 0.95),
            "frameGapP95Milliseconds": (pct(gaps, 0.95) or 0.0) * 1000.0 if gaps else None,
            "normalFlips": normal_flips,
            "issues": issues,
        }
        steps.append(step_summary)
        issue_text = ",".join(issues) if issues else "none"
        mapped_axis = mapped_summary["dominantAxis"] if mapped_summary else "--"
        mapped_range = fmt(mapped_summary["dominantRange"], 3, " m") if mapped_summary else "--"
        print(
            "  "
            f"{status} {step_id}: frames={len(step_records)} "
            f"expected={expected_axis}:{expected_direction} mappedDominant={mapped_axis} "
            f"range={mapped_range} lagP95={fmt(step_summary['renderLagP95'], 3, ' m')} "
            f"issues={issue_text}"
        )

    counts = collections.Counter(step["status"] for step in steps)
    return {
        "steps": steps,
        "summary": {
            "stepCount": len(steps),
            "pass": counts.get("PASS", 0),
            "warn": counts.get("WARN", 0),
            "fail": counts.get("FAIL", 0),
        },
    }


def analyze_file(path):
    records, bad = read_records(path)
    poses = [record for record in records if record.get("kind") == "handPose"]
    camera_frames = [record for record in records if record.get("kind") == "cameraFrame"]
    hits = [record for record in records if record.get("kind") == "handHit"]
    rejects = [record for record in records if record.get("kind") == "handHitReject"]

    print(f"\ntrace: {path}")
    print(f"records: total={len(records)} bad={bad} handPose={len(poses)} cameraFrame={len(camera_frames)} handHit={len(hits)} handHitReject={len(rejects)}")
    print(f"kinds: {dict(collections.Counter(record.get('kind', 'unknown') for record in records))}")
    print(f"sources: {dict(collections.Counter(record.get('source', 'none') for record in records))}")
    print(f"modes: {dict(collections.Counter(record.get('mode', 'unknown') for record in records))}")

    guided_summary = analyze_guided_capture(records)

    if not poses:
        print("replay: not ready, no handPose frames")
        return {
            "trace": str(path),
            "badRecords": bad,
            "records": len(records),
            "guided": guided_summary,
            "replay": {"summary": {"frames": 0}, "events": []},
        }

    wall_times = [float(record.get("wallTime", 0)) for record in poses]
    gaps = [
        max(0.0, wall_times[index] - wall_times[index - 1])
        for index in range(1, len(wall_times))
    ]
    duration = max(0.0, wall_times[-1] - wall_times[0])
    fps = (len(poses) - 1) / duration if duration > 0 and len(poses) > 1 else 0.0
    print(f"replay: ready frames={len(poses)} duration={duration:.3f}s averageFps={fps:.1f}")
    print(stats_line("frame gap", [gap * 1000.0 for gap in gaps], suffix=" ms", digits=1))

    raw_points = [v3(record, "rawPaddlePosition") for record in poses]
    mapped_points = [v3(record, "mappedPaddlePosition") for record in poses]
    rendered_points = [v3(record, "renderedPaddlePosition") for record in poses]
    palm_points = [v3(record, "palmPosition") for record in poses]
    ball_points = [v3(record, "ballPosition") for record in poses]

    for line in axis_ranges("raw paddle", raw_points):
        print(line)
    for line in axis_ranges("mapped paddle", mapped_points):
        print(line)
    for line in axis_ranges("rendered paddle", rendered_points):
        print(line)
    for line in axis_ranges("palm", palm_points):
        print(line)
    for line in axis_ranges("ball", ball_points):
        print(line)

    render_lag = [
        dist(raw, rendered)
        for raw, rendered in zip(raw_points, rendered_points)
        if raw is not None and rendered is not None
    ]
    print(stats_line("raw to rendered paddle lag", render_lag, suffix=" m"))
    logged_render_lag = [
        float(record.get("rawToRenderedDistance"))
        for record in poses
        if isinstance(record.get("rawToRenderedDistance"), (int, float))
    ]
    print(stats_line("logged raw to rendered lag", logged_render_lag, suffix=" m"))
    mapped_render_lag = [
        dist(mapped, rendered)
        for mapped, rendered in zip(mapped_points, rendered_points)
        if mapped is not None and rendered is not None
    ]
    print(stats_line("mapped to rendered paddle lag", mapped_render_lag, suffix=" m"))
    logged_mapped_render_lag = [
        float(record.get("mappedToRenderedDistance"))
        for record in poses
        if isinstance(record.get("mappedToRenderedDistance"), (int, float))
    ]
    print(stats_line("logged mapped to rendered lag", logged_mapped_render_lag, suffix=" m"))

    speed_values = []
    for record in poses:
        value = record.get("speed")
        if isinstance(value, (int, float)):
            speed_values.append(float(value))
        else:
            velocity = v3(record, "velocity")
            if velocity is not None:
                speed_values.append(vec_len(velocity))
    print(stats_line("reported paddle speed", speed_values, suffix=" m/s"))

    step_distances = []
    step_speeds = []
    jump_rows = []
    for index in range(1, len(raw_points)):
        previous = raw_points[index - 1]
        current = raw_points[index]
        if previous is None or current is None:
            continue
        step = dist(previous, current)
        gap = gaps[index - 1] if index - 1 < len(gaps) else 0
        step_distances.append(step)
        if gap > 0:
            step_speeds.append(step / gap)
        jump_rows.append((step, gap, poses[index].get("sequence"), poses[index].get("source", "none")))
    print(stats_line("raw step distance", step_distances, suffix=" m"))
    print(stats_line("raw step speed", step_speeds, suffix=" m/s"))

    orientation_deltas = []
    orientations = [quat(record, "rawPaddleOrientation") for record in poses]
    for index in range(1, len(orientations)):
        delta = quat_delta_degrees(orientations[index - 1], orientations[index])
        if delta is not None:
            orientation_deltas.append(delta)
    print(stats_line("orientation step", orientation_deltas, suffix=" deg", digits=2))

    face_normals = [v3(record, "paddleFaceNormal") for record in poses]
    normal_steps = []
    normal_flips = []
    for index in range(1, len(face_normals)):
        previous = face_normals[index - 1]
        current = face_normals[index]
        if previous is None or current is None:
            continue
        dot_value = clamp(vec_dot(vec_norm(previous), vec_norm(current)), -1.0, 1.0)
        normal_steps.append(math.degrees(math.acos(dot_value)))
        if dot_value < 0.0:
            normal_flips.append((poses[index].get("sequence"), dot_value, poses[index].get("source", "none")))
    print(stats_line("table face normal step", normal_steps, suffix=" deg", digits=2))
    continuity_dots = [
        float(record.get("normalContinuityDot"))
        for record in poses
        if isinstance(record.get("normalContinuityDot"), (int, float))
    ]
    print(stats_line("normal continuity dot", continuity_dots, digits=3))
    if normal_flips:
        print("table face normal sign flips:")
        for sequence, dot_value, source in normal_flips[:8]:
            print(f"  seq={sequence} dot={dot_value:.3f} source={source}")

    joint_counts = [len(record.get("joints") or []) for record in poses]
    print(stats_line("joint count", joint_counts, digits=1))

    slow_gaps = sorted(
        ((gap, poses[index + 1].get("sequence"), poses[index + 1].get("source", "none")) for index, gap in enumerate(gaps)),
        reverse=True,
    )[:5]
    if slow_gaps:
        print("largest frame gaps:")
        for gap, sequence, source in slow_gaps:
            print(f"  seq={sequence} gap={gap * 1000.0:.1f} ms source={source}")

    largest_jumps = sorted(jump_rows, reverse=True)[:5]
    if largest_jumps:
        print("largest raw paddle jumps:")
        for step, gap, sequence, source in largest_jumps:
            print(f"  seq={sequence} jump={step:.3f} m gap={gap * 1000.0:.1f} ms source={source}")

    if hits:
        print("hits:")
        for hit in hits[:10]:
            print(
                "  "
                f"seq={hit.get('sequence')} source={hit.get('source')} "
                f"hitSpeed={fmt(hit.get('hitSpeed'), 2, ' m/s')} "
                f"distance={fmt(hit.get('hitDistance'), 3, ' m')} "
                f"energy={fmt(hit.get('swingEnergy'), 2)} "
                f"angular={fmt(hit.get('paddleAngularSpeed'), 2, ' rad/s')}"
            )
    if rejects:
        print(f"hit rejects: {dict(collections.Counter(record.get('hitRejectReason') or record.get('status') for record in rejects))}")
        reject_distances = [record.get("hitDistance") for record in rejects if isinstance(record.get("hitDistance"), (int, float))]
        reject_energy = [record.get("swingEnergy") for record in rejects if isinstance(record.get("swingEnergy"), (int, float))]
        print(stats_line("reject distance", reject_distances, suffix=" m"))
        print(stats_line("reject energy", reject_energy))

    replay = replay_trace(records)
    print_replay_summary(replay)
    return {
        "trace": str(path),
        "badRecords": bad,
        "records": len(records),
        "guided": guided_summary,
        "replay": replay,
    }


def trace_files_from_paths(paths, latest):
    files = []
    for raw_path in paths:
        path = Path(raw_path).expanduser()
        if path.is_dir():
            files.extend(sorted(path.rglob("vision-hand-*.jsonl")))
            files.extend(sorted(p for p in path.rglob("*.jsonl") if p.name.startswith("vision-hand-") is False))
        elif path.is_file():
            files.append(path)
    unique = sorted(set(files), key=lambda p: p.stat().st_mtime if p.exists() else 0)
    if latest and unique:
        return [unique[-1]]
    return unique


def find_physical_vision_pro():
    json_path = Path(tempfile.gettempdir()) / f"bouncyball-devices-{timestamp()}.json"
    run(["/usr/bin/xcrun", "devicectl", "list", "devices", "--json-output", str(json_path)])
    data = json.loads(json_path.read_text(encoding="utf-8"))
    devices = data.get("result", {}).get("devices", [])
    candidates = []
    for device in devices:
        hardware = device.get("hardwareProperties", {})
        properties = device.get("deviceProperties", {})
        name = properties.get("name", "")
        marketing = hardware.get("marketingName", "")
        platform = hardware.get("platform", "")
        reality = hardware.get("reality", "")
        if reality != "physical":
            continue
        if platform not in ("visionOS", "xrOS") and "Vision Pro" not in f"{name} {marketing}":
            continue
        candidates.append((name or marketing or "Apple Vision Pro", device.get("identifier")))
    if not candidates:
        raise RuntimeError("No physical Vision Pro found by devicectl. Pass --device <id> after it is connected.")
    return candidates[0][1]


def pull_device(args):
    device = args.device
    if device == "auto":
        device = find_physical_vision_pro()
    out_root = Path(args.out).expanduser()
    destination = out_root / f"visionpro-{timestamp()}"
    destination.mkdir(parents=True, exist_ok=True)

    bundle_ids = [args.bundle_id]
    if args.bundle_id == DEFAULT_BUNDLE_ID:
        bundle_ids.append(LEGACY_BUNDLE_ID)

    last_error = None
    copied_bundle = None
    for bundle_id in bundle_ids:
        try:
            run([
                "/usr/bin/xcrun",
                "devicectl",
                "device",
                "copy",
                "from",
                "--device",
                device,
                "--domain-type",
                "appDataContainer",
                "--domain-identifier",
                bundle_id,
                "--source",
                TRACE_SUBDIR,
                "--destination",
                str(destination),
                "--timeout",
                str(args.timeout),
            ])
            copied_bundle = bundle_id
            break
        except RuntimeError as error:
            last_error = error
            if trace_files_from_paths([str(destination)], latest=False):
                copied_bundle = bundle_id
                print(f"warning: device copy ended with an error after traces were copied: {error}", file=sys.stderr)
                break

    if copied_bundle is None:
        raise last_error or RuntimeError("Trace copy failed")

    print(f"copied device traces: device={device} bundle={copied_bundle} destination={destination}")
    files = trace_files_from_paths([str(destination)], latest=True)
    if args.analyze and files:
        analyze_file(files[-1])
    elif not files:
        print("warning: no JSONL trace files found after copy", file=sys.stderr)


def booted_vision_simulator():
    result = run(["/usr/bin/xcrun", "simctl", "list", "devices", "-j"])
    data = json.loads(result.stdout)
    candidates = []
    for runtimes in data.get("devices", {}).values():
        for device in runtimes:
            if device.get("state") == "Booted" and "Apple Vision Pro" in device.get("name", ""):
                candidates.append(device.get("udid"))
    if not candidates:
        raise RuntimeError("No booted Vision Pro simulator found. Pass --udid <simulator udid>.")
    return candidates[0]


def pull_sim(args):
    udid = args.udid or booted_vision_simulator()
    out_root = Path(args.out).expanduser()
    destination = out_root / f"sim-{udid[:8]}-{timestamp()}"
    destination.mkdir(parents=True, exist_ok=True)

    bundle_ids = [args.bundle_id]
    if args.bundle_id == DEFAULT_BUNDLE_ID:
        bundle_ids.append(LEGACY_BUNDLE_ID)

    source_dir = None
    copied_bundle = None
    last_error = None
    for bundle_id in bundle_ids:
        result = run(
            ["/usr/bin/xcrun", "simctl", "get_app_container", udid, bundle_id, "data"],
            check=False,
        )
        if result.returncode != 0:
            last_error = RuntimeError(result.stderr.strip() or result.stdout.strip())
            continue
        candidate = Path(result.stdout.strip()) / TRACE_SUBDIR
        if candidate.exists():
            source_dir = candidate
            copied_bundle = bundle_id
            break

    if source_dir is None:
        raise last_error or RuntimeError("No simulator trace directory found")

    target = destination / "VisionHandTraces"
    shutil.copytree(source_dir, target, dirs_exist_ok=True)
    print(f"copied simulator traces: udid={udid} bundle={copied_bundle} destination={destination}")
    files = trace_files_from_paths([str(destination)], latest=True)
    if args.analyze and files:
        analyze_file(files[-1])
    elif not files:
        print("warning: no JSONL trace files found after copy", file=sys.stderr)


def push_sim(args):
    udid = args.udid or booted_vision_simulator()
    files = trace_files_from_paths(args.paths, latest=False)
    if not files:
        raise RuntimeError("No trace files found")

    bundle_ids = [args.bundle_id]
    if args.bundle_id == DEFAULT_BUNDLE_ID:
        bundle_ids.append(LEGACY_BUNDLE_ID)

    data_container = None
    copied_bundle = None
    last_error = None
    for bundle_id in bundle_ids:
        result = run(
            ["/usr/bin/xcrun", "simctl", "get_app_container", udid, bundle_id, "data"],
            check=False,
        )
        if result.returncode != 0:
            last_error = RuntimeError(result.stderr.strip() or result.stdout.strip())
            continue
        data_container = Path(result.stdout.strip())
        copied_bundle = bundle_id
        break

    if data_container is None:
        raise last_error or RuntimeError("Simulator app data container not found. Install BouncyBall on the simulator first.")

    target = data_container / TRACE_SUBDIR
    target.mkdir(parents=True, exist_ok=True)
    copied = []
    for file_path in files:
        destination = target / file_path.name
        shutil.copy2(file_path, destination)
        copied.append(destination)

    print(f"pushed traces to simulator: udid={udid} bundle={copied_bundle} destination={target}")
    for path in copied:
        print(f"  {path}")


def parse_neutral_note(note):
    if not isinstance(note, str) or not note.startswith("palm "):
        return None
    parts = note.split()
    if len(parts) != 4:
        return None
    try:
        return (float(parts[1]), float(parts[2]), float(parts[3]))
    except ValueError:
        return None


def joints_by_name(record):
    result = {}
    for joint in record.get("joints") or []:
        name = joint.get("name")
        position = v3(joint, "position")
        if name and position is not None:
            result[name] = position
    return result


def pose_from_axes(position, side_axis, finger_axis, face_axis):
    return {
        "position": position,
        "sideAxis": side_axis,
        "fingerAxis": finger_axis,
        "faceAxis": face_axis,
        "faceNormal": vec_mul(face_axis, -1.0),
    }


def mounted_paddle_center_from_grip(grip_position, finger_axis, face_axis, scale):
    blade_offset = 0.25 * scale
    face_offset = 0.012 * scale
    return vec_add(vec_add(grip_position, vec_mul(finger_axis, blade_offset)), vec_mul(face_axis, face_offset))


def current_raw_pose_from_joints(record, last_world_face_normal):
    joints = joints_by_name(record)
    wrist = joints.get("forearmWrist")
    index = joints.get("indexFingerKnuckle")
    middle = joints.get("middleFingerKnuckle")
    ring = joints.get("ringFingerKnuckle")
    if wrist is None or index is None or middle is None:
        return None, last_world_face_normal

    if ring is not None:
        knuckle_center = vec_mul(vec_add(vec_add(index, middle), ring), 1.0 / 3.0)
    else:
        knuckle_center = vec_mul(vec_add(index, middle), 0.5)

    finger_axis = vec_norm(vec_sub(knuckle_center, wrist))
    lateral_reference = ring or middle
    side_axis = vec_norm(vec_sub(lateral_reference, index))
    handed_sign = -1.0 if "Left" in str(record.get("source", "")) else 1.0
    face_axis = vec_norm(vec_mul(vec_cross(side_axis, finger_axis), handed_sign))
    side_axis = vec_norm(vec_cross(finger_axis, face_axis))
    face_axis = vec_norm(vec_cross(side_axis, finger_axis))
    finger_axis = vec_norm(vec_cross(face_axis, side_axis))

    face_normal = vec_mul(face_axis, -1.0)
    normal_reference = last_world_face_normal or (1.0, 0.0, 0.0)
    if vec_dot(face_normal, normal_reference) < 0.0:
        side_axis = vec_mul(side_axis, -1.0)
        face_axis = vec_mul(face_axis, -1.0)
        face_normal = vec_mul(face_normal, -1.0)

    paddle_position = mounted_paddle_center_from_grip(wrist, finger_axis, face_axis, 0.46)
    pose = pose_from_axes(paddle_position, side_axis, finger_axis, face_axis)
    pose["palmPosition"] = wrist
    pose["joints"] = joints
    return pose, face_normal


def map_current_point_to_table(point, neutral):
    delta = vec_sub(point, neutral)
    base = (-1.18, OfflineTableTennisSim.table_height + 0.36, 0.0)
    vertical_gain = 1.70 if delta[1] < 0.0 else 1.35
    return (
        clamp(base[0] + delta[2] * 3.4, -1.36, -0.18),
        clamp(base[1] + delta[1] * vertical_gain, OfflineTableTennisSim.table_height + 0.01, OfflineTableTennisSim.table_height + 1.00),
        clamp(base[2] + delta[0] * 2.2, -OfflineTableTennisSim.table_width * 0.5 - 0.10, OfflineTableTennisSim.table_width * 0.5 + 0.10),
    )


def map_current_vector_to_table(vector):
    return vec_norm((vector[2] * 3.4, vector[1] * 1.45, vector[0] * 2.2))


def current_mapped_pose(raw_pose, neutral):
    mapped_palm = map_current_point_to_table(raw_pose["palmPosition"], neutral)
    mapped_joints = {
        name: map_current_point_to_table(position, neutral)
        for name, position in raw_pose.get("joints", {}).items()
    }
    finger_axis = map_current_vector_to_table(raw_pose["fingerAxis"])
    side_axis = map_current_vector_to_table(raw_pose["sideAxis"])
    face_axis = map_current_vector_to_table(raw_pose["faceAxis"])
    side_axis = vec_norm(vec_cross(finger_axis, face_axis)) or side_axis
    face_axis = vec_norm(vec_cross(side_axis, finger_axis)) or face_axis
    finger_axis = vec_norm(vec_cross(face_axis, side_axis)) or finger_axis
    side_axis = vec_mul(side_axis, -1.0)
    face_axis = vec_mul(face_axis, -1.0)
    blade_center = mounted_paddle_center_from_grip(mapped_palm, finger_axis, face_axis, 1.34)
    position = (
        clamp(blade_center[0], -1.32, -0.06),
        clamp(blade_center[1], OfflineTableTennisSim.table_height + 0.02, OfflineTableTennisSim.table_height + 1.02),
        clamp(blade_center[2], -OfflineTableTennisSim.table_width * 0.5 - 0.08, OfflineTableTennisSim.table_width * 0.5 + 0.08),
    )
    pose = pose_from_axes(position, side_axis, finger_axis, face_axis)
    pose["palmPosition"] = mapped_palm
    pose["joints"] = mapped_joints
    return pose


def recorded_pose(record, prefix):
    position = v3(record, f"{prefix}PaddlePosition")
    orientation = quat(record, f"{prefix}PaddleOrientation")
    if position is None or orientation is None:
        return None
    return {
        "position": position,
        "sideAxis": quat_act(orientation, (1.0, 0.0, 0.0)),
        "fingerAxis": quat_act(orientation, (0.0, 1.0, 0.0)),
        "faceAxis": quat_act(orientation, (0.0, 0.0, 1.0)),
        "faceNormal": quat_act(orientation, (0.0, 0.0, -1.0)),
    }


def build_render_frames(records):
    frames = []
    neutral = None
    last_world_face_normal = None
    for record in records:
        if record.get("kind") == "handNeutral":
            neutral = parse_neutral_note(record.get("note")) or neutral
            last_world_face_normal = None
            continue
        if record.get("kind") != "handPose":
            continue
        raw_pose, last_world_face_normal = current_raw_pose_from_joints(record, last_world_face_normal)
        if raw_pose is None:
            continue
        if neutral is None:
            neutral = raw_pose["palmPosition"]
        frame = {
            "record": record,
            "raw": raw_pose,
            "current": current_mapped_pose(raw_pose, neutral),
            "recordedMapped": recorded_pose(record, "mapped"),
            "rendered": recorded_pose(record, "rendered"),
            "ball": v3(record, "ballPosition"),
            "sequence": record.get("sequence"),
            "time": float(record.get("appTime", 0.0)),
        }
        frames.append(frame)
    return frames


def load_font(size=16):
    try:
        from PIL import ImageFont
        return ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", size)
    except Exception:
        from PIL import ImageFont
        return ImageFont.load_default()


def panel_project(point, panel, bounds, components):
    x0, y0, x1, y1 = panel
    min_a, max_a, min_b, max_b = bounds
    a = point[components[0]]
    b = point[components[1]]
    px = x0 + (a - min_a) / max(max_a - min_a, 1e-6) * (x1 - x0)
    py = y1 - (b - min_b) / max(max_b - min_b, 1e-6) * (y1 - y0)
    return (px, py)


def draw_text(draw, xy, text, fill, font):
    draw.text(xy, text, fill=fill, font=font)


def draw_line_projected(draw, start, end, panel, bounds, components, fill, width=2):
    draw.line([panel_project(start, panel, bounds, components), panel_project(end, panel, bounds, components)], fill=fill, width=width)


def draw_dot_projected(draw, point, panel, bounds, components, fill, radius=4):
    px, py = panel_project(point, panel, bounds, components)
    draw.ellipse((px - radius, py - radius, px + radius, py + radius), fill=fill)


def draw_paddle_projected(draw, pose, panel, bounds, components, fill, outline, label, font, scale):
    if pose is None:
        return
    position = pose["position"]
    side = pose["sideAxis"]
    finger = pose["fingerAxis"]
    normal = pose["faceNormal"]
    half_width = 0.175 * scale
    half_height = 0.155 * scale
    corners = [
        vec_add(vec_add(position, vec_mul(side, -half_width)), vec_mul(finger, -half_height)),
        vec_add(vec_add(position, vec_mul(side, half_width)), vec_mul(finger, -half_height)),
        vec_add(vec_add(position, vec_mul(side, half_width)), vec_mul(finger, half_height)),
        vec_add(vec_add(position, vec_mul(side, -half_width)), vec_mul(finger, half_height)),
    ]
    points = [panel_project(corner, panel, bounds, components) for corner in corners]
    draw.polygon(points, fill=fill, outline=outline)
    handle_start = vec_add(position, vec_mul(finger, -half_height))
    handle_end = vec_add(handle_start, vec_mul(finger, -0.18 * scale))
    draw_line_projected(draw, handle_start, handle_end, panel, bounds, components, outline, width=5)
    arrow_end = vec_add(position, vec_mul(normal, 0.16 * scale))
    draw_line_projected(draw, position, arrow_end, panel, bounds, components, outline, width=3)
    px, py = panel_project(position, panel, bounds, components)
    draw_text(draw, (px + 6, py - 18), label, outline, font)


HAND_CONNECTIONS = [
    ("forearmWrist", "thumbKnuckle"),
    ("thumbKnuckle", "thumbIntermediateBase"),
    ("thumbIntermediateBase", "thumbIntermediateTip"),
    ("thumbIntermediateTip", "thumbTip"),
    ("forearmWrist", "indexFingerMetacarpal"),
    ("indexFingerMetacarpal", "indexFingerKnuckle"),
    ("indexFingerKnuckle", "indexFingerIntermediateBase"),
    ("indexFingerIntermediateBase", "indexFingerIntermediateTip"),
    ("indexFingerIntermediateTip", "indexFingerTip"),
    ("forearmWrist", "middleFingerMetacarpal"),
    ("middleFingerMetacarpal", "middleFingerKnuckle"),
    ("middleFingerKnuckle", "middleFingerIntermediateBase"),
    ("middleFingerIntermediateBase", "middleFingerIntermediateTip"),
    ("middleFingerIntermediateTip", "middleFingerTip"),
    ("forearmWrist", "ringFingerMetacarpal"),
    ("ringFingerMetacarpal", "ringFingerKnuckle"),
    ("ringFingerKnuckle", "ringFingerIntermediateBase"),
    ("ringFingerIntermediateBase", "ringFingerIntermediateTip"),
    ("ringFingerIntermediateTip", "ringFingerTip"),
    ("forearmWrist", "littleFingerMetacarpal"),
    ("littleFingerMetacarpal", "littleFingerKnuckle"),
    ("littleFingerKnuckle", "littleFingerIntermediateBase"),
    ("littleFingerIntermediateBase", "littleFingerIntermediateTip"),
    ("littleFingerIntermediateTip", "littleFingerTip"),
]


def draw_hand_skeleton(draw, joints, panel, bounds, components):
    for start, end in HAND_CONNECTIONS:
        if start in joints and end in joints:
            draw_line_projected(draw, joints[start], joints[end], panel, bounds, components, (80, 170, 255), width=2)
    for name, point in joints.items():
        radius = 5 if name in ("forearmWrist", "indexFingerKnuckle", "middleFingerKnuckle", "ringFingerKnuckle") else 3
        draw_dot_projected(draw, point, panel, bounds, components, (190, 230, 255), radius=radius)


def bounds_for_points(points, components, margin=0.12):
    values = [point for point in points if point is not None]
    if not values:
        return (-1.0, 1.0, -1.0, 1.0)
    a_values = [point[components[0]] for point in values]
    b_values = [point[components[1]] for point in values]
    min_a, max_a = min(a_values), max(a_values)
    min_b, max_b = min(b_values), max(b_values)
    if abs(max_a - min_a) < 0.05:
        min_a -= 0.025
        max_a += 0.025
    if abs(max_b - min_b) < 0.05:
        min_b -= 0.025
        max_b += 0.025
    return (min_a - margin, max_a + margin, min_b - margin, max_b + margin)


def draw_table_guides(draw, panel, bounds, components, side_view=False):
    table_min_x = -OfflineTableTennisSim.table_length * 0.5
    table_max_x = OfflineTableTennisSim.table_length * 0.5
    table_min_z = -OfflineTableTennisSim.table_width * 0.5
    table_max_z = OfflineTableTennisSim.table_width * 0.5
    table_y = OfflineTableTennisSim.table_height
    if side_view:
        draw_line_projected(draw, (table_min_x, table_y, 0.0), (table_max_x, table_y, 0.0), panel, bounds, components, (80, 150, 110), width=3)
        draw_line_projected(draw, (0.0, table_y, 0.0), (0.0, table_y + OfflineTableTennisSim.net_height, 0.0), panel, bounds, components, (230, 230, 230), width=2)
    else:
        corners = [
            (table_min_x, table_y, table_min_z),
            (table_max_x, table_y, table_min_z),
            (table_max_x, table_y, table_max_z),
            (table_min_x, table_y, table_max_z),
        ]
        points = [panel_project(corner, panel, bounds, components) for corner in corners]
        draw.polygon(points, outline=(80, 150, 110))
        draw_line_projected(draw, (0.0, table_y, table_min_z), (0.0, table_y, table_max_z), panel, bounds, components, (230, 230, 230), width=2)


def render_frame_png(frame, output_path, width, height):
    from PIL import Image, ImageDraw
    image = Image.new("RGB", (width, height), (12, 13, 17))
    draw = ImageDraw.Draw(image, "RGBA")
    title_font = load_font(22)
    font = load_font(15)
    small_font = load_font(12)

    margin = 30
    gap = 22
    panel_w = (width - margin * 2 - gap * 2) // 3
    panel_h = height - 130
    panels = [
        (margin, 86, margin + panel_w, 86 + panel_h),
        (margin + panel_w + gap, 86, margin + panel_w * 2 + gap, 86 + panel_h),
        (margin + panel_w * 2 + gap * 2, 86, margin + panel_w * 3 + gap * 2, 86 + panel_h),
    ]

    record = frame["record"]
    draw_text(draw, (margin, 22), f"Vision Pro hand trace frame seq={frame['sequence']} t={frame['time']:.2f}s source={record.get('source', '--')}", (245, 245, 245), title_font)
    draw_text(draw, (margin, 54), "green raw hand paddle, orange current mapped paddle, gray recorded mapped paddle, cyan rendered paddle", (180, 185, 195), font)

    raw = frame["raw"]
    current = frame["current"]
    recorded = frame["recordedMapped"]
    rendered = frame["rendered"]
    ball = frame["ball"]

    raw_points = list(raw.get("joints", {}).values()) + [raw["position"]]
    raw_bounds = bounds_for_points(raw_points, (0, 1), margin=0.08)
    table_top_bounds = (-1.55, 1.55, -1.02, 1.02)
    table_side_bounds = (-1.55, 1.55, 0.62, 1.95)

    for panel, title in zip(panels, ("Raw hand X/Y", "Table top X/Z", "Table side X/Y")):
        draw.rectangle(panel, outline=(70, 75, 85), width=1)
        draw_text(draw, (panel[0] + 10, panel[1] + 10), title, (235, 235, 235), font)

    draw_hand_skeleton(draw, raw.get("joints", {}), panels[0], raw_bounds, (0, 1))
    draw_paddle_projected(draw, raw, panels[0], raw_bounds, (0, 1), (30, 210, 110, 70), (90, 255, 160, 230), "raw hand", small_font, 0.46)

    draw_table_guides(draw, panels[1], table_top_bounds, (0, 2), side_view=False)
    for point in current.get("joints", {}).values():
        draw_dot_projected(draw, point, panels[1], table_top_bounds, (0, 2), (100, 160, 255, 150), radius=2)
    draw_paddle_projected(draw, recorded, panels[1], table_top_bounds, (0, 2), (190, 190, 190, 42), (210, 210, 210, 150), "recorded", small_font, 1.34)
    draw_paddle_projected(draw, rendered, panels[1], table_top_bounds, (0, 2), (30, 220, 240, 55), (90, 240, 255, 210), "rendered", small_font, 1.34)
    draw_paddle_projected(draw, current, panels[1], table_top_bounds, (0, 2), (255, 150, 35, 70), (255, 180, 70, 240), "current", small_font, 1.34)
    if ball is not None:
        draw_dot_projected(draw, ball, panels[1], table_top_bounds, (0, 2), (255, 190, 70, 255), radius=6)

    draw_table_guides(draw, panels[2], table_side_bounds, (0, 1), side_view=True)
    for point in current.get("joints", {}).values():
        draw_dot_projected(draw, point, panels[2], table_side_bounds, (0, 1), (100, 160, 255, 130), radius=2)
    draw_paddle_projected(draw, recorded, panels[2], table_side_bounds, (0, 1), (190, 190, 190, 42), (210, 210, 210, 150), "recorded", small_font, 1.34)
    draw_paddle_projected(draw, rendered, panels[2], table_side_bounds, (0, 1), (30, 220, 240, 55), (90, 240, 255, 210), "rendered", small_font, 1.34)
    draw_paddle_projected(draw, current, panels[2], table_side_bounds, (0, 1), (255, 150, 35, 70), (255, 180, 70, 240), "current", small_font, 1.34)
    if ball is not None:
        draw_dot_projected(draw, ball, panels[2], table_side_bounds, (0, 1), (255, 190, 70, 255), radius=6)

    metrics = [
        f"mappedToRendered={fmt(record.get('mappedToRenderedDistance'), 3, ' m')}",
        f"rawToRendered={fmt(record.get('rawToRenderedDistance'), 3, ' m')}",
        f"speed={fmt(record.get('speed'), 2, ' m/s')}",
        f"normalDot={fmt(record.get('normalContinuityDot'), 3)}",
        f"hitDistance={fmt(record.get('hitDistance'), 3, ' m')}",
    ]
    draw_text(draw, (margin, height - 34), "  ".join(metrics), (210, 215, 220), font)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    image.save(output_path)


def write_contact_sheet(image_paths, output_path):
    from PIL import Image, ImageDraw
    if not image_paths:
        return
    thumbs = []
    for path in image_paths:
        image = Image.open(path).convert("RGB")
        image.thumbnail((420, 260))
        thumbs.append((path, image.copy()))
    cols = min(2, len(thumbs))
    rows = int(math.ceil(len(thumbs) / cols))
    cell_w = 460
    cell_h = 310
    sheet = Image.new("RGB", (cols * cell_w, rows * cell_h), (18, 19, 23))
    draw = ImageDraw.Draw(sheet)
    font = load_font(14)
    for index, (path, image) in enumerate(thumbs):
        col = index % cols
        row = index // cols
        x = col * cell_w + 20
        y = row * cell_h + 20
        sheet.paste(image, (x, y))
        draw.text((x, y + image.height + 8), path.name, fill=(230, 230, 230), font=font)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(output_path)


def parse_index_list(value):
    if not value:
        return []
    indexes = []
    for part in value.split(","):
        part = part.strip()
        if not part:
            continue
        indexes.append(int(part))
    return indexes


def select_render_frames(frames, args):
    if args.indices:
        selected = []
        for index in parse_index_list(args.indices):
            safe_index = max(0, min(len(frames) - 1, index))
            selected.append(frames[safe_index])
        return selected
    if args.times:
        times = [float(part.strip()) for part in args.times.split(",") if part.strip()]
        return [min(frames, key=lambda frame: abs(frame["time"] - time_value)) for time_value in times]
    count = max(1, args.frames)
    if count >= len(frames):
        return frames
    return [frames[round(index * (len(frames) - 1) / max(count - 1, 1))] for index in range(count)]


def render_trace(args):
    files = trace_files_from_paths(args.paths, latest=args.latest)
    if not files:
        raise RuntimeError("No trace files found")
    out_root = Path(args.out).expanduser()
    out_root.mkdir(parents=True, exist_ok=True)
    all_outputs = []
    for file_path in files:
        records, bad = read_records(file_path)
        frames = build_render_frames(records)
        if not frames:
            print(f"warning: no renderable handPose frames in {file_path}", file=sys.stderr)
            continue
        selected = select_render_frames(frames, args)
        trace_out = out_root if len(files) == 1 else out_root / file_path.stem
        outputs = []
        for index, frame in enumerate(selected):
            sequence = frame.get("sequence") or index
            output_path = trace_out / f"{args.prefix}-{index + 1:02d}-seq-{sequence}.png"
            render_frame_png(frame, output_path, args.width, args.height)
            outputs.append(output_path)
            all_outputs.append(output_path)
        contact_sheet = trace_out / f"{args.prefix}-contact-sheet.png"
        write_contact_sheet(outputs, contact_sheet)
        all_outputs.append(contact_sheet)
        print(f"rendered {len(outputs)} frames from {file_path}")
        print(f"contact sheet: {contact_sheet}")
        if bad:
            print(f"warning: skipped {bad} malformed JSONL records", file=sys.stderr)
    if not all_outputs:
        raise RuntimeError("No render images were written")
    print("render outputs:")
    for path in all_outputs:
        print(f"  {path}")


def list_devices(_args):
    json_path = Path(tempfile.gettempdir()) / f"bouncyball-devices-{timestamp()}.json"
    run(["/usr/bin/xcrun", "devicectl", "list", "devices", "--json-output", str(json_path)])
    data = json.loads(json_path.read_text(encoding="utf-8"))
    for device in data.get("result", {}).get("devices", []):
        hardware = device.get("hardwareProperties", {})
        properties = device.get("deviceProperties", {})
        if hardware.get("reality") != "physical":
            continue
        name = properties.get("name", "")
        marketing = hardware.get("marketingName", "")
        platform = hardware.get("platform", "")
        if platform in ("visionOS", "xrOS") or "Vision Pro" in f"{name} {marketing}":
            print(f"{device.get('identifier')}  {name or marketing}  platform={platform}")


def main():
    parser = argparse.ArgumentParser(description="Pull and analyze BouncyBall Vision hand traces.")
    subparsers = parser.add_subparsers(dest="command", required=True)

    analyze = subparsers.add_parser("analyze", help="Analyze JSONL trace files or directories.")
    analyze.add_argument("paths", nargs="+")
    analyze.add_argument("--latest", action="store_true", help="Analyze only the newest trace.")
    analyze.add_argument("--out", help="Write analysis JSON summary to this path.")

    replay = subparsers.add_parser("replay", help="Run offline hand-hit and bot-return replay from JSONL traces.")
    replay.add_argument("paths", nargs="+")
    replay.add_argument("--latest", action="store_true", help="Replay only the newest trace.")
    replay.add_argument("--out", help="Write replay JSON summary to this path.")

    render = subparsers.add_parser("render", help="Render hand joints and paddle poses from Vision Pro JSONL traces.")
    render.add_argument("paths", nargs="+")
    render.add_argument("--latest", action="store_true", help="Render only the newest trace.")
    render.add_argument("--out", default=f"/tmp/bouncyball-hand-render-{timestamp()}")
    render.add_argument("--frames", type=int, default=8, help="Number of evenly spaced frames to render.")
    render.add_argument("--indices", help="Comma separated zero based frame indexes to render.")
    render.add_argument("--times", help="Comma separated trace times in seconds to render.")
    render.add_argument("--width", type=int, default=1600)
    render.add_argument("--height", type=int, default=980)
    render.add_argument("--prefix", default="hand-render")

    pull_dev = subparsers.add_parser("pull-device", help="Copy traces from a physical Vision Pro app container.")
    pull_dev.add_argument("--device", default="auto")
    pull_dev.add_argument("--bundle-id", default=DEFAULT_BUNDLE_ID)
    pull_dev.add_argument("--out", default="/tmp/bouncyball-hand-traces")
    pull_dev.add_argument("--timeout", type=int, default=60)
    pull_dev.add_argument("--analyze", dest="analyze", action="store_true", default=True)
    pull_dev.add_argument("--no-analyze", dest="analyze", action="store_false")

    pull_sim_parser = subparsers.add_parser("pull-sim", help="Copy traces from a Vision Pro simulator app container.")
    pull_sim_parser.add_argument("--udid")
    pull_sim_parser.add_argument("--bundle-id", default=DEFAULT_BUNDLE_ID)
    pull_sim_parser.add_argument("--out", default="/tmp/bouncyball-hand-traces")
    pull_sim_parser.add_argument("--analyze", dest="analyze", action="store_true", default=True)
    pull_sim_parser.add_argument("--no-analyze", dest="analyze", action="store_false")

    push_sim_parser = subparsers.add_parser("push-sim", help="Copy real Vision Pro traces into the Vision Pro simulator app container.")
    push_sim_parser.add_argument("paths", nargs="+")
    push_sim_parser.add_argument("--udid")
    push_sim_parser.add_argument("--bundle-id", default=DEFAULT_BUNDLE_ID)

    subparsers.add_parser("devices", help="List physical Vision Pro devices visible to devicectl.")

    args = parser.parse_args()
    try:
        if args.command == "analyze":
            files = trace_files_from_paths(args.paths, latest=args.latest)
            if not files:
                raise RuntimeError("No trace files found")
            results = []
            for file_path in files:
                results.append(analyze_file(file_path))
            if args.out:
                out_path = Path(args.out).expanduser()
                out_path.parent.mkdir(parents=True, exist_ok=True)
                out_path.write_text(json.dumps(results, indent=2, sort_keys=True), encoding="utf-8")
                print(f"wrote analysis summary: {out_path}")
        elif args.command == "replay":
            files = trace_files_from_paths(args.paths, latest=args.latest)
            if not files:
                raise RuntimeError("No trace files found")
            results = []
            for file_path in files:
                records, bad = read_records(file_path)
                replay_result = replay_trace(records)
                replay_result["trace"] = str(file_path)
                replay_result["badRecords"] = bad
                results.append(replay_result)
                print(f"\ntrace: {file_path}")
                print_replay_summary(replay_result)
            if args.out:
                out_path = Path(args.out).expanduser()
                out_path.parent.mkdir(parents=True, exist_ok=True)
                out_path.write_text(json.dumps(results, indent=2, sort_keys=True), encoding="utf-8")
                print(f"wrote replay summary: {out_path}")
        elif args.command == "render":
            render_trace(args)
        elif args.command == "pull-device":
            pull_device(args)
        elif args.command == "pull-sim":
            pull_sim(args)
        elif args.command == "push-sim":
            push_sim(args)
        elif args.command == "devices":
            list_devices(args)
        else:
            parser.error(f"Unknown command {args.command}")
    except RuntimeError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
