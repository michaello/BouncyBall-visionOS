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


def analyze_file(path):
    records, bad = read_records(path)
    poses = [record for record in records if record.get("kind") == "handPose"]
    hits = [record for record in records if record.get("kind") == "handHit"]
    rejects = [record for record in records if record.get("kind") == "handHitReject"]

    print(f"\ntrace: {path}")
    print(f"records: total={len(records)} bad={bad} handPose={len(poses)} handHit={len(hits)} handHitReject={len(rejects)}")
    print(f"kinds: {dict(collections.Counter(record.get('kind', 'unknown') for record in records))}")
    print(f"sources: {dict(collections.Counter(record.get('source', 'none') for record in records))}")
    print(f"modes: {dict(collections.Counter(record.get('mode', 'unknown') for record in records))}")

    if not poses:
        print("replay: not ready, no handPose frames")
        return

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
    mapped_render_lag = [
        dist(mapped, rendered)
        for mapped, rendered in zip(mapped_points, rendered_points)
        if mapped is not None and rendered is not None
    ]
    print(stats_line("mapped to rendered paddle lag", mapped_render_lag, suffix=" m"))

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

    print_replay_summary(replay_trace(records))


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

    replay = subparsers.add_parser("replay", help="Run offline hand-hit and bot-return replay from JSONL traces.")
    replay.add_argument("paths", nargs="+")
    replay.add_argument("--latest", action="store_true", help="Replay only the newest trace.")
    replay.add_argument("--out", help="Write replay JSON summary to this path.")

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
            for file_path in files:
                analyze_file(file_path)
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
