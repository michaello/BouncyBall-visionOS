"""Hong Kong tong lau, junctions and towers. Y is up, +X is down the street."""
from math import cos, pi, sin
from random import Random


# Exterior paint in sea air, three generations of replacement glazing.
PLASTER = ("796764", "806e62", "566e6c", "576976", "766168", "847566", "5a776e")
PANES = ("ffd395", "ffc479", "ffe3b5", "fff2c7", "96cfdf", "a2e5e4", "e78b75")
DARK = ("16202c", "132732", "1a303d", "242b3a", "1e2b39")
METAL = "65737a"
RUST = "814738"
IRON = "232c38"
SHADOW = "101823"


def tint(hex_color, factor):
    return ''.join(f'{min(255, round(int(hex_color[i:i+2], 16) * factor)):02x}' for i in (0, 2, 4))


def build(box, rod):
    """Emit only world-space geometry. Use independent random streams per building."""
    seq = 0

    def key(kind):
        nonlocal seq
        seq += 1
        return f'hk-{kind}-{seq}'

    def block(name, x, y, z, w, h, d, col, glow=0, mat='concrete'):
        box(key(name), x, y, z, w, h, d, col, glow, mat)

    def tube(name, a, b, r, col, glow=0, mat='metal'):
        rod(key(name), a, b, r, col, glow, mat)

    def cable(start, end, drop, radius, steps=8, col='14191f'):
        a = start
        for i in range(1, steps + 1):
            t = i / steps
            x, y, z = (u + (v - u) * t for u, v in zip(start, end))
            b = x, y - 4 * t * (1 - t) * drop, z
            tube('wire', a, b, radius, col)
            a = b

    def tenement(x, side, idx):
        rng = Random(73051 + 137 * idx + side)
        pick = rng.choice
        front = 4.42 + pick([0, .03, .12, .23, .42])
        floors = pick((5, 5, 6, 6, 7))
        pitch = pick((2.78, 2.93, 3.08))
        top = 3.60 + pitch * floors
        paint = PLASTER[(idx * 3 + side) % len(PLASTER)]
        trim = tint(paint, 1.24)
        frame = pick([IRON, METAL, '596868', '877c6f', '455355'])
        balcony = (idx + side) % 3 == 0
        opening = pick((1.38, 1.47, 1.58))
        hung = pick((False, False, True))

        # Local Z is distance out from the face, toward the road.
        def facade(k, u, y, z, w, h, d, color, glow=0, mat='concrete'):
            block(k, x + u, y, side * (front - z), w, h, d, color, glow, mat)

        def line(k, a, b, r, color):
            def world(p):
                return (x + p[0], p[1], side * (front - p[2]))
            tube(k, world(a), world(b), r, color)

        facade('walkup', 0, (3.6 + top) / 2, -3.85, 4, top - 3.6, 7.70, paint)
        facade('roof', 0, top, -3.74, 4, .26, 8.14, tint(paint, .81))
        facade('parapet', 0, top + .32, .04, 4, .48, .2, trim)
        facade('headroom', -.47, top + .97, -1.89, 2.46, 1.76, 2.28, tint(paint, .75))
        if idx % 2:
            facade('tank', .97, top + 1.82, -1.1, 1.22, 1.6, 1.55, '3c5c59', 0, 'metal')
            for dy in [1.14, 1.75, 2.49]:
                facade('hoop', .97, top + dy, -1.1, 1.27, .055, 1.61, METAL, 0, 'metal')
        line('antenna', (-.55, top + 1.4, -1), (-.55, top + 4, -1), .028, METAL)
        for dy in [3.4, 3.64, 3.95]:
            line('dipole', (-1, top + dy, -1), (-.1, top + dy, -1), .016, METAL)

        # Painted party walls, drainage stains, rain tracks below the roof edge.
        for u in [-1.93, 1.93]:
            facade('pier', u, (top + 3.6) / 2, .036, .14, top - 3.6, .13, trim)
        for _ in range(17):
            h = rng.uniform(.7, 4.1)
            facade('runoff', rng.uniform(-1.8, 1.8), top - h/2, .001 + rng.random()*.003,
                   rng.uniform(.026, .20), h, .009, tint(paint, rng.uniform(.49, .94)))
        for u, d, color in ((-1.825, .106, '514847'), (-1.68, .072, '728682'), (1.84, .051, RUST)):
            facade('stack', u, (top + 3.6)/2, .243, d, top - 3.6, d, color, 0, 'metal')
            for j in range(floors):
                facade('union', u, 4.4 + pitch*j, .243, d+.033, .11, d+.033, IRON, 0, 'metal')

        def condenser(u, y, z, detailed):
            # Steel supports, rain lip, fan opening, four blades and grille.
            body = pick(['9b9b89', 'adaba1', '778489', 'b6b3a2'])
            facade('compressor', u, y, z, .83, .505, .414, body, 0, 'metal')
            facade('drip', u, y+.27, z, .87, .037, .46, tint(body, .76), 0, 'metal')
            facade('intake', u-.13, y, z+.218, .421, .417, .022, IRON, 0, 'metal')
            facade('badge', u+.26, y+.122, z+.219, .204, .055, .034, '315a71', 0, 'painted')
            for delta in [-.28, .28]:
                facade('shoe', u+delta, y-.272, z-.11, .047, .044, .69, RUST, 0, 'metal')
                line('brace', (u+delta, y-.48, z-.30), (u+delta, y-.27, z+.19), .017, IRON)
            if detailed:
                def rim(a, radius):
                    return u-.13+radius*cos(a), y+radius*sin(a), z+.247
                for j in range(12):
                    a = pi*j/6
                    line('fan', rim(a, .195), rim(a+pi/6, .195), .013, METAL)
                    if j % 3 == 0:
                        line('vane', rim(a+.7, .032), rim(a, .154), .035, '4a5253')
                for j in range(-3, 4):
                    facade('grill', u-.13, y+.047*j, z+.292, .407, .009, .009, '808683', 0, 'metal')
                facade('fanHub', u-.13, y, z+.30, .067, .067, .018, body, 0, 'metal')
            line('coolant', (u+.40, y, z), (u+.53, y-.17, .13), .021, IRON)

        def window(u, y, j):
            lit = rng.random() < (.52 if j < 3 else .36)
            color = pick(PANES) if lit else pick(DARK)
            level = rng.uniform(.36, .91) if lit else .023
            w, h = opening, (1.51 if hung else 1.67)
            facade('reveal', u, y, .035, w+.17, h+.16, .135, tint(paint, .52))
            facade('frame', u, y, .108, w+.10, h+.096, .064, frame, 0, 'metal')
            facade('glass', u, y, .147, w, h, .018, color, level, 'glass')
            if lit and j < 4:
                # Shades partially drawn, lit opening remains visible below.
                shade = rng.uniform(.15, .75)
                facade('shade', u, y+h/2-shade/2, .161, w, shade, .009,
                       tint(color, .69), level*.49, 'cloth')
                if rng.random() < .64:
                    draw = w*rng.uniform(.12, .54)
                    edge = u + (draw-w)/2
                    facade('drape', edge, y, .171, draw, h, .009, tint(color, .56), level*.26, 'cloth')
                    for k in range(3):
                        facade('fold', edge+draw*(k-1)*.32, y, .18, .021, h, .011, tint(color, .47), level*.13, 'cloth')
            elif j < 2:
                facade('reflection', u-.31*w, y+.25, .167, .17*w, .62, .007,
                       pick(('518396', 'a14c65', '465568')), .12, 'glass')
            for pos in ((0,) if hung else (-.19, .19)):
                facade('mullion', u+pos*w, y, .206, .039, h+.054, .062, frame, 0, 'metal')
            facade('transom', u, y+(.04 if hung else .46), .215, w+.055, .042, .06, frame, 0, 'metal')
            facade('sill', u, y-h/2-.09, .148, w+.18, .089, .36, trim)
            for k in range(4 if j < 3 else 1):
                length = rng.uniform(.22, .49)
                facade('leak', u+rng.uniform(-.68, .68), y-h/2-.09-length/2, .01+rng.random()*.003,
                       rng.uniform(.015,.14), length, .013, tint(paint, rng.uniform(.52, .81)))
            if j < 2 and rng.random() < .36:
                for k in range(6):
                    facade('guard', u+(k-2.5)*w/6, y-.32, .30, .022, .99, .022, IRON, 0, 'metal')
                for dy in [-.77, .15]:
                    facade('grate', u, y+dy, .3, w+.05, .023, .027, METAL, 0, 'metal')

        for j in range(floors):
            base = 3.6 + j*pitch
            facade('belt', 0, base+.09, .102, 4, .18, .25, trim)
            facade('under', 0, base+.038, .158, 4, .063, .19, tint(paint, .61))
            for u in (-.84, .84):
                window(u, base+1.61, j)
            if balcony:
                facade('slab', 0, base+.128, .48, 3.80, .18, 1.04, tint(paint,.9))
                for dy in [.31, .82, 1.10]:
                    facade('rail', 0, base+dy, .96, 3.71, .035, .04, METAL, 0, 'metal')
                    for u in [-1.84, 1.84]:
                        facade('return', u, base+dy, .60, .04, .035, .72, IRON, 0, 'metal')
                for k in range(13):
                    facade('post', (k-6)*.305, base+.65, .956, .023, .94, .03, IRON, 0, 'metal')
                if rng.random()<.61:
                    for k in range(3):
                        length=rng.uniform(.38,.86)
                        facade('laundry', k*.51-.69, base+1.12-length/2, .993, .43, length, .038,
                               pick(('8e4154','537281','cfb48d','818e8a')), 0, 'cloth')
            if j < 2 or rng.random()<.49:
                condenser(pick([-.89, .82]), base+.57, .56 if balcony else .386, j<2)
            if j < 3:
                facade('meter', .024, base+1.84, .23, .168, .284, .131, IRON, 0, 'metal')
                line('conduit', (.024,base+1.78,.23),(.024,base+.28,.23),.016,METAL)
                line('conduit', (.024,base+.28,.23),(-1.68,base+.28,.23),.016,METAL)
                line('valve', (-1.82,base+.35,.25),(-1.82,base+.47,.52),.024,RUST)
        for dy in (0, .105, .173):
            c = side * (front-1.1)
            cable((x-2, 4.66+dy, c), (x+2, 4.59+dy, c), .33+dy, .014, 5)
        return top

    for side in (-1, 1):
        for idx in range(9):
            tenement(-16 + 4*idx, side, idx)

    # Junctions beyond the court. Local +u spans the road, +v runs into the distance.
    def junction(direction):
        rng = Random(10031 + 81 * direction)
        pick = rng.choice

        def street(name, u, y, v, width, height, depth, col, glow=0, mat='concrete'):
            block(name, v*direction, y, u*direction, depth, height, width, col, glow, mat)

        def line(name, a, b, radius, color, glow=0):
            def pt(p):
                return (p[2]*direction, p[1], p[0]*direction)
            tube(name, pt(a), pt(b), radius, color, glow)

        # A cooler, offset gap through each junction. The first row ends either
        # side of that gap, so towers beyond are actually visible at eye level.
        def tower(u, facade, width, depth, floors, columns, style, cap):
            height = 3.8 + 2.84*floors
            base = pick(('344c5a', '344855', '435962', '5a5058', '4c6362'))
            if style == 'near':
                base = pick(('475b5f', '624b50', '514853', '67686a'))
            cy = facade + depth/2
            street('tower', u, height/2, cy, width, height, depth, base)
            street('coping', u, height+.18, cy, width+.42, .36, depth+.47, tint(base, 1.25))
            street('plant', u-.12*width, height+1.34, cy-.89, width*.54, 2.32, depth*.52, tint(base, .76))
            if cap:
                apex = height+4.08
                street('lift', u+.21*width, height+2.04, cy, width*.35, 4.08, depth*.86, base)
                street('crown', u+.21*width, apex-.26, cy, width*.35+.14,.13,depth*.86+.14,cap,1.01,'glass')
                line('mast', (u,apex-1,cy), (u,apex+3.4,cy), .065, METAL)
                street('beacon', u, apex+3.5, cy, .21, .22, .21, 'ff342c', 2, 'glass')
            for side in (-1,1):
                street('fin', u+side*(width*.5-.21), height*.5, facade-.17,
                       .43, height, .56, tint(base, .68))
            step = width/columns
            for floor in range(floors):
                y = 5.24 + floor*2.84
                if style != 'far' or floor%3 == 0:
                    street('stringcourse',u,y-1.27,facade-.09,width-.07,.19,.46,tint(base,1.13))
                for i in range(columns):
                    xx = u + step*(i+.5-columns*.5)
                    lit = rng.random() < (.43 if style!='far' else .29)
                    if style=='far' and not lit:
                        continue
                    # Keep dim contrast along the return path of the ball.
                    contrast = .23 if abs(xx/facade)<.076 and (y-1.5)/facade<.073 else 1
                    tone = pick(PANES) if lit else pick(DARK)
                    power = rng.uniform(.29,.87)*contrast if lit else .015
                    h = 1.42 if style == 'near' else 1.11
                    w = step*pick((.52, .66, .74))
                    street('flat',xx,y,facade-.033,w,h,.079,tone,power,'glass')
                    if style=='near':
                        street('crossbar',xx,y+.28,facade-.092,w,.054,.06,IRON,0,'metal')
                        street('upright',xx-.17*w,y,facade-.089,.055,h,.07,IRON,0,'metal')
                        if rng.random()<.39:
                            street('cooler',xx+.21*w,y-.81,facade-.26,.76,.43,.53,'88877b',0,'metal')
                            street('louvre',xx+.21*w,y-.81,facade-.54,.52,.28,.043,IRON,0,'metal')
                if style!='far' and abs(u)>1:
                    # A second row down the exposed return face.
                    edge = u - (1 if u>0 else -1)*(width/2+.022)
                    for j in range(3):
                        lit = rng.random()<.29
                        street('wing',edge,y,facade+depth*(.21+.26*j),.068,1.14,1.48,
                               pick(PANES) if lit else pick(DARK), .42 if lit else 0, 'glass')
            if style=='near':
                for i in range(columns//2):
                    sw = 2*width/columns
                    xc = u-width*.5+sw*(i+.5)
                    col = pick(['ef2049','22bea7','f19848','224965'])
                    street('kiosk', xc,1.65,facade-.15,sw-.3,3.3,.34,SHADOW)
                    for j in range(9):
                        street('roller',xc,.37+.263*j,facade-.331,sw-.35,.222,.064,'34404c',0,'metal')
                    street('frieze',xc,3.18,facade-.49,sw-.17,.61,.96,tint(col,.45),0,'painted')
                    street('trim',xc,2.93,facade-1,sw-.15,.06,.073,col,1.26,'glass')
                    for j in range(4):
                        street('blade',xc+(j-1.5)*sw/5,3.23,facade-.981,sw*.17,.23,.083,
                               'f6c17f', .58 if j%2 else .87,'glass')
                for side in (-1,1):
                    xx=u+side*(width/2-.33)
                    street('flue',xx,height*.45,facade-.58,.14,height*.9,.22,RUST,0,'metal')

        # Wet cross street, raised pavements and the continuation down a back alley.
        street('continuation',0,-.08,52.5,52,.16,55,'25333f',0,'tile')
        for side in [-1,1]:
            street('crossing',side*12.18,-.086,21.52,16.3,.17,6.96,'1b2e3a',0,'tile')
            street('pavement',side*10.6,.087,25.2,15.8,.172,2.65,'43454d')
            street('kerb',side*10.6,.133,23.91,15.8,.15,.18,'736b6b')
            for j in range(15):
                street('mark',side*(2.02+j*.43),.004,22.6,.193,.006,1.42,'ae8f4c',0,'painted')
            tower(side*8.08, 25.42+.73*(side>0), 10.64, 8.9, 4 if side<0 else 6, 6, 'near', None)
            tower(side*17.82,26.39,8.81,7.2,6,4,'near',None)
            tower(side*8.34,35.79+side*1.02,11.34,7.43,9 if side>0 else 12,5,'mid',None)
            tower(side*15.7,44.87,11.96,9.2,13,6,'mid','ca6573')
            tower(side*6.93,46.96,10.42,7.9,9,5,'mid',None)
            tower(side*10.65,57.81,15.2,9.71,18 if side<0 else 22,8,'far','7dcecf')
            tower(side*21.92,67.83,14.3,11.06,20,7,'far',None)
            for i in range(5):
                street('alleyLamp',side*2.45,3.12,26.5+i*5.7,.61,.083,.43,
                       '59dbdd' if side<0 else 'ffb77b',.65,'glass')
        tower(-.32,68.1,15.3,10.1,15 if direction>0 else 18,8,'far','ffa17d')
        # A quieter structure between two bright storefronts catches the sightline.
        street('arcade',0,2.11,39.85,6.03,4.22,3.1,'243945')
        street('archway',0,1.67,38.27,4.61,3.33,.165,SHADOW)
        for u in [-2.49,2.49]:
            street('bollard',u,.49,24.22,.18,.98,.18,IRON,0,'metal')
            street('reflector',u,.81,24.22,.19,.145,.194,'ffc97d',.35,'painted')
            for y in (1.1,1.8,2.5):
                street('portal',u,y,38.13,.09,.47,.11,'748989',.19,'metal')
        # Taxi rank signals, produce stands and weather covers.
        for side in (-1,1):
            post = side * 3.16
            street('signalPole',post,2.66,24.10,.126,5.32,.126,IRON,0,'metal')
            street('signalHead',post,3.18,23.96,.44,1.13,.33,SHADOW,0,'metal')
            for i,col in enumerate(['54e391','ffa33e','fe283f']):
                active = i==(0 if side>0 else 2)
                street('bulb',post,2.86+i*.33,23.762,.219,.23,.069,col if active else '353030',2 if active else 0,'glass')
                street('visor',post,3+i*.33,23.716,.36,.035,.29,IRON,0,'metal')
            line('arm',(post,4.55,24.1),(side*2.56,5.3,24.1),.049,IRON)
            line('arm',(post,5.3,24.1),(side*1.43,5.3,24.1),.053,IRON)
            street('lamp',side*1.6,5.24,24.1,.76,.128,.37,'ffd79f',1.61,'glass')
            u = side * (4.88 if side<0 else 6.16)
            paint = '813332' if side<0 else '326968'
            street('handcart',u,.72,24.71,2.54,.75,.88,paint,0,'painted')
            for dx in [-1.17,1.17]:
                street('strut',u+dx,1.72,24.73,.047,1.63,.05,METAL,0,'metal')
                street('wheel',u+dx,.336,24.48,.29,.34,.28,IRON)
            for i in range(14):
                xx = u + .201*(i-6.5)
                canopy = paint if i%2 else 'c5a57f'
                street('canopy',xx,2.46,24.73,.202,.15,1.46,canopy,0,'cloth')
                street('fringe',xx,2.317,24.04,.193,.18,.075,canopy,0,'cloth')
            street('worklight',u,2.31,24.44,2.05,.047,.043,'ffe1a3',2.14,'glass')
            for i in range(4):
                xx=u+(i-1.5)*.60
                street('crate',xx,1.18,24.59,.574,.18,.76,'806046',0,'wood')
                color=pick(['b23c32','c97b32','b34329','697945'])
                for j in range(8):
                    street('fruit',xx+(j%4-1.5)*.132,1.299+rng.random()*.044,24.4+.154*(j//4),
                           .12,.144,.13,tint(color,rng.uniform(.76,1.21)),0,'painted')
        for j in range(3):
            cable((direction*24.1,5.14+.06*j,-3.16),(direction*24.1,5.14+.06*j,3.16),
                  .36+.145*j,.021,10)

    for direction in [-1,1]:
        junction(direction)
        for distance in (5.93, 13.86, 17.72):
            for j in range(3):
                cable((direction*distance, 7.75+j*.16, -4.86),
                      (direction*(distance-.75), 7.28+j*.12, 4.86), 1.27+j*.28, .018, 12)
