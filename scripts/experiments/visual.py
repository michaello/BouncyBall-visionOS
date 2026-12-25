"""Offscreen comparison. Scores describe measurable cues, never human preference."""
import hashlib
import json
import math
from pathlib import Path
import sys
import bpy
import numpy as np

folder = Path(sys.argv[sys.argv.index('--')+1])
variants = ['T0','procedural','authored','folding','bridge']
views = ['elevated','player','grazing','net']


def read(path, size=(720,540)):
    image = bpy.data.images.load(str(path))
    if tuple(image.size)!=size or path.stat().st_size<1000:
        raise ValueError(path)
    pixels = np.empty(len(image.pixels), dtype='f')
    image.pixels.foreach_get(pixels)
    bpy.data.images.remove(image)
    rgb = pixels.reshape(size[1],size[0],4)[::-1,:,:3]
    if not np.isfinite(rgb).all() or rgb.std()<.01:
        raise ValueError('empty render '+str(path))
    return rgb


def luminance(rgb):
    return rgb @ np.array([.2126,.7152,.0722],dtype='f')


def patch(image,point,r):
    x,y = np.rint(point).astype(int)
    if x<r or y<r or x+r>=image.shape[1] or y+r>=image.shape[0]:
        return None
    return image[y-r:y+r+1,x-r:x+r+1]


def compare(rgb, shifted, baseline, view):
    y = luminance(rgb)
    ball = patch(y,view['ball'],12)
    shadow = patch(y,view['contact'],4)
    line = patch(y,np.mean(view['line'],0),8)
    center = patch(rgb,np.mean(view['top'],axis=0),24)
    return dict(cpuAndRenderS=view['seconds'],maeVsT0=float(abs(rgb-baseline).mean()),
                motionMAE=float(abs(rgb-shifted).mean()),
                gradient=float(abs(np.diff(y,axis=1)).mean()),
                projected20mmPx=math.dist(*view['line']),
                lineRange=None if line is None else float(np.ptp(line)),
                contactMin=None if shadow is None else float(shadow.min()),
                ballContrast=None if ball is None else float(ball[9:16,9:16].max()-np.median(ball)),
                centerRGB=None if center is None else center.mean((0,1)).tolist())


def sheet(images):
    # Rows are fixed cameras, columns follow the variant manifest.
    combined = np.concatenate([np.concatenate(row,axis=1) for row in images],axis=0)
    h,w,_ = combined.shape
    rgba = np.ones((h,w,4),dtype='f')
    rgba[:,:,:3] = combined[::-1]
    image = bpy.data.images.new('Comparison',width=w,height=h,float_buffer=True)
    image.pixels.foreach_set(rgba.ravel())
    image.filepath_raw = str(folder/'comparison.png')
    image.file_format = 'PNG'
    image.save()
    if read(folder/'comparison.png',(w,h)).shape!=(h,w,3):
        raise ValueError('invalid sheet')


def validate_unique(images):
    if len(set(images))!=len(images):
        raise ValueError('duplicate variant')


def main():
    baseline = read(folder/'T0/table-wide.png',(1200,900))
    rows = {}
    matrix = [[] for _ in views]
    signatures = []
    for variant in variants:
        data = json.loads((folder/(variant+'.json')).read_text())
        measurements = {}
        for index,view in enumerate(views):
            rgb = read(folder/f'{variant}-{view}.png')
            moved = read(folder/f'{variant}-{view}-motion.png')
            matrix[index].append(rgb)
            measurements[view] = compare(rgb,moved,matrix[index][0],data['views'][view])
            if view=='elevated':
                signatures.append(hashlib.sha256(rgb.tobytes()).hexdigest())
                measurements[view]['originalT0MAE'] = float(abs(rgb-baseline[::5,::5].repeat(3,0).repeat(3,1)).mean())
        tapeError = (data['tapeTop']-.9125)*1000
        player = measurements['player']
        finish = measurements['elevated']['centerRGB']
        score = dict(shape=int(max(abs(x-y) for x,y in zip(data['top'],[2.74,1.525,.76]))<.001),
                     finish=int(finish[2]>finish[1] and finish[2]>finish[0]),
                     grounding=int(abs(data['floor'])<.001),
                     readability=int((player['ballContrast'] or 0)>.1),
                     tapeWithinTolerance=int(abs(tapeError)<1))
        rows[variant] = dict(triangles=data['triangles'], tapeErrorMm=tapeError, measurements=measurements,
                             cues=score,total=sum(score.values()))
    validate_unique(signatures)
    try:
        validate_unique(signatures+[signatures[-1]])
    except ValueError:
        print('duplicate render rejected')
    else:
        raise ValueError('accepted duplicate')
    sheet(matrix)
    metrics = dict(rows=views, columns=variants, results=rows,
        limits='Synthetic studio. Binary cues: regulation top, blue-dominant centre region, floor gap below 1 mm, player ball luminance contrast above 0.1 and tape within 1 mm. Motion MAE includes parallax and sampling noise. Null means outside crop. T photograph comparison deferred to Q22.')
    (folder/'metrics.json').write_text(json.dumps(metrics,indent=2,allow_nan=False))
    print({k:v['total'] for k,v in rows.items()})


if __name__=='__main__':
    main()
