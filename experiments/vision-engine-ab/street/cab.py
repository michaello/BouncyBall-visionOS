"""A parked red urban taxi. Body coordinates are metres, front along positive X."""
from math import cos, pi, sin, sqrt
from PIL import Image, ImageDraw, ImageFont


def build(box, rod, light, panel):
    red, shade, black = 'cc1723', '7c1121', '12141b'
    chrome, silver, glass = 'ced5da', 'bfc8cf', '152733'

    def at(x, y, z):
        return 9 + x, y, -2 + z

    def part(k, x, y, z, w, h, d, col, glow=0, mat='metal'):
        box('cab-'+k, *at(x,y,z), w,h,d, col,glow,mat)

    def strip(k, a, b, r, col, glow=0, mat='metal'):
        rod('cab-'+k, at(*a), at(*b), r, col, glow, mat)

    def plaque(text, w, h, ink, base, font='Arial Narrow Bold'):
        im = Image.new('RGB', (w,h), '#'+base)
        draw = ImageDraw.Draw(im)
        f = ImageFont.truetype('/System/Library/Fonts/Supplemental/'+font+'.ttf', round(h*.84))
        draw.text((w/2,h/2),text,font=f,anchor='mm',fill='#'+ink)
        draw.rounded_rectangle((2,2,w-3,h-3),radius=7,width=3,outline='#'+ink)
        return im

    # Lower panels stop short of the wheel wells. The separate bumpers wrap
    # around both flanks, with rubber overriders and a narrow brightwork line.
    part('floor',0,.301,0,4.35,.128,1.233,black)
    part('sill',0,.454,0,2.048,.438,1.678,shade)
    part('body',0,.76,0,4.436,.271,1.697,red)
    part('waist',0,.907,0,4.216,.087,1.642,'e52329')
    part('boot',-1.814,.962,0,.732,.079,1.607,red)
    part('lip',-2.181,.981,0,.066,.051,1.576,'e8313c')
    part('bonnet',1.697,.923,0,.87,.068,1.59,red)
    for s in (-1,1):
        part('valance',1.954*s,.475,0,.476,.398,1.638,shade)
        part('bumper',s*2.085,.43,0,.412,.197,1.698,red)
        part('rubber',s*2.115,.477,0,.363,.071,1.725,black)
        part('bumper-trim',s*2.166,.516,0,.273,.019,1.726,chrome)
        part('plate-holder',s*2.218,.644,0,.052,.171,.502,black)
        part('door',0,.575,s*.843,2.061,.581,.031,red)
        part('skirt',0,.296,s*.851,2.054,.047,.033,shade)
        part('rub-strip',0,.509,s*.865,2.052,.041,.018,black)
        part('belt-trim',-.072,.938,s*.826,2.88,.025,.028,chrome)
        for x in (-.999,-.066,.976):
            part('shutline',x,.585,s*.861,.011,.572,.007,shade)
        for x in (-.849,.108):
            part('handle',x,.793,s*.874,.159,.034,.024,black)
            part('pull',x,.806,s*.895,.137,.019,.013,chrome)
        # Segmented circular tire, machined rim, hub and steel wheel spokes.
        for x in (-1.377,1.377):
            hub=.31
            for i in range(20):
                yy=(i-9.5)*.031
                chord=2*sqrt(.31**2-yy**2)
                part('tread',x,hub+yy,s*.745,chord,.031,.196,'111217',0,'painted')
            def point(t,r,z):
                return (x+r*cos(t),hub+r*sin(t),s*z)
            for i in range(20):
                a=i*pi/10
                b=a+pi/10
                strip('rim',point(a,.194,.852),point(b,.194,.852),.012,chrome)
                if i%2==0:
                    strip('spoke',point(a,.05,.851),point(a+.14,.182,.851),.022,'8b959b')
                if i<10:
                    strip('arch',point(a,.331,.846),point(b,.331,.846),.025,red)
                    strip('arch-lip',point(a,.327,.875),point(b,.327,.875),.009,shade)
            part('hub',x,hub,s*.861,.119,.125,.044,chrome)
            part('medallion',x,hub,s*.889,.063,.068,.019,'252d31')
        # Full-width dark tail panel with wraparound lenses and index strips.
        part('lens-housing',-2.224,.752,s*.58,.045,.228,.489,black)
        part('brake',-2.253,.748,s*.594,.023,.13,.389,'fb1224',2.55,'glass')
        part('stop-core',-2.269,.777,s*.598,.013,.029,.341,'ff5341',4,'glass')
        part('turn',-2.257,.835,s*.62,.022,.034,.334,'ff8634',.58,'glass')
        part('reverse',-2.263,.748,s*.392,.025,.111,.082,'c1b5a6',.21,'glass')
        part('corner',-2.147,.743,s*.854,.174,.147,.027,'e41a22',1.22,'glass')
        part('reflector',-2.294,.389,s*.65,.009,.037,.182,'b9221c',.56,'glass')
        light(*at(-2.443,.705,s*.62),'ff1021',.64)
        part('lamp',2.226,.748,s*.57,.072,.149,.437,'ffedbf',1.35,'glass')
        part('indicator',2.179,.743,s*.79,.105,.152,.101,'ec8733',.47,'glass')
        light(*at(2.68,.49,s*.59),'ffe3b3',.65)
    part('grille',2.228,.776,0,.044,.212,.692,black)
    for y in [.7,.75,.8,.85]:
        part('slat',2.256,y,0,.016,.012,.66,chrome)
    part('rear-trim',-2.236,.893,0,.019,.023,1.611,chrome)
    part('badge',-2.242,.815,0,.027,.05,.101,chrome)
    panel(at(-2.247,.644,0),.464,.12,(-1,0,0),plaque('HK  6281',464,120,'161418','f7ba24'))
    # Raked windscreen and rear glass, narrowed toward the silver rain gutter.
    for i in range(20):
        t=(i+.5)/20
        left,right=-1.455+.617*t,1.281-.62*t
        part('glazing',(left+right)/2,.957+.544*t,0,right-left,.028,1.544-.206*t,
             ('29424e' if i in (10,11,17) else glass),.052,'glass')
    for s in [-1,1]:
        for x,top in [(-1.457,-.846),(-1.316,-.757),(1.277,.655)]:
            strip('pillar',(x,.96,.783*s),(top,1.49,.679*s),.048,silver)
        strip('b-post',(-.06,.96,.777*s),(-.06,1.491,.679*s),.042,black)
        strip('quarter',(-1.039,.96,.777*s),(-.834,1.411,.691*s),.022,black)
        strip('mirror-stem',(1.02,1.019,.781*s),(.989,1.066,.939*s),.025,black)
        part('mirror',.978,1.081,.93*s,.124,.096,.171,red)
        part('mirror-glass',.909,1.081,.93*s,.015,.076,.127,'798b9a',0,'glass')
        strip('gutter',(-.855,1.491,.683*s),(.671,1.491,.683*s),.022,chrome)
    for i in range(6):
        t=.13+.109*i
        part('heater',-1.464+.617*t,.955+.544*t,0,.014,.006,1.39-.206*t,'664037')
    part('third-brake',-1.39,1.022,0,.052,.035,.341,'ec291f',2.3,'glass')
    part('roof',-.087,1.513,0,1.555,.072,1.382,silver)
    part('roof-crown',-.088,1.554,0,1.419,.051,1.281,'d5dbdf')
    strip('antenna',(-.732,1.56,.33),(-.868,1.922,.33),.006,black)
    part('roof-mount',.127,1.601,0,.289,.052,.569,black)
    part('top-light',.127,1.694,0,.208,.145,.521,'ffe8b8',1.26,'glass')
    part('cap',.127,1.771,0,.165,.021,.471,'fff5da',1,'glass')
    sign=plaque('T A X I',502,139,'ae1821','ffe9c1','Arial Black')
    for s in [-1,1]:
        panel(at(.127+s*.109,1.695,0),.506,.138,(s,0,0),sign)
    # Municipal door lettering sits between the handle and protective rub strip.
    decal=Image.new('RGB',(352,191),'#b91723')
    draw=ImageDraw.Draw(decal)
    tc=ImageFont.truetype('/System/Library/Fonts/STHeiti Medium.ttc',106)
    en=ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial Black.ttf',69)
    draw.text((176,57),'的 士',font=tc,anchor='mm',fill='#fff5da')
    draw.text((176,151),'T A X I',font=en,anchor='mm',fill='#fff5da')
    for s in (-1,1):
        panel(at(.53,.693,s*.863),.352,.191,(0,0,s),decal)
