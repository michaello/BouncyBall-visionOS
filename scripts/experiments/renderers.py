"""Paired frames, timing distributions and image-space measurements."""
from pathlib import Path
import sys
import json
import numpy as np
sys.path.insert(0,str(Path(__file__).parent))
from visual import read, views, sheet, folder, compare, luminance

base = Path(sys.argv[-1])
geometry = json.loads((base/'folding.json').read_text())
frames = json.loads((folder/'frames.json').read_text())
paths = ['rk','metal']
metrics = {}
panels = []
for view in views:
    trials = [r for r in frames if r['view']==view and r['tick']>=0]
    if [f['tick'] for f in trials]!=list(range(60)):
        raise ValueError('incomplete timing series')
    panels.append([])
    info = {}
    for path in paths:
        cost = [f[path+'MS'] for f in trials]
        if min(cost)<=0:
            raise ValueError('invalid timing')
        shots = [read(folder/f'{path}-{view}-{i}.png') for i in [0,1,15,30,45]]
        panels[-1].append(shots[0])
        panels[-1].append(shots[2])
        if np.array_equal(shots[0],shots[2]):
            raise ValueError('stationary frames')
        obs = compare(shots[0],shots[1],read(base/f'T0-{view}.png'),geometry['views'][view])
        obs.pop('cpuAndRenderS')
        # Discrete Laplacian. Includes both edges and high-frequency artifacts.
        laplacian = []
        for image in shots:
            y = luminance(image)
            laplacian.append(float(np.var(y[1:-1,:-2]+y[1:-1,2:]+y[:-2,1:-1]+y[2:,1:-1]-4*y[1:-1,1:-1])))
        obs.update(p50MS=float(np.median(cost)),p95MS=float(np.percentile(cost,95)),
                   p99MS=float(np.percentile(cost,99)),maxMS=max(cost),
                   laplacianVariance=laplacian,samples=len(cost))
        info[path]=obs
    a,_,b,_ = panels[-1]
    if np.array_equal(a,b):
        raise ValueError('duplicated engine frames')
    info['pairedMAE'] = float(abs(a-b).mean())
    masks = [img.max(2)>.001 for img in (a,b)]
    info['silhouetteIoUWithFloor'] = float(np.logical_and(*masks).sum()/np.logical_or(*masks).sum())
    print(view, info['pairedMAE'], info['silhouetteIoUWithFloor'])
    metrics[view] = info

sheet(panels)
source = Path(__file__).parent
lines = {file.stem:sum(bool(s.strip()) for s in file.read_text().splitlines())
         for file in (source/'Capture.swift',source/'MetalScene.swift',source/'RendererTrials.swift')}
for path in paths:
    timing = [f[path+'MS'] for f in frames if f['tick']>=0]
    print(path,'p50/p95/p99 ms',np.percentile(timing,[50,95,99]))
    if (metrics['player'][path]['ballContrast'] or 0) < .05:
        raise ValueError('missing or obscured ball '+path)
(folder/'metrics.json').write_text(json.dumps(dict(results=metrics,nonblankLines=lines,
    rows=views,columns=['RealityKit tick 0','RealityKit tick 15','Metal tick 0','Metal tick 15'],
    resolution=[720,540],warmupPerView=5,
    limits='Local completion timings, serial GPU work with alternating order. No headset compositor, foveation, passthrough or thermal run. Metal approximates material response and ambient lighting. Laplacian also responds to aliases. Floor included in mask.',
    decision='Keep RealityKit. A smaller renderer feature set cannot establish an equivalent visual workload.'),indent=2,allow_nan=False))
