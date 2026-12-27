"""Build the shared three-dimensional evening market, in floor-relative meters."""
from pathlib import Path
import math,struct,random,subprocess,sys
from neon import vertical, fascia
import festive, repair, stall
from PIL import Image,ImageDraw,ImageFont,ImageFilter,ImageChops,ImageOps
from math import pi,sin,cos
here=Path(__file__).resolve().parent
work=Path(sys.argv[1]).resolve()
work.mkdir(exist_ok=True,parents=True)
rng=random.Random(8107)
boxes=[];rods=[];panels=[];lamps=[]
def vadd(a,b):return tuple(x+y for x,y in zip(a,b))
def mul(a,n):return tuple(x*n for x in a)
def cross(a,b):return tuple(a[i-2]*b[i-1]-a[i-1]*b[i-2] for i in range(3))
def mag(a):return math.sqrt(sum(k*k for k in a))
def unit(a):return mul(a,1/max(.00001,mag(a)))
def rgb(col):return tuple(bytes.fromhex(col))
def box(name,x,y,z,w,h,d,color,glow=0,mat='concrete'):
    boxes.append((name,(x,y,z),(w,h,d),color,glow,mat))
def rod(name,a,b,radius,color,glow=0,mat='metal'):
    rods.append((name,a,b,radius,color,glow,mat))
def light(x,y,z,color,power):
    lamps.append(((x,y,z),rgb(color),power))
patches=[]
vertices={}
def quad(a,b,c,d,color,glow=0,mat='metal'):
    # Keep the actual corner positions at export. The light baker works in the
    # tangent plane fitted to the four samples at the center of each patch.
    center=mul(vadd(vadd(a,b),vadd(c,d)),.25)
    u=mul(vadd(vadd(d,c),mul(vadd(a,b),-1)),.5)
    v=mul(vadd(vadd(b,c),mul(vadd(a,d),-1)),.5)
    if mag(cross(u,v))<1e-10:return
    patches.append(((center,u,v,color,glow,mat),(a,d,c,b)))

def panel(c,w,h,direction,art):
    u=(0,0,-direction[0]*w) if direction[0] else (direction[2]*w,0,0)
    panels.append((c,u,(0,-h,0),art))

tc='/System/Library/Fonts/STHeiti Medium.ttc'
song='/System/Library/Fonts/Supplemental/Songti.ttc'
en='/System/Library/Fonts/Supplemental/Arial Narrow Bold.ttf'
black='/System/Library/Fonts/Supplemental/Arial Black.ttf'
def letters(img,word,rect,col,font=tc,stroke=0):
    f=ImageFont.truetype(font,124)
    if not all(f.getmask(ch).getbbox() for ch in word if ch.strip()):
        f=ImageFont.truetype(tc,124)
    assert all(f.getmask(ch).getbbox() for ch in word if ch.strip()),word
    x1,y1,x2,y2=f.getbbox(word,stroke_width=stroke)
    mask=Image.new('L',(x2-x1,y2-y1))
    ImageDraw.Draw(mask).text((-x1,-y1),word,fill=255,font=f,stroke_width=stroke)
    x,y,w,h=(int(i) for i in rect)
    img.paste('#'+col,(x,y,x+w,y+h),mask.resize((w,h),Image.Resampling.LANCZOS))
def glow(mask,col,base):
    # Colored glass, secondary glow on enamel and a hotter central trace.
    for size,gain in [(31,2.5),(11,1.45),(4,1.15),(0,1.0)]:
        blur=mask.filter(ImageFilter.GaussianBlur(size)) if size else mask
        base=ImageChops.add(base,ImageOps.colorize(blur.point(lambda p:p*gain),(0,0,0),rgb(col)))
    return ImageChops.add(base,ImageOps.colorize(mask,(0,0,0),tuple(min(255,x//2+65) for x in rgb(col))))
def menu(j):
    im=Image.new('RGB',(224,324),'#e1d6b9')
    d=ImageDraw.Draw(im)
    d.rectangle((3,3,220,320),outline='#983526',width=6)
    d.rectangle((10,10,214,61),fill='#bf221c')
    letters(im,'今日精選' if j%2 else '招牌美食',(27,14,168,42),'fff6d0',song)
    for k,x in enumerate(['雲吞麵','蜜汁叉燒','椰汁冰','鮮蝦餃','港式奶茶','牛腩粉','蛋撻']):
        letters(im,x,(21,77+k*34,len(x)*29,26),'282222',tc)
        letters(im,str([38,46,20,29,24,51,16][k]+j%3),(170,77+k*34,29,26),'8f2018',en)
        d.line((22,106+k*34,202,106+k*34),fill='#a87d64',width=1)
    return im
def notice(j):
    # Different paper stock, design and subject for each non-food business.
    notices = {
        1: ('剪髮', 'HAIR STUDIO', '4d191f', 'deac88'),
        3: ('藥房', 'DISPENSARY', '175746', 'b6d8a4'),
        7: ('客房', 'ROOMS', '672922', 'debca4'),
        8: ('電器維修', 'AUDIO SERVICE', '182d48', '77b4ae'),
        11: ('即日取件', 'EXPRESS', '1d435d', '92cbd5'),
        13: ('工具', 'HARDWARE', '402622', 'd2ad69'),
        16: ('沖印', 'PHOTO', '5d2633', 'eaa180')
    }
    if j not in notices: return menu(j)
    text,subtitle,ink,paper=notices[j]
    im=Image.new('RGB',(224,324),'#'+paper)
    d=ImageDraw.Draw(im)
    d.rectangle((5,5,218,318),outline='#'+ink,width=4)
    for k in range(5):
        d.polygon([(10,155+19*k),(214,82+19*k),(214,94+19*k),(10,167+19*k)],fill='#'+ink)
    d.ellipse((47,79,177,209),fill='#'+paper,outline='#'+ink,width=11)
    if j==8:
        d.rounded_rectangle((64,121,160,174),radius=6,fill='#'+ink)
        d.rounded_rectangle((74,131,150,154),radius=11,fill='#'+paper)
        for x in (87,137):d.ellipse((x-8,135,x+8,151),fill='#'+ink)
    else:
        letters(im,shops[j][0][0],(75,108,74,74),ink,tc,3)
    letters(im,text,(18,19,188,49),ink,tc,2)
    letters(im,subtitle,(17,240,190,28),ink,en)
    letters(im,'238'+str(j%10)+' '+str(4621+j*107),(35,278,154,26),ink,en)
    return im

def evening_bus():
    # Stopped along the cross street. Keep the bright lamps below the ball line.
    x=22.45
    def body(h,z,d,w,b,c,g=0,mat='painted',offset=0):
        box('bus',x+offset,h,z-1.31,d,b,w,c,g,mat)
    body(2.33,-3.6,2.43,11.45,3.84,'8b1724',.12)
    body(4.26,-3.6,2.37,11.29,.09,'c7c7af',.17)
    body(4.39,-6.9,1.66,3.9,.23,'393e48')
    body(.64,-3.6,2.45,11.53,.16,'d39e6a',.17)
    for h in (1.69,3.48):
        body(h,-3.6,2.46,11.42,1.11,'061621')
        for k in range(10):
            z=1.53-k*1.119
            if h<2 and k in (0,4):
                for a in (-.26,.26):
                    body(1.36,z+a,.09,.46,1.81,'132e40',.08,'painted',-1.21)
                    body(1.79,z+a,.037,.37,.042,'e2be63',.36,'metal',-1.27)
                continue
            pane=('285057','5e6959','876b4b','16344b','363f4d')[(k+int(h))%5]
            body(h,z,.038,1.036,.92,pane,.22,'painted',-1.231)
            body(h,z+.17,.042,.031,.97,'242324',.06,'painted',-1.254)
            body(h+.379,z,.035,.96,.045,'fff7c2',1.9,'glass',-1.258)
            for dz in (-.31,.15):
                body(h-.309,z+dz,.04,.252,.331,'1d2835',.02,'cloth',-1.26)
                body(h-.283,z+dz,.057,.269,.039,'86523a',.15,'metal',-1.28)
    for z in (.43,-6.46,-7.82):
        for side in [-1,1]:
            for rad,depth,col in [(.48,1.218,'131822'),(.28,1.248,'757572'),(.109,1.265,'3d3840')]:
                for i in range(11):
                    a=i*pi/11
                    body(.49+rad*.5*sin(a),z+rad*.5*cos(a),.11,rad*.99*abs(cos(a))+.056,
                         rad*.99*abs(sin(a))+.056,col,.04,'metal',side*depth)
                    body(.49-rad*.5*sin(a),z-rad*.5*cos(a),.11,rad*.99*abs(cos(a))+.056,
                         rad*.99*abs(sin(a))+.056,col,.04,'metal',side*depth)
    body(.89,2.115,.087,.11,.14,'ffdb86',4,'glass',-1.217)
    for z in (1.93,-1.23,-3.6,-5.9,-8.93):
        body(.56,z,.062,.13,.065,'ff8e16',2.5,'glass',-1.245)
    ad=Image.new('RGB',(768,92),'#8e2829')
    letters(ad,'九龍夜市',(26,7,300,77),'ffd698',song,1)
    letters(ad,'KOWLOON NIGHT MARKET',(351,20,384,53),'d9b779',en)
    panel((x-1.253,2.56,-3.61),8.4,.63,(-1,0,0),Image.blend(ad,Image.new('RGB',ad.size,'#112637'),.49))
    for z in (-1.5,1.75):
        light(x-1.44,2.31,z-1.31,'ff7c36',1.46)
    for z,col in [(-2.67,'e82f25'),(2.67,'38deba')]:
        rod('signal',(18.2,0,z),(18.2,3.13,z),.047,'162331')
        box('housing',18.1,2.62,z,.24,.72,.23,'161c29')
        for k in range(3):
            lit=k==(0 if z<0 else 2)
            box('signal',17.97,2.84-k*.22,z,.025,.15,.15,col if lit else '2e333a',4 if lit else 0,'glass')
        light(17.88,2.62,z,col,4.2)

def pharmacy():
    im=Image.new('RGB',(280,280),'#081420')
    a=Image.new('L',im.size)
    d=ImageDraw.Draw(a)
    d.line([(94,15),(186,15),(186,94),(265,94),(265,186),(186,186),(186,265),(94,265),(94,186),(15,186),(15,94),(94,94),(94,15)],fill=246,width=7)
    im=glow(a,'00ec95',im)
    letters(im,'藥',(86,91,108,105),'f7ffd2',song)
    return im
def wire(a,b,sag,r=.012):
    q=a
    for k in range(1,19):
        f=k/18
        p=vadd(vadd(mul(a,1-f),mul(b,f)),(0,-4*f*(1-f)*sag,0))
        rod('wire',q,p,r,'181f25')
        q=p

shops=[
 ('海記冰室','HOI KEE CAFE','ffcaa0','773125','fe692c'),
 ('美都髮廊','MIDO HAIR DESIGN','b0fbff','123945','46e3f4'),
 ('永興茶餐廳','WING HING RESTAURANT','ffd999','8e1518','f43124'),
 ('大華藥房','TAI WAH DISPENSARY','fcffdb','096451','2cf7bb'),
 ('新記麵家','SUN KEE NOODLES','fff2c6','8f1418','ff452a'),
 ('明發押','MING FAT PAWN','ffbb73','501c32','ff204b'),
 ('金龍酒家','GOLDEN DRAGON','f9dfaa','c52416','ff3913'),
 ('海景賓館','HARBOUR HOTEL','ff8da7','480f28','ff1566'),
 ('光明電器','KWONG MING ELECTRIC','94e1ff','1a3059','2ed7ff'),
 ('美心餅店','MEI SUM BAKERY','ffc0a3','752b20','ed5737'),
 ('深夜食堂','MIDNIGHT KITCHEN','fff1c4','26404a','ffc275'),
 ('順利洗衣','SHUN LEE LAUNDRY','99e6f9','063347','4edbfd'),
 ('華星旅社','WAH SING HOTEL','fef6cd','821a30','fb3252'),
 ('聯合五金','LUEN HOP TOOLS','f3dfab','50442b','f7da80'),
 ('添記燒味','TIM KEE ROAST','ffc568','83121e','ff3526'),
 ('好運麻雀','GOOD LUCK CLUB','62f8c1','033e45','18cfaa'),
 ('麗華照相','LAI WAH PHOTO','fbb4b0','412534','fb3c58'),
 ('廣發海味','KWONG FAT TRADING','fae495','12303b','f1ba62')]
def enamel(name,width):
    # Place original generated paint in the sign atlas, under physical metal trim.
    with Image.open(here/'art'/f'{name}.png') as image:
        return image.convert('RGB').resize((width,round(width*image.height/image.width)),Image.Resampling.LANCZOS)

def storefront(x,s,j):
    z=s*4.42
    word,label,fg,bg,col=shops[j]
    def put(name,a,h,t,w,b,d,c,gl=0,mat='metal'):
        box(name,x+a,h,z-s*t,w,b,d,c,gl,mat)
    def strip(a,b,c,r=.024,gl=0):
        rod('rail',(x+a[0],a[1],z-s*a[2]),(x+b[0],b[1],z-s*b[2]),r,c,gl)
    def placard(a,h,t,w,b,art):
        panel((x+a,h,z-s*t),w,b,(0,0,-s),art)
    put('lintel',0,3.48,0,4,.29,1.05,'827467',0,'concrete')
    for side in (-1,1):
        put('column',side*1.9,1.84,.03,.21,3.64,.68,'9a9485',0,'tile')
        put('base',side*1.9,.33,.03,.24,.45,.71,'4d5453',0,'concrete')
        put('upright',side*1.77,1.47,.24,.082,2.81,.18,'485058')
    fasciaY=3.05 if j%2 else 3.12
    put('enamel',0,fasciaY,.37,3.83,.85,.44,bg)
    placard(0,fasciaY,.602,3.78,.8,fascia(word,label,fg,bg,j))
    put('casing',0,3.53,.59,3.94,.046,.13,'798689')
    put('strip',0,3.49,.657,3.68,.024,.025,fg,1.8)
    put('shadewell',0,2.62,.55,3.74,.07,1.55,'453d3c')
    put('tube',0,2.564,.84,3.31,.03,.061,'ffe6b2' if j%2==0 else '9bdadd',2.7)
    closed=j in (0,3,10,13,16)
    if j==6:
        stall.build(box,rod,light,panel,quad,x,s)
        # Vitreous enamel at the front of the stall, between the kick and worktop.
        placard(-.35,.682,.916,2.07,.69,enamel("dragon",1008))
        for h in (.335,1.031):
            put("counter rail",-.35,h,.923,2.11,.018,.018,"ac733b")
        for a in (-1.39,.69):
            put("edge",a,.682,.924,.018,.71,.019,"a77945")
    elif j==8:
        repair.build(box,rod,light,panel,quad,x,s)
    elif closed:
        put('shutter',0,1.32,.15,3.54,2.6,.17,'485152',0,'metal')
        for k in range(26):
            put('louvre',0,.21+k*.091,.26,3.53,.02,.04,'778281')
        for side in [-1,1]:
            put('channel',side*1.71,1.3,.267,.07,2.41,.055,'373433')
        if j!=0:
            placard(-1.15+.63*(j%4),1.36,.29,.52,.752,notice(j))
    else:
        c='ffb16a' if j%2==0 or j==7 else '9ef3f1'
        put('back',0,1.42,-2.51,3.67,2.84,.18,'beab8a',0,'tile')
        put('ceiling',0,2.63,-1.33,3.88,.11,2.95,'655951')
        put('inside',0,.095,-1.3,3.9,.1,3,'937452',0,'tile')
        for side in (-1,1):
            put('wall',1.86*side,1.4,-1.26,.16,2.8,2.78,'8d7e63',0,'tile')
        for u in (-1.88,-.72):
            put('tube',0,2.53,u,2.1,.044,.071,'fff2c5',2.35)
            light(x,2.23,z-s*u,c,1.85)
        for k in range(3):
            h=.58+.41*k
            put('shelf',.24,h,-2.15,2.85,.048,.49,'332620')
            for n in range(23):
                a=-1.07+n*.119
                ht=rng.uniform(.12,.31)
                put('stock',a,h+.024+ht/2,-2.06,.087,ht,.1,rng.choice(['b73619','cd8d28','485448','67702a','ece2cc','6c170e']))
                put('neck',a,h+.036+ht,-2.06,.048,.039,.052,'dcc06c')
                if n%2:put('wrap',a,h+ht*.6,-2,.087,ht*.4,.014,'edd3b4')
        for n in range(5):
            put('price',-1.29+.63*n,2.05,-2.26,.59,.67,.084,'5b2814')
            placard(-1.29+.63*n,2.05,-2.2,.55,.65,menu(j+n))
        put('bar',-.44,.59,.025,2.51,.89,.61,'734633',0,'wood')
        put('bar-top',-.44,1.055,.02,2.66,.053,.71,'bda892')
        for k in range(12):
            put('trim',-1.63+k*.21,.618,.34,.012,.82,.022,'47302b')
        for n in range(4):
            a=-1.6+n*.8
            put('post',a,1.84,.12,.038,1.59,.049,'524839')
            put('rail',-.41,1.32+n*.32,.12,2.48,.023,.046,'a08a69')
        for n in range(7):
            a=-1.48+n*.24
            put('sauce',a,1.18,.245,.105,.21,.08,rng.choice(['ac1f14','e7bf8d','24543c']))
            put('cap',a,1.3,.245,.056,.035,.05,'cd4330')
        put('door',1.3,.75,.21,.87,1.2,.105,'453b38')
        for h in [1.36,2.38]:put('door-trim',1.27,h,.21,.93,.04,.105,'978979')
        for a in [.84,1.71]:put('door-trim',a,1.34,.21,.04,2.4,.105,'978979')
        placard(1.26,.88,.271,.39,.58,menu(j))
        if j%3!=1:
            for k in range(3):
                a=-1.26+k*.71
                put('seat',a,.68,.74,.38,.058,.34,'b92315',0,'painted')
                for side in (-1,1):
                    for sign in [-1,1]:
                        strip((a+.136*side,.68,.74+.11*sign),(a+.175*side,.15,.74+.15*sign),'962e20',.021)
                strip((a-.15,.31,.89),(a+.15,.31,.89),'c0432a',.014)
        light(x-.23,2.29,z-s*.54,c,2.7)
        if j in (6,4,10,17):
            # Ceiling-hung notice over one end of the counter.
            for a in [-1.63,-1.15]:
                strip((a,2.6,.71),(a,1.89,.71),'423c35',.006)
            placard(-1.39,1.66,.71,.49,.65,menu(j))
        if j==11:
            # The shutter is in front of the shop, with separate metal slats.
            put('roller door',0,1.37,.44,3.44,2.35,.075,'263f40')
            placard(0,1.36,.481,3.35,2.23,enamel('koi',1008))
            for k in range(27):
                put('raised edge',0,.25+k*.085,.486,3.39,.005,.01,'3c5353')
            for a in (-1.71,1.71):
                put('guide',a,1.38,.49,.055,2.38,.12,'414548')
        if j in (7,9,1):
            # Venues with shop windows, roller doors and a display stand.
            for k in range(4):
                put('dark-glass',-1.28+.836*k,1.49,.41,.804,2.18,.018,'19383b',.012,'glass')
                for m in range(13):
                    put('blinds',-1.28+.836*k,2.51-m*.082,.433,.797,.024,.021,'958b76')
                put('profile',-1.7+.836*k,1.38,.47,.052,2.35,.072,'343e42')
            placard(-.81,1.23,.48,1.47,.46,fascia(word,label,fg,bg,j))
            placard(.79,1.35,.48,.405,.585,notice(j))

    for k in [-1,1]:
        strip((1.77*k,2.67,.33),(1.77*k,2.25,1.17),'848078')
    if j in (1,4,6,7,8,12,14,17):
        for n in range(28):
            a=-1.82+.135*n
            fabric=['681818','204349','674f36','242e33'][j%4]
            col='a5956c' if j in (4,14) and n%2==0 else fabric
            ht=2.35+.025*sin(n*1.4)+.05*cos(j)-.12*sin(pi*n/28)
            t=1.07+.13*cos(j)
            def edge(b,h,q): return x+a+b,h,z-s*q
            quad(edge(0,2.68,.32),edge(.136,2.68,.32),edge(.136,ht,t),edge(0,ht,t),col,.02,'cloth')
            put('fringe',a+.067,ht-.072,t,.138,.15,.014,col,.015,'cloth')
            put('hem',a+.067,ht-.139,t+.006,.138,.014,.021,'907353',0,'cloth')
    if j in (2,4,6,12,17):
        for n,a in enumerate((-1.36,1.28) if j!=4 else (-1.38,-.87,1.31)):
            festive.lantern(box,rod,light,quad,x+a,1.94+.11*sin(n+j),z-s*1.24,.208+.029*(n%2))
        light(x-1,1.8,z-s*1.28,'ff3215',1.2)
    # Stackable market baskets with contrasting perforated rims.
    for k in range((1+j%3) if j in (2,4,7,8,14,17) else 0):
        a=1.45
        h=.29+.292*k
        paint=['c44026','327068','b88d38','29414a'][(j+k)%4]
        put('crate',a,h,.98,.56,.278,.5,paint,0,'painted')
        for y in (-.125,.11): put('lip',a,h+y,.98,.58,.035,.52,paint)
        for n in range(9):put('slot',a-.22+.055*n,h,1.231,.028,.14,.009,'292528')
    if j%2:
        for a in [1.5,-1.37]:
            put('mount',a,3.64,.55,.071,.49,1.28,'433a38')
            strip((a,3.49,1.12),(a,4.09,.41),'564c46')
    light(x,2.8,z-s*1.52,col,3.0)
    # Electrical conduit, junction boxes, heat-stained drain pipes.
    for n in range(3):
        a=-1.85+n*.081
        strip((a,.21,.43),(a,2.71,.43),'6c6960',.024)
        for h in (.33,1.34,2.11):
            put('pipe-clamp',a,h,.43,.077,.03,.084,'282729')
    put('fuse',-1.79,.91,.5,.24,.36,.186,'586563')
    for n in range(6):put('vent',-1.79,1.02-.024*n,.6,.15,.009,.013,'282529')
    for k in range(3):
        wire((x-1.81,2.56,z-s*.6),(x+.55,2.59,z-s*.64),.126+.09*k,.008)


def assemble():
    import tenements
    tenements.build(box,rod)
    import cab
    cab.build(box,rod,light,panel,quad)
    evening_bus()
    festive.gutter(box,rod,quad)
    for s in (-1,1):
        # Saturated soft shop spill across the adjacent building fronts.
        for a in range(-16,18,4):
            light(a+1.5,2.1,2.01*s,'ee3814' if s<0 else '03959a',.7)
    # Reflected street light under the damp decks of the elevated crossing.
    for a in (-1,1):
        box('viaduct',a*20,6.15,0,3.5,.37,26,'434b48')
        for z in [-5.1,5.1]:
            box('pier',a*20,2.95,z,.74,5.9,.79,'494b49')
            for i in range(7):
                box('chevron',a*18.95,1.05+i*.185,z,.048,.093,.7,'fdae37',.34)
        for i in range(34):
            z=-9+i*.56
            box('bridge-post',a*18.3,6.76,z,.055,.84,.059,'414548',0,'metal')
        for i in range(3):box('bridge-rail',a*18.3,6.51+i*.32,0,.089,.042,18,'534647',0,'metal')
        for z in [-6,-2,2,6]:
            box('fluorescent',a*18.23,6.03,z,.042,.067,3.51,'8fc4ef',1.85)
            light(a*17.87,5.83,z,'5aaae4',7.2)
    for x,z in [(12.8,2.41),(14.11,2.59),(16.42,2.64),(-5.3,2.59),(-4.63,2.58)]:
        box('rubber-base',x,.038,z,.43,.065,.4,'14121c')
        for n in range(15):
            w=.34-n*.019
            box('marker',x,.085+n*.042,z,w,.044,w,'e67c36' if n not in (7,8,9) else 'e7e3d2',.12,'painted')

    for s in (-1,1):
        for n,x in enumerate(range(-16,17,4)):
            index=([1,9,3,15,4,6,12,10,5] if s<0 else [16,13,7,0,11,8,14,2,17])[n]
            storefront(x,s,index)
            # Porcelain plaques and electrical switches on the piers.
            box('meter',x+1.9,1.52,s*4,.22,.36,.23,'527073',0,'metal')
            for v in (.03,.08):
                rod('feed',(x+1.86+v,1.53,s*4),(x+1.86+v,3.6,s*4),.012,'38362c')
            if n%2==0:
                d=x+1.24
                box('shade',d,1.31,3.05*s,.047,2.37,.047,'ded0ba',0,'metal')
                for step in (.21,.48,.75):box('band',d,step,3.05*s,.058,.15,.058,'a92918',0,'painted')
        for k in range(8):
            wire((-16+k*4,3.53,s*3.85),(-12+k*4,3.53,s*3.85),.16+k%3*.06,.018)
        for k in range(66):
            a=-19.5+.6*k
            box('kerb',a,.065,s*3.25,.593,.13,.22,rng.choice(['968584','89766b','8a8271','77787a']))
            box('paving',a,.072,s*3.91,.595,.142,1.09,'6a6262',0,'tile')
            if k%7==3:
                box('gutter',a,.003,s*3.01,.5,.016,.19,'11161c')
                for b in range(10):box('grate',a-.219+.048*b,.015,s*3.01,.021,.013,.17,'6b6661',0,'metal')
    # Crossing cables and uneven brackets at several heights break up the block silhouette.
    for i,x in enumerate([-14,-8,1.6,6.4,11,16,20]):
        for j in range(3):
            y=6.6+(i%3)*.9+j*.118
            wire((x,y,-4.32),(x+.41*i,y+.54,4.2),.66+.16*j,.014 if j else .026)
        if i in (1,3,5):
            wire((x,5.21,-4),(x+.2,5.2,4),.68,.01)
            a=x+.1
            box('pendant',a,4.53,0,.54,.14,.28,'27323a',0,'metal')
            box('diffuser',a,4.46,0,.49,.025,.221,'c8e5ed',3)
            light(a,4.29,0,'a6eeff',10)
    # Projecting signboards at irregular heights and distances. Paint both sides.
    for i,(x,s,y,h,w,k) in enumerate([
        (-13,1,4.5,2.35,1,0),(-11,-1,4.8,3.76,1.21,9),(-7.7,1,4.5,3.1,1.12,2),(-6,-1,4.4,2.45,1.62,11),
        (-2.9,1,5.8,3.6,1.1,4),(-.5,-1,5.11,3.63,.86,15),(1.33,1,5.63,3.54,1.01,7),
        (4.94,-1,3.52,2.70,.94,6),(4.19,1,3.47,2.74,.84,11),(7.53,-1,6.58,4.15,1.44,12),
        (8,1,6.81,4.94,1.37,2),(11.5,-1,3.99,2.89,.82,8),(11.27,1,4.5,2.4,.86,5),
        (13.35,-1,6.24,5.22,1.42,4),(15.4,1,6,4.99,.95,15),(17.61,-1,4.48,3.35,1.18,1)]):
        word,label,fg,bg,col=shops[k]
        if i==7:col='ff2e0b'
        if i==8:col='08d6bd'
        art=vertical(word,label,col,fg if i%2==0 else col,i)
        # Restrict contrast gradually behind the opponent.
        if i not in (7,8):
            fog=min(.68,.15+.026*abs(x))
            art=Image.blend(art,Image.new('RGB',art.size,'#0b2b36'),fog)
        z=s*(2.42+.22*sin(x))
        box('blade',x,y,z,.182,h,w,'261e22',0,'painted')
        for q in [-1,1]:
            panel((x+q*.094,y,z),w-.02,h-.021,(q,0,0),art)
            box('rim',x,y+h*q*.499,z,.195,.038,w+.02,'5d504a',0,'metal')
            box('tube',x,y,z+q*w*.49,.19,h-.045,.018,col,2.1)
            yy=y+h*q*.37
            rod('beam',(x,yy,s*4.4),(x,yy,z),.043,'282528')
            rod('guy',(x,yy,z),(x-.6,yy+.61,s*4.3),.021,'4e4f4b')
        light(x-.45,y,z,col,16.2 if i in (7,8) else 5.1)
        light(x+.57,y-.54,z,col,8.7 if i in (7,8) else 2.4)
    for x,s,y in [(6.37,1,3.08),(-3,-1,3.32),(15,-1,4.02)]:
        z=2.89*s
        box('med',x,y,z,.18,.84,.83,'182220')
        panel((x-.094,y,z),.826,.835,(-1,0,0),pharmacy())
        rod('support',(x,y,s*4.2),(x,y,z),.037,'28313a')
        light(x-.24,y,z,'19fc94',1.93)
    # A pair of circular tram-era light boxes.
    for x,y,z,word in [(7.6,3.12,-1.92,'押'),(-6.8,3.55,2.21,'茶')]:
        a=Image.new('L',(384,384))
        d=ImageDraw.Draw(a);d.ellipse((12,12,372,372),outline=245,width=10)
        d.ellipse((27,27,357,357),outline=235,width=4)
        art=glow(a,'ff3513',Image.new('RGB',a.size,'#10111c'))
        f=Image.new('RGB',a.size)
        letters(f,word,(78,76,233,225),'ffffff',tc,2)
        art=glow(f.getchannel(0),'ffbb36',art)
        panel((x,y,z),.87,.87,(-1,0,0),art)
        rod('support',(x,y+.43,z),(x,y+.43,math.copysign(4.3,z)),.026,'45493d')
        light(x-.4,y,z,'ff6727',3.5)
    # Narrow side alleys continue past the T junctions.
    for s in [-1,1]:
        for n in range(10):
            x=s*(20+n*2.68)
            z=2.2*(-1)**n
            art=vertical(shops[n][0],shops[n][1],shops[n][4],'ffb66c',n)
            box('small',x,4.2+n%3,z,.15,3,.85,'202729')
            panel((x-s*.078,4.2+n%3,z),.84,2.99,(-s,0,0),Image.blend(art,Image.new('RGB',art.size,'#1f5362'),.42))
        for n in range(9):
            light(s*(12+n*3.4),3.25,(-1)**n*2.29,['ff702d','11c8ee','ef1a58'][n%3],4.2)
        # Recessed sign on the far side of the crossing. Gaps reveal the next block.
        for k in range(3):
            box('soffit',s*28.2,4.42+k*.31,0,.23,.087,5.6,'75cadc',.56)
        for k in range(6):
            box('beacon',s*30.7,2.23,.9*k-2.25,.09,.13,.12,'ffd292',1.9)
        light(s*27.8,3.47,0,'18bae2',12.4)
        for z in (-1.75,1.85):
            box('post',s*19.2,1.46,z,.06,2.92,.069,'26434a',.17)
            for i in range(3):
                box('reflector',s*19.13,.43+i*.28,z,.01,.085,.057,'efa03d',1.24)
        # Guardrails line the curb, out of the play envelope.
        for x in [-10.8,-5.5,.83,6.37,12.5,15.38]:
            z=s*3.18
            for k in range(7):
                a=x+k*.337
                rod('fence',(a,.11,z),(a,.94 if k%3==0 else .859,z),.033 if k%3==0 else .012,'707673')
            for y in (.26,.805,.94):rod('rail',(x,y,z),(x+2.05,y,z),.024,'9a9485')
    for x in (-15,-7,3.2,13,22):
        light(x,2.65,0,'96d4e7',1.6)

# Convert the primitives into world-space faces. Each surface receives its own
# lightmap island. Signs and road use separate, higher-resolution maps.
mats=['concrete','metal','wood','glass','tile','painted','cloth']
geo=[]
occluders=[]
def face(c,u,v,color,g,m):
    geo.append((c,u,v,rgb(color),g,mats.index(m)))
def geometry():
    for name,c,size,color,g,m in boxes:
        if min(size)<=0:raise ValueError(name)
        start=len(geo)
        for a in range(3):
            b,d=(a+1)%3,(a+2)%3
            for side in (-1,1):
                p=list(c);p[a]+=side*size[a]*.5
                u=[0]*3;u[b]=size[b]
                v=[0]*3;v[d]=-side*size[d]
                face(p,u,v,color,g,m)
        occluders.append((*c,*size,start))
    for patch,corners in patches:
        vertices[len(geo)]=corners
        face(*patch)
    for name,a,b,r,color,g,m in rods:
        v=vadd(b,mul(a,-1))
        if mag(v)<1e-5:continue
        u=mul(unit(cross(v,(0,1,0) if abs(unit(v)[1])<.98 else (1,0,0))),r)
        w=mul(unit(cross(u,v)),r)
        center=mul(vadd(a,b),.5)
        for q,t in [(u,w),(w,mul(u,-1)),(mul(u,-1),mul(w,-1)),(mul(w,-1),u)]:
            face(vadd(center,mul(t,-1)),mul(q,2),v,color,g,m)

def pack(sizes,dim,pad):
    locations={}
    x=y=h=0
    for i,(w,d) in sorted(enumerate(sizes),key=lambda p:-p[1][1]):
        if x+w+2*pad>dim:x=0;y+=h;h=0
        if d+y+2*pad>dim:return
        locations[i]=(x+pad,y+pad,w,d)
        h=max(h,d+2*pad);x+=w+2*pad
    return [locations[i] for i in range(len(sizes))]

def export(i,items,dim,dh=None):
    verts=bytearray();tri=bytearray()
    for k,(c,u,v,(x,y,w,h)) in enumerate(items):
        for corner,(a,b) in enumerate([(0,0),(1,0),(1,1),(0,1)]):
            p=vertices[k][corner] if i==0 and k in vertices else vadd(vadd(c,mul(u,a-.5)),mul(v,b-.5))
            verts.extend(struct.pack('<5f',*p,(x+.5+(w-1)*a)/dim,(y+.5+(h-1)*b)/(dh or dim)))
        tri.extend(struct.pack('<6I',*(4*k+idx for idx in (0,2,1,0,3,2))))
    (here/f'city{i}.bin').write_bytes(struct.pack('<II',len(verts)//20,len(tri)//4)+verts+tri)
    print(i,len(items),'faces',flush=True)

def make():
    assemble();geometry()
    print('district',len(boxes),len(rods),len(lamps),len(panels),flush=True)
    dim=4096
    # A spectator can lean into both rows of shops. Budget by viewing distance
    # from the entire walkable lane, not just the table center. Avoid allocating
    # detailed islands to box faces which always point away from the lane.
    surface=[]
    for index,(c,u,v,color,g,m) in enumerate(geo):
        x,y,z=c
        distance=math.hypot(x,z,max(0,y-3))
        weight=min(1,5/max(1,distance))**1.6
        if 6.4<x<11.5 and y<1.9 and -3<z<-1:
            weight=1.76
        elif -1.9<x<7.9 and 2.85<abs(z)<7 and y<3.7:
            weight=1.70
        limit=1 if g>=1 else (8 if distance>20 else 320)
        if index<6*len(boxes):
            axis=(index//2)%3
            side=1 if index%2 else -1
            # Include the nearest interiors and both side alleys in the visibility volume.
            if side*(c[axis]-(0,1.4,0)[axis]) > (7,2.4,7)[axis]:
                limit=min(3,limit)
        surface.append((mag(u)*weight,mag(v)*weight,limit))
    scale=64
    while scale>1:
        sizes=[(max(1,min(cap,int(w*scale+.6))), max(1,min(cap,int(h*scale+.6))))
               for w,h,cap in surface]
        rect=pack(sizes,dim,2)
        if rect:break
        scale*=.96
    if not rect: raise RuntimeError('Geometry atlas did not fit')
    print('texels per meter',scale,flush=True)
    export(0,[(g[0],g[1],g[2],r) for g,r in zip(geo,rect)],dim)
    images={id(p[3]):p[3] for p in panels}
    scale=1
    while True:
        sizes=[(round(im.width*scale),round(im.height*scale)) for im in images.values()]
        loc=pack(sizes,dim,4)
        if loc:break
        scale*=.89
    atlas=Image.new('RGB',(dim,dim))
    byid=dict(zip(images,loc))
    for key,(x,y,w,h) in byid.items():
        im=images[key].resize((w,h),Image.Resampling.LANCZOS)
        atlas.paste(im,(x,y))
        for dx,dy,edge in [(-4,0,(0,0,1,h)),(w,0,(w-1,0,w,h)),(0,-4,(0,0,w,1)),(0,h,(0,h-1,w,h))]:
            atlas.paste(im.crop(edge).resize((4,h) if dx else (w,4)),(x+dx,y+dy))
    atlas.save(here/'atlas1.jpg',quality=93,subsampling=0)
    (work/'panels.rgb').write_bytes(atlas.tobytes())
    export(1,[(c,u,v,byid[id(im)]) for c,u,v,im in panels],dim)
    # Denser texels around the court, continuous UVs along the gutter.
    street=[-25,-9,-5.5,-2.5,2.5,5.5,9,25]
    bounds=[0,195,495,1148,2948,3601,3901,4096]
    export(2,[(((x+y)*.5,0,0),(y-x,0,0),(0,0,9),(a,0,b-a,2048)) for x,y,a,b in zip(street,street[1:],bounds,bounds[1:])],4096,2048)
    with (work/'blocks').open('w') as f:
        print(len(geo),len(boxes),len(panels),len(lamps),*bounds,file=f)
        for (c,u,v,color,g,m),r in zip(geo,rect): print(*c,*u,*v,*color,g,m,*r,file=f)
        for q in occluders:print(*q,file=f)
        for c,u,v,im in panels:print(*c,*u,*v,*byid[id(im)],file=f)
        for a,col,p in lamps: print(*a,*col,p,file=f)

if __name__=='__main__':
    if '--relight' not in sys.argv:make()
    if '--layout' not in sys.argv:
        # Decode the CC0 material maps once for the offline renderer.
        with (work/'scans.rgb').open('wb') as stream:
            for name in ('asphalt_02_diff','asphalt_02_nor_gl','asphalt_02_rough','damaged_plaster_diff'):
                with Image.open(here/'maps'/f'{name}_2k.jpg') as scan:
                    assert scan.size==(2048,2048)
                    stream.write(scan.convert('RGB').tobytes())
        subprocess.run(['clang++','-O3','-std=c++17',here/'bake.cpp','-o',work/'bake'],check=True)
        subprocess.run([work/'bake'],cwd=work,check=True)
        for i,h in [(0,4096),(2,2048)]:
            im=Image.frombytes('RGB',(4096,h),(work/f'bake{i}.rgb').read_bytes())
            im.save(here/f'atlas{i}.jpg',quality=93,subsampling=0)
        Image.frombytes('L',(4096,2048),(work/'film.mask').read_bytes()).save(here/'puddles.png')
