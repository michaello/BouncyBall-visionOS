"""Procedural neon and old enamel sign art for the Kowloon street.

Two entry points mirror the former district helpers:
    vertical(word, label, col, border, kind) -> 320 x about 1150 RGB image
    fascia(word, english, col, dark, j)      -> 768 x 180 RGB image

Everything is drawn at twice final size with Pillow only.  Neon is built
as glass tube masks (contour bands following the glyphs, never flat bold
type), then given layered halo falloff, a fine hot core and a small
specular offset.  Substrates carry rain streaks, salt, rust lift, seams,
rivets, clips and wiring.  Deterministic in word and shop index.
"""
import os
import math
import random
import zlib
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont, ImageOps

SS = 2
HEITI = "/System/Library/Fonts/STHeiti Medium.ttc"
SONG = "/System/Library/Fonts/Supplemental/Songti.ttc"
ARIAL_N = "/System/Library/Fonts/Supplemental/Arial Narrow Bold.ttf"
ARIAL_B = "/System/Library/Fonts/Supplemental/Arial Black.ttf"
CN_SONG_FIRST = (SONG, HEITI)
CN_HEITI_FIRST = (HEITI, SONG)
EN_FONTS = (ARIAL_N, ARIAL_B, HEITI)
_font_cache = {}


def _hex(col):
    col = str(col).lstrip("#")
    return tuple(int(col[i:i + 2], 16) for i in (0, 2, 4))


def _mix(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def _seed(*parts):
    data = "|".join(str(p) for p in parts).encode("utf-8")
    return zlib.crc32(data) & 0x7FFFFFFF


def _font(path, size):
    size = max(6, int(size))
    key = (path, size)
    if key not in _font_cache:
        try:
            _font_cache[key] = ImageFont.truetype(path, size)
        except Exception:
            _font_cache[key] = ImageFont.load_default()
    return _font_cache[key]


def _has_glyphs(font, text):
    for ch in text:
        if not ch.strip():
            continue
        try:
            if font.getmask(ch).getbbox() is None:
                return False
        except Exception:
            return False
    return True


def _pick_font(text, size, paths):
    for path in paths:
        if os.path.exists(path):
            f = _font(path, size)
            if _has_glyphs(f, text):
                return f
    return _font(paths[-1], size) if paths else ImageFont.load_default()


def _lut(gain):
    return [min(255, int(i * gain)) for i in range(256)]


def _noise(w, h, rng, lo, hi, blur=6):
    sw = max(8, w // 28)
    sh = max(8, h // 28)
    lut = [lo + (i * (hi - lo)) // 255 for i in range(256)]
    small = Image.frombytes("L", (sw, sh), rng.randbytes(sw * sh)).point(lut)
    out = small.resize((w, h), Image.Resampling.BICUBIC)
    return out.filter(ImageFilter.GaussianBlur(max(1, blur))) if blur else out


def _add_colour(base, mask, col, gain=1.0):
    m = mask.point(_lut(gain)) if gain != 1.0 else mask
    return ImageChops.add(base, ImageOps.colorize(m, (0, 0, 0), col))


def _neon(base, tube, neon, core=None, core_col=(255, 246, 225),
          strength=1.0, tube_gain=1.0, highlight=0.34):
    """Layered halo falloff, coloured glass, fine core, glass highlight."""
    out = base
    for radius, gain in ((36, 1.35), (15, 0.95), (5, 0.6)):
        blurred = tube.filter(ImageFilter.GaussianBlur(radius))
        out = _add_colour(out, blurred, neon, gain * strength)
    out = _add_colour(out, tube, neon, tube_gain * (0.72 + 0.28 * strength))
    if core is not None:
        out = _add_colour(out, core, core_col, tube_gain)
    if highlight > 0:
        shifted = ImageChops.offset(tube, -3, -5)
        hi = ImageChops.multiply(tube, shifted).point(_lut(highlight))
        out = _add_colour(out, hi, (255, 244, 214), 1.0)
    return out


def _paint(base, mask, col, rng, lo=140):
    """Worn painted lettering: solid colour broken by grain and streaks."""
    worn = ImageChops.multiply(mask, _noise(mask.width, mask.height, rng, lo, 255, 7))
    solid = Image.new("RGB", mask.size, col)
    return Image.composite(solid, base, worn)


# substrates
def _substrate(w, h, base_col, rng, corrugated=False, seams=3):
    im = Image.new("RGB", (w, h), base_col)
    d = ImageDraw.Draw(im, "RGBA")
    if corrugated:
        dark = _mix(base_col, (0, 0, 0), 0.45)
        lite = _mix(base_col, (190, 215, 205), 0.20)
        for x in range(0, w, 26):
            d.line((x, 0, x, h), fill=dark + (255,), width=6)
            d.line((x + 8, 0, x + 8, h), fill=lite + (255,), width=3)
    for i in range(1, seams + 1):
        y = h * i // (seams + 1)
        d.line((0, y, w, y), fill=_mix(base_col, (0, 0, 0), 0.55) + (255,), width=3)
        d.line((0, y + 3, w, y + 3), fill=_mix(base_col, (210, 220, 215), 0.13) + (255,), width=2)
    # Rain tracks from the top, rust weeps, salt bloom and lifted paint.
    ov = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    od = ImageDraw.Draw(ov)
    for _ in range(30):
        x = rng.randrange(w)
        y0 = rng.randrange(-40, h // 5)
        ln = rng.randrange(90, 460)
        wd = rng.randrange(3, 11)
        tone = (gd := rng.choice([(6, 10, 12), (128, 84, 52), (150, 162, 155)]))
        od.polygon([(x - wd // 2, y0), (x + wd // 2, y0), (x + wd // 4, y0 + ln),
                    (x - wd // 4, y0 + ln)], fill=tone + (rng.randrange(28, 88),))
    for _ in range(15):
        cx, cy = rng.randrange(w), rng.randrange(h)
        rx, ry = rng.randrange(18, 90), rng.randrange(10, 48)
        od.ellipse((cx - rx, cy - ry, cx + rx, cy + ry),
                   fill=(86, 58, 38, rng.randrange(24, 66)))
    for _ in range(9):  # salt clusters, mostly low and at the edges
        cx = rng.choice([rng.randrange(0, w // 4), rng.randrange(3 * w // 4, w),
                         rng.randrange(w)])
        cy = rng.randrange(2 * h // 3, h)
        for _ in range(26):
            x = cx + rng.randrange(-46, 47)
            y = cy + rng.randrange(-26, 27)
            r = rng.randrange(1, 4)
            od.ellipse((x - r, y - r, x + r, y + r),
                       fill=(178, 182, 170, rng.randrange(50, 150)))
    ov = ov.filter(ImageFilter.GaussianBlur(2))
    im = Image.alpha_composite(im.convert("RGBA"), ov).convert("RGB")
    # Broad faded patches.
    patch = _noise(w, h, rng, 0, 255, 26).point(_lut(0.30))
    faded = Image.new("RGB", (w, h), _mix(base_col, (122, 134, 126), 0.42))
    im = Image.composite(faded, im, patch)
    # Rivets along the top and bottom edges of the board.
    d = ImageDraw.Draw(im)
    for x in list(range(30, w - 20, 150)):
        for y in (20, h - 26):
            d.ellipse((x - 6, y - 6, x + 6, y + 6), fill="#23282c",
                      outline="#59625f", width=2)
            d.point((x - 2, y - 2), fill="#9aa49d")
    return im


def _clips(im, rng, positions, vertical=True):
    """Dark stand-off clips that grip the tubes, drawn over the glow."""
    d = ImageDraw.Draw(im, "RGBA")
    for (x, y) in positions:
        if vertical:
            box = (x - 9, y - 20, x + 9, y + 20)
        else:
            box = (x - 20, y - 9, x + 20, y + 9)
        d.rounded_rectangle(box, radius=5, fill=(16, 18, 20, 235),
                            outline=(104, 110, 106, 255), width=2)
        d.line((box[0] + 3, box[1] + 3, box[2] - 3, box[1] + 3),
               fill=(150, 156, 150, 180), width=2)
    return im


def _top_wiring(im, rng, x0, x1, y_top=0):
    """Sagging feed wires to a small junction box at the top corner."""
    d = ImageDraw.Draw(im, "RGBA")
    jx, jy = x1, 44
    d.rounded_rectangle((jx - 34, jy - 22, jx + 34, jy + 22), radius=8,
                        fill=(22, 25, 27, 245), outline=(96, 102, 98, 255), width=3)
    for k in range(3):
        d.ellipse((jx - 18 + k * 18 - 4, jy - 4, jx - 18 + k * 18 + 4, jy + 4),
                  fill=(150, 140, 110, 255))
    for off, sag in ((0, 26), (16, 40)):
        pts = []
        for i in range(13):
            t = i / 12
            x = x0 + (jx - x0) * t
            y = y_top + (jy - y_top) * t + 4 * t * (1 - t) * sag + off * t
            pts.append((x, y))
        d.line(pts, fill=(10, 12, 13, 235), width=4)
    return im


# glyphs
def _glyph(ch, w, h, paths):
    fit_w, fit_h = int(w * 0.94), int(h * 0.94)
    for path in paths:
        if not os.path.exists(path):
            continue
        f = _font(path, int(h * 1.35))
        if not _has_glyphs(f, ch):
            continue
        bb = f.getbbox(ch)
        if not bb:
            continue
        m = Image.new("L", (bb[2] - bb[0], bb[3] - bb[1]), 0)
        ImageDraw.Draw(m).text((-bb[0], -bb[1]), ch, fill=255, font=f)
        scale = min(fit_w / m.width, fit_h / m.height)
        nw, nh = max(8, int(m.width * scale)), max(8, int(m.height * scale))
        m = m.resize((nw, nh), Image.Resampling.LANCZOS)
        out = Image.new("L", (w, h), 0)
        out.paste(m, ((w - nw) // 2, (h - nh) // 2))
        return out
    f = ImageFont.load_default()
    out = Image.new("L", (w, h), 0)
    ImageDraw.Draw(out).text((w // 2, h // 2), ch, fill=255, font=f, anchor="mm")
    return out


def _tube_pair(glyph, mode):
    if mode == "filled":
        tube = glyph
        core = glyph.filter(ImageFilter.MinFilter(31))
    elif mode == "double":
        outer = ImageChops.subtract(glyph.filter(ImageFilter.MaxFilter(37)),
                                    glyph.filter(ImageFilter.MaxFilter(15)))
        inner = ImageChops.subtract(glyph.filter(ImageFilter.MinFilter(15)),
                                    glyph.filter(ImageFilter.MinFilter(37)))
        tube = ImageChops.lighter(outer, inner)
        core = tube.filter(ImageFilter.MinFilter(9))
    else:  # single contour tube
        tube = ImageChops.subtract(glyph.filter(ImageFilter.MaxFilter(11)),
                                   glyph.filter(ImageFilter.MinFilter(11)))
        core = tube.filter(ImageFilter.MinFilter(7))
    return tube, core


def _fit_font(text, max_w, max_h, paths, tracking=0):
    f0 = _pick_font(text, 100, paths)
    dummy = ImageDraw.Draw(Image.new("RGB", (8, 8)))
    if tracking:
        tw = sum(f0.getlength(c) for c in text) + tracking * 5 * max(0, len(text) - 1)
    else:
        bb = dummy.textbbox((0, 0), text, font=f0)
        tw = bb[2] - bb[0]
    bb = dummy.textbbox((0, 0), text, font=f0)
    th = max(10, bb[3] - bb[1])
    scale = min(max_w / max(1.0, tw), max_h / th)
    return _pick_font(text, max(8, int(100 * scale)), paths)


def _text_mask(w, h, text, cx, cy, font, tracking=0, stroke=0, rng=None, jitter=0):
    m = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(m)
    if tracking and len(text) > 1:
        widths = [d.textlength(c, font=font) for c in text]
        total = sum(widths) + tracking * (len(text) - 1)
        x = cx - total / 2
        for ch, cw in zip(text, widths):
            jy = rng.randrange(-jitter, jitter + 1) if (rng and jitter) else 0
            d.text((x, cy + jy), ch, fill=255, font=font, anchor="lm",
                   stroke_width=stroke, stroke_fill=255)
            x += cw + tracking
    else:
        jy = 0
        d.text((cx, cy + jy), text, fill=255, font=font, anchor="mm",
               stroke_width=stroke, stroke_fill=255)
    return m


# dragon
def _dragon(w, h, cx, cy, rng):
    """Sinuous dragon as parallel outline tubes inside a medallion."""
    gold = Image.new("L", (w, h), 0)
    verm = Image.new("L", (w, h), 0)
    dg = ImageDraw.Draw(gold)
    dv = ImageDraw.Draw(verm)
    rx, ry = 238, 148
    for inset, wd, layer in ((0, 11, dg), (20, 5, dg)):
        layer.ellipse((cx - rx + inset, cy - ry + inset, cx + rx - inset,
                       cy + ry - inset), outline=255, width=wd)
    # Spine: a long S with the head raised at the right end.
    spine = []
    for i in range(41):
        t = i / 40
        x = cx - 178 + t * 330
        y = cy + 56 * (1 - t) + (1 - t) * 8 + \
            (1 - 2 * abs(t - 0.42)) * 0 + \
            math.sin(t * 9.4 - 0.7) * 44 - t * 78
        spine.append((x, y))

    def offset(p, q, dist):
        dx, dy = q[0] - p[0], q[1] - p[1]
        ln = max(1.0, (dx * dx + dy * dy) ** 0.5)
        return (p[0] - dy / ln * dist, p[1] + dx / ln * dist)

    back, belly = [], []
    for i, p in enumerate(spine):
        q = spine[min(i + 1, len(spine) - 1)]
        back.append(offset(p, q, -16 - 5 * (1 - i / 40)))
        belly.append(offset(p, q, 16 + 4 * (1 - i / 40)))
    dg.line(back, fill=255, width=8)
    dg.line(belly, fill=255, width=8)
    for i in range(2, 40, 3):  # rib ticks between the two body lines
        dg.line((back[i], belly[i]), fill=255, width=6)
    # Dorsal fin spikes along the back.
    tips = []
    for i in range(2, 39, 4):
        bx, by = back[i]
        px, py = spine[i]
        nx, ny = bx - px, by - py
        tips.append((bx + nx * 1.5, by + ny * 1.5))
    if tips:
        seq = []
        for i in range(2, 39, 4):
            seq.append(tuple(back[i]))
            seq.append(tuple(tips[len(seq) // 8] if False else
                             (back[i][0] * 2 - spine[i][0], back[i][1] * 2 - spine[i][1])))
        dg.line(seq, fill=255, width=6)
    # Tail fin at the left end.
    tx, ty = spine[0]
    dg.line([(tx, ty), (tx - 44, ty - 34), (tx - 18, ty + 2), (tx - 46, ty + 30),
             (tx, ty)], fill=255, width=7)
    # Legs with clawed feet.
    for ti in (13, 29):
        bx, by = belly[ti]
        knee = (bx - 16, by + 38)
        foot = (bx + 8, by + 66)
        dg.line([(bx, by), knee, foot], fill=255, width=8)
        for spread in (-16, 0, 16):
            dg.line([(foot[0], foot[1]), (foot[0] + spread, foot[1] + 16)],
                    fill=255, width=6)
    # Head: elongated snout, jaw, brow, horns, mane, whisker.
    hx, hy = spine[-1][0] + 26, spine[-1][1] - 30
    skull = [(hx - 46, hy - 26), (hx + 18, hy - 38), (hx + 66, hy - 16),
             (hx + 74, hy + 6), (hx + 30, hy + 16), (hx + 52, hy + 30),
             (hx - 6, hy + 34), (hx - 40, hy + 18), (hx - 58, hy - 4)]
    dg.line(skull + [skull[0]], fill=255, width=8)
    dg.line([(hx - 4, hy + 16), (hx + 44, hy + 20)], fill=255, width=6)  # mouth line
    for txoff in (18, 34, 50):  # teeth ticks
        dg.line([(hx + txoff, hy + 16), (hx + txoff - 4, hy + 28)], fill=255, width=4)
    dg.line([(hx - 10, hy - 22), (hx + 22, hy - 30)], fill=255, width=7)  # brow
    for horn_base in ((hx - 30, hy - 28), (hx - 44, hy - 14)):
        tip = (horn_base[0] - 34, horn_base[1] - 34)
        mid = ((horn_base[0] + tip[0]) // 2 - 8, (horn_base[1] + tip[1]) // 2)
        dg.line([(horn_base[0], horn_base[1]), mid, (mid[0] - 12, mid[1] - 16), tip],
                fill=255, width=6)
    mane = []
    for i in range(6):  # zigzag mane down the neck
        mane.append((hx - 34 - i * 9, hy - 20 + i * 13))
        mane.append((hx - 58 - i * 9, hy - 6 + i * 13))
    dg.line(mane, fill=255, width=6)
    whisker = []
    for i in range(13):
        t = i / 12
        whisker.append((hx + 58 + t * 66, hy + 2 + t * 58 - t * t * 30))
    dg.line(whisker, fill=255, width=5)
    dg.ellipse((hx + 10, hy - 16, hx + 26, hy), fill=255)  # eye
    gold = gold.filter(ImageFilter.GaussianBlur(1))
    # Flaming pearl below the head, and two cloud spirals in vermilion.
    dg.ellipse((cx + 118, cy + 62, cx + 162, cy + 106), outline=255, width=8)
    for i in range(9):
        a = i * 0.9
        px = cx + 140 + (30 - i * 2.6) * math.cos(a)
        py = cy + 84 + (30 - i * 2.6) * math.sin(a) * 0.7
        dv.line([(px, py), (px + 12, py - 6)], fill=180, width=5)
    for sx, sy in ((cx - 150, cy + 92), (cx + 40, cy + 108)):
        pts = []
        for i in range(17):
            t = i / 16
            a = t * 7.0
            r = 4 + t * 26
            pts.append((sx + r * math.cos(a),
                        sy + r * 0.55 * math.sin(a)))
        dv.line(pts, fill=200, width=6)
    return gold, verm


# vertical
_STYLES = [
    # base, corrugated, tube mode, font order, border kind
    ("#0c141b", False, "single", CN_SONG_FIRST, "corners"),
    ("#0a130f", True, "double", CN_HEITI_FIRST, "none"),
    ("#471216", False, "filled", CN_SONG_FIRST, "painted"),
    ("#0d1622", False, "single", CN_HEITI_FIRST, "full-gap"),
    ("#171008", False, "filled", CN_HEITI_FIRST, "double-thin"),
    ("#0f2027", False, "double", CN_SONG_FIRST, "left-rail"),
]


def vertical(word, label, col, border, kind):
    wf = 320
    hero = word == "金龍酒家" and kind == 7
    jade = word == "順利洗衣" and kind == 8
    style = 0 if (hero or jade) else (kind + len(word)) % len(_STYLES)
    base_hex, corrugated, mode, font_paths, border_kind = _STYLES[style]
    if jade:
        base_hex, corrugated, mode, font_paths = "#091311", True, "single", CN_SONG_FIRST
    if hero:
        base_hex, mode, font_paths = "#0b1118", "double", CN_SONG_FIRST
    hf = 1180 if hero else 1140
    w, h = wf * SS, hf * SS
    rng = random.Random(_seed("vertical", word, kind, label))
    neon = _hex(col)
    if hero:
        neon = _mix(neon, (255, 38, 16), 0.45)
        core_col = (255, 208, 150)
        strength = 1.28
    elif jade:
        neon = (7, 190, 171)
        core_col = (117, 232, 214)
        strength = 0.81
    else:
        neon = _mix(neon, (24, 28, 30), 0.14)
        core_col = _mix(neon, (255, 250, 232), 0.72)
        strength = 0.39 + (style % 3) * 0.05

    im = _substrate(w, h, _hex(base_hex), rng, corrugated=corrugated,
                    seams=2 if style in (1, 4) else 3)
    if style == 2 and not hero:
        d = ImageDraw.Draw(im)
        gold_line = _mix(_hex(border), (190, 150, 80), 0.45)
        d.rounded_rectangle((20 * SS // 2, 20 * SS // 2, w - 20, h - 20), radius=22,
                            outline=gold_line, width=3)

    # Layout.
    top = (196 if hero else 40) * SS
    label_cy = (hf - 46) * SS
    zone_h = label_cy - top - 30 * SS
    n = max(1, len(word))
    cell_h = zone_h // n
    glyph_w = 236 * SS
    glyph_h = min(cell_h - 16 * SS, 206 * SS)

    tube_all = Image.new("L", (w, h), 0)
    core_all = Image.new("L", (w, h), 0)
    gold_tube = Image.new("L", (w, h), 0)
    flicker = rng.randrange(n) if (not hero and not jade and style in (1, 5)) else -1
    for i, ch in enumerate(word):
        glyph = _glyph(ch, glyph_w, glyph_h, font_paths)
        tube, core = _tube_pair(glyph, mode)
        mottle_lo = 208 if hero else (172 if style in (2, 4) else 192)
        tube = ImageChops.multiply(tube, _noise(glyph_w, glyph_h, rng, mottle_lo, 255, 5))
        if i == flicker:
            tube = tube.point(_lut(0.42))
            core = core.point(_lut(0.42))
        if not hero and not jade:
            tube = tube.rotate(rng.uniform(-1.2, 1.2), resample=Image.Resampling.BICUBIC)
            core = core.rotate(rng.uniform(-1.2, 1.2), resample=Image.Resampling.BICUBIC)
        jx = rng.randrange(-5, 6) * SS // 2 if not hero else 0
        x = (w - glyph_w) // 2 + jx
        y = top + i * cell_h + (cell_h - glyph_h) // 2 + rng.randrange(-3, 4)
        tube_all.paste(tube, (x, y), tube)
        core_all.paste(core, (x, y), core)

    # Frame tubes and corner furniture, per design language.
    dt = ImageDraw.Draw(tube_all)
    dg2 = ImageDraw.Draw(gold_tube)
    inset = 15 * SS
    if hero:
        dt.rounded_rectangle((inset, inset, w - inset, h - inset), radius=30,
                             outline=255, width=11)
        dg2.rounded_rectangle((inset + 20, inset + 20, w - inset - 20, h - inset - 20),
                              radius=22, outline=255, width=4)
    elif jade:
        pass  # deliberately unbordered
    elif border_kind == "corners":
        ln = 64 * SS
        for cx, cy, sx, sy in ((inset, inset, 1, 1), (w - inset, inset, -1, 1),
                               (inset, h - inset, 1, -1), (w - inset, h - inset, -1, -1)):
            dt.line((cx, cy, cx + sx * ln, cy), fill=255, width=9)
            dt.line((cx, cy, cx, cy + sy * ln), fill=255, width=9)
    elif border_kind == "full-gap":
        dt.rounded_rectangle((inset, inset, w - inset, h - inset), radius=26,
                             outline=255, width=9)
        dt.rectangle((inset, h - inset - 70 * SS, inset + 78 * SS, h - inset + 4), fill=0)
    elif border_kind == "double-thin":
        dt.rounded_rectangle((inset, inset, w - inset, h - inset), radius=24,
                             outline=255, width=6)
        dt.rounded_rectangle((inset + 16, inset + 16, w - inset - 16, h - inset - 16),
                             radius=18, outline=255, width=3)
    elif border_kind == "left-rail":
        dt.line((inset, inset + 40, inset, h - inset - 40), fill=255, width=10)
        dt.line((inset, inset + 40, inset + 66 * SS, inset + 40), fill=255, width=10)
        dt.line((inset, h - inset - 40, inset + 66 * SS, h - inset - 40), fill=255, width=10)
    # Style 1 and style 2 get no neon frame: painted line or bare board.

    # Label lettering: tracked, natural proportions, never stretched.
    label_text = (label or "").upper()
    lab_font = _fit_font(label_text, int(w * 0.84), int(26 * SS), EN_FONTS,
                         tracking=int(3 * SS))
    track = int(3 * SS)
    widths = [ImageDraw.Draw(tube_all).textlength(c, font=lab_font) for c in label_text]
    while widths and sum(widths) + track * (len(widths) - 1) > w * 0.86 and track > 1:
        track -= 2
    label_mask = _text_mask(w, h, label_text, w // 2, label_cy, lab_font,
                            tracking=track, rng=rng, jitter=1)

    im = _neon(im, tube_all, neon, core_all, core_col, strength=strength,
               tube_gain=1.06 if hero else (0.89 if jade else 0.58))

    dragon_gold = dragon_verm = None
    if hero:
        dragon_gold, dragon_verm = _dragon(w, h, w // 2, int(108 * SS), rng)
        dcore = dragon_gold.filter(ImageFilter.MinFilter(9))
        im = _neon(im, dragon_verm, neon, None, strength=0.9, tube_gain=0.8)
        im = _neon(im, dragon_gold, (255, 168, 36), dcore, (255, 228, 160),
                   strength=0.95, tube_gain=1.0)
    if jade:
        # A small diamond tube above the lettering, the only ornament.
        dm = Image.new("L", (w, h), 0)
        dd = ImageDraw.Draw(dm)
        cx, cy, r = w // 2, int(26 * SS), int(11 * SS)
        dd.line([(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)], fill=255, width=5)
        im = _neon(im, dm, neon, None, core_col, strength=0.7, tube_gain=0.8)

    # Label finish: hero gold paint, jade pale paint, others alternate.
    if hero:
        im = _paint(im, label_mask, (222, 172, 82), rng, lo=165)
    elif jade:
        im = _paint(im, label_mask, (168, 228, 218), rng, lo=150)
    elif style % 2 == 0:
        im = _paint(im, label_mask, _mix(neon, (178, 170, 150), 0.5), rng, lo=130)
    else:
        im = _neon(im, label_mask, neon, None, strength=0.34, tube_gain=0.55, highlight=0)

    # Wiring, clips and one obscured strap on a couple of secondary designs.
    im = _top_wiring(im, rng, int(70 * SS), w - int(52 * SS))
    clip_pts = []
    if hero:
        clip_pts = [(inset, int(h * 0.30)), (w - inset, int(h * 0.55)),
                    (inset, int(h * 0.78))]
    elif jade:
        clip_pts = [(int(w * 0.16), int(h * 0.24)), (int(w * 0.84), int(h * 0.62)),
                    (int(w * 0.18), int(h * 0.86))]
    elif border_kind in ("full-gap", "double-thin", "corners"):
        clip_pts = [(inset, int(h * 0.42)), (w - inset, int(h * 0.70))]
    if clip_pts:
        im = _clips(im, rng, clip_pts, vertical=True)
    if style in (1, 4) and not hero and not jade:
        d = ImageDraw.Draw(im, "RGBA")
        sx = int(w * 0.115)
        d.rectangle((sx - 13, 30 * SS, sx + 13, h - 30 * SS), fill=(18, 19, 20, 242),
                    outline=(96, 98, 94, 255), width=3)
        for yy in range(int(60 * SS), h - int(60 * SS), int(150 * SS)):
            d.ellipse((sx - 6, yy - 6, sx + 6, yy + 6), fill=(52, 54, 52, 255))
        d.line((sx + 6, int(h * 0.7), sx + 10, h - 40), fill=(110, 72, 44, 160), width=5)
    return im.resize((wf, hf), Image.Resampling.LANCZOS)


# fascia
def _foil(w, h, rng):
    img = Image.new("RGB", (1, 48))
    d = ImageDraw.Draw(img)
    tones = [(216, 178, 96), (238, 202, 120), (176, 132, 62), (246, 218, 150),
             (196, 152, 74)]
    y = 0
    while y < 48:
        seg = rng.randrange(3, 9)
        d.rectangle((0, y, 0, min(48, y + seg)), fill=rng.choice(tones))
        y += seg
    return img.resize((w, h), Image.Resampling.BILINEAR)


def fascia(word, english, col, dark, j):
    wf, hf = 768, 180
    w, h = wf * SS, hf * SS
    rng = random.Random(_seed("fascia", word, j, english))
    ground = _hex(dark)
    ink = _mix(_hex(col), (255, 244, 214), 0.28)
    im = _substrate(w, h, ground, rng, corrugated=False, seams=0)
    d = ImageDraw.Draw(im, "RGBA")
    # Enamel plate seams and a worn pinstripe pair.
    for x in range(int(190 * SS), w, int(190 * SS)):
        d.line((x, 6, x, h - 6), fill=_mix(ground, (0, 0, 0), 0.5) + (200,), width=3)
        d.line((x + 3, 6, x + 3, h - 6), fill=_mix(ground, (255, 255, 255), 0.10) + (160,), width=2)
    stripe = _mix(ink, (170, 130, 70), 0.35)
    for yy in (10 * SS, h - 10 * SS):
        d.line((8, yy, w - 8, yy), fill=stripe + (200,), width=3)
    # corner screws
    for cx, cy in ((16 * SS, 16 * SS), (w - 16 * SS, 16 * SS),
                   (16 * SS, h - 16 * SS), (w - 16 * SS, h - 16 * SS)):
        d.ellipse((cx - 7, cy - 7, cx + 7, cy + 7), fill=(30, 32, 33, 255),
                  outline=(140, 140, 128, 255), width=2)
        d.line((cx - 4, cy, cx + 4, cy), fill=(160, 158, 144, 255), width=2)

    variant = j % 4
    en_text = (english or "").upper()
    # Layout zones in final pixels, scaled inside the helpers by SS.
    if variant == 0:
        name_cx, name_cy, name_w = 455 * SS, 72 * SS, 560 * SS
        en_cx, en_cy, en_w = 455 * SS, 148 * SS, 520 * SS
    elif variant == 1:
        name_cx, name_cy, name_w = 384 * SS, 70 * SS, 640 * SS
        en_cx, en_cy, en_w = 384 * SS, 150 * SS, 600 * SS
    elif variant == 2:
        name_cx, name_cy, name_w = 384 * SS, 74 * SS, 620 * SS
        en_cx, en_cy, en_w = 250 * SS, 150 * SS, 380 * SS
    else:
        name_cx, name_cy, name_w = 360 * SS, 70 * SS, 600 * SS
        en_cx, en_cy, en_w = 560 * SS, 150 * SS, 360 * SS

    name_font = _fit_font(word, name_w, int(96 * SS),
                          CN_SONG_FIRST if variant in (1, 2) else CN_HEITI_FIRST)
    en_font = _fit_font(en_text, en_w, int(25 * SS), EN_FONTS, tracking=int(2 * SS))

    if variant == 0:
        # Painted roundel with the first character, a common old shop device.
        rcx, rcy, rr = 92 * SS, 90 * SS, 62 * SS
        cream = _mix(ink, (214, 178, 110), 0.4)
        d.ellipse((rcx - rr, rcy - rr, rcx + rr, rcy + rr), outline=cream + (235,), width=6)
        d.ellipse((rcx - rr + 12, rcy - rr + 12, rcx + rr - 12, rcy + rr - 12),
                  outline=cream + (200,), width=3)
        f0 = _pick_font(word[:1], int(74 * SS), CN_SONG_FIRST)
        m0 = _text_mask(w, h, word[:1], rcx, rcy, f0)
        im = _paint(im, m0, cream, rng, lo=150)
    if variant == 3:
        # Small negative seal at the right end.
        sx, sy, sw = 700 * SS, 62 * SS, 30 * SS
        seal_col = _mix((168, 32, 26), ground, 0.25)
        d.rounded_rectangle((sx - sw, sy - sw, sx + sw, sy + sw // 2), radius=8,
                            fill=seal_col + (235,), outline=ink + (220,), width=3)
        f0 = _pick_font(word[:1], int(44 * SS), CN_HEITI_FIRST)
        m0 = _text_mask(w, h, word[:1], sx, sy - sw // 4, f0)
        im = _paint(im, m0, (244, 232, 204), rng, lo=120)

    # Shop name with a hard enamel drop shadow.
    name_mask = _text_mask(w, h, word, name_cx, name_cy, name_font,
                           rng=rng, jitter=2 if variant == 3 else 0)
    shadow = ImageChops.offset(name_mask, 4, 5)
    im = _paint(im, shadow, _mix(ground, (0, 0, 0), 0.55), rng, lo=190)
    if variant == 2:
        # Gold foil letters: gradient clipped to the glyph shapes.
        bb = name_mask.getbbox() or (0, 0, w, h)
        foil = _foil(bb[2] - bb[0], bb[3] - bb[1], rng)
        layer = Image.new("RGB", (w, h), ground)
        layer.paste(foil, (bb[0], bb[1]))
        worn = ImageChops.multiply(name_mask, _noise(w, h, rng, 150, 255, 6))
        im = Image.composite(layer, im, worn)
        hi = ImageChops.offset(name_mask, -2, -3)
        im = _paint(im, ImageChops.multiply(hi, name_mask).point(_lut(0.35)),
                    (255, 240, 200), rng, lo=200)
    else:
        im = _paint(im, name_mask, ink, rng, lo=145 if variant == 3 else 165)

    # English line: tracked capitals in natural proportion.
    en_mask = _text_mask(w, h, en_text, en_cx, en_cy, en_font, tracking=int(2 * SS),
                         rng=rng, jitter=1)
    if variant == 1:
        im = _paint(im, en_mask, _mix(ink, (216, 178, 110), 0.45), rng, lo=145)
        d = ImageDraw.Draw(im, "RGBA")
        rule_y = en_cy
        for x0, x1 in ((70 * SS, en_cx - en_w // 2 - 18 * SS),
                       (en_cx + en_w // 2 + 18 * SS, w - 70 * SS)):
            if x1 > x0:
                d.line((x0, rule_y, x1, rule_y), fill=stripe + (210,), width=3)
    else:
        im = _paint(im, en_mask, _mix(ink, ground, 0.12), rng, lo=140)

    # Salt damage, scratches and chips over paint and enamel alike.
    d = ImageDraw.Draw(im, "RGBA")
    for _ in range(26):
        x, y = rng.randrange(w), rng.randrange(h)
        ln = rng.randrange(14, 90)
        ang = rng.choice([(ln, 0), (ln // 2, ln // 3), (ln // 3, ln)])
        tone = rng.choice([(168, 172, 160, 110), (40, 42, 44, 130), (128, 92, 58, 120)])
        d.line((x, y, x + ang[0], y + ang[1]), fill=tone, width=2)
    for _ in range(220):
        x = rng.randrange(w)
        y = rng.randrange(h * 3 // 5, h) if rng.random() < 0.75 else rng.randrange(h)
        r = rng.randrange(1, 4)
        d.ellipse((x - r, y - r, x + r, y + r),
                  fill=(186, 188, 176, rng.randrange(60, 170)))
    for _ in range(22):  # chips showing dark steel along the lower edge
        x = rng.randrange(w)
        y = h - rng.randrange(4, 22)
        s = rng.randrange(5, 18)
        d.polygon([(x, y), (x + s, y - rng.randrange(2, 7)), (x + s // 2, y + 6),
                   (x - s // 3, y + 3)], fill=(52, 54, 54, 210))
    # Grime rising from the bottom edge.
    grad = Image.new("L", (1, 64))
    for yy in range(64):
        grad.putpixel((0, yy), int(120 * (yy / 63) ** 2))
    grime = grad.resize((w, h), Image.Resampling.BILINEAR)
    dark_img = Image.new("RGB", (w, h), _mix(ground, (8, 9, 8), 0.6))
    im = Image.composite(dark_img, im, grime)
    return im.resize((wf, hf), Image.Resampling.LANCZOS)


__all__ = ["vertical", "fascia"]
