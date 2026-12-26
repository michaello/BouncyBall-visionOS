"""Read the transferred Mac trial without relabeling it as a headset run."""
import hashlib,json,math,csv,sys
from pathlib import Path
out=Path(sys.argv[1])
src=out/'shrimpy/realitykit'
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def load(path):return json.loads(path.read_text())
r=load(src/'analysis.json')
assert r['scene']==digest(Path(__file__).parent/'street/scene.json')
assert r['rally']==digest(out/'rally.jsonl')
assert 'GPU Apple M2 Max' in (src/'capture.log').read_text()
assert len(r['images'])==36
for name,h in r['images'].items():assert digest(src/name)==h,name
for name,h in load(out/'references/Court-A/locked.json').items():assert digest(Path(name))==h,name
for name,h in load(out/'references/HK-01/locked.json').items():assert digest(out/'references/HK-01'/name)==h,name
trace=list(csv.DictReader((src/'trace.csv').read_text().splitlines()))
assert len(trace)==2844
table=['| Scene | Median ms | p95 ms | p99 ms |','|---|---:|---:|---:|']
for phase,label in zip('ABCD',['Neutral','Street','Street with motion','Motion with two lights']):
    times=sorted(float(x['wall_ms']) for x in trace if x['phase']==phase)
    assert len(times)==711
    values=[times[math.ceil(k*len(times)/100)-1] for k in (50,95,99)]
    assert values==[r['phases'][phase]['p'+str(k)] for k in (50,95,99)]
    table.append('| '+label+' | '+' | '.join(f'{v:.2f}' for v in values)+' |')
assert all(s in (out/'shrimpy/simC.log').read_text() for s in ['AB authored true street true','hit-left','AB reset'])
print('Checked two reference locks, 36 transferred frames, 2844 trace rows and 12 percentiles')
edits={x['task']:float(x['first_frame_ms']) for x in csv.DictReader((src/'edits.csv').read_text().splitlines())}
builds=[next(float(s.split()[0]) for s in (src/(name+'.log')).read_text().splitlines() if ' real ' in s) for name in ['cold','warm']]
footprint=next(int(s.split()[0]) for s in (src/'capture.log').read_text().splitlines() if 'peak memory footprint' in s)
size=sum(int(s.split()[0]) for s in (src/'sizeKiB.txt').read_text().splitlines())
file=out/'measurements.json'
m=load(file) if file.exists() else {}
m['macRealityKit']=dict(r,editMs=edits,buildSeconds=builds,footprintBytes=footprint,sizeKiB=size)
m['findings']=[
'## Mong Kok court on Shrimpy',
'Keep the current implementation for testing. There is no measured engine winner. The M2 Max rendered a playable RealityKit street scene. The Unreal portable gameplay and import checks passed. Neither Unreal runtime output nor physical Vision Pro measurements are available.',
'## RealityKit on Apple M2 Max',
'Single-camera 1920 × 1080 offscreen wall time through GPU completion. The trial sampled a 60-second replay every 250 ms across three cameras, excluding image saves. Each phase has 711 measurements. These times cannot establish headset refresh rate or input latency.',
'\n'.join(table),
f'Cold and warm builds took {builds[0]} and {builds[1]} seconds. The executable, bundle and street assets used {size} KiB on disk. Peak process footprint was {footprint:,} bytes. Peak Metal allocation was {r["maxMetalAllocatedBytes"]:,} bytes.',
f'Changing the sign and dimming the light took {edits["raise_sign_20cm"]:.2f} ms and {edits["dim_light_20pct"]:.2f} ms to the next completed frame. These measure runtime response only. Production editing cost and migration payback remain unknown. The optimized pass kept two of five lamps, about one minute of implementation work. No equal Unreal tuning pass ran.',
'## Visual and input evidence',
'The procedural street has 12 signs, 2,889 boxes and 259 moving objects. The steam and taxi lights remain stylized. In the local five-second player view the paddle covers the ball even on the neutral court. Review the sideline camera for that contact. No photorealism or wearer score is claimed.',
'The Shrimpy Release simulator logged a serve, bounce, assisted returns and reset using synthetic button requests. The fixture independently reproduced 7,200 poses and 234 events. Unreal mesh staging and 18 camera projections passed offline. Unreal wet materials, audio, tracking and packaging still require runtime validation.',
'## Missing evidence',
'Q10, Q11, Q13 and Q15 require a licensed Unreal installation. Q16 lacks development profiles for the two test IDs. Q17 to Q20 lack a reachable headset and paired wearer trials. No sustained frame pacing, thermal soak, contact accuracy, pose age, blinded scores or cross-engine improvement was measured.',
'See shrimpy/realitykit/trace.csv, shrimpy/rallyC.mov, shrimpy/simC.log, references/HK-01, realitykit/compare.json, unreal, toolchain.log and results.json. The latter indexes evidence by SHA-256.']
file.write_text(json.dumps(m,indent=2))
