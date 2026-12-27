"""Supplementary gate for real paired engine PNGs. Independent of the 100-point score."""
import json
import math
from pathlib import Path
import sys

from PIL import Image
from score import physics, require, digest


def project(view, ball):
    def dot(a,b):
        return sum(x*y for x,y in zip(a,b))
    def unit(v):
        return [x/math.hypot(*v) for x in v]
    def cross(a,b):
        return [a[i-2]*b[i-1]-a[i-1]*b[i-2] for i in range(3)]
    eye = view["eye"]
    forward = unit([x-y for x,y in zip(view["target"],eye)])
    right = unit(cross(forward,[0,1,0]))
    up = cross(right,forward)
    point = [x+h-y for x,h,y in zip(ball,[0,.76,0],eye)]
    scale = 540/math.tan(math.radians(view["fov"]/2))/dot(forward,point)
    return 960+scale*dot(right,point), 540-scale*dot(up,point), .02*scale


def coverage(path, center):
    x,y,r = center
    with Image.open(path) as im:
        require(im.size==(1920,1080), "expected 1080p capture")
        im = im.convert('RGB')
    disk = [im.getpixel((i,j))
            for j in range(int(y-r),int(y+r)+1) for i in range(int(x-r),int(x+r)+1)
            if (i+.5-x)**2+(j+.5-y)**2 <= (.8*r)**2]
    # The published ball in both night scenes is warm white, never a red blade.
    return sum(min(c)>110 and max(c)-min(c)<70 for c in disk)/len(disk)


def compare(root):
    plan=json.loads(Path(__file__).with_name('cases.json').read_text())
    frames=list(map(json.loads,(root/'rally.jsonl').read_text().splitlines()))
    physics(frames,plan)
    report={}
    for engine in ('realitykit','unreal'):
        values={}
        for cam in plan['cameras']:
            if cam['id'] not in ('player','sideline','low'):
                continue
            for tick in plan['witnesses']:
                name=f"C-{cam['id']}-{tick//plan['Hz']}.png"
                path=root/engine/name
                center=project(cam,frames[tick]['ball'])
                values[name]={"coverage":round(coverage(path,center),4), "sha256":digest(path)}
        misses=[k for k,v in values.items() if v['coverage']<plan['ballCoverage']]
        report[engine]={"images":values,"failed":misses}
    return report


if __name__=='__main__':
    result=compare(Path(sys.argv[1]))
    print(json.dumps(result,indent=2))
    raise SystemExit(int(any(r['failed'] for r in result.values())))
