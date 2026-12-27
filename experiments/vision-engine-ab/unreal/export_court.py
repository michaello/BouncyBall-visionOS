"""Flatten the two known Blender USD assets; reject changed transform conventions."""
import re
import json
import struct
import subprocess
import shutil
from recipe import ASSETS,HERE,STREET,sha

def vector(text):
    return [float(v) for v in text.strip('()').split(',')]

def export(name,out):
    data=subprocess.check_output(['usdcat',str(ASSETS/(name+'.usdc'))],text=True)
    table=name=='FoldingTable'
    assert 'metersPerUnit = 1' in data and 'upAxis = "Y"' in data
    assert 'xformOp:rotateXYZ = (-90, 0, 0)' in data
    if table:assert data.count('xformOpOrder')==1
    else:assert 'xformOp:scale = (2.0833333, 2.0833333, 2.0833333)' in data
    colors=dict((m,vector(c)) for m,c in re.findall(r'def Material "(\w+)".*?inputs:diffuseColor = (\([^)]*\))',data,re.S))
    sections=[]
    for block in data.split('def Xform "')[1:]:
        if 'def Mesh "' not in block:continue
        def attr(tag):
            return re.search(tag+' = (.*)',block).group(1)
        move=vector(attr('xformOp:translate')) if 'xformOp:translate =' in block else [0,0,0]
        flip=-1 if '-180' in block.partition('def Mesh')[0] else 1
        pts=[]
        for point in re.findall(r'\([^)]*\)',attr('points')):
            x,y,z=vector(point)
            if table:pts.append((100*x,-100*y,100*z))
            else:
                # Undo the authoring display enlargement. Center the blade on its collision origin.
                scale=100 * .16/.15
                pts.append((scale*(x*flip+move[0]),scale*(z*flip+move[2]),scale*(y+move[1]-.029)))
        counts=[int(v) for v in attr('faceVertexCounts').strip('[]').split(',')]
        indices=[int(v) for v in attr('faceVertexIndices').strip('[]').split(',')]
        assert sum(counts)==len(indices) and min(indices)>=0 and max(indices)<len(pts)
        faces=[]
        i=0
        for n in counts:
            for j in range(1,n-1):
                faces.extend([indices[i],indices[i+j],indices[i+j+1]])
            i+=n
        color=colors[attr('material:binding').split('/')[-1].rstrip('>')]
        sections.append((pts,faces,color))
    assert len(sections)==data.count('def Mesh "')>0
    width=2*max(abs(p[0]) for pts,_,_ in sections for p in pts)
    assert (270<width<285 if table else 14<width<17),width
    with (out/(name+'.bin')).open('wb') as b:
        b.write(struct.pack('<i',len(sections)))
        for pts,faces,color in sections:
            b.write(struct.pack('<ii3f',len(pts),len(faces),*color))
            for p in pts:b.write(struct.pack('<3f',*p))
            b.write(struct.pack('<%di'%len(faces),*faces))
    print(name,len(sections),'sections',sum(len(f)//3 for _,f,_ in sections),'triangles',round(width,3),'cm')

def stage(root):
    out=HERE/'Content/Evidence'
    out.mkdir(parents=True,exist_ok=True)
    for name in ('FoldingTable','AuthoredPaddle'):export(name,out)
    shutil.copy2(root/'rally.jsonl',out/'rally.jsonl')
    recipe=json.loads((root/'unreal/recipe.json').read_text())
    if recipe.get('baked'):
        for layer in recipe['layers']:
            for key in ('atlas','mesh'):
                name=layer[key]
                shutil.copy2(STREET/name,out/name)
                if sha(out/name)!=recipe['files'][name]:
                    raise ValueError('Staging checksum mismatch: '+name)
    else:
        shutil.copy2(STREET/'wet.png',out/'wet.png')
    shutil.copy2(root/'unreal/recipe.json',out/'recipe.json')

    import wave
    with wave.open(str(STREET/'ambience.wav')) as audio:
        assert (audio.getsampwidth(),audio.getframerate(),audio.getnchannels())==(2,24000,1)
        (out/'rain.pcm').write_bytes(audio.readframes(audio.getnframes()))
