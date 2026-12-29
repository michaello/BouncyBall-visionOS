import json
import gzip
import subprocess
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import patch
import uuid

import collect


class RecorderTests(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.root = Path(t.name) / "private data"
        self.root.mkdir(mode=0o700)
        self.sid = str(uuid.uuid4())
        self.role = "vision"
        self.target = dict(id="00000000-0000000000000000", bundle="com.test.BouncyBall.AB")
        self.config = {self.role: self.target}
        self.folder = self.root / self.role
        self.part = "rally-1786453311234-" + self.sid + "-000001.jsonl"
        self.name = self.folder / self.sid
        self.device = dict(hardwareProperties={"udid": self.target["id"], "reality": "physical"},
                           connectionProperties={"pairingState": "paired", "tunnelState": "connected"})

    def sample(self, seq, *, count=20, mean=3, p95=10, **kwargs):
        rec = dict(v=1, role=self.role, seq=seq, session=self.sid.upper(), wall=1681947265+seq, uptime=640+seq,
                   kind="summary", tags={"thermal": "nominal"}, values={"memory_mib": 100+seq},
                   metrics={"frame_ms": dict(count=count, min=1, mean=mean, max=30, p95=p95)})
        rec.update(kwargs)
        return json.dumps(rec).encode() + b"\n"

    def test_delayed_missing_start_rotation_partial_invalid_and_dedup(self):
        self.assertEqual(collect.merge(self.folder, self.role, self.sample(4)+self.sample(5)[:14]), (1,0))
        info = collect.read(self.name.with_suffix(".json"))
        self.assertEqual(info["missing_sequences"], 4)
        self.assertTrue(info["missing_start"])
        start = self.sample(0, kind="session_start", metrics={}, values={}, tags={"build": "35"})
        self.assertEqual(collect.merge(self.folder, self.role, start+
            self.sample(4)+self.sample(5, count=10, mean=6, p95=21)+self.sample(6, role="phone")+b"bad\n"), (2,2))
        self.assertEqual(collect.merge(self.folder, self.role, start), (0,0))
        info = collect.read(self.name.with_suffix(".json"))
        self.assertFalse(info["missing_start"])
        self.assertEqual(info["missing_sequences"], 3)
        self.assertEqual(info["records"], 3)
        self.assertEqual(info["events"], dict(session_start=1, summary=2))
        self.assertEqual(info["thermal_samples"], dict(nominal=2))
        self.assertEqual(info["peak_memory_mib"], 105)
        self.assertEqual(info["largest_gap_s"], 4)
        self.assertEqual(info["app"]["build"], "35")
        self.assertEqual(info["metrics"]["frame_ms"], dict(count=30, mean=4, min=1, max=30, highest_window_p95=21))
        self.assertIn("frame_ms", self.name.with_suffix(".txt").read_text())
        self.assertEqual(self.name.with_suffix(".jsonl").stat().st_mode & 0o777, 0o600)

    def test_breakdown_by_venue_and_rally(self):
        records = (self.sample(0, kind="venue_ready", tags={"stage":"market"}) +
                   self.sample(1, kind="venue_ready", tags={"stage":"baked"}) +
                   self.sample(2, kind="rally_event", tags={"event":"hit-left"}))
        self.assertEqual(collect.merge(self.folder, "vision", records), (3,0))
        report = collect.read(self.name.with_suffix(".json"))
        self.assertEqual(report["venues"], {"market":1, "baked":1})
        self.assertEqual(report["rally_events"], {"hit-left":1})

    def test_separate_bot_returns_from_wall_drills(self):
        records = (self.sample(0, kind="venue_ready", tags={"stage":"market"}) +
                   self.sample(1, kind="play_start", tags={"mode":"Bot"}) +
                   self.sample(2, kind="contact", tags={"input":"hand"}, values={"accepted":1}) +
                   self.sample(3, kind="venue_ready", tags={"stage":"mixed"}) +
                   self.sample(4, kind="play_start", tags={"mode":"Wall"}) +
                   self.sample(5, kind="contact", tags={"input":"swing_assist"}, values={"accepted":1}) +
                   self.sample(6, kind="rally_event", tags={"event":"practiceWall"}))
        self.assertEqual(collect.merge(self.folder, "vision", records), (7, 0))
        report = collect.read(self.name.with_suffix(".json"))
        self.assertEqual(report["venues"], {"market":1, "mixed":1})
        self.assertEqual(report["play_breakdown"], {"market/Bot":{"accepted_hand":1},
                         "mixed/Wall":{"accepted_swing_assist":1, "practiceWall":1}})

    def test_contacts_by_source_and_physical_gap(self):
        def contact(seq, source, result, gap):
            return self.sample(seq, kind="contact", tags={"input":source},
                               values={"accepted":result, "gap_physical_m":gap, "impact_gap_m":4})
        late = (contact(5, "swing_assist", 1, 0.9001) + contact(6, "swing_assist", 0, 1.0) +
                contact(7, "swing_assist", 1, 0.9) + contact(8, "scripted", 1, 1.3) +
                self.sample(9, kind="swing_detected", values={"gap_physical_m":3}) +
                self.sample(10, kind="swing_detected", values={"gap_physical_m":4}) +
                contact(11, "edge_assist", 1, 0.08) + contact(12, "edge_assist", 0, 0.11))
        early = (self.sample(0, kind="contact", tags={"input":"button"}, values={"accepted":1}) +
                 contact(1, "hand", 1, 0.12) + contact(2, "hand", 0, 0.03) +
                 contact(3, "button", 0, 0.07) + contact(4, "scripted", 0, 1.7))
        collect.merge(self.folder, "vision", late)
        collect.merge(self.folder, "vision", early+late)
        info = collect.read(self.name.with_suffix(".json"))
        self.assertEqual(info["accepted_returns"], {"button":1, "hand":1, "swing_assist":2, "scripted":1, "edge_assist":1})
        self.assertEqual(info["rejected_contacts"], dict.fromkeys(collect.CONTACT_INPUTS, 1))
        self.assertEqual(info["unclassified_contacts"], 0)
        self.assertEqual(info["oldest_contact_gap_physical_m"], 0.12)
        self.assertEqual(info["assisted_over_0_9m"], 2)
        self.assertEqual(info["accepted_assisted_over_0_9m"], 1)
        self.assertEqual(info["swing_detected"], 2)
        text = self.name.with_suffix(".txt").read_text()
        for fragment in ["Swings detected 2", "0.12 m", "above 0.9 m 2, including 1 accepted", "'swing_assist': 2"]:
            self.assertIn(fragment, text)

    def test_missed_strokes_survive_rotation_and_phone_snapshot(self):
        start = (self.sample(0, kind="venue_ready", tags={"stage":"mixed"}, metrics={}, values={}) +
                 self.sample(1, kind="play_start", tags={"mode":"Wall"}, metrics={}, values={}) +
                 self.sample(2, kind="miss_clip", tags={"side":"left", "mode":"Wall"}, metrics={},
                             values={"clip":42, "scale":0.65, "steps":1, "poses":1}))
        detail = (self.sample(3, kind="miss_pose", tags={"side":"left"}, metrics={},
                              values={"clip":42, "index":0, "time":-0.0101, "x":-1.24, "qw":0.70710678}) +
                  self.sample(4, kind="miss_step", tags={"tracking":"tracked"}, metrics={},
                              values={"clip":42, "index":0, "tick":320, "vx":-2.38, "spin_y":31.1}))
        # Source parts may arrive out of order. Orphan samples are not additional clips.
        self.assertEqual(collect.merge(self.folder, self.role, detail), (2, 0))
        self.assertEqual(collect.read(self.name.with_suffix(".json"))["miss_clips"], 0)
        self.assertEqual(collect.merge(self.folder, self.role, start + detail), (3, 0))
        info = collect.read(self.name.with_suffix(".json"))
        self.assertEqual(info["miss_clips"], 1)
        self.assertEqual(info["play_breakdown"]["mixed/Wall"], {"miss_clip":1})
        self.assertEqual(info["metrics"]["miss_clip.scale"]["mean"], 0.65)
        self.assertFalse(any(k.startswith(("miss_pose.", "miss_step.")) for k in info["metrics"]))
        self.assertIn("Missed stroke clips 1", self.name.with_suffix(".txt").read_text())
        snapshot = self.root / collect.SLOTS[0]
        count, _ = collect.write_snapshot(snapshot, collect.snapshot_sources(self.folder))
        self.assertEqual(count, 5)
        expected = [json.loads(line) for line in (start + detail).splitlines()]
        self.assertEqual([json.loads(line) for line in gzip.decompress(snapshot.read_bytes()).splitlines()], expected)

    def test_no_contact_inference_from_legacy_logs(self):
        rows = (self.sample(0, kind="contact", values={"accepted":1}, tags={"input":"other"}) +
                self.sample(1, kind="contact", values={"accepted":None}, tags={"input":"hand"}) +
                self.sample(2, kind="rally_event", tags={"event":"hit-left"}, values={"accepted":1}) +
                self.sample(3, kind="contact", tags={"input":"swing_assist"}, values={"impact_gap_m":3}))
        collect.merge(self.folder, "vision", rows)
        info = collect.read(self.name.with_suffix(".json"))
        self.assertIsNone(info["oldest_contact_gap_physical_m"])
        self.assertEqual(info["assisted_over_0_9m"], 0)
        self.assertEqual(info["swing_detected"], 0)
        self.assertEqual(info["unclassified_contacts"], 3)
        self.assertEqual(sum(info["accepted_returns"].values()), 0)
        self.assertEqual(sum(info["rejected_contacts"].values()), 0)
        self.assertIn("contact gap unavailable", self.name.with_suffix(".txt").read_text())

    def test_skip_unpaired_and_simulated(self):
        for item in ([], [{}], [dict(self.device, connectionProperties={"pairingState":"unpaired"})],
                     [dict(self.device, hardwareProperties={"udid":self.target["id"], "reality":"simulated"})],
                     [dict(self.device, connectionProperties={"pairingState":"paired","tunnelState":"disconnected"})]):
            self.assertFalse(collect.paired(item, self.target["id"]))
        self.assertTrue(collect.paired([self.device], self.target["id"]))

    def test_growing_file_is_complete(self):
        raw = self.sample(0)+self.sample(1)
        def fake(*args, **kwargs):
            if args[:3] == ("device", "info", "files"):
                return dict(files=[dict(name=self.part, metadata=dict(size=12, lastModDate="known"))])
            Path(args[args.index("--destination")+1]).write_bytes(raw)
        with patch("collect.ctl", side_effect=fake):
            result = collect.pull(self.root, self.role, self.target)
        self.assertEqual(result["state"], "growing")
        self.assertEqual(result["added"], 2)
        self.assertEqual(result["incomplete"], 0)

    def test_timeout_retries_only_once(self):
        error = subprocess.TimeoutExpired(["xcrun"], 35)
        ok = subprocess.CompletedProcess(["xcrun"], 0, b'{"result":{"ok":true}}')
        with patch("collect.time.sleep"), patch("collect.subprocess.run", side_effect=[error, ok]) as run:
            self.assertEqual(collect.ctl("list", "devices"), {"ok": True})
            self.assertEqual(run.call_count, 2)
            self.assertIn("60", run.call_args.args[0])
        with patch("collect.time.sleep"), patch("collect.subprocess.run", side_effect=error) as run:
            with self.assertRaises(subprocess.TimeoutExpired):
                collect.ctl("list", "devices")
            self.assertEqual(run.call_count, 2)

    def test_snapshot_limits_and_minimization(self):
        self.folder.mkdir()
        (self.folder/"not-a-session.jsonl").write_bytes(b"never send")
        (self.folder/(str(uuid.uuid4())+".jsonl")).symlink_to(self.folder/"not-a-session.jsonl")
        collect.merge(self.folder, self.role, self.sample(1)+self.sample(2))
        collect.merge(self.folder, self.role, self.sample(3, tags={"thermal":"nominal","udid":self.target["id"]},
                                                              extra="do not forward"))
        limit = len(self.name.with_suffix(".jsonl").read_bytes())-5
        output = self.root/"mirror.gz"
        with patch("collect.MAX_RELAY", limit):
            n, size = collect.write_snapshot(output, collect.snapshot_sources(self.folder))
        payload = gzip.decompress(output.read_bytes())
        self.assertEqual(n, 2)
        self.assertEqual(len(payload), size)
        self.assertLessEqual(size, limit)
        self.assertNotIn(self.target["id"].encode(), payload)
        self.assertNotIn(b"do not forward", payload)
        self.assertEqual([json.loads(line)["seq"] for line in payload.splitlines()], [2,3])

    def test_two_slots_retry_after_disconnect_and_verify(self):
        phone = dict(id="00000000-0000000000000001",bundle="com.test.BouncyBall.PaddleAB")
        phone_device = dict(self.device,hardwareProperties=dict(udid=phone["id"],reality="physical"))
        collect.save_json(self.root/"config.json", dict(vision=self.target,phone=phone))
        uploads, slots = [], {}
        devices = [self.device]
        corrupt = False
        def fake(*args, **kwargs):
            def arg(key):
                return args[args.index(key)+1]
            if args == ("list","devices"):
                return dict(devices=devices)
            if args[:3] == ("device","info","files"):
                if arg("--subdirectory")==collect.SOURCE:
                    return dict(files=[])
                self.assertEqual(arg("--subdirectory"), "Documents")
                self.assertEqual(arg("--search"), "HeadsetSessions-")
                return dict(files=[dict(name=k, metadata=dict(size=len(v))) for k,v in slots.items()])
            self.assertEqual(arg("--device"),phone["id"])
            self.assertEqual(arg("--domain-identifier"),phone["bundle"])
            self.assertEqual(arg("--domain-type"),"appDataContainer")
            self.assertNotIn("--remove-existing-content", args)
            if args[:3] == ("device","copy","to"):
                remote = arg("--destination")
                self.assertIn(remote, ["Documents/"+n for n in collect.SLOTS])
                slots[remote]=Path(arg("--source")).read_bytes()
                uploads.append(remote)
                return
            self.assertEqual(args[:3], ("device","copy","from"))
            Path(arg("--destination")).write_bytes(b"truncated" if corrupt else slots[arg("--source")])
        with patch("collect.ctl",side_effect=fake):
            collect.merge(self.folder, self.role, self.sample(0))
            self.assertEqual(collect.once(self.root)["relay"]["state"],"offline")
            self.assertFalse(uploads)
            devices[:] = [phone_device]
            sent=collect.once(self.root)["relay"]
            self.assertEqual(sent["state"],"verified")
            self.assertEqual(sent["file"],collect.SLOTS[0])
            first=slots[uploads[0]]
            self.assertEqual(collect.once(self.root)["relay"]["state"], "unchanged")
            self.assertEqual(len(uploads),1)
            collect.merge(self.folder, self.role, self.sample(1))
            corrupt=True
            self.assertEqual(collect.once(self.root)["relay"]["state"], "deferred")
            self.assertEqual(slots[uploads[0]],first)
            self.assertEqual(collect.read(self.root/"relay.json")["file"],collect.SLOTS[0])
            corrupt=False
            self.assertEqual(collect.once(self.root)["relay"]["records"],2)
            self.assertEqual(uploads[-1],uploads[-2])
            self.assertEqual(uploads[-1],"Documents/"+collect.SLOTS[1])
            self.assertEqual(len(gzip.decompress(slots[uploads[-1]]).splitlines()),2)
            slots.clear()  # Simulate app reinstallation.
            self.assertEqual(collect.once(self.root)["relay"]["state"],"verified")
            self.assertNotIn(phone["id"],(self.root/"status.json").read_text())

    def test_install_only_in_temporary_tree(self):
        plist = self.root / "agents/collector.plist"
        with patch("collect.subprocess.run") as launcher:
            collect.install(self.root, self.config, plist)
            self.assertEqual(launcher.call_count, 2)
            self.assertEqual(launcher.call_args.args[0][1], "bootstrap")
        args = plistlib.loads(plist.read_bytes())
        self.assertEqual(args["StartInterval"], 120)
        self.assertNotEqual(args.get("ProcessType"), "Background")
        self.assertTrue(args["RunAtLoad"])
        self.assertEqual(args["ProgramArguments"][-2:], [str(self.root/"collect.py"), "once"])
        self.assertNotIn(self.target["id"], plist.read_text())
        self.assertEqual((self.root/"config.json").stat().st_mode & 0o777, 0o600)
        self.assertEqual(self.root.stat().st_mode & 0o777, 0o700)
        self.assertEqual((self.root/"collect.py").read_bytes(), Path(collect.__file__).read_bytes())

    def test_simulated_subprocess_and_failure_recovery(self):
        # Feed the real CLI adapter against a temporary command on disk. No device or launchd.
        fixture = self.root / "device"
        fixture.mkdir()
        source = fixture / self.part
        source.write_bytes(self.sample(0))
        collect.save_json(self.root/"config.json", self.config)
        collect.save_json(fixture/"devices.json", {"devices":[self.device]})
        shim = self.root / "fake"
        shim.write_text("""import sys, pathlib, json
f=pathlib.Path(__file__).parent/'device'
args=sys.argv[1:]
assert args[:1]==['--timeout'] and args[-2:]==['--json-output','-']
a=args[2:-2]
if a==['list','devices']:
    data=json.loads((f/'devices.json').read_text())
else:
    assert a[a.index('--domain-type')+1]=='appDataContainer'
    assert a[a.index('--domain-identifier')+1]=='com.test.BouncyBall.AB'
    if a[:3]==['device','info','files']:
        assert a[a.index('--subdirectory')+1]=='Documents/RallyDiagnostics'
        data={'files':[{'name': 'RallyDiagnostics/'+p.name, 'metadata':{'size':p.stat().st_size,'lastModDate':'known'}} for p in f.glob('*.jsonl')]}
    else:
        assert a[:3]==['device','copy','from']
        src=a[a.index('--source')+1]
        assert src.startswith('Documents/RallyDiagnostics/rally-')
        if (f/'interrupt').exists():sys.exit(1)
        pathlib.Path(a[a.index('--destination')+1]).write_bytes((f/pathlib.Path(src).name).read_bytes())
        sys.exit(0)
print(json.dumps({'result':data}))
""")
        (fixture/"unrelated.jsonl").write_bytes(self.sample(1))
        with patch.object(collect, "DEVICECTL", ["/usr/bin/python3", "-I", str(shim)]):
            status = collect.once(self.root)
            self.assertEqual(status[self.role]["added"], 1)
            self.assertEqual(collect.once(self.root)[self.role]["copied"], 0)
            source.write_bytes(self.sample(0)+self.sample(1))
            (fixture/"interrupt").touch()
            self.assertEqual(collect.once(self.root)[self.role]["state"], "deferred")
            self.assertEqual(collect.read(self.name.with_suffix(".json"))["records"], 1)
            (fixture/"interrupt").unlink()
            self.assertEqual(collect.once(self.root)[self.role]["added"], 1)
            source.write_bytes(self.sample(0))
            self.assertEqual(collect.once(self.root)[self.role]["added"], 0)
            self.assertEqual(collect.read(self.name.with_suffix(".json"))["records"], 2)
            source.write_bytes(self.sample(0)+b"{")
            self.assertEqual(collect.once(self.root)[self.role]["state"], "partial")
            self.assertEqual(collect.once(self.root)[self.role]["copied"], 0)
            source.write_bytes(self.sample(0) + self.sample(1) + self.sample(2))
            self.assertEqual(collect.once(self.root)[self.role]["added"], 1)
            collect.save_json(fixture/"devices.json", {"devices":[]})
            self.assertEqual(collect.once(self.root)[self.role]["state"], "offline")
            self.assertNotIn(self.target["id"], (self.root/"status.json").read_text())


if __name__ == "__main__":
    unittest.main()
