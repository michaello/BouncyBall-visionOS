"""Electronics repair shop shutter replacement: half-closed night workshop.

Interior behind the shopfront at x=4, s=+1.  A ribbed security gate is
pulled down over the far half of the frontage, the roller shutter hangs
overhead over the open half, and a crowded repair bench fills the inside:
stacks of CRT televisions, one noisy analog screen, a small screen
showing a scanlined harbour sunset, and warm lamplight.
"""

import math
import random

from PIL import Image, ImageDraw, ImageFilter


def _noise_screen():
    """Muted greenish-cyan analog static with a rolling band. Very dark."""
    rng = random.Random(807)
    small = Image.new("RGB", (120, 90), "#0d2226")
    px = small.load()
    for yy in range(90):
        for xx in range(120):
            n = rng.randrange(70)
            warm = rng.randrange(14)
            px[xx, yy] = (14 + n // 3 + warm, 44 + n, 46 + n - warm // 2)
    im = small.resize((320, 240), Image.Resampling.BILINEAR)
    d = ImageDraw.Draw(im)
    # Dim rolling band and a soft off-centre bright patch, kept low.
    d.rectangle((0, 96, 319, 138), fill="#2c5a58")
    glow = Image.new("RGB", im.size, "#000000")
    gd = ImageDraw.Draw(glow)
    gd.ellipse((70, 66, 250, 176), fill="#3a6a62")
    glow = glow.filter(ImageFilter.GaussianBlur(18))
    from PIL import ImageChops
    im = ImageChops.add(im, glow)
    for yy in range(0, 240, 3):
        d.line((0, yy, 319, yy), fill="#0a1a1c")
    for yy in (40, 180):  # dark vignette bands
        d.rectangle((0, yy - 6, 319, yy + 5), fill="#0b1e20")
    return im


def _sunset_screen():
    """Original harbour sunset illustration, scanlined and dim."""
    W, H = 256, 200
    im = Image.new("RGB", (W, H))
    top = (16, 36, 50)
    mid = (84, 62, 58)
    low = (112, 74, 54)
    px = im.load()
    for yy in range(H):
        t = yy / H
        if t < 0.55:
            f = t / 0.55
            c = tuple(int(top[i] + (mid[i] - top[i]) * f) for i in range(3))
        else:
            f = (t - 0.55) / 0.45
            c = tuple(int(mid[i] + (low[i] - mid[i]) * f) for i in range(3))
        for xx in range(W):
            px[xx, yy] = c
    d = ImageDraw.Draw(im)
    d.ellipse((116, 78, 172, 134), fill="#8f6f4c")          # low sun
    d.ellipse((128, 90, 160, 122), fill="#a07a52")
    d.rectangle((0, 126, W, 128), fill="#3a3f42")           # horizon
    sky = [(0, 126), (0, 108), (26, 108), (26, 96), (44, 96), (44, 118),
           (66, 118), (66, 88), (84, 88), (84, 122), (140, 122), (140, 104),
           (158, 104), (158, 126), (256, 126)]
    d.polygon(sky, fill="#10181c")                          # skyline silhouette
    d.rectangle((196, 70, 200, 126), fill="#10181c")        # crane mast
    d.line((198, 74, 238, 96), fill="#10181c", width=3)
    d.line((198, 74, 162, 96), fill="#10181c", width=2)
    d.polygon([(38, 146), (82, 146), (72, 156), (46, 156)], fill="#0e1418")  # junk hull
    d.polygon([(60, 146), (60, 116), (78, 146)], fill="#16222a")             # sail
    rng = random.Random(41)
    for _ in range(70):                                     # water glints
        yy = rng.randrange(132, 196)
        xx = rng.randrange(6, 240)
        ln = rng.randrange(4, 20)
        d.line((xx, yy, min(W - 4, xx + ln), yy), fill="#5c5548", width=1)
    for yy in range(0, H, 3):
        d.line((0, yy, W - 1, yy), fill="#1c2422")
    for i in range(10):                                     # vignette frame
        d.rectangle((i, i, W - 1 - i, H - 1 - i), outline="#141c1e")
    return im


def _chart_poster():
    """Dark service-chart poster: schematic lines, a tube diagram, bar text."""
    im = Image.new("RGB", (224, 288), "#2a251e")
    d = ImageDraw.Draw(im)
    d.rectangle((6, 6, 217, 281), outline="#5c5240", width=3)
    d.rectangle((18, 16, 206, 44), fill="#3d3428")
    for i, w in enumerate((120, 150, 90, 140, 70)):
        y = 60 + i * 13
        d.rectangle((22, y, 22 + w, y + 5), fill="#6a6250")
    d.ellipse((70, 140, 154, 224), outline="#71806e", width=3)     # tube outline
    d.ellipse((94, 168, 130, 206), outline="#71806e", width=2)
    d.line((112, 140, 112, 168), fill="#71806e", width=2)
    d.line((112, 206, 112, 238), fill="#71806e", width=2)
    for x in (52, 172):
        d.rectangle((x, 150, x + 26, 214), outline="#7a6544", width=2)
        for k in range(4):
            d.line((x + 4, 166 + k * 12, x + 22, 166 + k * 12), fill="#7a6544", width=2)
    d.line((30, 250, 194, 250), fill="#5c5240", width=2)
    d.rectangle((150, 258, 196, 274), outline="#6e3a34", width=2)
    return im


def _calendar_poster():
    im = Image.new("RGB", (200, 260), "#27241f")
    d = ImageDraw.Draw(im)
    d.rectangle((5, 5, 194, 254), outline="#5a5040", width=3)
    d.rectangle((14, 14, 185, 52), fill="#40342a")
    for i in range(3):
        d.rectangle((22, 22 + i * 11, 22 + (110 - i * 30), 27 + i * 11), fill="#6e6250")
    for r in range(5):
        for c in range(7):
            x, y = 18 + c * 24, 68 + r * 30
            d.rectangle((x, y, x + 18, y + 22), outline="#4e4638", width=1)
            d.line((x + 3, y + 12, x + 12, y + 12), fill="#4e4638", width=1)
    d.ellipse((104, 128, 116, 140), outline="#7a4038", width=2)
    return im


def _notice():
    """Weathered taped notice for the gate. Dark, worn, low contrast."""
    im = Image.new("RGB", (200, 248), "#38312a")
    d = ImageDraw.Draw(im)
    rng = random.Random(9)
    for _ in range(500):
        x, y = rng.randrange(198), rng.randrange(246)
        d.point((x, y), fill="#2e2921")
    d.rectangle((8, 8, 191, 239), outline="#5c5244", width=3)
    d.rectangle((16, 16, 184, 46), fill="#463a30")
    for i, w in enumerate((130, 152, 96, 142, 118, 64)):
        y = 60 + i * 16
        d.rectangle((20, y, 20 + w, y + 6), fill="#6e6353")
    d.ellipse((138, 188, 182, 232), outline="#6e4038", width=3)
    d.line((146, 210, 174, 210), fill="#6e4038", width=2)
    return im


def build(box, rod, light, panel, quad, x, s):
    rng = random.Random(807)

    def B(name, cx, cy, cz, w, h, dep, col, g=0, mat="metal"):
        box(name, cx, cy, cz, w, h, dep, col, g, mat)

    def R(a, b, rad, col, g=0, mat="metal", name="rod"):
        rod(name, a, b, rad, col, g, mat)

    def Qz(z, x0, x1, y0, y1, col, g=0, mat="metal"):       # faces -Z (street)
        quad((x0, y0, z), (x0, y1, z), (x1, y1, z), (x1, y0, z), col, g, mat)

    def Qzb(z, x0, x1, y0, y1, col, g=0, mat="metal"):      # faces +Z (back)
        quad((x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z), col, g, mat)

    def Qx(px, z0, z1, y0, y1, col, g=0, mat="metal"):      # faces -X (up-street)
        quad((px, y0, z1), (px, y1, z1), (px, y1, z0), (px, y0, z0), col, g, mat)

    def cable(a, b, sag, col="191d20", rad=0.011, segs=8):
        prev = a
        for k in range(1, segs + 1):
            f = k / segs
            p = (a[0] + (b[0] - a[0]) * f,
                 a[1] + (b[1] - a[1]) * f - 4 * f * (1 - f) * sag,
                 a[2] + (b[2] - a[2]) * f)
            R(prev, p, rad, col, 0, "cloth", "cable")
            prev = p

    # room shell: floor, back and side walls, ceiling (all interior)
    B("floor", x, 0.10, 5.22, 3.48, 0.12, 3.15, "3b3833", 0, "tile")
    for i in range(7):   # worn floor tiles, slight tone steps
        B("floor-tile", x - 1.5 + i * 0.5, 0.165, 4.6, 0.46, 0.012, 0.9,
          "443f38" if i % 2 else "39352f", 0, "tile")
    B("back-wall", x, 1.33, 6.74, 3.48, 2.34, 0.12, "49413a", 0, "tile")
    B("right-wall", x + 1.68, 1.33, 5.22, 0.12, 2.34, 3.15, "453e38", 0, "tile")
    B("left-wall-rear", x - 1.70, 1.33, 5.95, 0.12, 2.34, 1.7, "3e3a34", 0, "tile")
    B("ceiling", x, 2.47, 5.22, 3.48, 0.08, 3.15, "322e2b", 0, "concrete")
    for bz in (4.3, 5.3, 6.3):
        B("ceiling-beam", x, 2.38, bz, 3.4, 0.09, 0.12, "2c2622", 0, "wood")
    # damp stains on the back wall
    Qz(6.675, x - 1.2, x - 0.5, 1.6, 2.3, "3a332c", 0, "tile")
    Qz(6.675, x + 0.7, x + 1.3, 0.5, 1.1, "3d352d", 0, "tile")

    # front frame around the replacement opening
    B("post-l", x - 1.70, 1.32, 3.67, 0.1, 2.36, 0.12, "2b2f33")
    B("post-mid", x + 0.02, 1.32, 3.67, 0.1, 2.36, 0.12, "2b2f33")
    B("post-r", x + 1.70, 1.32, 3.67, 0.1, 2.36, 0.12, "2b2f33")
    B("header", x, 2.45, 3.68, 3.48, 0.12, 0.14, "2b2f33")
    B("threshold", x, 0.17, 3.72, 3.48, 0.05, 0.22, "4a4a44", 0, "metal")

    # roller shutter overhead over the open half (near side)
    sx0, sx1 = x - 1.66, x - 0.06
    for i in range(7):
        y0 = 2.08 + i * 0.06
        Qz(3.70, sx0, sx1, y0, y0 + 0.058, "3a434c" if i % 2 else "323b44", 0, "metal")
    B("shutter-bar", (sx0 + sx1) / 2, 2.05, 3.71, sx1 - sx0, 0.05, 0.05, "272e36")
    # curled roll at the shutter's bottom edge, in series around the X axis
    roll_pts = [(2.08, 3.70), (1.99, 3.68), (1.92, 3.72), (1.90, 3.80),
                (1.93, 3.87), (2.00, 3.90), (2.06, 3.87)]
    for i in range(len(roll_pts) - 1):
        (ya, za), (yb, zb) = roll_pts[i], roll_pts[i + 1]
        quad((sx0, ya, za), (sx1, ya, za), (sx1, yb, zb), (sx0, yb, zb),
             "36404a" if i % 2 else "2e3741", 0, "metal")
    B("shutter-housing", (sx0 + sx1) / 2, 2.44, 3.84, sx1 - sx0 + 0.1, 0.14, 0.2, "2c333b")
    R((sx1 - 0.12, 2.42, 3.78), (sx1 - 0.12, 2.12, 3.86), 0.012, "232830", 0, "metal", "crank")
    R((sx1 - 0.12, 2.12, 3.86), (sx1 - 0.02, 2.12, 3.86), 0.012, "232830", 0, "metal", "crank")

    # ribbed security gate pulled down over the far half
    gx0, gx1 = x + 0.08, x + 1.66
    B("gate-panel", (gx0 + gx1) / 2, 0.73, 3.70, gx1 - gx0, 1.14, 0.05, "333d47")
    for i in range(13):   # vertical ribs on the solid lower gate
        rx = gx0 + 0.12 + i * 0.125
        if x + 0.55 < rx < x + 1.05:   # gap behind the taped notice
            continue
        B("gate-rib", rx, 0.73, 3.665, 0.04, 1.08, 0.035, "47535c")
    B("gate-rail", (gx0 + gx1) / 2, 1.33, 3.68, gx1 - gx0, 0.07, 0.06, "272e36")
    B("gate-lockbar", (gx0 + gx1) / 2, 0.32, 3.65, gx1 - gx0 - 0.1, 0.06, 0.04, "22282f")
    # upper grille: verticals, rails and a sparse diagonal lattice
    for i in range(12):
        vx = gx0 + 0.07 + i * 0.135
        B("grille-v", vx, 1.86, 3.69, 0.028, 1.04, 0.03, "3d4750")
    for ry in (1.58, 2.12):
        B("grille-h", (gx0 + gx1) / 2, ry, 3.69, gx1 - gx0 - 0.04, 0.035, 0.03, "3d4750")
    for i in range(6):
        dx = gx0 + 0.08 + i * 0.26
        R((dx, 1.38, 3.70), (dx + 0.24, 2.36, 3.70), 0.009, "333d47", 0, "metal", "grille-diag")
        R((dx + 0.24, 1.38, 3.70), (dx, 2.36, 3.70), 0.009, "333d47", 0, "metal", "grille-diag")
    # padlock and hasp
    B("padlock", x + 0.86, 0.82, 3.63, 0.09, 0.11, 0.035, "5a5244")
    R((x + 0.83, 0.87, 3.63), (x + 0.83, 0.94, 3.63), 0.009, "6a6a66", 0, "metal", "shackle")
    R((x + 0.89, 0.87, 3.63), (x + 0.89, 0.94, 3.63), 0.009, "6a6a66", 0, "metal", "shackle")
    R((x + 0.83, 0.94, 3.63), (x + 0.89, 0.94, 3.63), 0.009, "6a6a66", 0, "metal", "shackle")
    # rusty wear patches low on the gate
    for wx, wy, ww, wh in ((0.3, 0.45, 0.3, 0.16), (1.25, 0.6, 0.22, 0.3), (0.9, 0.22, 0.36, 0.1)):
        Qz(3.672, gx0 + wx, gx0 + wx + ww, wy, wy + wh, "4a3628", 0, "metal")
    # taped notice on the gate, very dark
    B("notice-back", x + 0.80, 0.78, 3.665, 0.5, 0.62, 0.015, "38312a", 0, "painted")
    panel((x + 0.80, 0.78, 3.655), 0.46, 0.58, (0, 0, -1), _notice())
    for tx in (x + 0.60, x + 1.00):   # tape strips
        B("tape", tx, 1.10, 3.65, 0.09, 0.03, 0.012, "4c4438", 0, "painted")

    # benches
    # main bench along the right wall, top y~0.98
    B("bench-top", x + 1.28, 0.94, 5.35, 0.78, 0.07, 2.9, "5a4632", 0, "wood")
    B("bench-shelf", x + 1.28, 0.38, 5.35, 0.7, 0.04, 2.7, "4a3a28", 0, "wood")
    for lz in (4.05, 6.65):
        for lx in (x + 0.95, x + 1.60):
            B("bench-leg", lx, 0.5, lz, 0.06, 0.8, 0.06, "2e2c28")
    for i in range(4):    # drawer fronts facing -X
        dz = 4.35 + i * 0.62
        B("drawer", x + 0.90, 0.72, dz, 0.03, 0.34, 0.52, "54432e", 0, "wood")
        R((x + 0.875, 0.72, dz - 0.12), (x + 0.875, 0.72, dz + 0.12), 0.012, "8a8478", 0, "metal", "handle")
    # back bench along the rear wall
    B("backbench-top", x - 0.1, 0.92, 6.42, 3.1, 0.06, 0.52, "52402e", 0, "wood")
    for lx in (x - 1.5, x - 0.1, x + 1.3):
        B("backbench-leg", lx, 0.5, 6.42, 0.07, 0.8, 0.4, "2e2c28")
    B("backbench-shelf", x - 0.1, 0.3, 6.42, 3.0, 0.04, 0.44, "43331f", 0, "wood")

    # CRT helper, screen facing -X
    def crt_x(cx, cy, cz, dep, wid, hgt, body, screen_art=None, live=False):
        B("crt-body", cx, cy, cz, dep, hgt, wid, body, 0, "painted")
        fx = cx - dep / 2
        B("crt-neck", cx + dep / 2 + 0.05, cy + 0.02, cz, 0.12, hgt * 0.62, wid * 0.66, body, 0, "painted")
        B("crt-bezel", fx - 0.015, cy, cz, 0.04, hgt * 0.96, wid * 0.98, "23272b", 0, "painted")
        sw, sh = wid * 0.74, hgt * 0.66
        sy = cy + hgt * 0.06
        if screen_art is not None:
            panel((fx - 0.04, sy, cz), sw, sh, (-1, 0, 0), screen_art)
        else:   # dark glass, faintly varied quad cells
            cols = ["18242a", "1c2a2c", "141e24", "202c2c"]
            for r in range(3):
                for c in range(4):
                    z0 = cz - sw / 2 + c * sw / 4
                    y0 = sy - sh / 2 + r * sh / 3
                    Qx(fx - 0.04, z0, z0 + sw / 4 - 0.004, y0, y0 + sh / 3 - 0.004,
                       cols[(r * 4 + c) % 4], 0, "glass")
        for k in range(3):   # side knobs and a tuning dial on the front edge
            B("crt-knob", fx - 0.02, cy - hgt * 0.28 + k * 0.09, cz + wid * 0.40,
              0.05, 0.05, 0.05, "3a3f42")
        for k in range(5):   # top vents
            B("crt-vent", cx - dep * 0.2 + k * 0.07, cy + hgt / 2 + 0.006, cz,
              0.035, 0.012, wid * 0.5, "1e2225")
        # carry handle on top
        hz = cz
        R((cx - dep * 0.3, cy + hgt / 2, hz - wid * 0.25),
          (cx - dep * 0.3, cy + hgt / 2 + 0.09, hz), 0.014, "2a2e30", 0, "painted", "handle")
        R((cx - dep * 0.3, cy + hgt / 2 + 0.09, hz),
          (cx - dep * 0.3, cy + hgt / 2, hz + wid * 0.25), 0.014, "2a2e30", 0, "painted", "handle")
        if live:
            B("crt-led", fx - 0.045, cy - hgt * 0.38, cz - wid * 0.38, 0.02, 0.018, 0.018,
              "c83228", 2.0, "glass")
        return fx

    # main noisy CRT on the bench
    crt_x(x + 1.30, 1.38, 4.98, 0.54, 0.74, 0.64, "4b4a44", _noise_screen(), True)
    # smaller CRT nearer the open front, harbour sunset on its screen
    crt_x(x + 1.28, 1.26, 4.16, 0.42, 0.52, 0.48, "3f4240", _sunset_screen(), False)
    B("crt-feet", x + 1.28, 1.00, 4.16, 0.3, 0.03, 0.4, "22252a")

    # receiver stacked behind the small set
    B("receiver", x + 1.28, 1.20, 4.62, 0.4, 0.2, 0.5, "3a3c3e", 0, "metal")
    Qx(x + 1.075, 4.42, 4.82, 1.24, 1.27, "5d5644", 0, "glass")
    for k in range(4):
        R((x + 1.05, 1.17, 4.47 + k * 0.1), (x + 1.11, 1.17, 4.47 + k * 0.1),
          0.016, "8a8474", 0, "metal", "receiver-knob")
    B("receiver-led", x + 1.07, 1.28, 4.44, 0.02, 0.015, 0.015, "b43a26", 1.6, "glass")

    # floor stacks of dormant sets, facing the street
    def crt_z(cx, cy, cz, wid, hgt, dep, body):
        B("crt-body", cx, cy, cz, wid, hgt, dep, body, 0, "painted")
        fz = cz - dep / 2
        B("crt-bezel", cx, cy, fz - 0.015, wid * 0.96, hgt * 0.94, 0.04, "22262a", 0, "painted")
        cols = ["17232a", "1b282c", "141d22", "1e2a2a"]
        for r in range(3):
            for c in range(4):
                x0 = cx - wid * 0.36 + c * wid * 0.18
                y0 = cy - hgt * 0.24 + r * hgt * 0.22
                Qz(fz - 0.04, x0, x0 + wid * 0.176, y0, y0 + hgt * 0.214,
                   cols[(r + c) % 4], 0, "glass")
        for k in range(3):
            B("crt-knob", cx + wid * 0.42, cy - hgt * 0.25 + k * 0.08, fz - 0.03,
              0.045, 0.045, 0.04, "3a3f42")
        for k in range(4):
            B("crt-vent", cx - wid * 0.3 + k * 0.16, cy + hgt / 2 + 0.006, cz,
              0.09, 0.012, dep * 0.5, "1e2225")
        R((cx - wid * 0.3, cy + hgt / 2, cz), (cx - wid * 0.3, cy + hgt / 2 + 0.08, cz),
          0.013, "2a2e30", 0, "painted", "handle")
        R((cx - wid * 0.3, cy + hgt / 2 + 0.08, cz), (cx + wid * 0.3, cy + hgt / 2 + 0.08, cz),
          0.013, "2a2e30", 0, "painted", "handle")
        R((cx + wid * 0.3, cy + hgt / 2 + 0.08, cz), (cx + wid * 0.3, cy + hgt / 2, cz),
          0.013, "2a2e30", 0, "painted", "handle")

    crt_z(x - 1.05, 0.48, 6.3, 0.66, 0.56, 0.5, "48443e")          # floor stack, rear left
    crt_z(x - 1.02, 1.04, 6.32, 0.56, 0.46, 0.44, "3f4245")
    crt_z(x - 0.98, 1.48, 6.34, 0.44, 0.38, 0.38, "51483c")
    # antennae on the top dormant set
    R((x - 0.98, 1.68, 6.34), (x - 1.35, 2.25, 6.15), 0.007, "7a7d78", 0, "metal", "aerial")
    R((x - 0.98, 1.68, 6.34), (x - 0.68, 2.18, 6.5), 0.007, "7a7d78", 0, "metal", "aerial")
    # a low set on a crate mid-room, facing -X
    B("crate", x - 0.85, 0.32, 5.0, 0.62, 0.32, 0.62, "5a4a34", 0, "wood")
    crt_x(x - 0.85, 0.82, 5.0, 0.44, 0.56, 0.5, "444847")
    # speaker cabinets against the back wall
    for sx, sh in ((x + 0.55, 0.95), (x + 1.25, 0.78)):
        B("speaker", sx, 0.16 + sh / 2, 6.42, 0.52, sh, 0.3, "2e2a26", 0, "wood")
        fz = 6.26
        for ring_r, col in ((0.17, "3c3833"), (0.10, "2c2824")):
            pts_in, pts_out = [], []
            for k in range(8):
                a = k * math.pi / 4 + 0.2
                pts_out.append((sx + ring_r * math.cos(a), 0.55 + ring_r * math.sin(a)))
                pts_in.append((sx + ring_r * 0.55 * math.cos(a), 0.55 + ring_r * 0.55 * math.sin(a)))
            for k in range(8):
                j = (k + 1) % 8
                quad((pts_out[k][0], pts_out[k][1], fz), (pts_in[k][0], pts_in[k][1], fz - 0.012),
                     (pts_in[j][0], pts_in[j][1], fz - 0.012), (pts_out[j][0], pts_out[j][1], fz),
                     col, 0, "cloth")
        B("speaker-cap", sx, 0.55, fz - 0.015, 0.09, 0.09, 0.02, "3a342c", 0, "cloth")
        B("speaker-tweeter", sx, 0.16 + sh - 0.13, fz - 0.01, 0.07, 0.07, 0.02, "36322c", 0, "cloth")
    # cardboard boxes and a parts crate on the floor, rear corner
    B("cardboard", x - 1.35, 0.36, 4.35, 0.5, 0.4, 0.5, "5f4f38", 0, "cloth")
    B("cardboard", x - 1.28, 0.70, 4.38, 0.42, 0.28, 0.42, "554631", 0, "cloth")
    B("parts-crate", x + 0.2, 0.30, 4.35, 0.55, 0.28, 0.4, "3d4a42", 0, "painted")
    for k in range(5):
        R((x + 0.02 + k * 0.09, 0.44, 4.35), (x + 0.02 + k * 0.09, 0.58, 4.35),
          0.012, "6a6d68", 0, "metal", "part")

    # clutter on the back bench: audio gear, manuals, turntable
    B("amp", x - 1.25, 1.06, 6.42, 0.62, 0.2, 0.36, "33373a", 0, "metal")
    Qz(6.235, x - 1.52, x - 0.98, 1.10, 1.15, "57503e", 0, "glass")
    for k in range(5):
        R((x - 1.45 + k * 0.11, 1.03, 6.20), (x - 1.45 + k * 0.11, 1.03, 6.26),
          0.017, "8a8474", 0, "metal", "amp-knob")
    B("deck", x - 0.35, 1.02, 6.42, 0.55, 0.14, 0.4, "2e3236", 0, "metal")
    B("platter", x - 0.48, 1.10, 6.42, 0.27, 0.018, 0.27, "1d1f22", 0, "painted")
    B("deck-label", x - 0.48, 1.117, 6.42, 0.09, 0.008, 0.09, "6e4a3a", 0, "painted")
    R((x - 0.18, 1.16, 6.30), (x - 0.42, 1.13, 6.40), 0.008, "8a8a84", 0, "metal", "tonearm")
    for i in range(8):    # manuals and folders standing in a rack
        B("manual", x + 0.45 + i * 0.055, 1.12, 6.52, 0.04, 0.34, 0.24,
          ["4a4438", "3c4640", "54423a", "403c34"][i % 4], 0, "painted")
    B("manual-rack", x + 0.64, 1.0, 6.52, 0.5, 0.05, 0.26, "2c2c2c")
    # boxes of spares on the lower back shelf
    for i in range(4):
        B("spare-box", x - 1.3 + i * 0.68, 0.45, 6.42, 0.5, 0.26, 0.36,
          ["4c4234", "3a4442", "544638", "423c34"][i], 0, "cloth")

    # clutter on the main bench around the two live sets
    # multimeter with red diode, probes trailing to the small set
    B("meter", x + 1.05, 1.06, 4.55, 0.16, 0.18, 0.24, "5d4a30", 0, "painted")
    Qx(x + 0.965, 4.48, 4.62, 1.09, 1.13, "7a6c46", 0, "glass")
    B("meter-led", x + 0.96, 1.14, 4.50, 0.015, 0.015, 0.015, "c83228", 1.8, "glass")
    cable((x + 1.0, 1.02, 4.50), (x + 1.22, 0.99, 4.30), 0.06, "7a2e26", 0.008, 6)
    cable((x + 1.0, 1.02, 4.60), (x + 1.25, 0.99, 4.78), 0.05, "22262a", 0.008, 6)
    # screwdrivers, soldering iron, solder spool
    for i, (oz, col) in enumerate(((5.55, "6e3a2e"), (5.66, "2e4a52"), (5.44, "5d5232"))):
        R((x + 0.98, 1.005, oz), (x + 1.18, 1.005, oz + 0.05), 0.011, col, 0, "painted", "driver-handle")
        R((x + 1.18, 1.005, oz + 0.05), (x + 1.34, 1.005, oz + 0.09), 0.005, "8a8a84", 0, "metal", "driver-shaft")
    R((x + 1.0, 1.01, 5.85), (x + 1.22, 1.01, 5.98), 0.013, "33302c", 0, "painted", "iron")
    R((x + 1.22, 1.01, 5.98), (x + 1.36, 1.015, 6.06), 0.005, "9a9a94", 0, "metal", "iron-tip")
    R((x + 1.52, 0.98, 5.70), (x + 1.52, 1.06, 5.70), 0.038, "7a7d78", 0, "metal", "solder-spool")
    cable((x + 1.3, 1.04, 6.0), (x + 1.45, 1.3, 6.25), 0.10, "1d2023", 0.009, 7)
    # rows of small components: cans, clips, a stripped chassis board
    for i in range(9):
        cz = 4.05 + i * 0.16
        B("component", x + 1.52, 1.025, cz, 0.05, 0.09, 0.05,
          ["3a4a4e", "4e4438", "333f4a", "54483c"][i % 4], 0, "metal")
    B("chassis-board", x + 1.12, 1.0, 5.25, 0.35, 0.02, 0.5, "2e4a3a", 0, "painted")
    for i in range(7):
        B("chassis-part", x + 1.0 + (i % 3) * 0.11, 1.03, 5.12 + (i // 3) * 0.16,
          0.05, 0.04, 0.06, ["3a3a3a", "5d4a34", "2e3a4a"][i % 3], 0, "metal")
    # open tool roll: flat cloth with screwdriver silhouettes as thin boxes
    B("tool-roll", x + 1.3, 0.985, 6.25, 0.4, 0.015, 0.3, "4a3e30", 0, "cloth")
    for i in range(4):
        B("tool-bit", x + 1.3, 1.0, 6.16 + i * 0.06, 0.3, 0.012, 0.025, "6a6d68", 0, "metal")

    # cables: drops from sets, a floor coil, ceiling feed
    cable((x + 1.5, 1.25, 5.2), (x + 1.55, 0.35, 5.6), 0.05, "191d20", 0.012, 8)
    cable((x + 1.45, 1.2, 4.35), (x + 1.3, 0.3, 4.7), 0.12, "1d2124", 0.01, 8)
    cable((x - 0.8, 0.9, 5.2), (x - 0.55, 0.2, 5.55), 0.05, "191d20", 0.011, 7)
    coil_c = (x - 0.35, 0.19, 4.45)
    prev = None
    for k in range(17):
        a = k * math.pi / 4
        p = (coil_c[0] + 0.17 * math.cos(a), coil_c[1], coil_c[2] + 0.17 * math.sin(a))
        if prev:
            R(prev, p, 0.014, "20242a", 0, "cloth", "cable-coil")
        prev = p
    cable((x + 0.4, 2.42, 5.3), (x + 1.3, 2.35, 6.1), 0.07, "1b1e20", 0.009, 8)

    # mint fluorescent tube under the ceiling
    B("tube-housing", x + 0.1, 2.40, 5.3, 2.0, 0.05, 0.16, "3a3f3c")
    R((x - 0.85, 2.35, 5.3), (x + 1.05, 2.35, 5.3), 0.021, "cfe0d2", 1.4, "glass", "mint-tube")
    for hx in (x - 0.7, x + 0.9):
        R((hx, 2.42, 5.3), (hx, 2.50, 5.3), 0.008, "2c2c2c", 0, "metal", "tube-hanger")

    # articulated desk lamp shedding warm light on the bench
    lamp_base = (x + 1.42, 1.02, 6.05)
    B("lamp-base", lamp_base[0], 1.0, lamp_base[2], 0.16, 0.04, 0.16, "2e2a26")
    elbow = (x + 1.30, 1.55, 5.95)
    head = (x + 1.02, 1.78, 5.72)
    R(lamp_base, elbow, 0.014, "33302c", 0, "metal", "lamp-arm")
    R(elbow, head, 0.014, "33302c", 0, "metal", "lamp-arm")
    shades_top, shades_bot = [], []
    for k in range(8):
        a = k * math.pi / 4
        shades_top.append((head[0] + 0.045 * math.cos(a), head[1] + 0.10,
                           head[2] + 0.045 * math.sin(a)))
        shades_bot.append((head[0] + 0.11 * math.cos(a), head[1] - 0.06,
                           head[2] + 0.11 * math.sin(a)))
    for k in range(8):
        j = (k + 1) % 8
        quad(shades_top[k], shades_top[j], shades_bot[j], shades_bot[k],
             "4a3a2a" if k % 2 else "413222", 0.3, "painted")
    B("lamp-bulb", head[0], head[1] - 0.07, head[2], 0.05, 0.05, 0.05, "e8a34e", 2.2, "glass")
    cable(elbow, (x + 1.45, 1.05, 6.2), 0.08, "1d2023", 0.008, 6)

    # posters (very dark)
    panel((x - 0.62, 1.98, 6.675), 0.88, 1.12, (0, 0, -1), _chart_poster())
    B("poster-pin", x - 0.98, 2.52, 6.66, 0.03, 0.03, 0.02, "6a6a62")
    panel((x + 1.615, 2.02, 5.75), 0.66, 0.88, (-1, 0, 0), _calendar_poster())

    # lights: mint tube, desk lamp, two screens, faint pavement bounce
    light(x + 0.3, 2.30, 5.3, "a8dcc4", 1.5)
    light(x + 1.02, 1.66, 5.72, "ff9a44", 1.9)
    light(x + 0.80, 1.42, 4.98, "46d8c8", 1.15)
    light(x + 0.85, 1.28, 4.16, "e88a4e", 0.55)
    light(x - 0.85, 0.85, 3.45, "3fb8c8", 0.4)
