"""Lock independently rendered venue views and reproducible camera checkpoints."""
import argparse
import hashlib
import json
import math
import re
import subprocess
import tempfile
import wave
from pathlib import Path
from PIL import Image, ImageChops, ImageFilter, ImageStat

here=Path(__file__).resolve().parent
parser=argparse.ArgumentParser()
parser.add_argument('--run',required=True)
run=parser.parse_args().run
assert re.fullmatch(r'[a-zA-Z0-9_-]+',run)
out=here.parents[2]/'artifacts/engine-ab'/run/'references/HK-01'
out.mkdir(parents=True,exist_ok=True)
data=json.loads((here/'scene.json').read_text())
boxes=data['boxes']
lights=data['lights']
cameras=data['cameras']

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def save(name,content):
    encoded=(json.dumps(content,indent=2,sort_keys=True,ensure_ascii=False)+'\n').encode()
    path=out/name
    if path.exists():
        assert path.read_bytes()==encoded,f'Existing lock changed: {name}. Select a fresh run.'
    else:
        path.write_bytes(encoded)

def dot(a,b):
    return sum(x*y for x,y in zip(a,b))

def cross(a,b):
    return [a[i-2]*b[i-1]-a[i-1]*b[i-2] for i in range(3)]

def unit(a):
    return [x/math.sqrt(dot(a,a)) for x in a]

def matrix(cam):
    # Row-major world to camera. Positive depth, screen Y down.
    eye=cam['eye']
    front=unit([a-b for a,b in zip(cam['target'],eye)])
    right=unit(cross(front,[0,1,0]))
    down=cross(front,right)
    basis=[right,down,front]
    focal=540/math.tan(math.radians(cam['fov']/2))
    extrinsic=[row+[-dot(eye,row)] for row in basis]
    pixels={}
    for i,x in enumerate((-1.37,0,1.37)):
        for j,z in enumerate((-.7625,.7625)):
            a,b,d=[dot(row,[x,.76,z,1]) for row in extrinsic]
            uv=[960+focal*a/d,540+focal*b/d]
            assert d>0 and 0<=uv[0]<1920 and 0<=uv[1]<1080,(cam['id'],uv)
            pixels[f'{i}-{j}']=uv
    return dict(worldToCamera=extrinsic,intrinsics=[[focal,0,960],[0,focal,540],[0,0,1]],pixels=pixels,**cam)

assert len(set(b['id'] for b in boxes))==len(boxes)
road=next(b for b in boxes if b['id']=='road')
assert road['size']==[20,.13,9] and road['center']==[0,-.065,0]
assert all(any(abs(p)-size*.5>=limit for p,size,limit in zip(b['center'],b['size'],(3,3,1.5))) for b in boxes if b!=road and b['phase']=='B')
for i in range(1,13):
    key=f'sign{i:02d}'
    assert any(b['id']==key+'-board' for b in boxes)
    assert sum(b['id'].startswith(key+'-glyph-') and b['glow']>0 for b in boxes)>=6
assert all(any(b['id'].startswith(kind+'-') and b['phase']=='C' for b in boxes) for kind in ('rain','steam','taxi'))
assert len(cameras)==3
assert len(data['signs'])==12
assert Image.open(here/'wet.png').size==(1024,512)
with wave.open(str(here/'ambience.wav')) as w:
    assert w.getnchannels()==1 and w.getnframes()==192000
hashes={f:digest(here/f) for f in ['scene.json','wet.png','ambience.wav','build.py','offline.cpp','reference.py']}
save('assets.json',dict(sha256=hashes,units='meter',axis='Y up',bounds='20 x 9 m road',
        signs=data['signs'],boxes=len(boxes),lights=len(lights),
        textures=[dict(path='wet.png',usage='road albedo',space='sRGB',uv='U -10 to 10 X, V -4.5 to 4.5 Z')],
        rights={p:dict(origin='Original procedural work for BouncyBall, no third-party art, fonts or recordings',author='BouncyBall project',license='Project owned',attribution='None required by third parties',redistribution='Project owner controls redistribution') for p in hashes}))
save('cameras.json',dict(resolution=[1920,1080],coordinates='world to camera rows, depth positive, screen Y down, pixel origin upper left',landmarks='Table corners and net endpoints at y=0.76 m, x=-1.37/0/1.37 then z=-0.7625/0.7625 m',cameras=list(map(matrix,cameras))))
lock=out/'locked.json'
if lock.exists():
    checks=json.loads(lock.read_text())
    assert len(checks)==11 and all(digest(out/k)==v for k,v in checks.items())
    print('Verified locked references',digest(lock))
    raise SystemExit

def record(b,t):
    x,y,z=b['center']
    if b['id'].startswith('rain-'):
        y=.1+(y-.1+1000-7.6*t)%5
    elif b['id'].startswith('steam-'):
        y+=.32*math.sin(t+x)
    elif b['id'].startswith('taxi-'):
        z+=6*math.sin(.42*t)
    return [x,y,z,*b['size'],*b['color'],b['glow'],b['roughness'],int(b==road)]

def lines(items):
    return ''.join(' '.join(map(str,row))+'\n' for row in items)

with tempfile.TemporaryDirectory(dir=out) as work:
    folder=Path(work)
    exe=folder/'ray'
    subprocess.run(['clang++','-std=c++20','-O3','-Werror','-Wall','-Wextra',here/'offline.cpp','-o',exe],check=True)
    tex=folder/'wet.rgb'
    tex.write_bytes(Image.open(here/'wet.png').tobytes())
    source=folder/'scene'
    result=folder/'image.rgb'
    for t in [30,5,55]:
        for camera in cameras:
            rows=[[len(boxes),len(lights)]]
            rows.extend(record(b,t) for b in boxes)
            rows.extend([*l['center'],*l['color'],l['intensity']] for l in lights)
            rows.append([*camera['eye'],*camera['target'],camera['fov']])
            source.write_text(lines(rows))
            subprocess.run([exe,source,tex,result],check=True)
            img=Image.frombytes('RGB',(1920,1080),result.read_bytes())
            emission=img.point(lambda p:max(0,(p-192)*2))
            img=ImageChops.screen(img,emission.filter(ImageFilter.GaussianBlur(9)))
            img=ImageChops.screen(img,emission.filter(ImageFilter.GaussianBlur(36)))
            stats=ImageStat.Stat(img.convert('L'))
            assert 5<stats.mean[0]<210 and stats.stddev[0]>15
            path=out/f"{camera['id']}-{t:02d}.png"
            img.save(path)
            print(path.name,path.stat().st_size,'mean',round(stats.mean[0],2),'sigma',round(stats.stddev[0],2),flush=True)
files=[*out.glob('*.png'),out/'assets.json',out/'cameras.json']
assert len(files)==11 and len(set(map(digest,files)))==11
save('locked.json',{p.name:digest(p) for p in files})
print('HK-01',len(boxes),'boxes, 12 glyph signs, 9 views, 18 projected landmarks, SHA256',digest(lock))
