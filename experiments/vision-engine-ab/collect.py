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
ue=out/'shrimpy/unreal'
import subprocess,random,shutil
subprocess.run([sys.executable,Path(__file__).parent/'unreal/audit.py',out/'shrimpy'],check=True)
u=load(ue/'analysis.json')
assert u['rally']==r['rally'] and u['samples']==r['samples']
archive=load(ue/'archive.json')
app=ue/'device/VisionOS/RallyAB.app'
assert archive['architecture']=='arm64' and 'platform VISIONOS' in archive['build']
assert len(archive['hashes'])>0 and all(digest(app/f)==h for f,h in archive['hashes'].items())
assert sum((app/f).stat().st_size for f in archive['hashes'])==archive['bytes']
assert 'BUILD SUCCESSFUL' in (out/'shrimpy/ue-package.log').read_text()
u['buildSeconds']=[next(float(s.split()[0]) for s in (out/'shrimpy'/name).read_text().splitlines() if ' real ' in s) for name in ['ue-final.log','ue-nowarm.log']]
m['macUnreal']=u
m['visionArchive']=archive
m['packaging']=f'Verified {len(archive["hashes"])} archive files ({archive["bytes"]:,} bytes) against the Shrimpy hashes. Unreal produced an unsigned arm64 visionOS 27 SDK build with both emissive materials. The cook logged a shader warning for the unused editor landscape visualization material. The street geometry does not use it.'
print('Verified UE device archive',archive['bytes'],'bytes')
table=['| Scene | RealityKit median | RealityKit p95 | Unreal median | Unreal p95 |','|---|---:|---:|---:|---:|']
for phase,label in zip('ABCD',['Neutral','Street','Street with motion','Motion with two lights']):
    values=[engine['phases'][phase][key] for engine in (r,u) for key in ('p50','p95')]
    table.append('| '+label+' | '+' | '.join(f'{v:.2f} ms' for v in values)+' |')
blind=out/'blind'
blind.mkdir(exist_ok=True)
key={}
with (blind/'unfilled.csv').open('w') as f:
    w=csv.writer(f)
    w.writerow(['pair','label','readability','depth','neon','wetness','atmosphere'])
    items=sorted(name for name in u['images'] if name.startswith('C-'))
    random.Random(20261227).shuffle(items)
    for i,name in enumerate(items):
        for j,location in enumerate((src,ue) if i%2==0 else (ue,src)):
            tag='AB'[j]
            fileName=f'{i+1:02}-{tag}.png'
            key[fileName]=str((location/name).relative_to(out))
            shutil.copy2(location/name,blind/fileName)
            w.writerow([i+1,tag]+['']*5)
(out/'blind-key.json').write_text(json.dumps(key,indent=2))
m['findings']=[
'## Mong Kok court on Shrimpy',
'Keep RealityKit while the headset comparison is outstanding. Both prototypes rendered on the M2 Max. RealityKit recorded lower frame times across all four scenes. Unreal ran in editor game mode, which adds overhead. These measurements cannot establish a Vision Pro winner.',
'## Mac timings',
'Both engines rendered the same 60-second rally offscreen at 1920 × 1080. The test sampled every 250 ms in three camera positions and excluded the image-save ticks. Each phase has 711 samples. RealityKit measures wall time through GPU completion. Unreal measures game tick intervals including an explicit GPU wait. Neither measures sustained headset frame rate.',
'\n'.join(table),
f'RealityKit cold and warm builds took {builds[0]} and {builds[1]} seconds. Its executable, resource bundle and venue assets used {size} KiB. Peak process footprint was {footprint:,} bytes. Unreal peak process memory was {u["peak"]:,} bytes including editor services. The two memory counters have different definitions.',
f'Raising the sign and dimming a light took {edits["raise_sign_20cm"]:.2f} and {edits["dim_light_20pct"]:.2f} ms to the next completed frame in RealityKit. Unreal medians were {u["editedMedianMs"][0]:.2f} and {u["editedMedianMs"][1]:.2f} ms. These are runtime changes. Authoring time and migration payback remain unknown. Both optimized passes retained two of five lamps. Reducing lights did not improve Unreal p95 in this run.',
f'Unreal took 36 minutes 21 seconds from the initial editor compilation to a successful build, including a generated-header retry. After that the instrumented project rebuilt in {u["buildSeconds"][0]:.2f} seconds and a warm build took {u["buildSeconds"][1]:.2f} seconds. The engine is shared across projects, so these times should be considered separately from the Swift package build.',
'## Visual and input checks',
'The venue uses 2,889 boxes, 12 signs and 259 moving objects. Steam and taxi beams remain stylized. The paddle obscures the ball in the RealityKit player view at five seconds. The low neutral camera looks at an unlit underside. The final Unreal run uses separate emissive components to avoid the original default-material substitution. Check the nine randomized pairs under blind before drawing visual conclusions.',
'The visionOS simulator logged a serve, bounce, assisted returns and reset. Unreal logged a scripted serve, bounce, paddle return, second bounce and reset in Mac game mode. The shared playback has 7,200 poses and 234 events. The interactive engines use different collision implementations.',
'## Device evidence',
m.get('packaging','Unreal packaging still requires verification.'),
'The physical headset and development profiles were unavailable. There are no measured live hand contacts, motion latency, thermal soak or wearer scores. The blind score sheet is intentionally empty.',
'See shrimpy/realitykit/trace.csv, shrimpy/unreal/analysis.json, shrimpy/rallyC.mov, references/HK-01, toolchain.log and results.json. The last file indexes the evidence by SHA-256.']
file.write_text(json.dumps(m,indent=2))
