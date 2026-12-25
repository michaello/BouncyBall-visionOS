"""Synthetic JSONL regression cases for contact attribution in the actual analyzer."""
import json
from pathlib import Path
from types import SimpleNamespace
import sys
import tempfile

SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))
import vision_validation_analyze as analyzer


def checkpoint(status, note=""):
    return dict(kind="validationCheckpoint", status=status, note=f"checkpoint={status} {note}")


def contact(sequence):
    return [dict(kind="handHit", source="Simulated hand", sequence=sequence),
            dict(kind="handHitApplied", status="Mounted hand", sequence=sequence, isArmed=True)]


def cases():
    marker = dict(kind="validationNaturalContact", sequence=15, status="accepted", note="frameLoop=true")
    start = checkpoint("naturalContactCandidate")
    end = checkpoint("naturalContactComplete", "observed=true")
    natural = [start, *contact(15), marker, end]
    forced = [checkpoint("forcedContactCandidate"), *contact(32), checkpoint("forcedContactComplete")]
    reject = dict(kind="handHitReject", hitRejectReason="obbDistance", sequence=46)
    rejected = [checkpoint("forcedRejectCandidate"), reject, checkpoint("forcedRejectComplete")]
    smoke = forced + rejected
    yield "both paths", natural + smoke, (True, True)
    yield "forced alone", smoke, (False, True)
    yield "natural with unrelated rejection", [reject] + natural, (True, False)
    yield "natural skipped", [checkpoint("naturalContactSkipped")] + smoke, (False, True)
    yield "forced hit skipped", natural + [checkpoint("forcedContactSkipped")] + rejected, (True, False)
    yield "forced reject skipped", [reject] + natural + forced + [checkpoint("forcedRejectSkipped")], (True, False)
    yield "late forced hit", natural + [forced[0], forced[-1], *contact(32)] + rejected, (True, False)
    yield "missing forced application", natural + forced[:2] + forced[-1:] + rejected, (True, False)
    yield "unattributed reject", natural + forced + [rejected[0], dict(kind="handHitReject"), rejected[-1]], (True, False)
    yield "reject also applied", natural + forced + [rejected[0], reject, *contact(46), rejected[-1]], (True, False)
    yield "forced cannot supply natural hit", [start, marker, end] + smoke, (False, True)
    yield "application outside natural interval", [*contact(15), start, marker, end] + smoke, (False, True)
    yield "marker after completion", [start, *contact(15), end, marker] + smoke, (False, True)
    yield "wrong sequence", [start, *contact(14), marker, end] + smoke, (False, True)
    yield "direct call", [start, *contact(15), dict(marker,note="frameLoop=false"), end] + smoke, (False, True)
    yield "missing frame provenance", [start, *contact(15), dict(marker,note=""), end] + smoke, (False, True)
    yield "duplicate marker", [start, *contact(15), marker, marker, end] + smoke, (False, True)
    yield "out of order", [end, *contact(15), marker, start] + smoke, (False, True)
    yield "cross session", [start, *contact(15), dict(kind="sessionStart"), marker, end] + smoke, (False, True)
    yield "observed false", natural[:-1] + [checkpoint("naturalContactComplete","observed=false")] + smoke, (False, True)
    yield "irrelevant events outside windows", [*contact(1),reject] + natural + smoke + contact(60), (True, True)


def main():
    work = SCRIPTS.parent / "artifacts/revival/work"
    work.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=work) as directory:
        d = Path(directory)
        args = SimpleNamespace(update_baseline=False, baseline=SCRIPTS/"vision_validation_baseline.json",
                               proof_detail="strict", **{k:d/k for k in (
                                   "trace", "app_log", "startup_screenshot", "diagnostics_screenshot",
                                   "run_json", "startup_annotated", "diagnostics_annotated", "visual_analysis",
                                   "trace_quality", "natural_swing_contact", "baseline_comparison")})
        failures = []
        count = 0
        for name, records, expected in cases():
            count += 1
            args.trace.write_text("".join(json.dumps(record)+"\n" for record in records))
            gates = analyzer.analyze(args)["gates"]
            actual = gates["naturalContact"]["passed"], gates["forcedCoverage"]["passed"]
            natural = json.loads(args.natural_swing_contact.read_text())
            if actual != expected or natural["passed"] != expected[0]:
                failures.append(f"{name} expected {expected} got {actual}")
            if expected[1]:
                metrics = gates["forcedCoverage"]["metrics"]
                if (metrics["hitCount"], metrics["rejectCount"], metrics["rejectReasons"]) != (1,1,{"obbDistance":1}):
                    failures.append(f"{name} incorrect forced counts {metrics}")
        for failure in failures:
            print(failure)
        print(f"contact attribution: {count} synthetic traces, {len(failures)} failed checks")
        return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
