"""Match player frames with the same ball, toggling only shadow casting."""
from pathlib import Path
import sys
import json
import math
import numpy as np

sys.path.insert(0,str(Path(__file__).parent))
from visual import read, luminance, sheet, compare, views, folder, patch

reference = Path(sys.argv[-1])
rig = json.loads((reference/'folding.json').read_text())['views']
raw = json.loads((folder/'lighting.json').read_text())
modes = ['default','environment','ao','atlas','dynamic','combined','advanced']
rooms = ['bright','dim','hall']
results = {}
checks = {}
for room in rooms:
    matrix = [[] for _ in views]
    for mode in modes:
        label = room+'-'+mode
        record = raw[label]
        observations = {}
        for i,view in enumerate(views):
            image = read(folder/f'{label}-{view}.png')
            moved = read(folder/f'{label}-{view}-motion.png')
            matrix[i].append(image)
            camera = dict(rig[view])
            camera['seconds'] = record['milliseconds'][view]/1000
            obs = compare(image,moved,read(reference/f'T0-{view}.png'),camera)
            obs['gpuCompletionMs'] = 1000*obs.pop('cpuAndRenderS')
            if view=='player':
                x,y = camera['contact']
                control = read(folder/f'{label}-empty.png')
                baseline = patch(luminance(control),(x,y),15)
                shaded = patch(luminance(image),(x,y),15)
                diff = np.maximum(0,baseline-shaded)
                diff[diff<.001] = 0
                row,col = np.nonzero(diff)
                obs['shadowPixels'] = len(row)
                obs['shadowContrast'] = float(diff.max()/max(.0001,baseline.max()))
                if len(row):
                    weights = diff[row,col]
                    u,v = np.average(col,weights=weights)-15,np.average(row,weights=weights)-15
                    obs['shadowOffsetPx'] = float(math.hypot(u,v))
                    obs['gapPx'] = float(np.min(np.hypot(col-15,row-15)))
                else:
                    obs.update(shadowOffsetPx=None,gapPx=None)
            observations[view]=obs
        score = dict(shape=abs(rig['elevated']['line'][0][0]-rig['elevated']['line'][1][0])>0,
            finish=observations['grazing']['gradient']>.0005, grounding=observations['player']['shadowPixels']>0,
            readability=observations['player']['ballContrast']>.10, line=(observations['player']['lineRange'] or 0)>.15)
        results[label]=dict(views=observations,cues=score,score=sum(score.values()))
    env,ao,atlas = matrix[1][1:4]
    fallback = read(folder/f'{room}-fallback-player.png')
    changed = int((abs(env-atlas).max(2)>.001).sum())
    error = float(abs(ao-fallback).mean())
    if not raw[room+'-atlas']['atlas'] or not changed or error>.0001 or raw[room+'-fallback']['atlas']:
        raise ValueError((room,changed,error))
    checks[room]=dict(changedPixels=changed,fallbackMAE=error)
    sheet(matrix)
    (folder/'comparison.png').rename(folder/(room+'.png'))
    print(room,checks[room],[(m,results[room+'-'+m]['views']['player']['shadowPixels']) for m in modes])

(folder/'metrics.json').write_text(json.dumps(dict(rows=views,columns=modes,results=results,controls=checks,
    limits='Mac offscreen. Synthetic room presets, fixed exposure. Shadow centroid and nearest pixel relative to projected contact from cast-off controls. No shadow means unmeasured gap. Motion difference includes parallax. No headset or physical room proof.'),indent=2,allow_nan=False))
