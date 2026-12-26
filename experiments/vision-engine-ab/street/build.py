"""Author a shared metric streetscape. No downloaded assets or font dependencies."""
from pathlib import Path
import json, math, random, struct, wave
from PIL import Image, ImageDraw
from math import sin
rng=random.Random(374)
boxes=[]
lights=[]
cameras=[
 dict(id='player',eye=[-2.7,1.59,0],target=[2.0,1.18,0],fov=58),
 dict(id='sideline',eye=[-1.85,1.65,3.25],target=[0.65,1.55,-0.8],fov=57),
 dict(id='low',eye=[-3.55,0.25,-1.44],target=[1.4,1.22,0.28],fov=61)]
def rgb(hexcode):
    return [round(int(hexcode[i:i+2],16)/255,4) for i in (0,2,4)]
def v(*args):
    return [round(x,5) for x in args]
def box(k,x,y,z,w,h,d,c,g=0,r=.63,dynamic=False):
    boxes.append(dict(id=k if k=='road' or k.endswith('-board') else k+'-'+str(len(boxes)),
                      center=v(x,y,z),size=v(w,h,d),color=rgb(c),glow=g,roughness=r,phase='C' if dynamic else 'B'))
def light(x,y,z,c,i):
    lights.append(dict(center=v(x,y,z),color=rgb(c),intensity=i))
box('road',0,-.065,0,20,.13,9,'343e49',0,.19)
light(-1.6,4.6,0,'e0f2ff',470)
light(2.1,4.6,0,'b9eaff',410)
steel='515761'
rust='834e43'
brass='aa813d'
for s in [-1,1]:
    z=s*4.25
    box('curb',0,.066,s*3.95,20,.13,1.1,'515968')
    box('yellow',0,.003,s*3.09,20,.006,.07,'cc9a38',0,.34)
    box('yellow',0,.003,s*3.24,20,.006,.07,'d19e38',0,.34)
    for j in range(32):
        x=-9.6875+j*.625
        box('paver',x,.146,s*3.93,.611,.03,1.045,rng.choice(['56505b','675c60','686673','68646e']))
        if j%6==0:
            box('gutter',x,.005,s*3.32,.49,.009,.13,'101419')
            for b in range(10):
                box('grate',x-.225+b*.05,.012,s*3.32,.012,.01,.13,steel)
    for j in range(5):
        x=-8+j*4
        c=rng.choice(['927e72','556263','665563','897765','547174'])
        box('facade',x,10,s*5.21,3.99,20,1.7,c)
        for b in range(8):
            h=rng.uniform(1.5,7)
            box('stain',x+rng.uniform(-1.83,1.83),11-h/2,z+s*.105,rng.uniform(.02,.2),h,.017,'505053')
        for b in range(5):
            y=4.85+b*3
            box('ledge',x,y-1.13,z,3.97,.12,.52,'615a59')
            for m in (-1,1):
                xx=x+m*.86
                box('sash',xx,y,z,1.45,1.66,.24,'25232a')
                pane=rng.choice(['ffe48d','e59965','aadbe1','2d3441','243241','232c32'])
                box('pane',xx,y,z-s*.13,1.32,1.51,.04,pane,.66 if pane[0]!='2' else .05,.2)
                for a in [-.27,.27]:
                    box('mullion',xx+a,y,z-s*.16,.04,1.53,.06,steel)
                box('mullion',xx,y+.42,z-s*.16,1.4,.04,.06,steel)
                if rng.random()<.5:
                    box('compressor',xx,y-.86,z-s*.34,.87,.53,.45,'908a79')
                    for a in range(5):
                        box('vent',xx,y-1+a*.07,z-s*.57,.69,.032,.01,'342f35')
            if b%2==0:
                for a in range(4):
                    box('rail',x,y-1+a*.26,z-s*.37,3.71,.024,.025,steel)
                for a in range(5):
                    box('rail',x-1.84+a*.92,y-.63,z-s*.37,.022,.8,.022,steel)
        for a in [1.79,1.92]:
            box('pipe',x+a,9,z-s*.24,.08,18,.08,rust)
            for b in range(8):
                box('collar',x+a,1.2+b*2.15,z-s*.24,.114,.1,.115,steel)
        box('cable',x,3.63,z-s*.49,4,.036,.035,'12191d')
        box('cable',x,3.71,z-s*.48,4,.042,.036,'18181e')
        box('pillar',x-1.87,1.83,z-s*.21,.26,3.64,.57,c)
        box('eave',x,3.19,z-s*.45,4,.25,1.37,'272a31')
        opened=j in ([1,3] if s<0 else [2,4])
        neon='ffac54' if s<0 else '54ffe7'
        if opened:
            box('shop',x,1.6,z,3.52,2.8,.37,'171722')
            for a in range(3):
                y=.64+a*.65
                box('shelf',x,y,z-s*.26,3.44,.067,.19,brass)
                box('tube',x,y+.51,z-s*.22,3.3,.025,.04,neon,3)
                for b in range(16):
                    h=rng.uniform(.19,.37)
                    xx=x-1.53+b*.204
                    box('jar',xx,y+.04+h/2,z-s*.285,.15,h,.139,rng.choice(['962822','dfa657','56492f','267e72','eee3c0']))
                    box('label',xx,y+.04+h/2,z-s*.36,.13,.077,.015,'f2d7af')
            for a in range(5):
                box('door',x-1.69+a*.845,1.54,z-s*.41,.045,2.86,.045,steel)
            for a in range(10):
                box('valance',x-1.62+.36*a,2.81,z-s*1.08,.35,.39,.048,'b12532' if a%2==0 else 'e5b673')
            box('counter',x,.58,z-s*.66,3.27,.86,.49,'61353b')
            box('bar',x,1.03,z-s*.66,3.32,.066,.54,'c99f76')
            light(x,2.65,z-s*1.1,neon,135)
        else:
            box('shutter',x,1.57,z,3.55,2.84,.43,'373439',0,.4)
            for a in range(26):
                box('slat',x,.23+a*.105,z-s*.23,3.49,.024,.05,steel)
        box('tube',x,3.04,z-s*.98,3.54,.036,.042,neon,3)
# Hand-drafted 10x10 neon tubing. Last number in each segment is the second endpoint.
glyphs={
 '大':'0393 4043 4355 4309 5599','同':'0009 0090 9099 9979 2272 2427 2474 7477 2777',
 '五':'1080 3034 2474 7479 3419 0999','金':'4003 5093 2272 1494 4249 1628 8678 0999',
 '牛':'2013 1282 4049 0595','肉':'0292 0209 9299 9979 4042 4225 4253 5375 4546 4628 4678',
 '天':'1080 0393 4144 4409 4499','星':'1014 1080 8084 1282 1484 2517 2686 4846 2878 0999',
 '昌':'1013 1080 8083 1181 1383 0509 0595 9599 0797 0999','山':'0209 4048 0898 9299',
 '水':'4049 4929 0333 3308 4399 6492','日':'1019 1080 8089 1484 1989',
 '月':'1116 1609 1181 8189 8969 1484 1787','小':'4049 4929 2307 7397',
 '田':'0009 0090 9099 0494 4049 0999','中':'0107 0191 9197 0797 4049',
 '東':'0191 4049 1316 1383 8386 1686 1484 4609 4699','方':'4051 0292 3235 3509 3585 8579 7959',
 '行':'2002 2305 2429 5191 4494 6469 6949','木':'0393 4049 4308 4398'}
labels='大同 五金 牛肉 天星 大昌 山水 日月 小田 中山 東方 金行 木行'.split()
colors=['fb215d','19e2ff','ffbc34','ff4da2','4dffe1','ff302d']
for n,name in enumerate(labels):
    s=1 if n%2 else -1
    x=-7+3.08*(n//2)+s*.41
    y=4.85+1.56*((n//2+n%2)%2)
    z=s*2.99
    k=f'sign{n+1:02d}'
    c=colors[(n*5+n//4)%6]
    box(k+'-board',x,y,z,.1,2.24,1.02,'161323')
    for side in [-1,1]:
        box(k+'-border',x,y+side*1.08,z,.14,.026,1,c,4)
        box(k+'-border',x,y,z+side*.47,.14,2.16,.026,c,4)
        box('bracket',x,y+side*.89,s*3.91,.14,.11,1,steel)
    light(x-.25,y,s*2.46,c,264)
    for row,ch in enumerate(name):
        for segment in glyphs[ch].split():
            a,b,u,w=map(int,segment)
            # Short runs approximate diagonal tubing with contiguous luminous glass.
            count=max(abs(a-u),abs(b-w)) if a!=u and b!=w else 1
            for j in range(count):
                t=(j+.5)/count
                box(k+'-glyph',x,y+(.52-row*1.04)+(4.5-b-(w-b)*t)*.082,z+(a+(u-a)*t-4.5)*.082,.159,abs(b-w)*.082/count+.038,abs(a-u)*.082/count+.038,c,6)
for i in range(225):
    x=rng.uniform(-9,9)
    z=rng.choice([-1,1])*rng.uniform(1.76,3.92)
    box('rain',x,rng.uniform(.15,5),z,.007,.076,.007,'678ca8',.65,.3,True)
for i in range(32):
    box('steam',rng.uniform(3.2,3.88),rng.uniform(.47,1.8),-3.21,.055,.045,.046,'6a7378',.11,.55,True)
for s in [-1,1]:
    box('taxi',9.46,.52,s*.66,.09,.142,.32,'ffda90',7,.1,True)
assert len(set(b['id'] for b in boxes))==len(boxes)
assert all(b['size'][j]>0 for b in boxes for j in range(3))
Path('scene.json').write_text(json.dumps(dict(boxes=boxes,cameras=cameras,lights=lights,signs=labels),ensure_ascii=False,separators=(',',':')))
print(len(boxes),'boxes')
im=Image.new('RGB',(1024,512))
noise=[[[rng.random() for x in range(64)] for y in range(32)] for _ in range(3)]
for y in range(512):
    for x in range(1024):
        a=sum(noise[i][(y//q)%32][(x//q)%64] for i,q in enumerate((1,3,13)))
        p=int(31+a*9+rng.gauss(0,5)+4*sin(x*.025+sin(y*.03)))
        im.putpixel((x,y),(p,p+5,p+13))
im.save('wet.png')
with wave.open('ambience.wav','w') as out:
    out.setparams((1,2,24000,0,'NONE','NONE'))
    data=bytearray()
    wind=0
    for i in range(24000*8):
        t=i/24000
        wind=wind*.985+rng.gauss(0,160)
        rain=rng.gauss(0,670)
        motor=sin(math.tau*67*t+9*sin(t*math.pi/4))*430
        data+=struct.pack('<h',int((wind+rain+motor)*min(1,t*12,(8-t)*12)))
    out.writeframes(data)
