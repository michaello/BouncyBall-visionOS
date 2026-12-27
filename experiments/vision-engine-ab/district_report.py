"""Validate a baked street run on the M2 Max, or a byte-for-byte copy of it."""
import csv
import hashlib
import json
import math
from pathlib import Path
import re
import subprocess
import sys

here = Path(__file__).resolve().parent
root = Path(sys.argv[1]).resolve()
rk = root / 'realitykit'
ue = root / 'unreal'


def check(value, why):
    if not value:
        raise ValueError(why)


def digest(path):
    with path.open('rb') as source:
        return hashlib.file_digest(source, 'sha256').hexdigest()


def read(path):
    return json.loads(path.read_text())


def put(path, value):
    path.write_text(json.dumps(value, indent=2) + '\n')


def verify_capture(folder, label, analysis):
    check(analysis['rally'] == digest(root / 'rally.jsonl'), label + ' rally')
    for name, expected in analysis['images'].items():
        check(digest(folder / name) == expected, name + ' checksum')
    for phase in 'ABC':
        for eye in ('player', 'low', 'sideline'):
            for second in (5, 30, 55):
                name = f'{phase}-{eye}-{second}.png'
                check(name in analysis['images'], name)
    return {p: analysis['phases'][p] for p in 'ABC'}


def verify_trace(analysis):
    rows = list(csv.DictReader((rk / 'trace.csv').read_text().splitlines()))
    for phase in 'ABC':
        times = []
        for view in ('player', 'sideline', 'low'):
            samples = [r for r in rows if r['phase'] == phase and r['camera'] == view]
            check([int(r['tick']) for r in samples] == [
                t for t in range(0, 7200, 30) if t not in (600, 3600, 6600)
            ], view + ' ticks')
            times.extend(float(r['wall_ms']) for r in samples)
        times.sort()
        check(len(times) == 711 and all(math.isfinite(x) and x > 0 for x in times), 'RK timings')
        for percentile in (50, 95, 99):
            value = times[math.ceil(len(times)*percentile/100)-1]
            check(value == analysis['phases'][phase][f'p{percentile}'], phase + ' percentile')


reality = read(rk / 'analysis.json')
recipe = read(ue / 'recipe.json')
check('GPU Apple M2 Max' in (rk / 'capture.log').read_text(), 'unexpected GPU')
check(reality['maxProjectionErrorPx'] < 2, 'camera projection')
check(reality['scene'] == recipe['files']['scene.json'], 'scene mismatch')
assets = {layer[k] for layer in recipe['layers'] for k in ('mesh', 'atlas')}
check(len(assets) == 6 and set(reality['bakedAssets']) == assets, 'missing baked layers')
for name in assets:
    check(reality['bakedAssets'][name] == recipe['files'][name] == digest(here / 'street' / name), name)
verify_trace(reality)
subprocess.run([sys.executable, here / 'unreal/audit.py', root, '--district'], check=True)
unreal = read(ue / 'analysis.json')
timings = {
    'RealityKit': verify_capture(rk, 'RealityKit', reality),
    'Unreal': verify_capture(ue, 'Unreal', unreal),
}
grey = (ue / 'grey-player.log').read_text(errors='replace')
check(re.findall(r'LogTemp: Display: rally (\w+)', grey)[:5] ==
      ['serve', 'bounce', 'return', 'bounce', 'reset'], 'Unreal gameplay')
archive = read(ue / 'archive.json')
check(archive['architecture'] == 'arm64' and 'platform VISIONOS' in archive['build'], 'platform')
check(assets <= set(archive['inputs']), 'missing package input')
app = ue / 'device/VisionOS/RallyAB.app'
actual = {str(p.relative_to(app)): digest(p) for p in app.rglob('*') if p.is_file()}
check(actual == archive['hashes'], 'archive checksum mismatch')
check(sum((app / name).stat().st_size for name in actual) == archive['bytes'], 'archive size')
proof = [rk / 'analysis.json', rk / 'trace.csv', rk / 'capture.log',
         ue / 'analysis.json', ue / 'archive.json', ue / 'recipe.json', ue / 'grey-player.log']
proof += [ue / f'{phase}-{eye}.{suffix}' for phase in 'ABC'
          for eye in ('low', 'player', 'sideline') for suffix in ('csv', 'log')]
result = dict(verdict='Provisional', hardware='Apple M2 Max', resolution=[1920, 1080],
              ticks=7200, hertz=120, samplesPerPhase=711, matchedPairs=27,
              timingsMilliseconds=timings, metrics=[reality['metric'], unreal['metric']],
              rally=reality['rally'], bakedAssets=reality['bakedAssets'],
              sourceTriangles=sum(layer['triangles'] for layer in recipe['layers']),
              origin='Project-authored geometry, generated lighting and rasterized macOS type. No fonts bundled.',
              visionArchiveBytes=archive['bytes'], signed=archive['signed'], headset=None,
              manifests={str(p.relative_to(root)): digest(p) for p in proof})
if 'reflectionMask' in reality or 'lightingProbe' in reality:
    for field, name in [('reflectionMask', 'puddles.png'), ('lightingProbe', 'street-probe.png')]:
        check(reality.get(field) == digest(here / 'street' / name), name + ' mismatch')
    result['realityKitLighting'] = {k: reality[k] for k in ('reflectionMask', 'lightingProbe')}
    result['origin'] = 'Original geometry and lettering with CC0 Poly Haven material maps. No fonts bundled.'
    result['materials'] = read(here / 'street/maps/provenance.json')
put(root / 'results.json', result)
print('Validated 27 pairs, 4266 timings, 6 shared assets and', len(actual), 'archive files')
print(json.dumps(timings))
