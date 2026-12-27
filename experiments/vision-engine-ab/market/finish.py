"""Relight the capture by world-space masks. Build wet road material maps and bilingual shop lightboxes."""
from pathlib import Path
import numpy as np
import sys
from PIL import Image, ImageChops, ImageDraw, ImageFont, ImageFilter
root=Path(sys.argv[1])
assets=root/'materials'
assets.mkdir(exist_ok=True)
maps=Path(__file__).resolve().parents[1]/'street/maps'
def sat(x):return np.clip(x,0,1)
def ramp(x):
    t=sat(x)
    return t*t*(3-2*t)
def color(v):return np.array(v,dtype=np.float32)

def lights():
    data=np.fromfile(root/'scan/full.bin','<f4').reshape(-1,14)
    # Align the original camera at x=-2.7, keep the measured floor at zero.
    x,y,z=data[:,:3].T
    x=x+0.49
    y=-y
    z=-z-2.47
    # Two spectator-side stalls are set back to clear the 3.25 m sideline.
    # The wider aisle tapers back into the original lane beyond the court.
    setback=1.51*ramp((x+9)/3)*ramp((4-x)/4.8)*ramp((4.8-y)/1.5)
    lateral=ramp((z-.1)/1.95)
    data[:,2]-=lateral*setback
    z=z+lateral*setback
    # Widen ground kernels between stalls. The stalls themselves stay rigid.
    t=sat((z-lateral*setback-.1)/1.95)
    stretch=6*t*(1-t)*setback/1.95
    q,a,b,c=data[:,6:10].T
    slope=np.stack((2*(a*c-q*b),2*(b*c+q*a),1-2*(a*a+b*b)),axis=1)
    data[:,3:6]*=1+stretch[:,None]*slope**2
    # Eliminate foreground floor overlap with the pavement. Keep the far street.
    joint=ramp((5.99-np.abs(x))*.53)*ramp((2.65+.30*ramp(z)-np.abs(z))*4)
    data[:,1]-=ramp((.2-np.abs(y))/.14)*.062*(1-joint)*ramp(8-np.abs(x))
    data[:,10]*=1-joint*ramp((.144-y)*13)
    keep=(data[:,10]>.012)&(x>-12)&(abs(z)<42)
    data[keep].tofile(root/'scan/hybrid.bin')
    rgb=sat(.5+data[:,11:]*.2820948)
    r,g,b=rgb.T
    gray=(.31*r+.59*g+.10*b)
    satrgb=sat(gray[:,None]+(rgb-gray[:,None])*1.34)
    # Dark blue-hour architecture, tungsten lightbox strips, turquoise spill and sodium lanterns.
    out=(satrgb**1.35)*color([.185,.265,.44])+color([.009,.019,.038])
    upper=ramp((y-3)/3)
    out*=1-.42*upper[:,None]
    lamp=(ramp((r-.38)*3)*ramp((r-g-.065)*7)+ramp((b-.35)*4)*ramp((b-r-.06)*8))
    lamp=sat(lamp+.4*ramp((r-.48)*6)*ramp((g-b-.13)*8))*ramp((y-3.95)*2)*ramp((6.4-y)*3)*ramp(3.6-abs(z))
    out+=lamp[:,None]*(satrgb*1.42+color([.42,.115,.018]))
    awning=ramp((abs(z)-1.68)*2)*ramp((4.25+setback*lateral-abs(z))*1.5)*ramp((3.85-y)*1.7)
    pool=.5+.5*np.cos(x*2.68+np.sign(z)*.6)
    cyan=ramp(z+0.4)*(.48+.48*np.cos(x*1.38+.68)**2)
    tint=(1-cyan[:,None])*color([1,.48,.215])+cyan[:,None]*color([.10,.92,1.06])
    wash=np.exp(-((y-1.95)/1.25)**2)*(.71+.46*pool)*awning
    out+=wash[:,None]*((satrgb**1.4)*tint+.042*tint)
    # Existing lettering and luminous details stay attached to the original ellipsoids.
    rim=np.exp(-((y-2.42)/.42)**2)*awning
    out+=rim[:,None]*((satrgb**2)*1.16+color([.10,.035,.01])*ramp((r-g)*6)[:,None])
    red=sat((r-g)*5)*ramp((r-.28)*4)
    out+=red[:,None]*awning[:,None]*color([.48,.018,.014])
    low=ramp((.35-y)*4)*ramp((2.86-abs(z))*4)
    reflected=(.77+.23*np.cos(x*2.37+.31*np.sin(5*z)))*(.75+.25*np.sin(z*7+.6*np.cos(x)))
    out+=low[:,None]*tint*rgb*reflected[:,None]*.59
    fog=ramp((x-6)/55)*.48
    out=out*(1-fog[:,None])+fog[:,None]*color([.06,.18,.275])
    data[:,11:]=(np.clip(out,0,1.15)-.5)/.2820948
    # Place low opacity halos in 3D at the actual captured lantern clusters.
    bright=(lamp>.4)&(abs(z)<2.6)&(x>0)&(x<36)&(y>4.7)&(y<6)
    p=data[bright,:3]
    keys=np.stack((np.rint(p[:,0]/.95),np.rint((p[:,2]+2.6)/.84)),axis=1)
    halos=[]
    for key in np.unique(keys,axis=0):
        cluster=(keys==key).all(axis=1)
        if cluster.sum()<25: continue
        center=np.median(p[cluster],axis=0)
        tint=np.median(rgb[bright][cluster],axis=0)
        hue=color([1,.23,.041]) if tint[0]>tint[2] else color([.25,.26,1])
        if tint[1]>.55 and tint[0]>tint[2]: hue=color([1,.58,.08])
        for width,alpha in ((.215,.31),(.50,.09)):
            halos.append([*center,width,width,width,1,0,0,0,alpha,*((hue-.5)/.2820948)])
    print('glow splats',len(halos))
    np.vstack((data[keep],np.asarray(halos,dtype='<f4'))).tofile(root/'scan/night.bin')
    print('preserved',int(keep.sum()),'lantern samples',int((lamp>.2).sum()))

def road():
    def tile(name):
        im=Image.open(maps/('asphalt_02_'+name+'_2k.jpg')).resize((768,768))
        return np.tile(np.asarray(im.convert('RGB')),(2,4,1))
    albedo=tile('diff')
    normal=tile('nor_gl')
    rough=tile('rough')[:,:,0]/255.
    normal=np.asarray(normal,dtype=np.float32)
    normal[:,:,:2]=(normal[:,:,:2]-128)*.73+128
    Image.fromarray(normal.astype('uint8')[::-1]).save(assets/'normal.jpg',quality=96,subsampling=0)
    v,u=np.mgrid[0:1536,0:3072].astype('float32')
    x,z=u/256.-6,v/256.-3
    pool=(np.sin(3*x+5*z)+np.sin(2*z+1.3*x)+np.sin(9*z-4*x)+np.sin(x*8+z*7))*.18
    slick=ramp(pool+.82-rough*.42)
    Image.fromarray(np.uint8(255*np.clip(rough*.38+.18-slick*.26,.055,.65))[::-1]).save(assets/'rough.jpg',quality=96)
    tex=(.73-.31*slick+.20*rough)[:,:,None]*albedo.astype('float32')
    for name in ('direct','path'):
        shade=np.array(Image.open(root/'bake'/(name+'.png')).convert('RGB').resize((3072,1536)))/255.
        # Soft red and cool pools are diffuse contributions shared across both path settings.
        mask=(.78+.22*np.sin(x*2.35+z*.8)+.11*pool+.16*slick)[:,:,None]
        mix=ramp(z*.58+.5)[:,:,None]
        cast=(color([1.05,.34,.29])*(1-mix)+color([.28,.72,1.07])*mix)*mask
        tint=cast*.79+.35
        fade=(1-.28*ramp((abs(x)-3)*.39)-.49*ramp((abs(z)-2)*1.5))[:,:,None]
        # RealityKit's image loader flips the file V origin on imported ground textures.
        Image.fromarray(np.uint8(np.clip(tex*shade*tint*fade*1.33,0,255))[::-1]).save(assets/(name+'.jpg'),quality=95,subsampling=0)

def signs():
    font='/System/Library/Fonts/STHeiti Medium.ttc'
    for n,(words,col) in enumerate([('港式茶餐廳',(255,66,26)),('海鮮小炒',(14,255,232)),('雲吞麵',(255,156,36)),('涼茶',(255,48,81)),('糖水',(85,206,255))]):
        size=(280,1100)
        tube=Image.new('L',size)
        d=ImageDraw.Draw(tube)
        d.rounded_rectangle((27,28,252,1071),27,outline=180,width=4)
        for i,word in enumerate(words):
            d.text((140,70+(i+.5)*960/len(words)),word,font=ImageFont.truetype(font,172),fill=255,anchor='mm',stroke_width=1)
        a=np.array(tube,dtype=float)/255
        halo=sum(np.asarray(tube.filter(ImageFilter.GaussianBlur(s)),dtype=float)*strength/255 for s,strength in [(5,.58),(19,.86),(48,.76)])
        img=color([9,12,17])+(halo+a)[:,:,None]*np.array(col)+a[:,:,None]*color([202,155,98])
        Image.fromarray(np.uint8(np.clip(img,0,255))).save(assets/('sign%d.png'%n))
    y,x=np.mgrid[-1:1:256j,-1:1:256j]
    foam=np.exp(-4*(x*x+y*y))*(.83+.17*np.cos(13*x+15*y)*np.sin(8*x-5*y))
    white=Image.new('RGBA',(256,256),'white')
    white.putalpha(Image.fromarray(np.uint8(255*foam)))
    white.save(assets/'mist.png')
if __name__=='__main__':
    lights()
    if 'grade' not in sys.argv:
        road()
        signs()
