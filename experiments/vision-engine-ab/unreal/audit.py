"""Validate actual Metal output from the development editor in game mode."""
from pathlib import Path
import csv, hashlib, math, json, re, statistics, sys
from PIL import Image, ImageChops, ImageStat
root=Path(sys.argv[1])
out=root/'unreal'
def check(ok,why):
    if not ok:raise ValueError(why)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def trial(name):
    log=(out/(name+'.log')).read_text(errors='replace')
    for marker in ['rhiname="Metal"','gpu="Apple M2 Max"','LogExit: Exiting.', 'UBT AutoSDK ReturnCode: 0']:
        check(marker in log,(name,marker))
    check('Fatal error' not in log and 'Error:' not in log,(name,[s for s in log.splitlines() if 'Error:' in s][:2]))
    return log
# The original full protocol always requires a smoke run and live edit timings.
# Baked street revisions use an explicit, separate visual comparison protocol.
district = sys.argv[2:] == ['--district']
if district:
    recipe = json.loads((out/'recipe.json').read_text())
    check(recipe.get('baked') and len(recipe['layers']) == 3, 'missing baked street')
else:
    smoke=trial('grey-player')
    check(re.findall(r'LogTemp: Display: rally (\w+)',smoke)[:5]==['serve','bounce','return','bounce','reset'],'bad interactive run')
report={'samples':0,'images':{},'edits':{},'peak':0,'phases':{},'metric':'Mac editor game mode, serial tick interval including GPU wait'}
for phase in ('ABC' if district else 'ABCD'):
    times=[]
    for view in ['player','sideline','low']:
        name=phase+'-'+view
        log=trial(name)
        rss=int(re.search(r'AB peak (\d+)',log)[1])
        report['peak']=max(report['peak'],rss)
        if district and phase!='A':
            for i,layer in enumerate(recipe['layers']):
                triangles = layer['triangles']*(2 if i==1 else 1)
                marker = f"AB baked {i} vertices={layer['vertices']} triangles={triangles} atlas=4096x"
                check(marker+('2048' if i==2 else '4096') in log, (name,marker))
            check('AB baked static:' in log, 'unexpected live edit pass')
        elif phase!='A':
            sign=re.search(r'AB sign (\d+) ([\d.]+)',log)
            check(sign and int(sign[1])>0,'missing sign edit')
            report['edits'][name]=[float(sign[2]),float(re.search(r'AB light ([\d.]+)',log)[1])]
        rows=list(csv.reader((out/(name+'.csv')).read_text().splitlines()))
        check([int(x[0]) for x in rows]==list(range(0,7200,30)),name+' missing frames')
        times.extend(float(ms) for tick,ms in rows if int(tick) not in (600,3600,6600))
        for t in (5,30,55):
            p=out/f'{name}-{t}.png'
            with Image.open(p) as img:
                lum=img.convert('L')
                check(img.size==(1920,1080),p)
                if phase=='A' and view=='low':
                    # The floor camera sees the unlit underside of the isolated table.
                    ref=Image.open(root/'realitykit'/p.name).convert('L')
                    check(lum.getextrema()[1]>200 and sum(lum.histogram()[40:])>1000 and
                          abs(ImageStat.Stat(lum).mean[0]-ImageStat.Stat(ref).mean[0])<10,p)
                else:
                    check(ImageStat.Stat(lum).stddev[0]>10,p)
            report['images'][p.name]=sha(p)
    times.sort()
    check(len(times)==711 and all(math.isfinite(t) and t>0 for t in times),phase)
    report['samples']+=len(times)
    report['phases'][phase]={f'p{k}':times[math.ceil(k*len(times)/100)-1] for k in (50,95,99)}
changes=[]
for view in ['player','sideline','low']:
    for t in (5,30,55):
        a,b,c=[Image.open(out/f'{p}-{view}-{t}.png').convert('RGB') for p in 'ABC']
        check(ImageStat.Stat(ImageChops.difference(a,b)).mean[0]>4,'no street')
        changes.append(sum(ImageChops.difference(b,c).convert('L').histogram()[12:]))
check(min(changes)>50,'no effects')
report['changedPixels']=changes
report['rally']=sha(root/'rally.jsonl')
report['editedMedianMs']=[statistics.median(v[i] for v in report['edits'].values()) for i in [0,1]] if not district else None
print(report['samples'],report['phases'],report['editedMedianMs'],min(changes),max(changes))
(out/'analysis.json').write_text(json.dumps(report,indent=2))
