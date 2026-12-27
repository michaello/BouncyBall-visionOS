"""Hong Kong 1980s sedan taxi, parked. Local metres: +X front, +Y up, +Z across.

The lower body, decks, greenhouse and bumpers are curved lofts built with the
free four-corner quad callback. Boxes are only small fittings and shadow cores.
"""
from math import cos, sin, pi
from random import Random
from PIL import Image, ImageDraw, ImageFont


FONT_NARROW = '/System/Library/Fonts/Supplemental/Arial Narrow Bold.ttf'
FONT_BOLD = '/System/Library/Fonts/Supplemental/Arial Bold.ttf'
FONT_BLACK = '/System/Library/Fonts/Supplemental/Arial Black.ttf'


def _font(paths, size):
    for p in paths:
        try:
            return ImageFont.truetype(p, size)
        except Exception:
            pass
    try:
        return ImageFont.load_default(size=size)
    except Exception:
        return ImageFont.load_default()


def _gradient(w, h, c0, c1):
    im = Image.new('RGB', (w, h))
    px = im.load()
    for y in range(h):
        t = y / max(1, h - 1)
        col = tuple(round(c0[k] + (c1[k] - c0[k]) * t) for k in range(3))
        for x in range(w):
            px[x, y] = col
    return im


def plate_art():
    w, h = 448, 112
    im = _gradient(w, h, (214, 174, 58), (180, 136, 39))
    d = ImageDraw.Draw(im)
    rng = Random(1983)
    for _ in range(950):
        x = rng.randrange(w)
        y = rng.randrange(h)
        ln = rng.randrange(1, 4)
        c = rng.choice([(158, 118, 33), (229, 194, 90), (126, 95, 30), (198, 157, 45)])
        d.line((x, y, min(w - 1, x + ln), y), fill=c, width=1)
    d.rounded_rectangle((5, 5, w - 6, h - 6), radius=9, outline=(16, 15, 18), width=5)
    text = 'HK 6281'
    size = 86
    paths = [FONT_NARROW, FONT_BOLD]
    f = _font(paths, size)
    while d.textlength(text, font=f) > w - 68 and size > 24:
        size -= 4
        f = _font(paths, size)
    d.text((w / 2 + 2, h / 2 - 2), text, font=f, anchor='mm', fill=(22, 20, 23))
    for x in (30, w - 30):
        d.ellipse((x - 5, 7, x + 5, 17), fill=(78, 70, 54))
        d.line((x - 3, 14, x + 3, 10), fill=(150, 142, 112), width=1)
    ov = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    od = ImageDraw.Draw(ov)
    for y in range(h):
        a = int(max(0.0, (y - h * .52) / (h * .48)) ** 1.6 * 92)
        od.line((0, y, w, y), fill=(28, 22, 18, a))
    for _ in range(80):
        x = rng.randrange(w)
        y = rng.randrange(int(h * .52), h)
        r = rng.randrange(1, 5)
        od.ellipse((x - r, y - r, x + r, y + r), fill=(24, 20, 16, rng.randrange(20, 72)))
    for _ in range(9):
        x = rng.randrange(w)
        y = rng.randrange(20, h - 10)
        od.line((x, y, x + rng.randrange(-24, 25), y + rng.randrange(-14, 15)),
                fill=(238, 224, 176, rng.randrange(18, 52)), width=1)
    return Image.alpha_composite(im.convert('RGBA'), ov).convert('RGB')


def sign_art(seed):
    w, h = 480, 120
    im = _gradient(w, h, (250, 238, 208), (226, 205, 164))
    d = ImageDraw.Draw(im)
    rng = Random(seed)
    d.rounded_rectangle((6, 6, w - 7, h - 7), radius=12, outline=(168, 26, 28), width=5)
    d.rounded_rectangle((15, 15, w - 16, h - 16), radius=8, outline=(150, 24, 26), width=2)
    size = 86
    paths = [FONT_BLACK, FONT_NARROW]
    f = _font(paths, size)
    track = 12
    def span():
        return sum(d.textlength(ch, font=f) for ch in 'TAXI') + track * 3
    while span() > w - 118 and size > 30:
        size -= 4
        f = _font(paths, size)
    total = span()
    x = (w - total) / 2
    y = h / 2 - 2
    for ch in 'TAXI':
        d.text((x + 2, y + 3), ch, font=f, anchor='lm', fill=(250, 216, 178))
        d.text((x, y), ch, font=f, anchor='lm', fill=(170, 24, 28))
        x += d.textlength(ch, font=f) + track
    for cx in (40, w - 41):
        d.polygon([(cx, y - 9), (cx + 9, y), (cx, y + 9), (cx - 9, y)], fill=(170, 24, 28))
    ov = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    od = ImageDraw.Draw(ov)
    for yy in range(h):
        a = int(max(0.0, (yy - h * .6) / (h * .4)) ** 1.5 * 66)
        od.line((0, yy, w, yy), fill=(60, 44, 30, a))
    for _ in range(60):
        x0 = rng.randrange(w)
        y0 = rng.randrange(10, h - 10)
        r = rng.randrange(1, 4)
        od.ellipse((x0 - r, y0 - r, x0 + r, y0 + r), fill=(90, 66, 42, rng.randrange(18, 56)))
    for _ in range(7):
        x0 = rng.randrange(w)
        od.line((x0, 0, x0, h), fill=(70, 52, 36, rng.randrange(6, 20)), width=rng.randrange(1, 3))
    return Image.alpha_composite(im.convert('RGBA'), ov).convert('RGB')


def build(box, rod, light, panel, quad):
    OX, OY, OZ = 9.0, 0.0, -2.0
    red = 'ba1720'
    red_low = '931019'
    red_hi = 'c82028'
    red_deep = '7d0d15'
    chrome = 'c3ccd1'
    chrome_dim = '98a2a9'
    black = '0e1014'
    glass = '142934'

    seq = 0
    def nm(tag):
        nonlocal seq
        seq += 1
        return 'cab-%s-%d' % (tag, seq)

    def W(p):
        return (OX + p[0], OY + p[1], OZ + p[2])

    def bx(tag, x, y, z, w, h, d, col, glow=0, mat='metal'):
        box(nm(tag), OX + x, OY + y, OZ + z, w, h, d, col, glow, mat)

    def rd(tag, a, b, r, col, glow=0, mat='metal'):
        rod(nm(tag), W(a), W(b), r, col, glow, mat)

    def pn(tag, c, w, h, direction, art):
        panel(W(c), w, h, direction, art)

    def sub(a, b):
        return (a[0] - b[0], a[1] - b[1], a[2] - b[2])

    def cross(a, b):
        return (a[1] * b[2] - a[2] * b[1],
                a[2] * b[0] - a[0] * b[2],
                a[0] * b[1] - a[1] * b[0])

    def dot(a, b):
        return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

    def qo(a, b, c, d, col, ref, glow=0, mat='metal'):
        # cross(b-a, d-a) must point along the outward reference
        n = cross(sub(b, a), sub(d, a))
        if dot(n, ref) < 0:
            a, b, c, d = a, d, c, b
        quad(W(a), W(b), W(c), W(d), col, glow, mat)

    def off(p, dx, dy, dz):
        return (p[0] + dx, p[1] + dy, p[2] + dz)

    # shapes
    YK = [(-2.32, .878), (-2.24, .932), (-2.12, .958), (-1.90, .972),
          (-1.55, .982), (-1.32, .982), (-1.26, .965), (-1.05, .958),
          (.92, .958), (1.04, .950), (1.18, .942), (1.45, .925),
          (1.78, .900), (2.05, .874), (2.22, .852), (2.32, .822)]

    def ytop(x):
        if x <= YK[0][0]:
            return YK[0][1]
        if x >= YK[-1][0]:
            return YK[-1][1]
        for (x0, y0), (x1, y1) in zip(YK, YK[1:]):
            if x <= x1:
                t = (x - x0) / (x1 - x0)
                t = t * t * (3 - 2 * t)
                return y0 + (y1 - y0) * t
        return YK[-1][1]

    def hw(x):
        return .862 - .048 * (abs(x) / 2.32) ** 6

    def ybase(x):
        t = max(0.0, (abs(x) - 1.72) / .60)
        return .295 + .085 * t * t

    def zsh(x):
        return hw(x) * .90

    def crown(x):
        return .026 if (x < -1.27 or x > 1.11) else 0.0

    def deckp(x, z, lift=0.0):
        zs = zsh(x)
        q = max(0.0, 1.0 - (z / zs) ** 2)
        return (x, ytop(x) + crown(x) * q + lift, z)

    def rx(z):
        return -2.304 - .012 * max(0.0, 1.0 - (z / .86) ** 2)

    def fx(z):
        return 2.304 + .012 * max(0.0, 1.0 - (z / .86) ** 2)

    def rear_top(z):
        zs = zsh(-2.31)
        q = max(0.0, 1.0 - (z / zs) ** 2)
        return ytop(-2.31) + .026 * q + .002

    def front_top(z):
        zs = zsh(2.31)
        q = max(0.0, 1.0 - (z / zs) ** 2)
        return ytop(2.31) + .026 * q + .002

    # shadow core
    bx('core', 0, .600, 0, 3.72, .56, 1.46, '101217', 0, 'painted')
    bx('valance-r', -2.18, .352, 0, .12, .10, 1.36, '0b0c10', 0, 'painted')
    bx('valance-f', 2.18, .352, 0, .12, .10, 1.36, '0b0c10', 0, 'painted')

    # lower body loft
    XS = [-2.31, -2.27, -2.19, -2.08, -1.94, -1.78, -1.60, -1.44, -1.32, -1.24,
          -1.12, -.96, -.78, -.58, -.36, -.14, .08, .30, .52, .72, .90, 1.06,
          1.18, 1.34, 1.52, 1.70, 1.88, 2.04, 2.16, 2.25, 2.32]

    def side_ring(x, s):
        h = hw(x)
        zt = ytop(x)
        yl = ybase(x)
        return [
            (x, yl + .004, s * h * .55),
            (x, yl, s * h * .86),
            (x, yl + .072, s * h * .975),
            (x, yl + .19, s * h),
            (x, .755, s * h * .998),
            (x, zt - .075, s * h * .975),
            (x, zt - .024, s * h * .935),
            (x, zt, s * h * .90),
        ]

    side_cols = [red_low, red_low, red, red, red, red, red_hi]
    for s in (-1, 1):
        for i in range(len(XS) - 1):
            x0, x1 = XS[i], XS[i + 1]
            r0 = side_ring(x0, s)
            r1 = side_ring(x1, s)
            for j in range(7):
                a, b, c, d = r0[j], r1[j], r1[j + 1], r0[j + 1]
                ym = .25 * (a[1] + b[1] + c[1] + d[1])
                zm = .25 * (a[2] + b[2] + c[2] + d[2])
                ref = (0, (ym - .55) * .7, s * max(.12, abs(zm)))
                qo(a, b, c, d, side_cols[j], ref, 0, 'metal')

    # top decks
    XD = [-2.31, -2.28, -2.22, -2.12, -1.98, -1.82, -1.64, -1.48, -1.37, -1.30,
          -1.26, -1.20, -1.08, -.94, -.76, -.56, -.36, -.16, .04, .24, .44, .62,
          .78, .92, 1.04, 1.12, 1.20, 1.32, 1.50, 1.70, 1.88, 2.04, 2.18, 2.27,
          2.32]
    ZN = [-1, -.965, -.88, -.72, -.52, -.28, 0, .28, .52, .72, .88, .965, 1]

    def deck_col(xm, znm):
        if xm < -1.262:
            return red_hi if abs(znm) < .52 else red
        if xm > 1.10:
            return 'bb1921' if abs(znm) < .52 else 'a6131c'
        if xm < -1.16 or xm > .93:
            return '111318'
        return '0e1115'

    for i in range(len(XD) - 1):
        x0, x1 = XD[i], XD[i + 1]
        xm = .5 * (x0 + x1)
        zs0, zs1 = zsh(x0), zsh(x1)
        for j in range(len(ZN) - 1):
            n0, n1 = ZN[j], ZN[j + 1]
            a = deckp(x0, n0 * zs0)
            b = deckp(x1, n0 * zs1)
            c = deckp(x1, n1 * zs1)
            d = deckp(x0, n1 * zs0)
            qo(a, b, c, d, deck_col(xm, .5 * (n0 + n1)), (0, 1, .18 * (n0 + n1)), 0, 'metal')

    # rear fascia
    ZR = [-.80, -.64, -.48, -.32, -.16, 0, .16, .32, .48, .64, .80]
    for z0, z1 in zip(ZR, ZR[1:]):
        a = (rx(z0), .545, z0)
        b = (rx(z1), .545, z1)
        c = (rx(z1), .680, z1)
        d = (rx(z0), .680, z0)
        qo(a, b, c, d, 'a4121b', (-1, 0, 0), 0, 'metal')

        a = (rx(z0) - .004, .680, z0)
        b = (rx(z1) - .004, .680, z1)
        c = (rx(z1) - .004, .862, z1)
        d = (rx(z0) - .004, .862, z0)
        qo(a, b, c, d, '121419', (-1, 0, 0), 0, 'metal')

        a = (rx(z0), .862, z0)
        b = (rx(z1), .862, z1)
        c = (rx(z1), rear_top(z1), z1)
        d = (rx(z0), rear_top(z0), z0)
        qo(a, b, c, d, red, (-1, 0, 0), 0, 'metal')

    # jewel tail lamps
    def lq(z0, z1, y0, y1, xoff, col, glow, mat='glass'):
        a = (rx(z0) - xoff, y0, z0)
        b = (rx(z1) - xoff, y0, z1)
        c = (rx(z1) - xoff, y1, z1)
        d = (rx(z0) - xoff, y1, z0)
        qo(a, b, c, d, col, (-1, 0, 0), glow, mat)

    def rbar(z0, z1, y, xoff, r, col, n=3, glow=0, mat='metal'):
        for k in range(n):
            za = z0 + (z1 - z0) * k / n
            zb = z0 + (z1 - z0) * (k + 1) / n
            zm = .5 * (za + zb)
            x = rx(zm) - xoff
            rd('lamp-trim', (x, y, za), (x, y, zb), r, col, glow, mat)

    y0, y1 = .690, .858
    vr = [0, .17, .34, .50, .67, .84, 1.0]
    red_rows = [('b00d16', .42), ('e81b25', 1.25), ('960912', .20),
                ('f32a2b', 1.85), ('c1121b', .68), ('ff4334', 2.45)]
    red_us = [.19, .46, .73, 1.0]

    for s in (-1, 1):
        def zp(u):
            return s * (.34 + .45 * u)

        for j in range(6):
            ya = y0 + (y1 - y0) * vr[j]
            yb_ = y0 + (y1 - y0) * vr[j + 1]
            col, gl = red_rows[j]
            for k in range(3):
                lq(zp(red_us[k]), zp(red_us[k + 1]), ya + .0015, yb_ - .0015,
                   .014, col, gl)

        for j in range(2):
            ya = y0 + (y1 - y0) * [.50, .75][j]
            yb_ = y0 + (y1 - y0) * [.75, 1.0][j]
            col, gl = [('bf6e16', .24), ('f49d2d', .68)][j]
            lq(zp(0), zp(.17), ya + .0015, yb_ - .0015, .014, col, gl)

        for j in range(2):
            ya = y0 + (y1 - y0) * [0, .24][j]
            yb_ = y0 + (y1 - y0) * [.24, .48][j]
            col, gl = [('8f9692', .12), ('d7dbd5', .38)][j]
            lq(zp(0), zp(.17), ya + .0015, yb_ - .0015, .014, col, gl)

        for v in vr[1:-1]:
            rbar(zp(.19), zp(1.0), y0 + (y1 - y0) * v, .020, .0026, 'b9c3c9', 3)
        rbar(zp(0), zp(.17), y0 + (y1 - y0) * .49, .020, .0030, 'b9c3c9', 1)
        rbar(zp(0), zp(.17), y0 + (y1 - y0) * .75, .020, .0022, 'b9c3c9', 1)
        zdiv = zp(.18)
        rd('lamp-div', (rx(zdiv) - .019, y0, zdiv), (rx(zdiv) - .019, y1, zdiv),
           .0036, chrome, 0, 'metal')
        rbar(zp(-.02), zp(1.02), y1 + .006, .021, .0065, 'd0d7db', 4)
        rbar(zp(-.02), zp(1.02), y0 - .006, .021, .0065, 'd0d7db', 4)
        for uu in (-.02, 1.02):
            zz = zp(uu)
            rd('lamp-frame', (rx(zz) - .021, y0 - .006, zz), (rx(zz) - .021, y1 + .006, zz),
               .0065, 'd0d7db', 0, 'metal')

        # wrap-around corner lens on the rear quarter
        for k, (ya, yb_, col, gl) in enumerate([
                (.700, .790, 'b20f18', .32), (.790, .846, 'ec1e27', .90),
                (.846, .866, 'de8b27', .38)]):
            x0w, x1w = -2.265, -2.105
            a = (x0w, ya, s * (hw(x0w) + .006))
            b = (x1w, ya, s * (hw(x1w) + .006))
            c = (x1w, yb_, s * (hw(x1w) + .006))
            d = (x0w, yb_, s * (hw(x0w) + .006))
            qo(a, b, c, d, col, (0, 0, s), gl, 'glass')
        for yy in (.700, .868):
            for k in range(2):
                xa = -2.265 + .08 * k
                xb_ = xa + .08
                rd('wrap-trim', (xa, yy, s * (hw(xa) + .010)),
                   (xb_, yy, s * (hw(xb_) + .010)), .006, chrome, 0, 'metal')

    # center garnish, chrome ribs, badge and lock
    for z0, z1 in zip([-.33, -.22, -.11, 0, .11, .22], [-.22, -.11, 0, .11, .22, .33]):
        a = (rx(z0) - .005, .680, z0)
        b = (rx(z1) - .005, .680, z1)
        c = (rx(z1) - .005, .862, z1)
        d = (rx(z0) - .005, .862, z0)
        qo(a, b, c, d, '16181d', (-1, 0, 0), 0, 'metal')
    for yy in (.708, .776, .844):
        rbar(-.315, .315, yy, .010, .0055, '8e989e', 4)
    bx('badge', -2.329, .792, 0, .014, .050, .104, 'c2cbd0', 0, 'metal')
    bx('badge-in', -2.338, .792, 0, .006, .022, .050, '2b3036', 0, 'metal')
    bx('lock', -2.327, .728, 0, .012, .030, .032, '181a1d', 0, 'metal')
    rbar(-.80, .80, .868, .011, .008, 'b9c3c9', 6)
    rbar(-.80, .80, .676, .007, .0045, '8f989e', 6)

    # license plate and plate lamps
    a = (-2.322, .548, -.238)
    b = (-2.322, .548, .238)
    c = (-2.322, .676, .238)
    d = (-2.322, .676, -.238)
    qo(a, b, c, d, '0c0e11', (-1, 0, 0), 0, 'metal')
    pn('plate', (-2.331, .612, 0), .44, .108, (-1, 0, 0), plate_art())
    for s in (-1, 1):
        bx('plate-lamp', -2.334, .674, s * .15, .024, .016, .055, 'f2ddab', 1.15, 'glass')

    # bumpers
    BP = [(-.042, .402), (.036, .402), (.050, .420), (.050, .447),
          (.050, .491), (.050, .513), (.036, .533), (-.042, .533)]
    BC = ['0d0f13', 'b8c2c8', 'c6cfd4', '0e0f13', 'bcc6cc', '9aa4aa', '1a1d22']
    BM = ['painted', 'metal', 'metal', 'painted', 'metal', 'metal', 'metal']
    BREF = [(0, -1), (0, -1), (1, -.3), (1, 0), (1, 0), (1, .35), (0, 1)]
    BACK = [(-1.98, -.805), (-2.10, -.803), (-2.20, -.792), (-2.262, -.765),
            (-2.280, -.70), (-2.280, -.55), (-2.280, -.38), (-2.280, -.19),
            (-2.280, 0), (-2.280, .19), (-2.280, .38), (-2.280, .55),
            (-2.280, .70), (-2.262, .765), (-2.20, .792), (-2.10, .803),
            (-1.98, .805)]
    FRONT = [(abs(x), z) for x, z in BACK]

    def make_bumper(path, tag):
        n = len(path)
        dirs = []
        for i in range(n):
            xa, za = path[max(0, i - 1)]
            xb_, zb_ = path[min(n - 1, i + 1)]
            tx, tz = xb_ - xa, zb_ - za
            ln = max(1e-9, (tx * tx + tz * tz) ** .5)
            nx, nz = -tz / ln, tx / ln
            if nx * path[i][0] + nz * path[i][1] < 0:
                nx, nz = -nx, -nz
            dirs.append((nx, nz))
        rings = []
        for i, (px, pz) in enumerate(path):
            nx, nz = dirs[i]
            rings.append([(px + nx * q, y, pz + nz * q) for q, y in BP])
        for i in range(n - 1):
            nx = .5 * (dirs[i][0] + dirs[i + 1][0])
            nz = .5 * (dirs[i][1] + dirs[i + 1][1])
            for j in range(7):
                rx_, ry_ = BREF[j]
                ref = (nx * rx_, ry_, nz * rx_)
                qo(rings[i][j], rings[i + 1][j], rings[i + 1][j + 1], rings[i][j + 1],
                   BC[j], ref, 0, BM[j])

    make_bumper(BACK, 'bumper-r')
    make_bumper(FRONT, 'bumper-f')

    for z in (-.47, .47):
        bx('overrider', -2.333, .468, z, .026, .158, .070, '0d0e12', 0, 'painted')
        bx('overrider-f', 2.327, .468, z, .026, .158, .070, '0d0e12', 0, 'painted')

    # exhaust and mudflaps
    rd('exhaust', (-2.08, .303, -.46), (-2.318, .308, -.46), .024, '514b47', 0, 'metal')
    rd('exhaust-in', (-2.303, .307, -.46), (-2.324, .308, -.46), .017, '0a0b0e', 0, 'painted')
    for s in (-1, 1):
        for xw in (-1.72, 1.12):
            bx('mudflap', xw, .228, s * .846, .026, .255, .128, '0c0d11', 0, 'painted')

    # wheels
    def wheel(xw, s):
        R = .310
        cy = .310
        N = 24
        rings = [(.662, .292), (.686, .310), (.830, .310), (.862, .294)]
        for i in range(N):
            a = 2 * pi * i / N
            b = 2 * pi * (i + 1) / N
            am = .5 * (a + b)
            ca, sa = cos(a), sin(a)
            cb, sb = cos(b), sin(b)
            cm, sm = cos(am), sin(am)
            for k in range(3):
                z0, r0 = rings[k]
                z1, r1 = rings[k + 1]
                qo((xw + r0 * ca, cy + r0 * sa, s * z0),
                   (xw + r0 * cb, cy + r0 * sb, s * z0),
                   (xw + r1 * cb, cy + r1 * sb, s * z1),
                   (xw + r1 * ca, cy + r1 * sa, s * z1),
                   '111217', (cm, sm, s * .15), 0, 'painted')
            for za, ra, zb, rb in [(.862, .294, .869, .252), (.869, .252, .861, .190)]:
                qo((xw + ra * ca, cy + ra * sa, s * za),
                   (xw + ra * cb, cy + ra * sb, s * za),
                   (xw + rb * cb, cy + rb * sb, s * zb),
                   (xw + rb * ca, cy + rb * sa, s * zb),
                   '191a20' if ra > .26 else '202228', (0, 0, s), 0, 'painted')
            qo((xw + .190 * ca, cy + .190 * sa, s * .861),
               (xw + .190 * cb, cy + .190 * sb, s * .861),
               (xw + .160 * cb, cy + .160 * sb, s * .868),
               (xw + .160 * ca, cy + .160 * sa, s * .868),
               'c2ccd1', (0, 0, s), 0, 'metal')
            qo((xw + .160 * ca, cy + .160 * sa, s * .868),
               (xw + .160 * cb, cy + .160 * sb, s * .868),
               (xw + .072 * cb, cy + .072 * sb, s * .854),
               (xw + .072 * ca, cy + .072 * sa, s * .854),
               '2b2f35', (0, 0, s), 0, 'metal')
        for k in range(8):
            a = 2 * pi * k / 8 + .2
            rd('spoke', (xw + .034 * cos(a), cy + .034 * sin(a), s * .864),
               (xw + .162 * cos(a), cy + .162 * sin(a), s * .862), .0115, 'b6c0c6')
        bx('hub', xw, cy, s * .852, .072, .072, .026, 'c6cfd3', 0, 'metal')
        # dark wheel-well arch plus chrome lip
        M = 18
        a0, a1 = -.22, pi + .22
        for i in range(M):
            a = a0 + (a1 - a0) * i / M
            b = a0 + (a1 - a0) * (i + 1) / M
            am = .5 * (a + b)
            ca, sa = cos(a), sin(a)
            cb, sb = cos(b), sin(b)
            ref = (0, sin(am), s * .9)
            qo((xw + .312 * ca, cy + .312 * sa, s * .857),
               (xw + .312 * cb, cy + .312 * sb, s * .857),
               (xw + .368 * cb, cy + .368 * sb, s * .857),
               (xw + .368 * ca, cy + .368 * sa, s * .857),
               '0a0b0e', ref, 0, 'painted')
            qo((xw + .366 * ca, cy + .366 * sa, s * .862),
               (xw + .366 * cb, cy + .366 * sb, s * .862),
               (xw + .379 * cb, cy + .379 * sb, s * .863),
               (xw + .379 * ca, cy + .379 * sa, s * .863),
               'b4bec4', ref, 0, 'metal')

    for xw in (-1.42, 1.42):
        for s in (-1, 1):
            wheel(xw, s)

    # greenhouse
    V = [0, .34, .68, 1.0]

    def side_top(x):
        if x <= -1.02:
            f = max(0.0, min(1.0, (-1.02 - x) / .28))
            return (.655 + (.778 - .655) * f, 1.432 + (.985 - 1.432) * f)
        if x < .632:
            return (.655, 1.432)
        f = max(0.0, min(1.0, (x - .632) / .498))
        return (.655 + (.798 - .655) * f, 1.432 + (.950 - 1.432) * f)

    def side_gh(x, v, s, extra=0.0):
        zt, yt = side_top(x)
        z = .806 + (zt - .806) * v + .012 * sin(pi * v) + extra
        y = .956 + (yt - .956) * v + .003 * sin(pi * v)
        return (x, y, s * z)

    XSIDE = [-1.30, -1.25, -1.17, -1.06, -.94, -.82, -.74, -.62, -.48, -.34,
             -.20, -.06, .04, .11, .17, .28, .42, .56, .68, .80, .90, .98,
             1.04, 1.10, 1.13]
    for s in (-1, 1):
        for i in range(len(XSIDE) - 1):
            x0, x1 = XSIDE[i], XSIDE[i + 1]
            xm = .5 * (x0 + x1)
            for j in range(3):
                a = side_gh(x0, V[j], s)
                b = side_gh(x1, V[j], s)
                c = side_gh(x1, V[j + 1], s)
                d = side_gh(x0, V[j + 1], s)
                qo(a, b, c, d, glass, (0, .25, s), .03, 'glass')
                if xm < -.74 or xm > .98:
                    col = red if j < 2 else red_hi
                    dm = 'metal'
                elif .04 < xm < .17:
                    col = '0d1014'
                    dm = 'painted'
                else:
                    continue
                a = side_gh(x0, V[j], s, .007)
                b = side_gh(x1, V[j], s, .007)
                c = side_gh(x1, V[j + 1], s, .007)
                d = side_gh(x0, V[j + 1], s, .007)
                qo(a, b, c, d, col, (0, .25, s), 0, dm)

    def gh_edge(x, s, r, col, n=3, extra=.009):
        for k in range(n):
            va = V[0] + (V[-1] - V[0]) * k / n
            vb = V[0] + (V[-1] - V[0]) * (k + 1) / n
            rd('win-trim', side_gh(x, va, s, extra), side_gh(x, vb, s, extra),
               r, col, 0, 'metal')

    for s in (-1, 1):
        for x in (-.74, .04, .17, .98):
            gh_edge(x, s, .0085, chrome if x in (-.74, .98) else 'aab4ba', 3)
        rd('belt-chrome', (-1.28, .964, s * .813), (1.11, .964, s * .813), .014, chrome)
        rd('roof-rail', (-1.02, 1.437, s * .662), (.634, 1.437, s * .662), .0115, chrome)

    # rear glass
    def rg(t, zn, offs=0.0):
        w = .775 + (.655 - .775) * t
        z = zn * w
        yb0 = .988 + .014 * (1 - zn * zn)
        yt0 = 1.432 + .022 * (1 - zn * zn)
        y = yb0 + (yt0 - yb0) * t
        x = -1.300 + .285 * t - .020 * (1 - zn * zn) * sin(pi * t)
        return (x - .85 * offs, y + .53 * offs, z)

    RGT = [0, .14, .30, .46, .62, .78, .90, 1.0]
    RGZ = [-1, -.9, -.72, -.48, -.22, 0, .22, .48, .72, .9, 1]
    for i in range(len(RGT) - 1):
        ta, tb = RGT[i], RGT[i + 1]
        for j in range(len(RGZ) - 1):
            z0, z1 = RGZ[j], RGZ[j + 1]
            zm = .5 * (z0 + z1)
            tm = .5 * (ta + tb)
            col = '0f1d26' if tm < .16 else ('1a303d' if .38 < tm < .52 else glass)
            gl = .02 if tm < .16 else .04
            qo(rg(ta, z0), rg(ta, z1), rg(tb, z1), rg(tb, z0),
               col, (-.85, .53, zm * .12), gl, 'glass')

    # rubber and chrome surround
    for zn0, zn1, n in [(-1, -.55, 1), (-.55, 0, 1), (0, .55, 1), (.55, 1, 1)]:
        rd('glass-gasket', rg(1, zn0, .004), rg(1, zn1, .004), .013, '0a0c10', 0, 'painted')
        rd('glass-chrome', rg(1, zn0, .012), rg(1, zn1, .012), .010, chrome)
        rd('glass-chrome-b', rg(0, zn0, .006), rg(0, zn1, .006), .010, chrome_dim)
        rd('trunk-seal', rg(0, zn0, -.004), rg(0, zn1, -.004), .014, '0a0c10', 0, 'painted')
    for zn in (-1, 1):
        for k in range(2):
            ta, tb = .5 * k, .5 * (k + 1)
            rd('glass-gasket-s', rg(ta, zn, .004), rg(tb, zn, .004), .013, '0a0c10', 0, 'painted')
            rd('glass-chrome-s', rg(ta, zn, .012), rg(tb, zn, .012), .010, chrome)

    # defroster lines sitting over the glass
    for t in (.18, .27, .36, .45, .54, .63, .72, .81):
        rd('defrost', rg(t, -.86, .014), rg(t, .86, .014), .0042, 'c47850', .05, 'metal')

    # rear seat headrests and shoulders read through the rear glass
    for hs in (-1, 1):
        tc, dt = .545, .068
        znc, dzn = hs * .50, .082
        for i in range(-2, 2):
            for j in range(-2, 2):
                if (i in (-2, 1)) and (j in (-2, 1)):
                    continue
                t0 = tc + i * dt
                t1 = t0 + dt
                z0 = znc + j * dzn
                z1 = z0 + dzn
                core = (i in (-1, 0)) and (j in (-1, 0))
                col = '3c2b32' if core else '2a2027'
                qo(rg(t0, z0, .008), rg(t0, z1, .008), rg(t1, z1, .008), rg(t1, z0, .008),
                   col, (-.85, .53, hs * .1), .02, 'cloth')
        for z0, z1 in [(hs * .26, hs * .48), (hs * .48, hs * .70)]:
            t0, t1 = .245, .365
            qo(rg(t0, z0, .004), rg(t0, z1, .004), rg(t1, z1, .004), rg(t1, z0, .004),
               '221b22', (-.85, .53, hs * .1), .01, 'cloth')

    # roof
    XR = [-1.045, -1.02, -.92, -.78, -.60, -.40, -.18, .04, .25, .44, .58, .64]
    ZROOF = [-1, -.94, -.80, -.60, -.36, -.12, .12, .36, .60, .80, .94, 1]
    for i in range(len(XR) - 1):
        x0, x1 = XR[i], XR[i + 1]
        for j in range(len(ZROOF) - 1):
            n0, n1 = ZROOF[j], ZROOF[j + 1]
            nm_ = .5 * (n0 + n1)
            def rp(x, n):
                return (x, 1.432 + .033 * (1 - n * n), .655 * n)
            col = 'd2d7d8' if abs(nm_) < .5 else 'c1c7ca'
            qo(rp(x0, n0), rp(x1, n0), rp(x1, n1), rp(x0, n1),
               col, (0, 1, n0 * .22), 0, 'metal')

    # windshield
    def ws(t, zn, offs=0.0):
        w = .792 + (.655 - .792) * t
        z = zn * w
        yb0 = .950 + .020 * (1 - zn * zn)
        yt0 = 1.432 + .022 * (1 - zn * zn)
        y = yb0 + (yt0 - yb0) * t
        x = 1.135 - .503 * t + .020 * (1 - zn * zn) * sin(pi * t)
        return (x + .85 * offs, y + .53 * offs, z)

    WST = [0, .2, .42, .65, .84, 1.0]
    WSZ = [-1, -.86, -.66, -.42, -.16, .16, .42, .66, .86, 1]
    for i in range(len(WST) - 1):
        ta, tb = WST[i], WST[i + 1]
        for j in range(len(WSZ) - 1):
            z0, z1 = WSZ[j], WSZ[j + 1]
            col = '1a303c' if ta > .6 else '132631'
            qo(ws(ta, z0), ws(ta, z1), ws(tb, z1), ws(tb, z0),
               col, (.85, .53, .5 * (z0 + z1) * .12), .04, 'glass')
    for zn in (-1, 1):
        rd('ws-trim', ws(0, zn, .004), ws(1, zn, .004), .014, chrome)
        rd('ws-rubber', ws(0, zn, -.004), ws(1, zn, -.004), .011, '0a0c10', 0, 'painted')
    for zn0, zn1 in [(-1, 0), (0, 1)]:
        rd('ws-top', ws(1, zn0, .004), ws(1, zn1, .004), .009, chrome_dim)
        rd('cowl', (1.140, .956 + .004, zn0 * .79), (1.140, .956 + .004, zn1 * .79),
           .012, '0c0e12', 0, 'painted')
    rd('wiper', (1.128, .982, -.48), (1.025, 1.014, -.06), .007, '0c0e12', 0, 'painted')
    rd('wiper', (1.128, .982, .06), (1.020, 1.016, .48), .007, '0c0e12', 0, 'painted')

    # front end
    for z0, z1 in zip(ZR, ZR[1:]):
        a = (fx(z0), .545, z0)
        b = (fx(z1), .545, z1)
        c = (fx(z1), .680, z1)
        d = (fx(z0), .680, z0)
        qo(a, b, c, d, 'a4121b', (1, 0, 0), 0, 'metal')
        a = (fx(z0) + .005, .680, z0)
        b = (fx(z1) + .005, .680, z1)
        c = (fx(z1) + .005, .815, z1)
        d = (fx(z0) + .005, .815, z0)
        qo(a, b, c, d, '121419', (1, 0, 0), 0, 'metal')
        a = (fx(z0), .815, z0)
        b = (fx(z1), .815, z1)
        c = (fx(z1), front_top(z1), z1)
        d = (fx(z0), front_top(z0), z0)
        qo(a, b, c, d, red, (1, 0, 0), 0, 'metal')

    for z0, z1 in zip([-.34, -.17, 0, .17], [-.17, 0, .17, .34]):
        zm = .5 * (z0 + z1)
        a = (fx(z0) + .008, .690, z0)
        b = (fx(z1) + .008, .690, z1)
        c = (fx(z1) + .008, .805, z1)
        d = (fx(z0) + .008, .805, z0)
        qo(a, b, c, d, '0d0f13', (1, 0, 0), 0, 'metal')
    for yy in (.708, .738, .768, .796):
        rd('grille-slat', (fx(0) + .017, yy, -.322), (fx(0) + .017, yy, .322),
           .0062, 'c3ccd1')
    for zz in (-.32, -.11, .11, .32):
        rd('grille-rib', (fx(zz) + .016, .692, zz), (fx(zz) + .016, .803, zz),
           .0052, 'aab3b9' if abs(zz) > .2 else '25282d')
    for yy in (.690, .806):
        rd('grille-frame', (fx(0) + .016, yy, -.36), (fx(0) + .016, yy, .36),
           .008, chrome)
    bx('front-badge', 2.333, .771, 0, .012, .050, .074, 'c6ced2', 0, 'metal')

    lens_cols = [('d2b68c', .55), ('f2d8ad', .95), ('e4c69b', .72), ('ffe9c3', 1.35)]
    for s in (-1, 1):
        zc = [s * .375, s * .535, s * .700]
        yc = [.698, .755, .812]
        for ci in range(2):
            for ri in range(2):
                z0, z1 = sorted((zc[ci], zc[ci + 1]))
                col, gl = lens_cols[ci + 2 * ri]
                a = (fx(z0) + .014, yc[ri], z0)
                b = (fx(z1) + .014, yc[ri], z1)
                c = (fx(z1) + .014, yc[ri + 1], z1)
                d = (fx(z0) + .014, yc[ri + 1], z0)
                qo(a, b, c, d, col, (1, 0, 0), gl, 'glass')
        for yy in (.692, .812):
            rd('hl-frame', (fx(s * .54) + .018, yy, min(s * .362, s * .715)),
               (fx(s * .54) + .018, yy, max(s * .362, s * .715)), .0065, chrome)
        for zz in (s * .362, s * .715):
            rd('hl-frame', (fx(zz) + .018, .692, zz), (fx(zz) + .018, .812, zz),
               .0065, chrome)
        for ci in range(2):
            za = s * (.725 if ci == 0 else .765)
            zb_ = s * (.765 if ci == 0 else .800)
            col, gl = [('bc6d18', .2), ('ea9b31', .55)][ci]
            a = (fx(za) + .015, .698, za)
            b = (fx(zb_) + .015, .698, zb_)
            c = (fx(zb_) + .015, .812, zb_)
            d = (fx(za) + .015, .812, za)
            qo(a, b, c, d, col, (1, 0, 0), gl, 'glass')

    # details
    # door shut lines, rub strips, handles, mirrors
    for s in (-1, 1):
        for xs in (-.74, .10, .99):
            for (y0_, z0_), (y1_, z1_) in [((.36, .833), (.58, .861)),
                                           ((.58, .861), (.80, .857)),
                                           ((.80, .857), (1.00, .836))]:
                rd('shut', (xs, y0_, s * z0_), (xs, y1_, s * z1_), .0052, '2a0a0e', 0, 'painted')
        rd('rub-strip', (-1.90, .620, s * .864), (1.86, .620, s * .864), .014, '0f1116', 0, 'painted')
        rd('rub-chrome', (-1.86, .648, s * .866), (1.82, .648, s * .866), .0055, 'b8c1c7')
        for xh in (-.16, .75):
            bx('handle', xh, .805, s * .874, .155, .030, .026, '15181d', 0, 'metal')
            rd('handle-trim', (xh - .066, .822, s * .888), (xh + .066, .822, s * .888),
               .0055, 'c0c9ce')
        # mirror
        rd('mirror-stem', (.985, 1.002, s * .828), (.945, 1.052, s * .922), .013, '15171c')
        bx('mirror', .930, 1.066, s * .946, .072, .064, .150, '1b1014', 0, 'metal')
        a = (.891, 1.036, s * .884)
        b = (.891, 1.036, s * 1.008)
        c = (.891, 1.096, s * 1.008)
        d = (.891, 1.096, s * .884)
        qo(a, b, c, d, '8093a0', (-1, 0, 0), 0, 'glass')

    # trunk lid seams, chrome trunk strip and badge
    for s in (-1, 1):
        for k in range(4):
            xa = -2.24 + .22 * k
            xb_ = xa + .22
            rd('trunk-seam', deckp(xa, s * .64, .004), deckp(xb_, s * .64, .004),
               .0045, '2a0b0f', 0, 'painted')
    for k in range(6):
        za = -.64 + 1.28 * k / 6
        zb_ = -.64 + 1.28 * (k + 1) / 6
        rd('trunk-seam', deckp(-1.365, za, .004), deckp(-1.365, zb_, .004),
           .0045, '2a0b0f', 0, 'painted')
        rd('trunk-seam', deckp(-2.235, za, .004), deckp(-2.235, zb_, .004),
           .0045, '2a0b0f', 0, 'painted')
    for k in range(6):
        za = -.665 + 1.33 * k / 6
        zb_ = -.665 + 1.33 * (k + 1) / 6
        rd('trunk-chrome', deckp(-2.195, za, .012), deckp(-2.195, zb_, .012),
           .009, chrome)
    bx('trunk-badge', -2.265, deckp(-2.265, 0, 0)[1] + .006, 0, .026, .012, .075, 'c0c9ce', 0, 'metal')

    # aerial
    rd('aerial', (-1.58, .995, .72), (-1.735, 1.775, .63), .005, '111318')
    bx('aerial-foot', -1.58, .982, .72, .070, .030, .045, '15171c', 0, 'metal')

    # roof light
    s_y0, s_y1 = 1.506, 1.642
    xb0, xb1 = -.062, .242
    zb0, zb1 = -.275, .275
    zt0, zt1 = -.243, .243
    bx('sign-foot', .090, 1.487, 0, .30, .050, .56, '111318', 0, 'metal')
    qo((xb0, s_y0, zb0), (xb0, s_y0, zb1), (xb0, s_y1, zt1), (xb0, s_y1, zt0),
       '17191e', (-1, 0, 0), 0, 'metal')
    qo((xb1, s_y0, zb0), (xb1, s_y0, zb1), (xb1, s_y1, zt1), (xb1, s_y1, zt0),
       '17191e', (1, 0, 0), 0, 'metal')
    qo((xb0, s_y0, zb1), (xb1, s_y0, zb1), (xb1, s_y1, zt1), (xb0, s_y1, zt1),
       '1b1e23', (0, 0, 1), 0, 'metal')
    qo((xb0, s_y0, zb0), (xb1, s_y0, zb0), (xb1, s_y1, zt0), (xb0, s_y1, zt0),
       '1b1e23', (0, 0, -1), 0, 'metal')
    for i in range(2):
        xa = xb0 + (xb1 - xb0) * i / 2
        xb_ = xb0 + (xb1 - xb0) * (i + 1) / 2
        for j in range(2):
            za = (-.243, 0, .243)[j]
            zb_ = (-.243, 0, .243)[j + 1]
            ya = s_y1 + (.007 if j == 1 else .0)
            yb_ = s_y1 + (.007 if j == 0 else .0)
            qo((xa, ya, za), (xb_, ya, za), (xb_, yb_, zb_), (xa, yb_, zb_),
               'ecdfc1', (0, 1, 0), .5, 'glass')
    sign_a = sign_art(177)
    sign_b = sign_art(223)
    pn('sign-rear', (xb0 - .002, 1.574, 0), .500, .126, (-1, 0, 0), sign_a)
    pn('sign-front', (xb1 + .002, 1.574, 0), .500, .126, (1, 0, 0), sign_b)

    # lights
    light(OX - 2.56, .74, OZ - .62, 'ff1622', .52)
    light(OX - 2.56, .74, OZ + .62, 'ff1622', .52)
    light(OX - 2.42, .662, OZ, 'ffdca0', .22)
    light(OX + .120, 1.605, OZ, 'ffd7a2', .42)
    light(OX + 2.50, .74, OZ - .55, 'ffe2b0', .52)
    light(OX + 2.50, .74, OZ + .55, 'ffe2b0', .52)
