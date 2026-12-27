"""Procedural festive details for the Kowloon night street.

Units are metres.  The callbacks follow district.py: box and rod take a
name first, light is a point light, and quad takes four absolute xyz
corners in perimeter order.  Only district material names are used.
"""
import math
import random

__all__ = ["lantern", "gutter"]


def _clamp01(v):
    return 0.0 if v < 0.0 else 1.0 if v > 1.0 else v


def _mix_rgb(a, b, t):
    t = _clamp01(t)
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def _hex(rgb):
    return "%02x%02x%02x" % tuple(max(0, min(255, int(round(c)))) for c in rgb)


def _scaled(rgb, f):
    return _hex(tuple(c * f for c in rgb))


def _hash01(*vals):
    s = 0.0
    for v in vals:
        s += float(v) * 12.9898
    x = math.sin(s) * 43758.5453
    return x - math.floor(x)


# lantern
# Vertical profile of the silk body: (height fraction, radius fraction).
_PROFILE = (
    (-1.00, 0.34), (-0.86, 0.60), (-0.68, 0.82), (-0.46, 0.94),
    (-0.22, 1.00), (0.00, 1.00), (0.22, 0.98), (0.46, 0.92),
    (0.68, 0.80), (0.86, 0.58), (1.00, 0.33),
)

# Carmine silk grading: dark crimson at the ends, hot gold at the belly.
_SILK_STOPS = (
    (-1.00, (96, 12, 20)),
    (-0.55, (165, 22, 22)),
    (-0.22, (226, 62, 22)),
    (0.00, (255, 150, 45)),
    (0.22, (238, 88, 28)),
    (0.55, (180, 28, 24)),
    (1.00, (102, 13, 22)),
)


def _silk_color(s):
    for i in range(len(_SILK_STOPS) - 1):
        s0, c0 = _SILK_STOPS[i]
        s1, c1 = _SILK_STOPS[i + 1]
        if s <= s1:
            return _mix_rgb(c0, c1, (s - s0) / max(1e-6, s1 - s0))
    return _SILK_STOPS[-1][1]


def _ring_points(cx, cy, cz, radius, count, rot, y_wobble=0.0):
    pts = []
    for k in range(count):
        a = rot + 2.0 * math.pi * k / count
        pts.append((cx + radius * math.cos(a),
                    cy + y_wobble * math.sin(a * 3.0),
                    cz + radius * math.sin(a)))
    return pts


def _band(quad, lower, upper, colors, glow, mat):
    """One outward facing frustum band between two equal rings."""
    n = len(lower)
    for k in range(n):
        k2 = (k + 1) % n
        quad(lower[k], upper[k], upper[k2], lower[k2],
             colors[k % len(colors)], glow, mat)


def lantern(box, rod, light, quad, x, y, z, sz):
    """A ribbed carmine silk lantern.

    At sz=0.25 the silk body is 0.47 m high and 0.36 m wide.
    Per lantern this emits about 528 quads and 179 rods.
    """
    s = float(sz)
    half_h = 0.94 * s          # 0.235 m at sz 0.25
    r_max = 0.72 * s           # 0.180 m at sz 0.25
    gores = 14
    per_gore = 3
    around = gores * per_gore
    levels = len(_PROFILE)
    seed = x * 1.37 + z * 2.11 + y * 0.71
    rot = 0.9 * _hash01(seed, 4.7)

    # Vertex grid.  Points at each gore boundary are pulled in to make
    # the creases; the two flank points of each gore stay full.
    pts = []
    thetas = []
    shapes = []
    for k in range(around):
        thetas.append(rot + 2.0 * math.pi * k / around)
        shapes.append(math.sin(math.pi * ((k % per_gore) / per_gore)))
    for (sf, rf) in _PROFILE:
        belly = 0.55 + 0.45 * rf
        row = []
        for k in range(around):
            gore = k // per_gore
            shape = shapes[k]
            r = r_max * rf
            r *= 1.0 - (0.040 + 0.045 * belly) * (1.0 - shape) ** 1.3
            r *= 1.0 + 0.010 * math.sin(gore * 2.17 + seed)
            # Bulged panels reach a little past the ends: scalloped hem.
            y_off = shape * 0.020 * s * (sf ** 3)
            row.append((x + r * math.cos(thetas[k]),
                        y + sf * half_h + y_off,
                        z + r * math.sin(thetas[k])))
        pts.append(row)

    # Silk panels: gold light strongest at the belly bulges, falling
    # smoothly to dark crimson in the creases and toward both ends.
    for i in range(levels - 1):
        s_mid = 0.5 * (_PROFILE[i][0] + _PROFILE[i + 1][0])
        base = _silk_color(s_mid)
        vert_glow = 0.45 + 2.05 * (max(0.0, math.cos(s_mid * math.pi * 0.5)) ** 1.35)
        for k in range(around):
            k2 = (k + 1) % around
            gore = k // per_gore
            avg_shape = 0.5 * (shapes[k] + shapes[k2])
            vary = 0.93 + 0.14 * _hash01(seed, gore * 3.1, i * 0.7)
            vary *= 0.97 + 0.05 * math.sin(s_mid * 9.0 + gore * 1.3 + seed)
            bright = (0.48 + 0.62 * avg_shape) * vary
            glow = vert_glow * (0.45 + 0.65 * avg_shape)
            glow = min(2.65, max(0.15, glow * (0.92 + 0.10 * _hash01(gore, seed))))
            quad(pts[i][k], pts[i + 1][k], pts[i + 1][k2], pts[i][k2],
                 _scaled(base, bright), glow, 'cloth')

    # Thin dark ribs standing in every crease, following the belly.
    rib_cols = ('381016', '2d0c12', '44141a')
    rib_off = 0.006 * s
    rib_r = 0.0075 * s
    for gore in range(gores):
        k = gore * per_gore
        a = thetas[k]
        ca, sa = math.cos(a), math.sin(a)
        col = rib_cols[gore % len(rib_cols)]
        prev = None
        for i in range(levels):
            px, py, pz = pts[i][k]
            cur = (x + (px - x) + rib_off * ca,
                   py,
                   z + (pz - z) + rib_off * sa)
            if prev is not None:
                rod('lantern-rib', prev, cur, rib_r, col, 0.0, 'wood')
            prev = cur

    # Gold collars over both openings, with a narrow bone ring beyond.
    golds = ('c9972f', 'b98a34', 'd9ad4a', 'bd9136')
    bones = ('e3d3ae', 'd8c49c')
    top_y = y + half_h
    bot_y = y - half_h
    # Top: silk edge, gold band, bone band, in that order upward.
    low = _ring_points(x, top_y - 0.016 * s, z, 0.262 * s, 28, rot)
    high = _ring_points(x, top_y + 0.058 * s, z, 0.212 * s, 28, rot)
    _band(quad, low, high, golds, 0.22, 'metal')
    low2 = _ring_points(x, top_y + 0.058 * s, z, 0.212 * s, 14, rot + 0.11)
    high2 = _ring_points(x, top_y + 0.098 * s, z, 0.188 * s, 14, rot + 0.11)
    _band(quad, low2, high2, bones, 0.08, 'painted')
    # Bottom: bone band, gold band, silk edge, downward.
    low3 = _ring_points(x, bot_y - 0.098 * s, z, 0.188 * s, 14, rot + 0.11)
    high3 = _ring_points(x, bot_y - 0.058 * s, z, 0.212 * s, 14, rot + 0.11)
    _band(quad, low3, high3, bones, 0.08, 'painted')
    low4 = _ring_points(x, bot_y - 0.058 * s, z, 0.212 * s, 28, rot)
    high4 = _ring_points(x, bot_y + 0.016 * s, z, 0.264 * s, 28, rot)
    _band(quad, low4, high4, golds, 0.22, 'metal')

    # Bone bead below the lantern, built as two small frustum bands.
    bead_cy = bot_y - 0.190 * s
    bead_top = _ring_points(x, bead_cy + 0.062 * s, z, 0.048 * s, 12, rot)
    bead_mid = _ring_points(x, bead_cy, z, 0.074 * s, 12, rot)
    bead_bot = _ring_points(x, bead_cy - 0.062 * s, z, 0.044 * s, 12, rot)
    _band(quad, bead_bot, bead_mid, bones, 0.10, 'painted')
    _band(quad, bead_mid, bead_top, bones, 0.10, 'painted')
    rod('lantern-pin', (x, bot_y - 0.060 * s, z),
        (x, bead_cy + 0.062 * s, z), 0.010 * s, 'c9972f', 0.15, 'metal')

    # Ornamental knot: two crossed diamond loops in dark crimson cord.
    knot_top_y = bead_cy - 0.062 * s
    knot_cy = knot_top_y - 0.105 * s
    knot_bot_y = knot_cy - 0.095 * s
    rod('lantern-pin', (x, knot_top_y, z), (x, knot_cy + 0.095 * s, z),
        0.010 * s, '7e1220', 0.05, 'cloth')
    for axis in (0, 1):
        tip_a = [x, knot_cy + 0.095 * s, z]
        tip_b = [x, knot_bot_y, z]
        side_a = [x, knot_cy, z]
        side_b = [x, knot_cy, z]
        if axis == 0:
            side_a[2] += 0.058 * s
            side_b[2] -= 0.058 * s
        else:
            side_a[0] += 0.058 * s
            side_b[0] -= 0.058 * s
        corners = [tuple(tip_a), tuple(side_a), tuple(tip_b), tuple(side_b)]
        for j in range(4):
            rod('lantern-knot', corners[j], corners[(j + 1) % 4],
                0.013 * s, '7e1220' if j % 2 else '8e1622', 0.05, 'cloth')

    # Tassel: independent strands of uneven length from the knot.
    strands = 11
    for i in range(strands):
        a = rot + 2.0 * math.pi * i / strands + 0.18 * math.sin(i * 2.3 + seed)
        ca, sa = math.cos(a), math.sin(a)
        length = (0.56 + 0.13 * _hash01(seed, i * 1.71)) * s
        start = (x + 0.030 * s * ca, knot_bot_y + 0.008 * s, z + 0.030 * s * sa)
        mid = (x + 0.075 * s * ca,
               knot_bot_y - 0.55 * length,
               z + 0.075 * s * sa)
        tip = (x + 0.105 * s * ca + 0.012 * s * math.sin(i * 3.7),
               knot_bot_y - length,
               z + 0.105 * s * sa)
        col = 'b98a34' if i % 5 == 4 else ('8e1622' if i % 2 else '7e1220')
        rod('lantern-tassel', start, mid, 0.0075 * s, col, 0.06, 'cloth')
        rod('lantern-tassel', mid, tip, 0.0065 * s, col, 0.06, 'cloth')

    # Gold bail loop over the top cap, then the cord up to height 2.7.
    cap_top = top_y + 0.098 * s
    apex_y = cap_top + 0.150 * s
    bail_pts = []
    for j in range(6):
        f = j / 5.0
        ang = math.pi * f
        bail_pts.append((x,
                         cap_top + math.sin(ang) * 0.150 * s,
                         z + math.cos(ang) * 0.150 * s))
    for j in range(5):
        a_pt, b_pt = bail_pts[j], bail_pts[j + 1]
        # Bail endpoints sit on the bone ring either side of the cap.
        if j == 0:
            a_pt = (x, cap_top, z + 0.150 * s)
        if j == 4:
            b_pt = (x, cap_top, z - 0.150 * s)
        rod('lantern-bail', a_pt, b_pt, 0.012 * s, 'c9972f', 0.15, 'metal')
    cord_top = 2.7 if apex_y < 2.62 else apex_y + 0.10
    cord_mid = (x + 0.010 * s, 0.5 * (apex_y + cord_top), z + 0.030 * s)
    rod('lantern-cord', (x, apex_y, z), cord_mid, 0.009 * s,
        '1c1714', 0.0, 'cloth')
    rod('lantern-cord', cord_mid, (x, cord_top, z), 0.009 * s,
        '1c1714', 0.0, 'cloth')

    # Warm light from within, spilling honey colour onto nearby surfaces.
    light(x, y, z, 'ffab4a', 1.7 * (s / 0.25))


# gutter
_LEAF_COLS = (
    '3a4426', '46502c', '2e3b22', '37402e', '4a4630',
    '5a4a2c', '6b5a33', '3d3325', '2c3524',
)
_FLECK_COLS = (
    '3a4426', '4a4630', '5a4a2c', '4c443a', '55534c', '33291f', '6b5a33',
)
_PAPER_COLS = ('6f675a', '7d7466', '655c50', '8a7f6d', '5d564c')
_gutter_calls = [0]


def _flat_pt(cx, cz, ang, along, across, y):
    ca, sa = math.cos(ang), math.sin(ang)
    return (cx + along * ca - across * sa,
            y,
            cz + along * sa + across * ca)


def _leaf(quad, rng, cx, cz):
    ang = rng.uniform(0.0, 2.0 * math.pi)
    length = rng.uniform(0.032, 0.072)
    width = length * rng.uniform(0.36, 0.52)
    lift = rng.uniform(0.000, 0.005)
    side_lift = rng.uniform(0.001, 0.006)
    tip_a = _flat_pt(cx, cz, ang, -0.5 * length, 0.0, 0.010)
    tip_b = _flat_pt(cx, cz, ang, 0.5 * length, 0.0, 0.010 + lift)
    side_a = _flat_pt(cx, cz, ang, 0.0, 0.5 * width, 0.010 + side_lift)
    side_b = _flat_pt(cx, cz, ang, 0.0, -0.5 * width, 0.010 + side_lift * 0.6)
    quad(tip_a, side_a, tip_b, side_b,
         rng.choice(_LEAF_COLS), 0.0, 'cloth')


def _fleck(quad, rng, cx, cz):
    ang = rng.uniform(0.0, 2.0 * math.pi)
    length = rng.uniform(0.008, 0.024)
    width = length * rng.uniform(0.35, 0.6)
    tip_a = _flat_pt(cx, cz, ang, -0.5 * length, 0.0, 0.010)
    tip_b = _flat_pt(cx, cz, ang, 0.5 * length, 0.0, 0.010)
    side_a = _flat_pt(cx, cz, ang, 0.0, 0.5 * width, 0.011)
    side_b = _flat_pt(cx, cz, ang, 0.0, -0.5 * width, 0.011)
    quad(tip_a, side_a, tip_b, side_b,
         rng.choice(_FLECK_COLS), 0.0, 'cloth')


def _paper(quad, rod, rng, cx, cz):
    ang = rng.uniform(0.0, 2.0 * math.pi)
    length = rng.uniform(0.085, 0.150)
    width = rng.uniform(0.055, 0.095)
    hl, hw = 0.5 * length, 0.5 * width
    curl = rng.uniform(0.004, 0.014)
    a = _flat_pt(cx, cz, ang, -hl, -hw, 0.010)
    b = _flat_pt(cx, cz, ang, -hl, hw, 0.010 + curl * 0.5)
    c = _flat_pt(cx, cz, ang, hl, hw, 0.010 + curl)
    d = _flat_pt(cx, cz, ang, hl, -hw, 0.010)
    base = rng.choice(_PAPER_COLS)
    quad(a, b, c, d, base, 0.0, 'painted')
    if rng.random() < 0.65:
        # A flap folded back along the far long edge, damp and irregular.
        flap = rng.uniform(0.35, 0.55) * width
        fold = rng.uniform(0.45, 0.95)
        top_y = 0.010 + curl * 0.5 + flap * fold
        far = hw + flap * math.sqrt(max(0.05, 1.0 - fold * fold))
        b2 = _flat_pt(cx, cz, ang, -hl, far, top_y)
        c2 = _flat_pt(cx, cz, ang, hl, far, top_y + curl * 0.4)
        under = (128, 118, 102) if base == '6f675a' else (104, 96, 84)
        quad(b, b2, c2, c, _hex(under), 0.0, 'painted')
        rod('wet-paper-fold', b, c, 0.0016, '4c443a', 0.0, 'cloth')


def gutter(box, rod, quad):
    """Rain carried leaves, flecks and damp paper in both gutters.

    Debris sits at y=0.01, |z| between 2.34 and 3.04, x between -4
    and 12, in sparse clumps with bare wet asphalt between them.
    Roughly 590 quads in total; the box callback is not needed here.
    """
    _gutter_calls[0] += 1
    rng = random.Random(917263 + 7919 * _gutter_calls[0])
    for side in (-1, 1):
        # Elongated clumps washed along the street, gaps between them.
        centres = []
        for i in range(15):
            centres.append(-3.7 + i * (15.4 / 14.0) + rng.uniform(-0.35, 0.35))
        for cx0 in centres:
            cz0 = side * rng.uniform(2.48, 2.92)
            n_leaf = rng.choice((2, 3, 4, 5, 6, 7, 9))
            for _ in range(n_leaf):
                lx = min(11.95, max(-3.95, cx0 + rng.gauss(0.0, 0.24)))
                lz = side * min(3.02, max(2.38, abs(cz0 + rng.gauss(0.0, 0.055))))
                _leaf(quad, rng, lx, lz)
            for _ in range(rng.choice((4, 5, 6, 8))):
                lx = min(11.95, max(-3.95, cx0 + rng.gauss(0.0, 0.30)))
                lz = side * min(3.02, max(2.38, abs(cz0 + rng.gauss(0.0, 0.07))))
                _fleck(quad, rng, lx, lz)
        # Sparse singles drifted between the clumps.
        for _ in range(55):
            _leaf(quad, rng, rng.uniform(-3.9, 11.9),
                  side * rng.uniform(2.40, 3.00))
        for _ in range(110):
            _fleck(quad, rng, rng.uniform(-3.9, 11.9),
                   side * rng.uniform(2.38, 3.02))
        # A few pieces of damp folded paper, never piled up.
        for _ in range(8):
            _paper(quad, rod, rng, rng.uniform(-3.5, 11.5),
                   side * rng.uniform(2.50, 2.95))
        # Short twigs caught in the gutter.
        for _ in range(9):
            cx = rng.uniform(-3.8, 11.8)
            cz = side * rng.uniform(2.45, 2.98)
            ang = rng.uniform(-0.5, 0.5) + (0.0 if rng.random() < 0.7 else 1.2)
            half = rng.uniform(0.035, 0.085)
            p1 = (cx - half * math.cos(ang), 0.012, cz - half * math.sin(ang))
            p2 = (cx + half * math.cos(ang), 0.012, cz + half * math.sin(ang))
            rod('gutter-twig', p1, p2, rng.uniform(0.0018, 0.0030),
                '33291f', 0.0, 'wood')
