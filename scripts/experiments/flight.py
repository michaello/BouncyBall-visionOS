"""Independent double-precision flight reference and signed curvature controls."""
import json
import math
import statistics

SPIN = {'zero':[0,0,0], 'top':[0,0,-140], 'back':[0,0,140], 'side':[0,140,0]}
SPEEDS = {'tune':[4,7,10], 'holdout':[3,6,11]}


def fixtures():
    return [dict(id=f'{split}-{model}-{speed}-{spin}', obstacle=model,
                 p=[-1.05,.55,0], v=[speed,.8,0], w=w, duration=.2, paddleSpeed=0)
            for split, speeds in SPEEDS.items() for speed in speeds
            for model in ['gravity','drag','full'] for spin,w in SPIN.items()]


def reference(f):
    # Integrate distance as a separate state. Exponential decay depends on
    # arc length, avoiding any discrete angular damping in the reference.
    def derivative(state):
        vx,vy,vz = state[3:6]
        speed = math.hypot(vx,vy,vz)
        drag = 0 if f['obstacle']=='gravity' else .134*speed
        scale = .0037*math.exp(-.015*state[6]) if f['obstacle']=='full' else 0
        ry,rz = [scale*w for w in f['w'][1:]]
        return [vx,vy,vz, ry*vz-rz*vy-drag*vx, rz*vx-9.8-drag*vy, -ry*vx-drag*vz, speed]

    state = f['p']+f['v']+[0.]
    h = 1/4800
    out = []
    for i in range(961):
        if i%5==0:
            out.append(dict(t=i*h,p=state[:3],v=state[3:6],w=[v*math.exp(-.015*state[6]) for v in f['w']]))
        def step(k, factor):
            return [x+h*factor*d for x,d in zip(state,k)]
        a = derivative(state)
        b = derivative(step(a,.5))
        c = derivative(step(b,.5))
        d = derivative(step(c,1))
        state = step([w+2*x+2*y+z for w,x,y,z in zip(a,b,c,d)],1/6)
    if f['obstacle']=='gravity':
        if abs(out[-1]['p'][1]-(.55+.8*.2-4.9*.2**2)) > 1e-10:
            raise ValueError('vacuum reference')
    return out


def signs(finals):
    for split,speeds in SPEEDS.items():
        for speed in speeds:
            group = {s:finals[f'{split}-full-{speed}-{s}'] for s in SPIN}
            if not (group['top'][1]<group['zero'][1]<group['back'][1] and group['side'][2]<0):
                raise ValueError('wrong spin direction')


def plot(folder, lines):
    parts = ['<svg xmlns="http://www.w3.org/2000/svg" width="850" height="460">',
             '<rect width="100%" height="100%" fill="white"/>',
             '<text x="50" y="32">Held-out full flight | position residual (mm) vs time (ms) | 11 m/s topspin</text>']
    maximum = max(1,math.ceil(max(map(max,lines.values()))))
    for i in range(5):
        y = 390-i*80
        parts.append(f'<path d="M60 {y}H760" stroke="#ddd"/><text x="10" y="{y}">{maximum*i/4:g}</text>')
        parts.append(f'<text x="{55+175*i}" y="420">{50*i}</text>')
    for i,(rate,values) in enumerate(lines.items()):
        color = ['#bd3518','#bc7f04','#047358','#3367cd','#6238a4'][i]
        points = ' '.join(f'{60+700*j/(len(values)-1):.2f},{390-320*v/maximum:.2f}' for j,v in enumerate(values))
        parts.append(f'<polyline points="{points}" stroke="{color}" fill="none" stroke-width="2"/>')
        parts.append(f'<text x="770" y="{70+i*25}" fill="{color}">{rate} Hz</text>')
    (folder/'residuals.svg').write_text('\n'.join(parts+['</svg>']))


def compare(folder):
    truth = {f['id']:reference(f) for f in fixtures()}
    (folder/'reference.json').write_text(json.dumps(truth))
    traces = json.loads((folder/'swift.json').read_text())
    table, lines, residuals = {}, {}, {}
    for rate in [60,120,240,480,960]:
        data = {r['id']:r['samples'] for r in traces if r['hz']==rate}
        if data.keys()!=truth.keys():
            raise ValueError('incomplete trajectories')
        finals = {k:s[-1]['p'] for k,s in data.items()}
        signs(finals)
        swapped = {k.replace('-top','-TEMP').replace('-back','-top').replace('-TEMP','-back'):v for k,v in finals.items()}
        try:
            signs(swapped)
        except ValueError:
            pass
        else:
            raise ValueError('accepted swapped topspin/backspin')
        for name, samples in data.items():
            ref = truth[name][::960//rate]
            if len(samples)!=len(ref) or any(abs(a['t']-b['t'])>1e-8 for a,b in zip(samples,ref)):
                raise ValueError('timestamp mismatch')
            errors = {key:[math.dist(a[key],b[key]) for a,b in zip(samples,ref)] for key in ('p','v','w')}
            residuals[f'{rate}-{name}'] = errors
            if name=='holdout-full-11-top':
                lines[rate]=[1000*v for v in errors['p']]
            split, model, speed, spin = name.split('-')
            table.setdefault(f'{split}-{model}-{rate}',[]).append([errors[k][-1] for k in 'pvw'])
    plot(folder,lines)
    (folder/'residuals.json').write_text(json.dumps(residuals,allow_nan=False))
    summary = {k:{unit:dict(median=statistics.median(col), p95=sorted(col)[math.ceil(.95*len(col))-1], maximum=max(col))
                  for unit,col in zip(['m','m/s','rad/s'],zip(*rows))} for k,rows in table.items()}
    print('Swapped spin rejected at five rates. Holdout 120 Hz',summary['holdout-full-120'])
    return summary,{k:[(a['t'],a['p']) for a in v[::4]] for k,v in truth.items() if k.startswith('holdout-full-')}
