"""Decode the Temple Street CC BY 4.0 scan from SOG v3 to interleaved RealityKit DC buffers."""
from pathlib import Path
import hashlib, json, subprocess, sys
import numpy as np
from PIL import Image

BASE = 'https://d28zzqy0iyovbz.cloudfront.net/c0c28787/v2/'
def fetch(root):
    for line in Path(__file__).with_suffix('.sha256').read_text().splitlines():
        checksum, name = line.split()
        p = root / name
        if not p.is_file():
            p.parent.mkdir(exist_ok=True,parents=True)
            temp = p.with_suffix(p.suffix+'.part')
            subprocess.run(['curl','-fsSL','--compressed','--retry','3',BASE+name,'-o',str(temp)],check=True)
            if hashlib.sha256(temp.read_bytes()).hexdigest()!=checksum:
                raise ValueError('Downloaded scan mismatch '+name)
            temp.rename(p)
        if hashlib.sha256(p.read_bytes()).hexdigest()!=checksum:
            raise ValueError('Corrupt scan '+name)

def decode(folder):
    meta = json.loads((folder/'meta.json').read_text())
    assert meta['version']==3
    def channel(key, width=3):
        with Image.open(folder/(key+'.webp')) as im:
            return np.asarray(im.convert('RGBA')).reshape(-1,4)[:meta['count'],:width]
    lo,hi = [np.array(meta['means'][k]) for k in ('mins','maxs')]
    t = (channel('means_l') + 256.0*channel('means_u'))/65535
    code = lo + (hi-lo)*t
    xyz = np.sign(code)*np.expm1(np.abs(code))
    scale = np.exp(np.array(meta['scales']['codebook'])[channel('scales')])
    rot = (channel('quats').astype(float)-128.)/127.
    r = np.linalg.norm(rot,axis=1,keepdims=True)
    angle = r*np.pi/2
    quat = np.hstack((np.cos(angle),rot*np.sin(angle)/np.maximum(r,1e-12)))
    rgba = channel('sh0',4)
    sh = np.array(meta['sh0']['codebook'])[rgba[:,:3]]
    opacity = rgba[:,3:4]/255
    return np.hstack((xyz,scale,quat,opacity,sh)).astype('<f4')

def prepare(root):
    fetch(root)
    data = np.vstack([decode(root/name) for name in ('0_0','0_1')])
    assert data.shape==(1000000,14) and np.isfinite(data).all()
    assert np.max(np.abs(np.linalg.norm(data[:,6:10],axis=1)-1))<1e-5
    x,y,z=data[:,:3].T
    print(np.percentile(data,[1,25,50,75,99],axis=0).round(2))
    use=(abs(z+2.47)<1.7)&(x>-6)&(x<6)&(y> -1.4)
    print('floor',[(i/20, int(((y[use]*20).round()==i).sum())) for i in range(-22,12,2)])
    data[:,3:6]=np.clip(data[:,3:6],1e-5,5)
    data.tofile(root/'full.bin')
if __name__ == '__main__':
    prepare(Path(sys.argv[1]))
