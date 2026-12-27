"""Golden Dragon Restaurant interior, storefront j=6 at x=4, s=-1.

Local coordinates used inside build():
  a = metres across the shopfront from the shop centre (world x = x + a)
  h = height in metres
  t = metres from the facade line, positive toward the street
World z is s * (4.42 - t), so t=-2.39 is the rear wall and t=0.94 is the
front limit.  Materials, colours and helper signatures follow district.py.
"""
import math
import random
from PIL import Image, ImageDraw, ImageFont

_TC = '/System/Library/Fonts/STHeiti Medium.ttc'
_SONG = '/System/Library/Fonts/Supplemental/Songti.ttc'
_EN = '/System/Library/Fonts/Supplemental/Arial Narrow Bold.ttf'
_BLACK = '/System/Library/Fonts/Supplemental/Arial Black.ttf'


def _font(size, kind='tc'):
    path = {'tc': _TC, 'song': _SONG, 'en': _EN, 'black': _BLACK}[kind]
    try:
        return ImageFont.truetype(path, int(size))
    except Exception:
        try:
            return ImageFont.load_default(size=int(size))
        except Exception:
            return ImageFont.load_default()


def _txt(d, xy, text, size, colour, kind='tc'):
    d.text(xy, text, fill=colour, font=_font(size, kind))


def _age(im, seed, n=700):
    """Deterministic grease spots, scratches and damp streaks on paper art."""
    r = random.Random(seed)
    w, h = im.size
    ov = Image.new('RGBA', im.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    for _ in range(n):
        x, y = r.randrange(w), r.randrange(h)
        rad = r.randrange(1, 5)
        d.ellipse((x - rad, y - rad, x + rad, y + rad),
                  fill=(109, 84, 58, r.randrange(10, 55)))
    for _ in range(26):
        x, y = r.randrange(w), r.randrange(h)
        d.line((x, y, x + r.randrange(-50, 90), y + r.randrange(-8, 24)),
               fill=(90, 70, 48, r.randrange(18, 60)), width=1)
    for _ in range(7):
        x = r.randrange(w)
        d.line((x, 0, x + r.randrange(-14, 14), h),
               fill=(105, 88, 60, r.randrange(12, 34)), width=r.randrange(2, 7))
    return Image.alpha_composite(im.convert('RGBA'), ov).convert('RGB')


def _lightbox_art():
    im = Image.new('RGB', (640, 300), '#f3e2b6')
    d = ImageDraw.Draw(im)
    for px in range(0, 640, 7):  # warm fluorescent tubes behind aged acrylic
        d.line((px, 0, px, 300), fill='#ecd7a4' if (px // 7) % 2 else '#f8ecd0', width=1)
    d.rectangle((0, 0, 639, 299), outline='#8f1d16', width=10)
    d.rectangle((14, 14, 626, 286), outline='#8f1d16', width=2)
    _txt(d, (168, 18), '金龍燒味', 58, '#8f1d16', 'song')
    _txt(d, (150, 88), 'GOLDEN DRAGON  ·  SIU MEI', 25, '#3c2c20', 'black')
    d.line((28, 124, 612, 124), fill='#8f1d16', width=3)
    left = [('蜜汁叉燒飯', '48'), ('脆皮燒肉飯', '52'), ('豉油雞飯', '46'), ('掛爐燒鴨飯', '54')]
    right = [('雲吞撈麵', '38'), ('牛腩粉', '42'), ('鮮蝦餃皇', '32'), ('椰汁年糕', '18')]
    for i, (name, price) in enumerate(left):
        y = 140 + i * 34
        _txt(d, (34, y), name, 27, '#2e2118', 'tc')
        _txt(d, (196, y), price, 27, '#8f1d16', 'black')
        d.line((246, y + 20, 292, y + 20), fill='#6d543a', width=2)
    for i, (name, price) in enumerate(right):
        y = 140 + i * 34
        _txt(d, (330, y), name, 27, '#2e2118', 'tc')
        _txt(d, (472, y), price, 27, '#8f1d16', 'black')
        d.line((522, y + 20, 584, y + 20), fill='#6d543a', width=2)
    d.rectangle((14, 272, 626, 286), fill='#8f1d16')
    _txt(d, (218, 268), '即煮粉麵 · 外賣自取', 15, '#f7e8c3', 'tc')
    return _age(im, 61)


def _backmenu_art():
    im = Image.new('RGB', (560, 260), '#232b24')
    d = ImageDraw.Draw(im)
    for py in range(0, 260, 26):
        d.line((0, py, 560, py), fill='#293328', width=2)
    d.rectangle((4, 4, 556, 256), outline='#c8b083', width=3)
    _txt(d, (222, 14), '粉麵', 44, '#efe0b8', 'song')
    _txt(d, (196, 66), 'N O O D L E S', 20, '#b7a67e', 'black')
    rows = [('鮮蝦雲吞麵', '38'), ('牛腩麵', '44'), ('豬手撈麵', '42'), ('墨魚片粉', '40'), ('淨雲吞', '30')]
    for i, (name, price) in enumerate(rows):
        y = 100 + i * 30
        _txt(d, (52, y), name, 24, '#e8dcc0', 'tc')
        d.line((232, y + 16, 432, y + 16), fill='#6d7263', width=2)
        _txt(d, (460, y), price, 24, '#d9a45c', 'black')
    return _age(im, 97, 260)


def _pricecard_art():
    im = Image.new('RGB', (480, 200), '#eee0bc')
    d = ImageDraw.Draw(im)
    d.rectangle((4, 4, 476, 196), outline='#93301d', width=5)
    _txt(d, (128, 12), '燒味飯', 46, '#93301d', 'song')
    _txt(d, (330, 24), '午市', 34, '#2e2118', 'song')
    rows = [('叉燒燒肉', '48'), ('燒鴨瀨粉', '54'), ('油雞飯', '46')]
    for i, (name, price) in enumerate(rows):
        y = 82 + i * 36
        _txt(d, (36, y), name, 30, '#2e2118', 'tc')
        _txt(d, (316, y), '$' + price, 30, '#93301d', 'black')
        d.line((200, y + 22, 300, y + 22), fill='#6d543a', width=2)
    ov = Image.new('RGBA', im.size, (0, 0, 0, 0))
    od = ImageDraw.Draw(ov)
    od.rectangle((8, 0, 78, 24), fill=(232, 214, 160, 190))
    od.rectangle((402, 0, 472, 24), fill=(232, 214, 160, 190))
    return Image.alpha_composite(_age(im, 43, 260).convert('RGBA'), ov).convert('RGB')


def _open_art():
    im = Image.new('RGB', (360, 160), '#2b1611')
    d = ImageDraw.Draw(im)
    d.rectangle((5, 5, 355, 155), outline='#ff5a2e', width=5)
    d.rectangle((13, 13, 347, 147), outline='#8f2a18', width=2)
    _txt(d, (58, 26), '營業中', 62, '#ffd9a8', 'song')
    _txt(d, (128, 112), 'O P E N', 26, '#ff8a5c', 'black')
    return _age(im, 19, 180)


def build(box, rod, light, panel, quad, x, s):
    def Z(t):
        return s * (4.42 - t)

    def P(a, h, t):
        return (x + a, h, Z(t))

    def B(name, a, h, t, w, hh, dd, col, glow=0, mat='concrete'):
        box(name, x + a, h, Z(t), w, hh, dd, col, glow, mat)

    def R(name, p, q, r, col, glow=0, mat='metal'):
        rod(name, P(*p), P(*q), r, col, glow, mat)

    def Q(p1, p2, p3, p4, col, glow=0, mat='metal'):
        pts = [P(*p) for p in (p1, p2, p3, p4)]
        if s > 0:
            pts = [pts[0], pts[3], pts[2], pts[1]]
        quad(pts[0], pts[1], pts[2], pts[3], col, glow, mat)

    def spin(c, profile, seg, ex, ez, col, glow=0, mat='painted', flip=False, phase=0.0):
        """Surface of revolution about a vertical axis through local centre c."""
        rings = []
        for dy, rad in profile:
            ring = []
            for k in range(seg):
                th = phase + 2.0 * math.pi * k / seg
                ring.append((c[0] + ex * rad * math.cos(th), c[1] + dy,
                             c[2] + ez * rad * math.sin(th)))
            rings.append(ring)
        for i in range(len(rings) - 1):
            for k in range(seg):
                k2 = (k + 1) % seg
                pts = (rings[i][k], rings[i + 1][k], rings[i + 1][k2], rings[i][k2])
                if flip:
                    pts = (pts[0], pts[3], pts[2], pts[1])
                Q(pts[0], pts[1], pts[2], pts[3], col, glow, mat)

    # shell: floor, rear and side walls, ceiling
    B('floor', 0, 0.175, -0.73, 3.46, 0.05, 3.30, '6b6053', 0, 'tile')
    B('floor-step', 1.32, 0.215, 0.62, 0.78, 0.03, 0.62, '7a6a55', 0, 'tile')
    B('drain', -0.35, 0.203, 0.78, 1.9, 0.006, 0.09, '2b2c2c', 0, 'metal')
    for i in range(13):
        B('drain-slot', -1.18 + i * 0.14, 0.207, 0.78, 0.018, 0.004, 0.07, '5d5f5e', 0, 'metal')
    B('back-wall', 0, 1.36, -2.38, 3.46, 2.32, 0.08, '877d6a', 0, 'tile')
    B('ceiling', 0, 2.495, -0.74, 3.46, 0.05, 3.26, '4c443e', 0, 'concrete')
    # Near (west) wall is solid only at the rear; the front part is the open
    # duck display.  The far wall stays solid, giving the stall its asymmetry.
    B('near-wall', -1.695, 1.36, -1.62, 0.07, 2.32, 1.54, '8d8473', 0, 'tile')
    B('far-wall', 1.695, 1.36, -0.75, 0.07, 2.32, 3.28, '857b68', 0, 'tile')

    # Aged wall tiles as individual quads, with an occasional deep teal tile.
    tile_cols = ['9a8f7a', '918671', 'a29883', '8a8474', '7d8a84', '978a74']
    ti = 0
    ty = 0.30
    row = 0
    while ty < 2.05:
        ta = -1.64 + (0.13 if row % 2 else 0.0)
        while ta < 1.46:
            col = tile_cols[(ti * 7 + row * 3) % len(tile_cols)]
            Q((ta, ty, -2.335), (ta + 0.245, ty, -2.335),
              (ta + 0.245, ty + 0.215, -2.335), (ta, ty + 0.215, -2.335), col, 0, 'tile')
            ta += 0.265
            ti += 1
        ty += 0.235
        row += 1
    ty = 0.30
    row = 0
    while ty < 2.42:
        tt = -2.36 + (0.12 if row % 2 else 0.0)
        while tt < -0.92:
            in_box = (-2.10 < tt < -0.98 and 1.54 < ty < 2.16)
            if not in_box:
                col = tile_cols[(ti * 5 + row) % len(tile_cols)]
                Q((-1.732, ty, tt), (-1.732, ty, tt + 0.22), (-1.732, ty + 0.215, tt + 0.22),
                  (-1.732, ty + 0.215, tt), col, 0, 'tile')
            tt += 0.24
            ti += 1
        ty += 0.235
        row += 1

    # stainless counter: front run plus a return along the near side
    B('counter-front', -0.35, 0.62, 0.62, 2.72, 0.84, 0.55, '6e777a', 0, 'metal')
    B('counter-return', -1.43, 0.62, -0.08, 0.50, 0.84, 1.46, '677075', 0, 'metal')
    B('counter-top', -0.35, 1.065, 0.60, 2.78, 0.05, 0.66, '99a3a3', 0, 'metal')
    B('counter-top-w', -1.43, 1.065, -0.08, 0.60, 0.05, 1.54, '939e9e', 0, 'metal')
    B('kick-front', -0.35, 0.27, 0.905, 2.66, 0.13, 0.012, '33393c', 0, 'metal')
    B('kick-west', -1.685, 0.27, -0.08, 0.012, 0.13, 1.40, '33393c', 0, 'metal')
    for i, a in enumerate([-1.52, -1.02, -0.52, -0.02, 0.48, 0.92]):
        B('counter-seam', a, 0.66, 0.898, 0.014, 0.72, 0.008, '454d4f', 0, 'metal')
        if i < 5:
            B('counter-seam-w', -1.683, 0.66, -0.62 + i * 0.28, 0.008, 0.72, 0.014, '454d4f', 0, 'metal')
    for a in (-1.35, -0.35, 0.55):  # rust weep at the kick plate
        B('counter-rust', a, 0.31, 0.912, 0.16, 0.05, 0.006, '5d3b26', 0, 'metal')
    # Rounded steel corner where the two counter runs meet.
    spin((-1.40, 1.09, 0.78), [(0, 0.09), (0.03, 0.10)], 10, 1, 1, '9aa2a2', 0, 'metal')
    R('counter-rail', (-1.62, 1.20, 0.86), (0.92, 1.20, 0.86), 0.014, 'a8b0ae', 0, 'metal')
    for a in (-1.55, -0.4, 0.85):
        R('counter-rail-post', (a, 1.09, 0.86), (a, 1.20, 0.86), 0.010, '8b9494', 0, 'metal')
    # Low back shelf over the front counter for bottles and plates.
    B('display-shelf', -0.45, 1.30, 0.24, 2.45, 0.035, 0.30, '7c8585', 0, 'metal')
    for a in (-1.55, -0.45, 0.65):
        R('shelf-bracket', (a, 1.30, 0.12), (a, 1.12, 0.42), 0.011, '565e60', 0, 'metal')
    # Corner posts carrying the duck rails.
    for a, t in ((-1.62, 0.82), (0.95, 0.82), (-1.62, -0.72)):
        B('post', a, 1.78, t, 0.045, 1.46, 0.045, '4e5658', 0, 'metal')

    # sculpted roast ducks, char siu and belly pork on hooks
    duck_profile = [(-0.28, 0.05), (-0.22, 0.50), (-0.12, 0.92), (-0.02, 1.0),
                    (0.10, 0.90), (0.19, 0.68), (0.26, 0.40), (0.325, 0.135)]

    def duck(a, t, yc, facing, scale=1.0):
        if facing == 'west':
            ex, ez, hx, hz = 0.115 * scale, 0.175 * scale, -0.045, 0.0
        elif facing == 'corner':
            ex, ez, hx, hz = 0.15 * scale, 0.15 * scale, -0.035, 0.045
        else:
            ex, ez, hx, hz = 0.175 * scale, 0.115 * scale, 0.0, 0.045
        prof = [(dy * scale, r) for dy, r in duck_profile]
        spin((a, yc, t), prof, 10, ex, ez, '8a2b12', 0.14, 'painted')
        # Tucked head at the top, offset toward the viewer side.
        spin((a + hx, yc + 0.30 * scale, t + hz), [(-0.035, 0.38), (0.035, 0.48)],
             8, 0.075 * scale, 0.075 * scale, '7a2410', 0.12, 'painted')
        # Feet tucked at the pointed bottom.
        for sgn in (-1, 1):
            off = (sgn * ex * 0.45, 0, hz * 0.4) if facing != 'west' else (hx * 0.4, 0, sgn * ez * 0.45)
            R('duck-foot', (a + off[0], yc - 0.25 * scale, t + off[2]),
              (a + off[0] * 1.5, yc - 0.33 * scale, t + off[2] * 1.5), 0.011, '6d3a1e', 0, 'painted')

    def hook(a, t, top, yc):
        R('hook', (a, top, t), (a, yc + 0.335, t), 0.007, 'b9bcb6', 0, 'metal')
        R('hook-bend', (a, yc + 0.36, t), (a + 0.035, yc + 0.315, t), 0.006, 'b9bcb6', 0, 'metal')

    R('duck-rail-f', (-1.62, 2.34, 0.40), (0.92, 2.34, 0.40), 0.013, '6a7072', 0, 'metal')
    R('duck-rail-w', (-1.46, 2.34, -0.72), (-1.46, 2.34, 0.42), 0.013, '6a7072', 0, 'metal')
    for a in (-0.88, -0.38, 0.12):
        duck(a, 0.40, 1.74, 'front', 1.0)
        hook(a, 0.40, 2.34, 1.74)
    duck(-1.34, 0.42, 1.72, 'corner', 1.04)
    hook(-1.34, 0.42, 2.34, 1.72)
    for t in (-0.42, -0.08):
        duck(-1.46, t, 1.76, 'west', 0.98)
        hook(-1.46, t, 2.34, 1.76)
    # Char siu strings and a slab of roast belly pork at the end of each run.
    siu_profile = [(-0.24, 0.06), (-0.18, 0.62), (-0.08, 0.95), (0.04, 1.0),
                   (0.14, 0.82), (0.21, 0.48), (0.24, 0.16)]
    for a in (0.52, 0.74):
        spin((a, 1.76, 0.40), siu_profile, 10, 0.095, 0.075, '7e2413', 0.14, 'painted')
        spin((a, 1.74, 0.40), [(-0.035, 1.01), (0.035, 1.01)], 10, 0.097, 0.077,
             'c98a5e', 0.06, 'painted')
        hook(a, 0.40, 2.34, 1.76)
    spin((-1.46, 1.78, -0.58), siu_profile, 10, 0.08, 0.13, '8a3319', 0.12, 'painted')
    hook(-1.46, -0.58, 2.34, 1.78)

    # enamel pendant shades with warm bulbs
    def pendant(a, t, shade_y, r=0.20):
        R('pendant-rod', (a, 2.52, t), (a, shade_y + 0.19, t), 0.009, '2e2c26', 0, 'metal')
        outer = [(0.0, r), (0.07, r * 0.87), (0.14, r * 0.52), (0.19, r * 0.26)]
        spin((a, shade_y, t), outer, 10, 1, 1, '1f3a36', 0.05, 'painted')
        inner = [(0.004, r * 0.97), (0.08, r * 0.78), (0.16, r * 0.32)]
        spin((a, shade_y, t), inner, 10, 1, 1, 'e6d3a4', 0.55, 'painted', flip=True)
        bulb = [(-0.05, 0.12), (-0.015, 0.75), (0.03, 0.6), (0.06, 0.14)]
        spin((a, shade_y + 0.04, t), bulb, 8, 0.045, 0.045, 'ffd9a0', 3.2, 'glass')

    pendant(-0.58, 0.10, 2.16, 0.21)
    pendant(-1.08, -0.38, 2.06, 0.18)
    pendant(0.95, -1.62, 2.18, 0.19)

    # bamboo steamers, bowls, bottles, plates
    def steamer(a, t, yb, r=0.19, h=0.085, lid=True, open_top=False, phase=0.0):
        spin((a, yb, t), [(0, r * 0.90), (h * 0.5, r), (h, r * 0.96)], 10, 1, 1,
             'b18e5c', 0, 'wood', phase=phase)
        spin((a, yb + h * 0.55, t), [(-0.008, r * 1.005), (0.012, r * 1.005)], 10, 1, 1,
             '7c5c36', 0, 'wood', phase=phase)
        if lid:
            spin((a, yb + h, t), [(0, r * 0.96), (0.025, r * 0.70), (0.05, r * 0.12)],
                 10, 1, 1, 'bb9a68', 0, 'wood', phase=phase)
        if open_top:
            for dx, dz in ((-0.07, 0.03), (0.06, -0.04), (0.0, 0.08)):
                spin((a + dx, yb + h + 0.015, t + dz),
                     [(-0.028, 0.3), (0.0, 0.85), (0.032, 0.15)],
                     8, 0.055, 0.055, 'f0e3c2', 0, 'painted')

    steamer(-1.52, 0.72, 1.09, 0.17, 0.08, True, False, 0.2)
    steamer(-1.50, 0.71, 1.225, 0.165, 0.08, True, False, 0.7)
    steamer(-1.51, 0.73, 1.36, 0.16, 0.075, True, False, 1.3)
    steamer(0.92, -1.92, 0.925, 0.20, 0.09, True, False, 0.4)
    steamer(0.90, -1.90, 1.065, 0.195, 0.09, True, False, 1.0)
    steamer(-0.36, -2.02, 0.895, 0.15, 0.07, False, True, 0.1)

    bowl_profile = [(0.0, 0.38), (0.02, 0.62), (0.05, 0.92), (0.075, 1.04)]

    def bowl(a, t, yb, scale=1.0, soup=None, col='e9e2cf'):
        ex = 0.105 * scale
        prof = [(dy * scale, r) for dy, r in bowl_profile]
        spin((a, yb, t), prof, 8, ex, ex, col, 0, 'painted')
        spin((a, yb + 0.052 * scale, t), [(-0.004, 0.16), (0.0, 0.92)], 8, ex, ex,
             soup or 'cfc3a4', 0, 'painted')
        spin((a, yb + 0.070 * scale, t), [(-0.006, 1.02), (0.004, 1.05)], 8, ex, ex,
             '33586b', 0, 'painted')

    bowl(0.68, 0.68, 1.09, 1.0, '8a4a26')
    bowl(0.69, 0.67, 1.13, 0.98, '8a4a26')
    bowl(0.67, 0.69, 1.17, 0.96, '7c3c1e')
    bowl(-1.47, -0.34, 1.09, 0.95)
    bowl(1.48, -2.00, 0.925, 1.05, '5d6b35')
    bowl(0.52, -1.80, 0.895, 0.9, '9c2d18')

    def bottle(a, t, yb, hgt, col, label='e6d3a8', r=0.033):
        spin((a, yb, t), [(0, 1.0), (hgt * 0.6, 1.0), (hgt * 0.85, 0.42), (hgt, 0.38)],
             8, r, r, col, 0.06, 'glass')
        spin((a, yb + hgt * 0.22, t), [(-0.004, 1.02), (hgt * 0.22, 1.02)], 8, r, r, label, 0, 'painted')
        spin((a, yb + hgt, t), [(-0.006, 1.05), (0.016, 0.8)], 8, r * 0.42, r * 0.42,
             '8f1d16', 0, 'painted')

    for i, a in enumerate((0.38, 0.55, 0.72)):
        bottle(a, 0.26, 1.318, 0.20 + 0.015 * (i % 2), ['6d1c10', '3c2410', '7a2d12'][i])
    bottle(-1.52, 0.20, 1.09, 0.21, '6d1c10')
    bottle(0.55, -2.20, 1.79, 0.18, '6d5a2a', r=0.029)
    bottle(0.95, -2.20, 1.79, 0.16, '41503e', r=0.029)

    def plate_stack(a, t, yb, n=4):
        for i in range(n):
            spin((a, yb + i * 0.018, t), [(0, 0.55), (0.008, 1.0), (0.016, 1.06)],
                 10, 0.11, 0.11, 'e3dac4' if i % 2 else 'd5cbb2', 0, 'painted')

    plate_stack(-0.95, 0.30, 1.318, 3)

    # Chopsticks in a holder, a small sauce bowl and a tissue box on the counter.
    spin((-1.20, 1.09, 0.30), [(0, 0.9), (0.09, 1.0)], 10, 0.045, 0.045, '33586b', 0, 'painted')
    for i in range(7):
        ang = i * 0.9
        R('chopstick', (-1.20, 1.17, 0.30),
          (-1.20 + 0.035 * math.cos(ang), 1.34, 0.30 + 0.035 * math.sin(ang)),
          0.0035, 'c9a86a', 0, 'wood')
    bowl(-0.10, 0.72, 1.09, 0.62, '7a2413')
    B('tissue', -1.05, 1.14, 0.74, 0.20, 0.10, 0.11, 'b9b09a', 0, 'painted')
    Q((-1.10, 1.19, 0.74), (-1.00, 1.19, 0.74), (-1.03, 1.27, 0.75), (-1.08, 1.26, 0.75),
      'efe6cc', 0, 'cloth')

    # Handwritten price tags on sticks along the display shelf.
    for a, hgt in ((-1.30, 1.30), (-0.45, 1.28), (0.35, 1.31)):
        R('tag-stick', (a, 1.32, 0.42), (a, hgt + 0.10, 0.44), 0.004, '7a6a4a', 0, 'wood')
        Q((a - 0.075, hgt + 0.02, 0.445), (a + 0.075, hgt + 0.02, 0.445),
          (a + 0.075, hgt + 0.12, 0.445), (a - 0.075, hgt + 0.12, 0.445), 'ead9ae', 0, 'painted')

    # kitchen along the back wall
    B('stove', -0.35, 0.52, -2.02, 1.85, 0.66, 0.62, '4c4f4d', 0, 'metal')
    B('stove-top', -0.35, 0.87, -2.02, 1.95, 0.045, 0.70, '6d7270', 0, 'metal')
    spin((-0.85, 0.89, -2.04), [(0, 0.92), (0.10, 1.0), (0.30, 1.0), (0.34, 0.94)],
         12, 0.27, 0.27, '8b9291', 0, 'metal')
    spin((-0.85, 1.23, -2.04), [(0, 1.02), (0.025, 0.95), (0.045, 0.55), (0.055, 0.10)],
         12, 0.26, 0.26, '7a8180', 0, 'metal')
    R('pot-handle', (-1.14, 1.12, -2.04), (-1.20, 1.20, -2.04), 0.012, '3a3d3c', 0, 'metal')
    R('pot-handle', (-0.56, 1.12, -2.04), (-0.50, 1.20, -2.04), 0.012, '3a3d3c', 0, 'metal')
    R('ladle', (-0.72, 1.18, -1.95), (-0.48, 1.42, -1.78), 0.007, 'b9bcb6', 0, 'metal')
    spin((-0.46, 1.42, -1.77), [(-0.015, 0.5), (0.0, 1.0), (0.02, 0.55)], 8, 0.045, 0.045,
         'a9aeab', 0, 'metal')
    # Wok with noodles and a small blue flame ring beneath it.
    spin((0.12, 0.93, -2.02), [(0, 0.30), (0.05, 0.72), (0.10, 1.0)], 12, 0.27, 0.27,
         '24272a', 0, 'metal')
    spin((0.12, 0.98, -2.02), [(-0.01, 0.25), (0.005, 0.88)], 12, 0.24, 0.24,
         'd9b96a', 0, 'painted')
    for i in range(5):
        ang = i * 1.25
        R('chopstick', (0.05, 1.02, -1.95),
          (0.05 + 0.20 * math.cos(ang + 0.6), 1.16, -1.95 + 0.16 * math.sin(ang)), 0.0035, 'c9a86a', 0, 'wood')
    for i in range(6):
        ang = i * math.pi / 3
        B('flame', 0.12 + 0.13 * math.cos(ang), 0.925, -2.02 + 0.13 * math.sin(ang),
          0.022, 0.035, 0.022, '7fb8d8', 1.6, 'glass')
    R('wok-handle', (0.38, 1.00, -2.02), (0.56, 1.06, -2.02), 0.011, '3a3d3c', 0, 'metal')
    # Back shelves with bottles, tins and stacked bowls.
    for sy in (1.74, 2.06):
        B('back-shelf', 0.85, sy, -2.20, 1.55, 0.04, 0.26, '5d4a36', 0, 'wood')
    bottle(1.25, -2.20, 2.08, 0.17, '7a3a1c', r=0.029)
    # Utensil rail under the upper shelf.
    R('utensil-rail', (0.20, 1.94, -2.16), (1.50, 1.94, -2.16), 0.008, '9aa09e', 0, 'metal')
    for a in (0.35, 0.65, 0.95, 1.25):
        R('utensil', (a, 1.94, -2.16), (a + 0.03, 1.72, -2.10), 0.005, 'b0b3ae', 0, 'metal')
        spin((a + 0.03, 1.70, -2.09), [(-0.02, 0.6), (0.01, 1.0), (0.035, 0.55)], 6, 0.04, 0.04,
             '9aa09e', 0, 'metal')

    # Prep table at the far end: chopping board, roast pork slab, cleaver.
    B('prep-top', 1.22, 0.90, -1.55, 0.92, 0.05, 1.05, '8a6a48', 0, 'wood')
    B('prep-shelf', 1.22, 0.38, -1.55, 0.82, 0.035, 0.92, '6d5638', 0, 'wood')
    for da in (-0.38, 0.38):
        for dt in (-0.44, 0.44):
            B('prep-leg', 1.22 + da, 0.53, -1.55 + dt, 0.05, 0.76, 0.05, '5d4a36', 0, 'wood')
    B('crate-under', 1.22, 0.55, -1.55, 0.55, 0.30, 0.60, '7a5c38', 0, 'wood')
    for dt in (-0.18, 0.0, 0.18):
        B('crate-slat', 1.22, 0.55, -1.55 + dt, 0.57, 0.045, 0.03, '93734a', 0, 'wood')
    B('board', 1.20, 0.945, -1.62, 0.62, 0.035, 0.42, 'c2a878', 0, 'wood')
    spin((1.18, 0.965, -1.62), [(0, 0.55), (0.045, 1.0), (0.075, 0.82), (0.09, 0.20)],
         10, 0.26, 0.16, '8a3319', 0.10, 'painted')
    spin((1.18, 1.045, -1.62), [(-0.006, 0.9), (0.004, 0.92)], 10, 0.20, 0.12,
         'c98a5e', 0.05, 'painted')
    for i in range(4):
        R('score', (0.98, 1.058, -1.74 + i * 0.08), (1.38, 1.058, -1.74 + i * 0.08),
          0.0035, '5d2010', 0, 'painted')
    B('cleaver-blade', 1.42, 0.98, -1.35, 0.20, 0.075, 0.018, 'aeb4b2', 0, 'metal')
    R('cleaver-handle', (1.32, 0.97, -1.35), (1.20, 0.97, -1.35), 0.012, '4a3421', 0, 'wood')

    # Wall fan on the back wall, rear doorway with a striped cloth curtain.
    fan_c = (-1.32, 2.16, -2.30)
    B('fan-motor', fan_c[0], fan_c[1], fan_c[2] - 0.04, 0.13, 0.13, 0.08, '4c5254', 0, 'metal')
    for k in range(3):
        ang = k * 2.09 + 0.5
        ca, sa = math.cos(ang), math.sin(ang)
        p1 = (fan_c[0] + 0.04 * ca - 0.045 * sa, fan_c[1] + 0.04 * sa + 0.045 * ca, fan_c[2])
        p2 = (fan_c[0] + 0.23 * ca - 0.085 * sa, fan_c[1] + 0.23 * sa + 0.085 * ca, fan_c[2])
        p3 = (fan_c[0] + 0.25 * ca + 0.05 * sa, fan_c[1] + 0.25 * sa - 0.05 * ca, fan_c[2])
        p4 = (fan_c[0] + 0.04 * ca + 0.05 * sa, fan_c[1] + 0.04 * sa - 0.05 * ca, fan_c[2])
        Q(p4, p3, p2, p1, '7d8a8c', 0, 'metal')
    for k in range(12):
        a1 = k * math.pi / 6
        a2 = (k + 1) * math.pi / 6
        R('fan-guard', (fan_c[0] + 0.27 * math.cos(a1), fan_c[1] + 0.27 * math.sin(a1), fan_c[2] + 0.02),
          (fan_c[0] + 0.27 * math.cos(a2), fan_c[1] + 0.27 * math.sin(a2), fan_c[2] + 0.02),
          0.004, '6d7476', 0, 'metal')
    B('door-dark', 1.38, 1.22, -2.36, 0.62, 2.05, 0.05, '1e1c18', 0, 'concrete')
    for i in range(6):
        a0 = 1.10 + i * 0.095
        wob1 = 0.018 * math.sin(i * 1.7)
        wob2 = 0.030 * math.sin(i * 1.7 + 0.8)
        Q((a0, 0.55, -2.28 + wob2), (a0 + 0.092, 0.55, -2.28 + wob2),
          (a0 + 0.092, 2.22, -2.30 + wob1), (a0, 2.22, -2.30 + wob1),
          '8a3325' if i % 2 else 'cfc0a0', 0, 'cloth')

    # Gas bottle, bucket and mop tucked behind the near counter return.
    spin((1.48, 0.20, -2.08), [(0, 0.72), (0.05, 1.0), (0.52, 1.0), (0.62, 0.72), (0.68, 0.30)],
         10, 0.20, 0.20, '2e5a5e', 0, 'metal')
    spin((1.48, 0.88, -2.08), [(-0.008, 1.02), (0.012, 1.02)], 10, 0.20, 0.20, '7a4a2c', 0, 'metal')
    B('gas-valve', 1.48, 0.93, -2.08, 0.07, 0.07, 0.07, '8b9291', 0, 'metal')
    spin((-1.48, 0.20, -1.05), [(0, 0.78), (0.26, 1.0)], 10, 0.19, 0.19, '6d7476', 0, 'metal')
    R('mop', (-1.52, 0.42, -1.12), (-1.30, 1.45, -1.30), 0.014, '8a6a48', 0, 'wood')
    Q((-1.56, 0.50, -1.10), (-1.54, 0.26, -1.14), (-1.42, 0.24, -1.12), (-1.38, 0.46, -1.08),
      '9a8a72', 0, 'cloth')
    # Two worn stools and a materials crate in the far-end gap.
    for sa, st, col in ((1.38, 0.42, 'a83a28'), (1.12, -0.12, '2e6b66')):
        B('stool-seat', sa, 0.47, st, 0.34, 0.045, 0.34, col, 0, 'painted')
        for da in (-0.13, 0.13):
            for dt in (-0.13, 0.13):
                R('stool-leg', (sa + da, 0.45, st + dt), (sa + da * 1.25, 0.20, st + dt * 1.25),
                  0.014, '7d8486', 0, 'metal')
    B('crate', 1.45, 0.36, -0.55, 0.48, 0.32, 0.48, '33586b', 0, 'painted')
    for i in range(5):
        B('crate-slot', 1.26 + i * 0.095, 0.36, -0.302, 0.045, 0.18, 0.01, '20272c', 0, 'painted')

    # panels: near-side lightbox, back menu, price card, open sign
    B('lightbox-case', -1.695, 1.86, -1.55, 0.07, 0.60, 1.16, '2b2f2e', 0, 'metal')
    B('lightbox-rim-t', -1.73, 2.165, -1.55, 0.02, 0.035, 1.20, '8f1d16', 0.25, 'painted')
    B('lightbox-rim-b', -1.73, 1.555, -1.55, 0.02, 0.035, 1.20, '8f1d16', 0.25, 'painted')
    panel((x - 1.738, 1.86, Z(-1.55)), 1.08, 0.54, (-1, 0, 0), _lightbox_art())
    R('lightbox-bracket', (-1.66, 2.20, -1.95), (-1.72, 2.30, -1.95), 0.009, '4c4f4d', 0, 'metal')
    R('lightbox-bracket', (-1.66, 2.20, -1.15), (-1.72, 2.30, -1.15), 0.009, '4c4f4d', 0, 'metal')
    # Small paper notice taped below the lightbox.
    Q((-1.736, 1.28, -1.86), (-1.736, 1.28, -1.52), (-1.736, 1.48, -1.50), (-1.736, 1.48, -1.84),
      'e8dcc0', 0, 'painted')

    B('backmenu-case', 0.72, 1.98, -2.30, 1.34, 0.62, 0.05, '3a2c1e', 0, 'wood')
    panel((x + 0.72, 1.98, Z(-2.27)), 1.26, 0.56, (0, 0, -s), _backmenu_art())

    # Keep the price card on the return panel, clear of the enamel artwork.
    B('pricecard-back', -1.699, 0.76, -0.08, 0.015, 0.38, 0.88, '5d4a36', 0, 'wood')
    panel((x-1.712, 0.76, Z(-0.08)), 0.82, 0.34, (-1,0,0), _pricecard_art())

    B('open-back', 1.30, 1.98, 0.72, 0.54, 0.26, 0.025, '2b201c', 0, 'metal')
    R('open-cord', (1.22, 2.11, 0.72), (1.22, 2.49, 0.72), 0.005, '2e2c26', 0, 'metal')
    R('open-cord', (1.38, 2.11, 0.72), (1.38, 2.49, 0.72), 0.005, '2e2c26', 0, 'metal')
    panel((x + 1.30, 1.98, Z(0.745)), 0.50, 0.22, (0, 0, -s), _open_art())

    # motivated warm lights (six)
    light(x - 0.58, 2.05, Z(0.10), 'ffb166', 3.0)    # front pendant pool
    light(x - 1.08, 1.98, Z(-0.38), 'ffc27d', 2.4)   # west display pendant
    light(x + 0.95, 2.08, Z(-1.62), 'ffb877', 2.2)   # kitchen pendant
    light(x - 1.80, 1.86, Z(-1.55), 'ffd9a0', 1.1)   # menu lightbox spill
    light(x - 0.40, 1.35, Z(0.92), 'ff9a4d', 1.3)    # counter front under awning
    light(x + 0.10, 1.45, Z(-1.95), 'ffd2a0', 1.7)   # stove and noodle pot
