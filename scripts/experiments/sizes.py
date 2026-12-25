"""Scale comparison using the fixed camera distance and a scaled target."""
import json
import sys
from pathlib import Path
import numpy as np
sys.path.insert(0,str(Path(__file__).parent))
from visual import folder, read, views, compare, sheet

reference = Path(sys.argv[-1])
data = json.loads((folder/'sizes.json').read_text())
controls = json.loads((reference/'folding.json').read_text())
columns = ['100','85','65','42']
matrix = []
for view in views:
    images = []
    eye,target,lens = controls['cameras'][view]
    forward = np.subtract(target,eye)
    distance = np.linalg.norm(forward)
    forward /= distance
    right = np.cross(forward,[0,0,1])
    right /= np.linalg.norm(right)
    up = np.cross(right,forward)
    for column in columns:
        scale = int(column)/100
        def project(p):
            delta = np.subtract(p,target)*scale
            factor = 720*lens/36/(distance+np.dot(forward,delta))
            return [360+factor*np.dot(right,delta),270-factor*np.dot(up,delta)]
        probe = dict(seconds=data[column]['timesMs'][view]/1000,ball=project([.39,-.30,.78]),
            contact=project([.39,-.30,.76]),line=[project([-.55,y,.76]) for y in (-.7625,-.7425)],
            top=[project([x,y,.76]) for x in (-1.37,1.37) for y in (-.7625,.7625)])
        frame = read(folder/f'{column}-{view}.png')
        moved = read(folder/f'{column}-{view}-motion.png')
        images.append(frame)
        values = compare(frame,moved,read(reference/f'T0-{view}.png'),probe)
        values['gpuCompletionMs'] = values.pop('cpuAndRenderS')*1000
        values['ballPx'] = probe['ball']
        data[column].setdefault('views',{})[view] = values
    matrix.append(images)
sheet(matrix)


def check(scale,row):
    dims = [row[k] for k in ('lengthM','widthM','topM','netM','diameterM')]
    if any(abs(a/scale-b)>.001 for a,b in zip(dims,[2.74,1.525,.76,.1525,.04])):
        raise ValueError('scaled geometry mismatch')
    extent = np.subtract(row['paddleMax'],row['paddleMin'])/scale
    full = np.subtract(data['100']['paddleMax'],data['100']['paddleMin'])
    if np.max(abs(extent-full))>.001 or abs(row['contactErrorM'])>.001*scale:
        raise ValueError('paddle or ball misalignment')


for column,row in data.items():
    check(int(column)/100,row)
    viewscores = row['views']
    row['cues'] = dict(shape=True,grounded=abs(row['contactErrorM'])<.001,finish=viewscores['grazing']['gradient']>.001,
                       readable=viewscores['player']['ballContrast']>.1,
                       line=(viewscores['player']['lineRange'] or 0)>.15)
    print(column,row['diameterM'],row['contactErrorM'],row['reach']['seated']['fullWidth'],row['cues'])
try:
    check(1,data['42'])
except ValueError:
    print('Rejected compact as regulation')
else:
    raise ValueError('negative control')
(folder/'metrics.json').write_text(json.dumps(dict(rows=views,columns=columns,results=data,
    decision='Regulation showcase, compact for reduced reach. Physical flight remains in table coordinates.',
    limits='Synthetic seated and standing envelopes only. No comfort or actual user reach evidence.'),
    indent=2,allow_nan=False))
