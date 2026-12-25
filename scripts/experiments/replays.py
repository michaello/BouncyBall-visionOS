import json
import math
from pathlib import Path


def compare(reference, other):
    if reference['seed']!=other['seed'] or len(reference['frames'])!=len(other['frames']):
        raise ValueError('different seed or length')
    first = None
    worst = {k:0. for k in ('position','velocity','spin')}
    for a,b in zip(reference['frames'],other['frames']):
        for key in worst:
            delta = math.dist(a[key],b[key])
            if not math.isfinite(delta):
                raise ValueError('invalid state')
            worst[key] = max(worst[key],delta)
        if first is None and a!=b:
            first = dict(tick=a['tick'],fields=[k for k in a.keys()|b.keys() if a.get(k)!=b.get(k)],expected=a,observed=b)
    return dict(firstDivergence=first,maximumDelta=worst,inputsEqual=reference['strokes']==other['strokes'])


def validate(folder):
    ref = json.loads((folder/'mac.json').read_bytes())
    frames = ref['frames']
    points = [r for r in frames if 'settled' in r['events']]
    if (not ref['strokes'] or not frames[-1].get('winner') or len(points)<7 or
        [x['tick'] for x in frames]!=list(range(1,len(frames)+1)) or
        [x['point'] for x in points]!=list(range(1,len(points)+1)) or
        {f['server'] for f in frames}!={'left','right'}):
        raise ValueError('incomplete match')
    results = {path:compare(ref,json.loads((folder/(path+'.json')).read_bytes())) for path in ['peer','iphone','ipad']}
    bad = json.loads((folder/'mac.json').read_bytes())
    bad['frames'][72]['spin'][1] += 1
    negative = compare(ref,bad)
    if negative['firstDivergence']['tick']!=73 or negative['maximumDelta']['spin']!=1:
        raise ValueError('corrupt tick not identified')
    (folder/'vision-fixture.json').write_text(json.dumps(dict(seed=ref['seed'],strokes=ref['strokes'],
        expected=frames[-1],tickHz=120,reference='mac.json')))
    report = dict(ticks=len(frames),points=len(points),returns=len(ref['strokes']),final=frames[-1],
                  results=results,corruption=negative)
    (folder/'metrics.json').write_text(json.dumps(report,indent=2))
    print('Match',len(frames),'ticks',len(points),'points',len(ref['strokes']),'returns',results)
    if any(v['firstDivergence'] or not v['inputsEqual'] for v in results.values()):
        raise ValueError('divergent replay')
