"""Matched-time fixture replay. Predictions tagged fixture never count as device captures."""
import json
import math
import random
import statistics
from pathlib import Path

METHODS = ['raw','current','oneEuro','kalman','velocity','predictionFixture','hybrid']


def truth(t):
    # Piecewise linear forehand, abrupt backhand reversal, hold and recovery.
    keys = [(0,0),(.25,0),(.48,.52),(.66,-.35),(.94,-.35),(1.12,.14),(1.4,.14)]
    for (a,x),(b,y) in zip(keys,keys[1:]):
        if a<=t<=b:
            u = x+(y-x)*(t-a)/(b-a)
            return [u,.95+.09*math.sin(u*5),-.3*u,1.6*u]
    return [.14,.95+.09*math.sin(.7),-.042,.224]


def inputs(seed):
    rng = random.Random(seed)
    samples = []
    for i in range(122):
        t = i/90
        stamp = t+rng.uniform(.003,.008)
        target = t+2/90
        label = ('hold' if t<.25 else 'forehand' if t<.48 else 'reversal' if t<.66
                 else 'stop' if t<.94 else 'recovery' if t<1.12 else 'hold')
        tracked = i not in range(89,99)
        actual = truth(t)
        noisy = [v+rng.gauss(0,.002 if j<3 else .012) for j,v in enumerate(actual)]
        # The test prediction producer only sees current and past motion.
        prediction = [x+2*(x-y) for x,y in zip(noisy,truth(max(t-1/90,0)))]
        samples.append(dict(time=t,arrival=stamp,target=target,render=stamp+.002,
            tracked=tracked,quality='tracked' if tracked else 'lost',label=label,
            position=noisy[:3],yaw=noisy[3],prediction=dict(origin='fixture',target=target,pose=prediction) if tracked else None))
    return samples


def ingest(row, origin):
    pred = row['prediction']
    if not row['tracked'] or not pred or pred['origin']!=origin or origin not in ('fixture','ARKit'):
        raise ValueError('missing pose or provenance mismatch')
    if (pred['target']!=row['target'] or not row['time']<=row['arrival']<=row['render']<=row['target']
            or row['target']-row['time']>.04 or len(pred['pose'])!=4 or not all(map(math.isfinite,pred['pose']))):
        raise ValueError('stale or mismatched prediction')
    return pred['pose']


class Kalman:
    """Position and velocity with white acceleration noise, per coordinate."""
    def __init__(self,x):
        self.x,self.v,self.a,self.b,self.c = x,0,.0001,0,4

    def step(self,z,dt,h,sigma):
        a,b,c = self.a+2*dt*self.b+dt*dt*self.c+400*dt**4,self.b+dt*self.c+800*dt**3,self.c+1600*dt*dt
        k,l = a/(a+sigma**2),b/(a+sigma**2)
        error = z-self.x-self.v*dt
        self.x += dt*self.v+k*error
        self.v += l*error
        self.a,self.b,self.c = (1-k)*a,(1-k)*b,c-l*b
        return self.x+h*self.v


def summary(values):
    return dict(n=len(values),p50=statistics.median(values),p95=sorted(values)[math.ceil(.95*len(values))-1],max=max(values))


def evaluate(rows,filters):
    traces = []
    history = []
    states = None
    for row,pair in zip(rows,filters,strict=True):
        sample = {k:row[k] for k in ['time','arrival','render','target','quality','label']}
        if not row['tracked']:
            if pair or row['prediction']:
                raise ValueError('pose during loss')
            traces.append(dict(**sample,estimates={}))
            history.clear()
            states = None
            continue
        raw = row['position']+[row['yaw']]
        t = row['time']
        h = row['target']-t
        nativeSlot = ingest(row,'fixture')
        dt = t-history[-1][0] if history else 0
        if dt>.04:
            history.clear()
            states = None
            dt = 0
        if not states:
            states = [Kalman(x) for x in raw]
        k = [s.step(x,dt,h,.002 if i<3 else .012) for i,(s,x) in enumerate(zip(states,raw))]
        current, euro = [v['position']+[v['yaw']] for v in pair]
        velocity = [(x-y)/dt for x,y in zip(raw,history[-1][1])] if dt else [0]*4
        extrapolate = [x+h*v for x,v in zip(raw,velocity)]
        if history and sum(a*b for a,b in zip(velocity,history[-1][2]))<0:
            hybrid = raw
        else:
            hybrid = [x+max(-.035,min(.035,.6*(y-x))) for x,y in zip(raw,k)]
        estimates = {}
        actual = truth(row['target'])
        for name,render in zip(METHODS,[raw,current,euro,k,extrapolate,nativeSlot,hybrid],strict=True):
            hit = raw if name=='current' else render
            estimates[name]=dict(hit=hit,render=render,rawHitM=math.dist(raw[:3],hit[:3]),
                rawRenderM=math.dist(raw[:3],render[:3]),hitRenderM=math.dist(hit[:3],render[:3]),
                positionM=math.dist(actual[:3],render[:3]),angleDeg=math.degrees(abs(actual[3]-render[3])),
                hitErrorM=math.dist(hit[:3],actual[:3]),overshootM=max(0,render[0]-.52,-.35-render[0]))
        traces.append(dict(**sample,raw=raw,reference=actual,estimates=estimates))
        history.append((t,raw,velocity))
    return traces


def verify(rows,traces):
    if any(bool(r['tracked'])!=bool(s['estimates']) for r,s in zip(rows,traces,strict=True)):
        raise ValueError('stale pose reused in gap')
    if any(set(r['estimates'])!=set(METHODS) for r in traces if r['estimates']):
        raise ValueError('missing method')


def analyze(folder,rows):
    traces = evaluate(rows,json.loads((folder/'filters.json').read_text()))
    verify(rows,traces)
    lost = next(i for i,row in enumerate(rows) if not row['tracked'])
    bad = traces.copy()
    bad[lost] = bad[lost-1]
    controls = []
    for name,fn in [('reused gap',lambda:verify(rows,bad)),('fake native',lambda:ingest(rows[0],'ARKit')),
                    ('wrong target',lambda:ingest(dict(rows[0],target=.09),'fixture'))]:
        try:
            fn()
        except ValueError:
            controls.append(name)
        else:
            raise ValueError(name)
    # Later observations are withheld until after inference. Drop target times
    # without a measured pose, including the trailing prediction horizon.
    later = {round(row['time'],8):row for row in rows if row['tracked']}
    stats = {}
    for method in METHODS:
        entries = [s['estimates'][method] for s in traces if s['estimates']]
        result = {k:summary([e[k] for e in entries]) for k in entries[0] if k not in ('hit','render')}
        result['holdJitterM'] = statistics.stdev(s['estimates'][method]['render'][0] for s in traces if s['time']<.21)
        measured = []
        for trial in traces:
            nextSample = later.get(round(trial['target'],8))
            if nextSample and trial['estimates']:
                entry = trial['estimates'][method]
                residual = math.dist(entry['render'][:3],nextSample['position'])
                measured.append(residual)
                entry['laterSampleErrorM']=residual
        result['laterSampleErrorM']=summary(measured)
        stats[method]=result
    if stats['velocity']['overshootM']['max']<.02 or len(traces)-len(entries)!=10:
        raise ValueError('missed overshoot or dropout')
    (folder/'traces.json').write_text(json.dumps(traces,allow_nan=False))
    print('rejected',controls,'max extrapolation overshoot',stats['velocity']['overshootM']['max'])
    return dict(results=stats,controls=controls,missing=10,origin='seeded synthetic',nativeSamples=0,
                limitations='Yaw-only angular motion. No ARKit accuracy or physical error evidence. Reversal and dropout deliberately coincide with fast strokes.')
