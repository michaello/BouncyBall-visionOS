#!/usr/bin/env python3
"""Collect only app diagnostics from configured paired devices. Never delete on device."""
import argparse
from collections import Counter, defaultdict
from datetime import datetime, timezone
import fcntl
import gzip
import hashlib
import json
import math
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import time
from uuid import UUID

ROOT = Path.home() / "Library/Application Support/BouncyBall/Diagnostics"
LABEL = "com.test.BouncyBall.sessioncollector"
PLIST = Path.home() / "Library/LaunchAgents" / (LABEL + ".plist")
SOURCE = "Documents/RallyDiagnostics"
ROLES = ("vision", "phone")
CONTACT_INPUTS = ("hand", "swing_assist", "edge_assist", "button", "scripted")
SLOTS = ("HeadsetSessions-0.jsonl.gz", "HeadsetSessions-1.jsonl.gz")
MAX_RELAY = 64 * 1024 * 1024  # Uncompressed. Both rotating snapshots fit independently.
RELAY_TAGS = {"os", "build", "model", "version", "stage", "quality", "input", "event",
              "mode", "phase", "style", "thermal", "state", "reason", "tracking", "action", "side", "selection", "pass", "type"}
SAFE = re.compile(r"[a-zA-Z0-9_.-]{1,110}")
DEVICECTL = ["/usr/bin/xcrun", "devicectl"]


def now():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def save(path, data):
    """Replace a file only after a complete write, with restrictive permissions."""
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        try:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
            os.replace(f.name, path)
        finally:
            Path(f.name).unlink(missing_ok=True)


def save_json(path, data):
    save(path, (json.dumps(data, indent=2, sort_keys=True, allow_nan=False) + "\n").encode())


def read(path):
    return json.loads(path.read_bytes()) if path.exists() else {}


def number(n):
    return type(n) in (float, int) and math.isfinite(n)


def summary(rows):
    times = [r["uptime"] for r in rows]
    first = rows[0]
    events = Counter(r["kind"] for r in rows)
    heat, memory, stats = Counter(), [], defaultdict(list)
    metadata, stages, rally_events = {}, Counter(), Counter()
    accepted = dict.fromkeys(CONTACT_INPUTS, 0)
    rejected = dict.fromkeys(CONTACT_INPUTS, 0)
    stage = mode = "unknown"
    sections = defaultdict(Counter)
    oldest_gap = None
    over_range = accepted_over_range = unclassified = 0
    for r in rows:
        tags = r.get("tags") or {}
        if r["kind"] == "venue_ready":
            stage = tags.get("stage", "unknown")
            if stage not in ("market", "baked", "mixed", "unavailable"):
                stage = "unknown"
            stages[stage] += 1
            mode = "unknown"
        if r["kind"] == "play_start":
            mode = tags.get("mode")
            if mode not in ("Wall", "Bot", "Friend"):
                mode = "unknown"
        key = f"{stage}/{mode}"
        if r["kind"] in ("swing_detected", "waiting_for_swing", "feed_resumed", "miss_clip"):
            sections[key][r["kind"]] += 1
        if r["kind"] == "contact":
            values = r.get("values") or {}
            source, result = tags.get("input"), values.get("accepted")
            # Sequence order follows the recorder even when parts arrive out of order.
            gap = values.get("gap_physical_m")
            if number(gap) and gap >= 0:
                if oldest_gap is None:
                    oldest_gap = gap
                if source == "swing_assist" and gap > 0.9:
                    over_range += 1
                    if number(result) and result == 1:
                        accepted_over_range += 1
            if source in CONTACT_INPUTS and number(result) and result in (0, 1):
                counts = accepted if result == 1 else rejected
                counts[source] += 1
                sections[key][("accepted_" if result else "rejected_")+source] += 1
            else:
                unclassified += 1
        if r["kind"] == "session_start":
            metadata.update({k: tags[k] for k in ("os", "model", "build", "version") if k in tags})
        if r["kind"] == "rally_event":
            label = str(tags.get("event", "unknown"))
            rally_events[label if SAFE.fullmatch(label) else "unknown"] += 1
            if label in ("settled", "hit-left", "practiceWall"):
                sections[key][label] += 1
        if "thermal" in tags:
            heat[str(tags["thermal"])] += 1
        # Keep every replay sample in JSONL and the phone mirror. Aggregate
        # only the header so long clips don't dominate the metric summaries.
        if r["kind"] in ("miss_pose", "miss_step"):
            continue
        for key, value in (r.get("values") or {}).items():
            if number(value) and SAFE.fullmatch(key):
                if key == "memory_mib":
                    memory.append(value)
                stats[r["kind"] + "." + key].append((1, value, value, value, None))
        for key, m in (r.get("metrics") or {}).items():
            if not SAFE.fullmatch(key) or not isinstance(m, dict):
                continue
            if all(number(m.get(k)) for k in ("count", "mean", "min", "max", "p95")) and m["count"] > 0:
                stats[key].append((m["count"], m["mean"], m["min"], m["max"], m["p95"]))
    metrics = {}
    for key, parts in sorted(stats.items()):
        n = sum(p[0] for p in parts)
        worst = [p[4] for p in parts if p[4] is not None]
        metrics[key] = dict(count=n, mean=round(sum(p[0]*p[1] for p in parts)/n, 6),
                            min=min(p[2] for p in parts), max=max(p[3] for p in parts))
        # Quantiles cannot be pooled from bucket quantiles.
        if worst:
            metrics[key]["highest_window_p95"] = max(worst)
    gaps = [b-a for a, b in zip(times, times[1:]) if b-a > 2.5]
    return dict(app=metadata, records=len(rows), events=events, venues=stages, rally_events=rally_events,
                play_breakdown={k: dict(v) for k, v in sections.items()}, miss_clips=events["miss_clip"],
                accepted_returns=accepted, rejected_contacts=rejected, unclassified_contacts=unclassified,
                oldest_contact_gap_physical_m=oldest_gap, assisted_over_0_9m=over_range,
                accepted_assisted_over_0_9m=accepted_over_range, swing_detected=events["swing_detected"],
                first_wall=first["wall"], last_wall=rows[-1]["wall"],
                span_s=round(times[-1]-times[0], 3), missing_start="session_start" not in events,
                missing_sequences=rows[-1]["seq"]+1-len(rows),
                gaps_over_2_5s=len(gaps), largest_gap_s=round(max(gaps, default=0), 3),
                thermal_samples=heat, peak_memory_mib=max(memory, default=None), metrics=metrics)


def describe(info):
    s = [f"Recorded span {info['span_s']} s, {info['records']} records. Missing sequences {info['missing_sequences']}.",
         f"Longest recording gap above 2.5 s was {info['largest_gap_s']} s. Missing start {info['missing_start']}.",
         "Venues " + str(dict(info["venues"])),
         "Rally events " + str(dict(info["rally_events"])),
         f"Missed stroke clips {info.get('miss_clips', 0)}"]
    for key, counts in info.get("play_breakdown", {}).items():
        s.append(f"{key} {counts}")
    if "accepted_returns" in info:
        gap = info["oldest_contact_gap_physical_m"]
        s += ["Accepted returns by input " + str(info["accepted_returns"]),
              "Rejected contacts by input " + str(info["rejected_contacts"]),
              f"Unclassified contacts {info['unclassified_contacts']}. Swings detected {info['swing_detected']}.",
              "Oldest recorded contact gap " + (f"{gap:.5g} m" if gap is not None else "unavailable"),
              f"Swing-assisted contacts above 0.9 m {info['assisted_over_0_9m']}, "
              f"including {info['accepted_assisted_over_0_9m']} accepted."]
    s += ["Thermal samples " + str(dict(info["thermal_samples"])),
          "Events " + str(dict(info["events"])),
          "Window p95 is the highest interval p95. A session percentile needs the original samples.",
          "scene_update_ms describes scene callback cadence. wet_gpu_ms times only the reflection pass.",
          "Metric | samples | mean | minimum | maximum | highest window p95"]
    for k, m in info["metrics"].items():
        s.append(f"{k} | {m['count']} | {m['mean']:.5g} | {m['min']:.5g} | {m['max']:.5g} | {m.get('highest_window_p95','-')}")
    return ("\n".join(s) + "\n").encode()


def parse(data, role):
    records = defaultdict(dict)
    invalid = 0
    # A copy can end mid-record. Only newline-terminated records are committed.
    for line in data.split(b"\n")[:-1]:
        try:
            r = json.loads(line, parse_constant=lambda _: None)
            if not isinstance(r["session"], str):
                raise ValueError
            sid = str(UUID(r["session"]))
            if (r["v"] != 1 or r["role"] != role or type(r["seq"]) is not int
                    or r["seq"] < 0 or not SAFE.fullmatch(r["kind"])
                    or not all(number(r[k]) for k in ("wall", "uptime"))
                    or any(not isinstance(r.get(k, {}), dict) for k in ("metrics", "values", "tags"))):
                raise ValueError
            records[sid].setdefault(r["seq"], r)
        except (ValueError, KeyError, TypeError, OverflowError):
            invalid += 1
    return records, invalid


def merge(folder, role, data):
    sessions, bad = parse(data, role)
    added = 0
    for sid, incoming in sessions.items():
        path = folder / (sid + ".jsonl")
        old = {}
        if path.exists():
            stored, errors = parse(path.read_bytes(), role)
            if errors or set(stored) != {sid}:
                raise ValueError("Invalid local archive")
            old = stored[sid]
        before = len(old)
        for seq, row in incoming.items():
            old.setdefault(seq, row)
        rows = [old[i] for i in sorted(old)]
        if before != len(rows):
            save(path, b"".join((json.dumps(r, separators=(",", ":"), allow_nan=False)+"\n").encode() for r in rows))
            added += len(rows)-before
        info = summary(rows)
        save_json(path.with_suffix(".json"), info)
        save(path.with_suffix(".txt"), describe(info))
    return added, bad


def ctl(*args, timeout=35):
    # Wireless CoreDevice tunnels sometimes need a second attempt after wake.
    for attempt in range(2):
        try:
            result = subprocess.run(DEVICECTL + ["--timeout", str(timeout), *args, "--json-output", "-"],
                                    stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                    timeout=timeout+8, check=True)
            if args[:2] == ("device", "copy"):
                return
            return json.loads(result.stdout)["result"]
        except (subprocess.TimeoutExpired, subprocess.CalledProcessError) as exc:
            transient = re.search(rb"timeout|timed out|disconnected|unreachable|connection (?:reset|refused|lost)",
                                  exc.stderr or b"", re.I)
            if attempt or (not transient and not isinstance(exc, subprocess.TimeoutExpired)):
                raise
            time.sleep(2)
            timeout = max(60, timeout)


def paired(devices, udid):
    for d in devices:
        hw = d.get("hardwareProperties", {})
        connection = d.get("connectionProperties", {})
        if hw.get("udid") == udid and hw.get("reality") == "physical" and connection.get("pairingState") == "paired":
            # A locally available device may have a disconnected idle tunnel until the first request.
            return connection.get("tunnelState") == "connected" or bool(connection.get("transportType"))
    return False


def pull(root, role, target):
    folder = root / role
    folder.mkdir(exist_ok=True, mode=0o700)
    flags = ("--device", target["id"], "--domain-type", "appDataContainer",
             "--domain-identifier", target["bundle"])
    files = ctl("device", "info", "files", *flags, "--subdirectory", SOURCE, "--no-recurse")["files"]
    index = folder / "index.json"
    seen = read(index)
    status = dict(state="ok", copied=0, added=0, invalid=0, files=0, incomplete=0)
    for f in files:
        name = Path(f.get("name") or f.get("relativePath", "")).name
        if (not name.startswith("rally-") or not name.endswith(".jsonl")
                or not SAFE.fullmatch(name) or f.get("resources", {}).get("isSymbolicLink")):
            continue
        status["files"] += 1
        meta = f.get("metadata", {})
        stamp = [meta.get("size"), meta.get("lastModDate")]
        if stamp == seen.get(name) and None not in stamp:
            continue
        with tempfile.TemporaryDirectory(dir=folder) as tmp:
            p = Path(tmp)/"download"
            ctl("device", "copy", "from", *flags, "--source", SOURCE+"/"+name, "--destination", str(p), timeout=40)
            if not p.is_file() or p.is_symlink():
                raise ValueError("Unexpected transfer")
            data = p.read_bytes()
        added, invalid = merge(folder, role, data)
        status["added"] += added
        status["invalid"] += invalid
        status["copied"] += 1
        if not data.endswith(b"\n"):
            status["incomplete"] += 1
        # A rotated part cannot repair a final incomplete line unless its size
        # or modification date changes. Avoid copying a dead session forever.
        if len(data) == stamp[0]:
            seen[name] = stamp
            save_json(index, seen)
        if status["incomplete"] or invalid or (stamp[0] is not None and len(data) < stamp[0]):
            status["state"] = "partial"
        elif stamp[0] is not None and len(data) > stamp[0] and status["state"] == "ok":
            status["state"] = "growing"
    return status


def snapshot_sources(folder):
    # Only files produced by merge() can participate. Ignore exports, config,
    # credentials, symlinks and phone sessions even if copied into this folder.
    files = []
    for path in folder.glob("*.jsonl"):
        try:
            if str(UUID(path.stem)) != path.stem or path.is_symlink() or not path.is_file():
                continue
        except ValueError:
            continue
        info = read(path.with_suffix(".json"))
        stat = path.stat()
        files.append((info.get("last_wall", stat.st_mtime), path, stat.st_size, stat.st_mtime_ns))
    return sorted(files)


def write_snapshot(path, files):
    # Take a suffix of complete, chronological records. A session can span many
    # four-MiB source parts; never cut a row in half at the retention boundary.
    remaining = MAX_RELAY
    chunks = []
    for _, source, size, _ in reversed(files):
        if not remaining:
            break
        with source.open("rb") as f:
            start = max(0, size-remaining)
            if start:
                f.seek(start-1)
                if f.read(1) != b"\n":
                    f.readline(remaining)
            chunk = f.read(remaining)
        if not chunk.endswith(b"\n"):
            chunk = chunk[:chunk.rfind(b"\n")+1]
        chunks.append((source.stem, chunk))
        remaining -= len(chunk)
        if start:
            break
    count = total = 0
    with path.open("wb") as raw, gzip.GzipFile(filename="", mode="wb", fileobj=raw, mtime=0, compresslevel=3) as out:
        for sid, chunk in reversed(chunks):
            for line in chunk.splitlines():
                row = json.loads(line)
                if row.get("role") != "vision" or str(UUID(row["session"])) != sid:
                    raise ValueError("Unexpected record in headset archive")
                item = {key: row[key] for key in ("v", "role", "session", "seq", "kind", "wall", "uptime",
                                                 "values", "metrics") if key in row}
                if "tags" in row:
                    item["tags"] = {k: v for k, v in row["tags"].items() if k in RELAY_TAGS}
                payload = (json.dumps(item, separators=(",", ":"), allow_nan=False)+"\n").encode()
                total += len(payload)
                if total > MAX_RELAY:
                    raise ValueError("Relay size exceeded")
                out.write(payload)
                count += 1
    return count, total


def relay(root, target):
    files = snapshot_sources(root/"vision")
    if not files:
        return {"state": "empty"}
    flags = ("--device", target["id"], "--domain-type", "appDataContainer",
             "--domain-identifier", target["bundle"])
    # Check only our two reserved slots. Missing files after an app reinstall
    # must trigger a new upload even if the source is unchanged.
    remote = ctl("device", "info", "files", *flags, "--subdirectory", "Documents", "--no-recurse",
                 "--search", "HeadsetSessions-")["files"]
    slots = {}
    for row in remote:
        name = Path(row.get("name") or row.get("relativePath", "")).name
        if name in SLOTS:
            if any(row.get("resources", {}).get(k) for k in ("isSymbolicLink", "isDirectory")):
                raise ValueError("Reserved path is not a file")
            slots[name] = row.get("metadata", {}).get("size")
    index = root/"relay.json"
    prior = read(index)
    source_key = hashlib.sha256(json.dumps([(p.name, n, t) for _,p,n,t in files]).encode()).hexdigest()
    current = prior.get("file")
    valid = current in slots and slots[current] == prior.get("bytes")
    if valid and prior.get("source") == source_key:
        return {"state": "unchanged", "file": current, "records": prior["records"]}
    # Always replace the inactive slot. The previous verified snapshot stays
    # readable through a disconnect or process interruption, with no delete.
    name = SLOTS[1] if current == SLOTS[0] or (not current and SLOTS[0] in slots) else SLOTS[0]
    dest = "Documents/"+name
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        src, back = Path(tmp)/name, Path(tmp)/"verified"
        count, total = write_snapshot(src, files)
        if not count:
            return {"state": "empty"}
        checksum = hashlib.sha256(src.read_bytes()).hexdigest()
        if valid and prior.get("sha256") == checksum:
            save_json(index, dict(prior, source=source_key))
            return {"state": "unchanged", "file": current, "records": count}
        ctl("device", "copy", "to", *flags, "--source", str(src), "--destination", dest, timeout=90)
        ctl("device", "copy", "from", *flags, "--source", dest, "--destination", str(back), timeout=90)
        if back.is_symlink() or hashlib.sha256(back.read_bytes()).hexdigest() != checksum:
            raise ValueError("Phone verification failed")
        verified = dict(file=name, records=count, raw_bytes=total, bytes=src.stat().st_size, sha256=checksum)
        save_json(index, dict(verified, source=source_key, verified_at=now()))
    return dict(verified, state="verified")


def once(root):
    config = read(root/"config.json")
    if not config:
        raise SystemExit("No local device configuration. Run install first.")
    with (root/"collector.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return {"state": "already collecting"}
        status = {"started": now()}
        errors = (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError)
        try:
            devices = ctl("list", "devices")["devices"]
        except errors as e:
            devices = []
            status["discovery"] = type(e).__name__
        for role in ROLES:
            if role not in config:
                continue
            entry = config[role]
            try:
                status[role] = pull(root, role, entry) if paired(devices, entry["id"]) else {"state": "offline"}
            except errors as e:
                status[role] = {"state": "deferred", "error": type(e).__name__}
        # A new session may have reached the Mac while the phone was offline.
        # Retry its delivery even when the headset is no longer present.
        if all(role in config for role in ROLES):
            try:
                phone = config["phone"]
                status["relay"] = relay(root, phone) if paired(devices, phone["id"]) else {"state": "offline"}
            except errors as e:
                status["relay"] = {"state": "deferred", "error": type(e).__name__}
        status["finished"] = now()
        save_json(root/"status.json", status)
        return status


def install(root, config, plist=PLIST):
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    root.chmod(0o700)
    save_json(root/"config.json", config)
    script = root/"collect.py"
    save(script, Path(__file__).read_bytes())
    # Use normal scheduling for short CoreDevice calls. Background priority
    # can starve discovery for longer than the wireless transfer timeout.
    job = dict(Label=LABEL, ProgramArguments=["/usr/bin/python3", "-I", str(script), "once"],
               StartInterval=120, RunAtLoad=True, Umask=0o077)
    domain = "gui/"+str(os.getuid())
    subprocess.run(["/bin/launchctl", "bootout", domain+"/"+LABEL], capture_output=True)
    save(plist, plistlib.dumps(job))
    subprocess.run(["/bin/launchctl", "bootstrap", domain, str(plist)], check=True)
    return {"installed": LABEL, "interval_s": 120, "destinations": list(config)}


def main():
    os.umask(0o077)
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("command", choices=["install", "once", "status"])
    for role in ROLES:
        cli.add_argument("--"+role+"-id")
        cli.add_argument("--"+role+"-bundle", default="com.test.BouncyBall."+("AB" if role=="vision" else "PaddleAB"))
    args = cli.parse_args()
    if args.command == "install":
        config = {}
        for role in ROLES:
            device = getattr(args, role+"_id")
            if device:
                bundle = getattr(args, role+"_bundle")
                if not re.fullmatch(r"[a-fA-F0-9-]{20,48}", device) or not SAFE.fullmatch(bundle):
                    cli.error("Invalid device or bundle value")
                config[role] = dict(id=device, bundle=bundle)
        if not config:
            cli.error("Provide at least one device ID")
        result = install(ROOT, config)
    elif args.command == "status":
        result = read(ROOT/"status.json")
    else:
        result = once(ROOT)
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
