"""Pixel probes in the matched RealityKit camera views."""
import sys
from pathlib import Path
import json
import numpy as np

sys.path.insert(0,str(Path(__file__).parent))
from visual import folder, views, read, sheet, compare, luminance, validate_unique, patch

base = Path(sys.argv[-1])
geometry = json.loads((base/'folding.json').read_text())
variants = ['basic','constant','mapped','baked','graph']
paths = json.loads((folder/'materials.json').read_text())
if paths['graph']['type']!='ShaderGraphMaterial' or 'Finish' not in paths['graph']['bindings']:
    raise ValueError('wrong graph')
if paths['mapped']['bindings']!=['albedo','roughness','normal'] or 'occlusion' not in paths['baked']['bindings']:
    raise ValueError('texture binding')
matrix = []
metrics = {name:{} for name in variants}
for view in views:
    images = []
    baseline = read(base/f'T0-{view}.png')
    for name in variants:
        image = read(folder/f'{name}-{view}.png')
        moved = read(folder/f'{name}-{view}-motion.png')
        images.append(image)
        camera = dict(geometry['views'][view])
        camera['seconds'] = paths[name]['milliseconds'][view]/1000
        m = compare(image,moved,baseline,camera)
        m['gpuCompletionMs'] = 1000*m.pop('cpuAndRenderS')
        y = luminance(image)
        if view=='player':
            m['whiteLineContrast'] = float(y[359:408,92:183].max()-np.median(y[349:372,175:196]))
            m['centerLineCoverage'] = float((y[306:347,201:290]>.25).mean())
            m['paddleRedPixels'] = int(((image[:,:,0]>image[:,:,2]*2)&(image[:,:,0]>.05)).sum())
        if view=='net':
            m['postP99'] = float(np.percentile(y[201:234,218:239],99))
            m['fastenerP95'] = float(np.percentile(y[323:354,244:278],95))
        if view=='grazing':
            top = y[255:265,150:245]
            m['grazingP95'] = float(np.percentile(top,95))
            m['grazingMedian'] = float(np.median(top))
        metrics[name][view] = m
    matrix.append(images)
    if view=='elevated':
        validate_unique([a.tobytes() for a in images])
        difference = abs(images[2]-images[3])
        affected = int((difference.max(2)>.001).sum())
        if not affected:
            raise ValueError('no occlusion effect')
sheet(matrix)
summary = dict(rows=views,columns=variants,measurements=metrics,bindings=paths,occlusionPixels=affected,
    limits='Mac RealityRenderer with directional shadow and synthetic studio environment. Motion MAE includes parallax. T0 differences include renderer and lighting. No hardware or photo claim.')
for name in variants:
    entry = metrics[name]
    cues = dict(registration=abs(geometry['tapeTop']-.9125)<.001,
        finish=entry['grazing']['grazingP95']<.9,grounding=entry['player']['contactMin'] is not None,
        readability=entry['player']['ballContrast']>.1, line=entry['player']['whiteLineContrast']>.2)
    entry['cues'] = cues
    print(name,cues,entry['player']['ballContrast'])
(folder/'metrics.json').write_text(json.dumps(summary,indent=2,allow_nan=False))
print('AO changed',affected,'pixels')
