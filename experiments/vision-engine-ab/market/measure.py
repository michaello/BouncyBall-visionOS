"""Paired checks on the HK04 control and five successive Temple Street variants."""
import csv,json,sys
from pathlib import Path
from statistics import median
import numpy as np
from PIL import Image
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent/'eval'))
from score import physics,require,quantile,digest

def rgb(path):
    with Image.open(path) as im:
        require(im.size==(1920,1080),'expected a 1080p capture')
        return np.asarray(im.convert('RGB'),dtype=np.int16)

def road(frame):
    # Two patches beside the player's end of the table. Exclude the playing surface.
    return np.stack([frame[920:1060,250:390],frame[920:1060,1530:1670]])

def white_road(frame):
    return round(float((road(frame).min(axis=-1)>=235).mean()),5)

def difference(a,b):
    return round(float(np.mean(np.abs(a-b))),4)

def stereo(a,b):
    # Vertical registration of the net and both stalls at 64 mm eye separation.
    # A local match needs more contrast than a featureless wall can provide.
    a,b=[x.mean(axis=-1) for x in (a,b)]
    vals=[]
    for i in range(95,970,84):
        for j in range(118,1810,120):
            patch=a[i:i+18,j:j+20]
            if np.std(patch)<14:continue
            costs=np.lib.stride_tricks.sliding_window_view(b[i-3:i+21,j-68:j+24],patch.shape)
            errors=np.mean(np.abs(costs-patch),axis=(2,3))
            dy,dx=np.unravel_index(errors.argmin(),errors.shape)
            if errors[dy,dx]<14:vals.append([int(68-dx),int(abs(dy-3))])
    require(len(vals)>12,'insufficient stereo correspondence')
    return dict(matched=len(vals),median_dx=median(x for x,y in vals),
                vertical_within_1px=round(sum(y<=1 for x,y in vals)/len(vals),4))

def evaluate(root):
    fixture=[json.loads(line) for line in (root/'rally.jsonl').read_text().splitlines()]
    rulefile=here.parent/'eval/cases.json'
    plan=json.loads(rulefile.read_text())
    result=dict(physics=physics(fixture,plan),cases=digest(rulefile),timing='M2 Max 1920x1080 macOS offscreen. One view. Not headset FPS.',runs={})
    expected={(v['id'],t) for v in plan['cameras'] if v['stride'] for t in range(v['offset'],plan['ticks'],v['stride'])}
    keys={(v,t) for v in ['player','sideline','low'] for t in plan['witnesses']}
    frames={}
    for n in range(4,10):
        p=root/('hk%02d'%n)
        require(digest(p/'cases.json')==result['cases'],'case mismatch')
        trace=list(csv.DictReader((p/'visibility.csv').read_text().splitlines()))
        values={(m['view'],int(m['tick'])):int(m['visible'])/int(m['core']) for m in trace}
        require(len(trace)==486 and set(values)==expected|keys and all(0<=v<=1 for v in values.values()),'missing pairs')
        visible={key for key,fraction in values.items() if fraction>=plan['ballCoverage']}
        timings=list(csv.DictReader((p/'times.csv').read_text().splitlines()))
        require([int(t['tick']) for t in timings]==list(range(0,7200,30)),'timing coverage')
        def sample(key):
            a=[float(t[key]) for t in timings]
            require(np.isfinite(a).all() and min(a)>=0,'invalid timing')
            return [round(quantile(a,k),3) for k in (.5,.95)]
        raw=rgb(p/'front.png')
        frames[n]=road(raw)
        left,right=rgb(p/'left.png'),rgb(p/'right.png')
        back=rgb(p/'return.png')
        s=stereo(left,right)
        d=dict(clear=len(visible&expected),fixed=len(visible&keys),weak=sorted(expected-visible),
               render_ms=sample('render_ms'),end_to_end_ms=sample('elapsed_ms'),metal_ms=sample('metal_ms'),
               max_metal_MiB=round(max(int(t['allocated']) for t in timings)/1048576,1),
               stereo=s,white_road=white_road(raw),reentry_mae=difference(raw,back),
               quality_events=[l for l in (p/'capture.log').read_text().splitlines() if 'Quality' in l],
               frames={f.name:digest(f) for f in sorted(p.glob('*.png'))})
        if n>4:
            d['splat_off_mae']=difference(raw[:490],rgb(p/'off.png')[:490])
            require(d['splat_off_mae']>5,'missing scan')
        if n>5:
            d['road_delta']=difference(frames[n],frames[n-1])
        require(d['white_road']<.05,'white fallback')
        require(d['reentry_mae']<3,'scene failed to return')
        d['stereo_gate']=s['median_dx']>0 and s['vertical_within_1px']>.90
        require((n>=8)==(d['metal_ms'][0]>0),'wrong reflection path')
        if n==7:require(d['road_delta']>.1,'bounced light missing')
        if n==8:require(d['road_delta']>1,'no visible ray contribution')
        d['playability_gate']=d['fixed']==9 and d['clear']>=456
        print(p.name,{k:v for k,v in d.items() if k not in ('frames','weak')},flush=True)
        result['runs'][p.name]=d
    if (root/'unbound.png').exists():
        require(white_road(rgb(root/'unbound.png'))>.80,'white frame control was not rejected')
    result['passes']=result['runs']['hk09']['playability_gate'] and result['runs']['hk09']['stereo_gate']
    result['bake']=json.loads((root/'bake/stats.json').read_text())
    (root/'results.json').write_text(json.dumps(result,indent=2)+'\n')
    return result

if __name__=='__main__':
    sys.exit(0 if evaluate(Path(sys.argv[1]))['passes'] else 1)
