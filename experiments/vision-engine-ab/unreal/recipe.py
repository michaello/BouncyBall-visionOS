"""Build and audit a compact UE import recipe in the current evidence directory."""
import hashlib
import json
import math
import os
import struct
from pathlib import Path

HERE=Path(__file__).resolve().parent
STREET=HERE.parent/'street'
ASSETS=HERE.parents[2]/'Packages/RealityKitContent/Sources/RealityKitContent/RealityKitContent.rkassets'

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def xyz(v, factor=100):
    return [round(v[i]*factor,7) for i in (0,2,1)]

def linear(rgb):
    return [c/12.92 if c<=.04045 else ((c+.055)/1.055)**2.4 for c in rgb]

def camera(c):
    return dict(id=c['id'],eye=xyz(c['eye']),target=xyz(c['target']),
                horizontalFov=math.degrees(2*math.atan(math.tan(math.radians(c['fov']/2))*16/9)))

def build(data):
    out=dict(units='cm',assets=[],lights=[],materials={},cameras=list(map(camera,data['cameras'])),
             signs=data['signs'],phases=dict(A=[],B=['B'],C=['B','C'],D=['B','C']),
             effects={'rain':'rain','taxi':'taxi','steam':'steam'},
             texture=dict(name='wet.png',sRGB=True,slot='BaseColor'),
             audio=dict(name='ambience.wav',phase='C',position=xyz([3.4,1,-3.21])),
             files={p.name:sha(p) for p in (STREET/'scene.json',STREET/'wet.png',STREET/'ambience.wav',
                                           ASSETS/'FoldingTable.usdc',ASSETS/'AuthoredPaddle.usdc')})
    keys={}
    for b in data['boxes']:
        texture=b['id']=='road'
        key=(tuple(b['color']),b['roughness'],b['glow'],texture)
        tag=keys.setdefault(key,'M%03d'%len(keys))
        out['materials'][tag]=dict(color=linear(b['color']),roughness=b['roughness'],
                                   glow=b['glow'],texture=texture)
        out['assets'].append(dict(id=b['id'],position=xyz(b['center']),scale=xyz(b['size'],1),
                                  material=tag,phase=b['phase']))
    for light in data['lights']:
        out['lights'].append(dict(position=xyz(light['center']),color=linear(light['color']),
                                  intensity=light['intensity']))
    return out

def audit(data,u):
    # Check reverse transforms independently of the converter (UE cube edge = 100 cm).
    assert u['texture']==dict(name='wet.png',sRGB=True,slot='BaseColor')
    assert u['phases']==dict(A=[],B=['B'],C=['B','C'],D=['B','C'])
    assert u['signs']==data['signs'] and len(u['signs'])==12
    indexed={item['id']:item for item in u['assets']}
    assert len(indexed)==len(u['assets'])==len(data['boxes'])
    assert all(f'sign{i:02d}-board' in indexed for i in range(1,13))
    def close(a,b):return math.dist(a,b)<1e-6
    def source(v,f=100):return [v[0]/f,v[2]/f,v[1]/f]
    for b in data['boxes']:
        spec=indexed[b['id']]
        assert close(b['center'],source(spec['position']))
        assert close(b['size'],source(spec['scale'],1))
        assert spec['phase']==b['phase']
        if b['phase']=='C':
            assert b['id'].split('-')[0] in u['effects']
        mat=u['materials'][spec['material']]
        assert mat['texture']==(b['id']=='road')
        assert mat['roughness']==b['roughness'] and mat['glow']==b['glow']
        assert close(mat['color'],linear(b['color']))
    assert len(data['lights'])==len(u['lights'])
    for a,b in zip(data['lights'],u['lights']):
        assert close(a['center'],source(b['position']))
        assert close(linear(a['color']),b['color']) and a['intensity']==b['intensity']
    assert {c['id'] for c in u['cameras']}=={'low','player','sideline'}
    for a,b in zip(data['cameras'],u['cameras']):
        assert a['id']==b['id']
        for k in ('eye','target'): assert close(a[k],source(b[k]))
        focal=960/math.tan(math.radians(b['horizontalFov']/2))
        assert abs(focal-540/math.tan(math.radians(a['fov']/2)))<1e-6

def landmarks(cameras,path):
    def dot(a,b): return sum(i*j for i,j in zip(a,b))
    def sub(a,b): return [i-j for i,j in zip(a,b)]
    def norm(v): return [x/math.hypot(*v) for x in v]
    errors=[]
    for c,ref in zip(cameras,json.loads(path.read_text())['cameras']):
        assert c['id']==ref['id']
        fx,fy,fz=forward=norm(sub(c['target'],c['eye']))
        rx,ry,_=right=norm([-fy,fx,0])
        up=[-ry*fz,rx*fz,fx*ry-fy*rx]
        focal=960/math.tan(math.radians(c['horizontalFov']/2))
        for i,x in enumerate((-137,0,137)):
            for j,y in enumerate((-76.25,76.25)):
                rel=sub([x,y,76],c['eye'])
                z=dot(rel,forward)
                assert z>0
                pixel=[960+focal*dot(rel,right)/z,540-focal*dot(rel,up)/z]
                errors.append(math.dist(pixel,ref['pixels'][f'{i}-{j}']))
    assert len(errors)==18 and max(errors)<=2
    print('18 Unreal camera projections, maximum error',round(max(errors),6),'px (math only)')

def baked_layers(street):
    """Partial atlas transfers are errors. Never silently grade legacy geometry."""
    names=[(street/f'city{i}.bin',street/f'atlas{i}.jpg') for i in range(3)]
    mode=os.environ.get('AB_STREET','auto')
    if mode not in ('auto','baked','legacy'):
        raise ValueError('AB_STREET must be auto, legacy or baked')
    if mode=='legacy' or (mode=='auto' and not any(p.exists() for pair in names for p in pair)):
        return []
    layers=[]
    for mesh,atlas in names:
        data=mesh.read_bytes()
        verts,count=struct.unpack_from('<II',data)
        if not verts or not count or count%3 or len(data)!=8+20*verts+4*count:
            raise ValueError(f'Bad vertex/index counts in {mesh}')
        points=memoryview(data)[8:8+20*verts]
        if not all(math.isfinite(v) for v in points.cast('f')):
            raise ValueError(f'Nonfinite vertex in {mesh}')
        if max(memoryview(data)[8+20*verts:].cast('I'))>=verts:
            raise ValueError(f'Index outside {mesh}')
        image=atlas.read_bytes()
        if not image.startswith(b'\xff\xd8') or not image.endswith(b'\xff\xd9'):
            raise ValueError(f'Incomplete JPEG {atlas}')
        layers.append(dict(mesh=mesh.name,atlas=atlas.name,vertices=verts,triangles=count//3,
                           material='EmissiveTexturedMaterial',parameter='Texture',sRGB=True))
    return layers

def verify(root):
    if not __debug__: raise SystemExit('Enable Python assertions')
    data=json.loads((STREET/'scene.json').read_text())
    recipe=build(data)
    audit(data,recipe)
    lock=root/'references/HK-01/cameras.json'
    if lock.exists(): landmarks(recipe['cameras'],lock)
    layers=baked_layers(STREET)
    if layers:
        recipe.update(baked=True,layers=layers)
        recipe['files'].update({layer[key]:sha(STREET/layer[key]) for layer in layers for key in ('mesh','atlas')})
        # The shared legacy manifest remains audited above. Stage only active assets.
        recipe['assets']=[b for b in recipe['assets'] if b['id'].startswith('rain-')]
        used={b['material'] for b in recipe['assets']}
        recipe['materials']={k:v for k,v in recipe['materials'].items() if k in used}
        recipe['effects']={'rain':'rain'}
        recipe['lights']=[]
        del recipe['texture'],recipe['files']['wet.png']
        print(f"Baked city: {sum(layer['triangles'] for layer in layers)} triangles, "
              f"{len(layers)} sRGB atlases, {len(recipe['assets'])} rain instances")
    path=root/'unreal'/'recipe.json'
    serialized=json.dumps(recipe,separators=(',',':'),ensure_ascii=False)
    path.write_text(serialized)
    assert json.loads(path.read_text())==recipe
    if layers:
        print(f"Baked recipe SHA256 {sha(path)}")
        return
    for case in ['sign','texture','camera','phase','transform']:
        bad=json.loads(serialized)
        if case=='sign':bad['assets']=[a for a in bad['assets'] if a['id']!='sign03-board']
        if case=='texture':bad['texture']['sRGB']=False
        if case=='camera':bad['cameras'][0]['eye'][0]*=.01
        if case=='phase':bad['assets'][-1]['phase']='B'
        if case=='transform':bad['assets'][0]['position'][2]+=1
        try:audit(data,bad)
        except AssertionError:continue
        raise RuntimeError('accepted corrupt '+case)
    print(f"Audited {len(recipe['assets'])} meshes, {len(recipe['materials'])} materials, "
          f"{len(recipe['lights'])} lights, 3 cameras and 4 phases. Rejected 5 corruptions. Recipe SHA256 {sha(path)}")
