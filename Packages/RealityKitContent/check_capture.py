"""Verify the rendered scene, not headset throughput. No Python packages required."""
import csv, hashlib, json, math, platform, struct, sys
from pathlib import Path

root, street = map(Path, sys.argv[1:])
out = root / 'realitykit'
scene = json.loads((street/'scene.json').read_text())
views = {c['id']:c for c in scene['cameras']}
def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()
def dot(a,b):
    return sum(x*y for x,y in zip(a,b))
def cross(a,b):
    x,y,z = a
    u,v,w = b
    return (y*w-z*v,z*u-x*w,x*v-y*u)
def unit(a):
    return [v/math.sqrt(dot(a,a)) for v in a]
def sub(a,b):
    return [x-y for x,y in zip(a,b)]
errors = []
for r in csv.DictReader((out/'projection.csv').read_text().splitlines()):
    cam = views[r['camera']]
    f = unit(sub(cam['target'],cam['eye']))
    right = unit(cross(f,[0,1,0]))
    up = cross(right,f)
    p = sub([float(r[k]) for k in 'xyz'],cam['eye'])
    s = 540 / math.tan(math.radians(cam['fov']/2)) / dot(p,f)
    errors.append(math.hypot(960+s*dot(p,right)-float(r['u']),540-s*dot(p,up)-float(r['v'])))
assert len(errors)==12 and max(errors)<2, errors
trace = list(csv.DictReader((out/'trace.csv').read_text().splitlines()))
digests, phases = {}, {}
for phase in 'ABCD':
    for view in views:
        ticks = [int(r['tick']) for r in trace if r['phase']==phase and r['camera']==view]
        assert ticks==[i for i in range(0,7200,30) if i not in (600,3600,6600)]
        for t in (5,30,55):
            file = out/f'{phase}-{view}-{t}.png'
            with file.open('rb') as f:
                assert struct.unpack('>II', f.read(24)[16:])==(1920,1080)
            assert file.stat().st_size>30000
            digests[file.name] = sha(file)
    times = sorted(float(r['wall_ms']) for r in trace if r['phase']==phase)
    assert all(math.isfinite(t) and t>0 for t in times)
    phases[phase] = {f'p{k}':times[math.ceil(len(times)*k/100)-1] for k in (50,95,99)}
assert len(set(digests.values()))>=27
for v in views:
    for t in (5,30,55):
        assert len({digests[f'{p}-{v}-{t}.png'] for p in 'ABC'})==3
report = dict(platform=platform.platform(), metric='sequential offscreen wall ms through GPU completion',
              samples=len(trace),resolution=[1920,1080],phases=phases,maxProjectionErrorPx=max(errors),
              maxMetalAllocatedBytes=max(int(r['metal_allocated_bytes']) for r in trace),
              rally=sha(root/'rally.jsonl'),scene=sha(street/'scene.json'),images=digests)
if (street/'city0.bin').exists():
    report['bakedAssets'] = {p.name:sha(p) for i in range(3)
                             for p in (street/f'city{i}.bin',street/f'atlas{i}.jpg')}
    if (street/'puddles.png').exists(): report['reflectionMask'] = sha(street/'puddles.png')
    if (street/'street-probe.png').exists(): report['lightingProbe'] = sha(street/'street-probe.png')
    report['storefrontEdit'] = 'Unavailable in single baked mesh'
(out/'analysis.json').write_text(json.dumps(report,indent=2))
print(len(trace),'samples',len(digests),'captures','projection error',max(errors),'px',phases)
