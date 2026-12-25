"""SI. All y coordinates refer to ball centres in the table frame."""
import json
import math
from pathlib import Path


def fixtures():
    rows = []

    def shot(name, p, v=(0, 0, 0), w=(0, 0, 0), obstacle='table', speed=0, duration=.16):
        rows.append(dict(id=name, p=p, v=v, w=w, obstacle=obstacle, paddleSpeed=speed, duration=duration))

    for x in (-1.32, -.45, .45, 1.32):
        for z in (-.71, 0, .71):
            for repeat in range(3):
                shot(f'drop-{x}-{z}-{repeat}', (x, .32, z), duration=1.25)
    for offset in (0, .005, .015, .021):
        shot(f'corner-{offset}', (1.37+offset, .32, .7625+offset), duration=.55)
    for spin in (-150, 0, 150):
        shot(f'friction-{spin}', (-.5, .16, 0), (4, -2, 0), (0, 0, spin))
    for speed in (3, 5, 20, 40):
        shot(f'fast-{speed}', (.4, .32, 0), (0, -speed, 0))
        shot(f'net-{speed}', (.25, .10, 0), (-speed, 0, 0), obstacle='net', duration=.10)
        for paddle in (0, 3):
            shot(f'paddle-{speed}-{paddle}', (.25, .25, 0), (-speed, 0, 0),
                 obstacle='paddle', speed=paddle, duration=.10)
    return rows


if __name__ == '__main__':
    print(json.dumps(fixtures()))


def reference(f):
    # Closed form vacuum flight and Newton impact, hollow sphere inertia.
    # Intentionally omit drag, compliance and lift to expose model differences.
    x, y, z = f['p']
    vx, vy, _ = f['v']
    gravity = 9.8
    if f['obstacle'] != 'table':
        speed = f['paddleSpeed']
        net = f['obstacle'] == 'net'
        t = (x - (.029 if net else .02)) / (speed - vx)
        return t, [speed + (.16 if net else .92) * (speed - vx), None, None], None
    dx, dz = max(0, abs(x)-1.37), max(0, abs(z)-.7625)
    if math.hypot(dx, dz) > .02:
        return None, None, None
    height = math.sqrt(.02**2 - dx**2 - dz**2)
    t = (vy + math.sqrt(vy**2 + 2*gravity*(y-height))) / gravity
    speed = gravity*t - vy
    impulse = 1.92 * speed * height/.02
    slide = vx + .02*f['w'][2]
    dv = -math.copysign(min(.25*impulse, .4*abs(slide)), slide)
    if dx or dz:
        # Smooth corner, upper bound on outward velocity without sliding friction.
        return t, [impulse*dx/.02, impulse*height/.02-speed, impulse*dz/.02], None
    return t, [vx+dv, .92*speed, 0], f['w'][2]+75*dv


def score(f, trace):
    samples = trace['samples']
    axis = int(f['obstacle'] == 'table')
    if (len(samples) < 3 or samples[-1]['t'] < f['duration']-1e-6 or
            any(math.dist(samples[0][k], f[k]) > 1e-5 for k in ('p','v','w')) or
            any(a['t'] >= b['t'] for a,b in zip(samples, samples[1:])) or
            not any(s['p'] != samples[0]['p'] for s in samples) or trace['hz'] <= 0):
        raise ValueError('invalid motion '+f['id'])
    t, velocity, spin = reference(f)
    # An impulse need not reverse vertical velocity at a glancing corner.
    hits = [i for i in range(1, len(samples))
            if samples[i]['v'][axis] - samples[i-1]['v'][axis] > max(.5, .4*abs(f['v'][axis]))]
    row = dict(id=f['id'], cadenceHz=trace['hz'], cpuSeconds=trace['cpuSeconds'],
               cpuPerSampleUs=1e6*trace['cpuSeconds']/(len(samples)-1),
               analyticTime=t, analyticVelocity=velocity, impulseSamples=hits,
               contactMismatch=bool(hits) != (t is not None))
    if hits and t is not None:
        impact = samples[hits[0]]
        row.update(timeErrorMs=(impact['t']-t)*1000,
                   velocityError=[a-b if b is not None else None for a,b in zip(impact['v'], velocity)],
                   spinErrorRadS=impact['w'][2]-spin if spin is not None else None)
    if f['id'].startswith('drop'):
        peaks = [a['p'][1]-.02 for a,b in zip(samples,samples[1:]) if a['v'][1]>0>=b['v'][1]]
        row.update(apexesM=peaks, passes=bool(peaks and .22 <= peaks[0] <= .24),
                   errorM=peaks[0]-.23 if peaks else None)
        # Exact quadratic drag integrated separately on descent and ascent.
        k = .134
        drag = math.log1p(.92**2 * (1-math.exp(-2*k*.3)))/(2*k)
        row.update(vacuumApexM=.3*.92**2, dragApexM=drag,
                   dragResidualM=peaks[0]-drag if peaks else None)
    return row


def compare(folder, engines):
    shots = {f['id']: f for f in fixtures()}
    summaries = {}
    for engine in engines:
        traces = json.loads((folder/(engine+'.json')).read_text())
        rates = [60,120,240,480,960] if engine == 'swift' else [None]
        if len(traces) != len(rates)*len(shots):
            raise ValueError('missing trials')
        for rate in rates:
            subset = [r for r in traces if rate is None or r['hz']==rate]
            if len(subset)!=len(shots) or {r['id'] for r in subset}!=shots.keys():
                raise ValueError('fixture mismatch')
            rows = [score(shots[r['id']],r) for r in subset]
            drops = [r for r in rows if 'passes' in r]
            heights = [r['apexesM'][0] for r in drops if r['apexesM']]
            if not heights:
                raise ValueError('no rebounds observed')
            name = engine+str(rate or '')
            summary = dict(trials=len(rows), dropPasses=sum(r['passes'] for r in drops),
                           dropTrials=len(drops), rangeM=[min(heights),max(heights)],
                           contactMismatches=[r['id'] for r in rows if r['contactMismatch']],
                           cadenceHz=sorted({r['cadenceHz'] for r in rows}),
                           totalCPUSeconds=sum(r['cpuSeconds'] for r in rows))
            summaries[name] = summary
            print(name, summary)
            (folder/(name+'-errors.json')).write_text(json.dumps(rows,indent=2,allow_nan=False))
    return summaries
