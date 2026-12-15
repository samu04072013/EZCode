"""Shared drawing primitives for the EZCode trailer."""
import math, os, random
from PIL import Image, ImageDraw, ImageFont, ImageFilter

W, H, FPS = 1920, 1080, 24
DUR = 60.0
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONT_DIR = os.path.join(ROOT, "fonts")

# ---------------- palette ----------------
BG      = (10, 14, 26)
BG2     = (14, 20, 36)
PANEL   = (22, 30, 50)
PANEL2  = (30, 40, 64)
STROKE  = (58, 72, 104)
TXT     = (240, 245, 255)
MUTED   = (150, 162, 188)
DIM     = (100, 112, 140)
LIME    = (170, 245, 70)
CYAN    = (70, 225, 255)
MAGENTA = (255, 80, 200)
AMBER   = (255, 200, 80)
ORANGE  = (255, 140, 60)
RED     = (255, 90, 100)
PURPLE  = (160, 120, 255)
GREEN   = (90, 230, 140)
WHITE   = (255, 255, 255)

# code syntax colors
C_KEY   = MAGENTA
C_STR   = AMBER
C_COM   = (110, 128, 118)
C_FN    = CYAN
C_NUM   = ORANGE
C_ID    = (225, 232, 245)
C_OP    = (170, 185, 210)
C_VAR   = LIME

_font_cache = {}
def F(kind, size):
    key = (kind, size)
    if key in _font_cache: return _font_cache[key]
    files = {
        "black": "ArchivoBlack-Regular.ttf",
        "mono":  "JetBrainsMono.ttf",
        "pixel": "Silkscreen-Regular.ttf",
        "pixelb":"Silkscreen-Bold.ttf",
    }
    f = ImageFont.truetype(os.path.join(FONT_DIR, files[kind]), size)
    _font_cache[key] = f
    return f

# ---------------- math / easing ----------------
def clamp(x, a=0.0, b=1.0): return max(a, min(b, x))
def clamp01(x): return clamp(x)
def lerp(a, b, t): return a + (b - a) * t
def seg(t, t0, t1): return clamp01((t - t0) / max(1e-6, (t1 - t0)))
def ease_out(t): t = clamp01(t); return 1 - (1 - t) ** 3
def ease_in(t): t = clamp01(t); return t ** 3
def ease_io(t): t = clamp01(t); return 0.5 - 0.5 * math.cos(math.pi * t)
def ease_back(t, s=1.7):
    t = clamp01(t) - 1
    return 1 + (s + 1) * t ** 3 + s * t ** 2
def spring(t, freq=5.0, decay=6.0):
    t = clamp01(t)
    if t >= 1: return 1.0
    return 1 - math.exp(-decay * t) * math.cos(freq * math.pi * 2 * t)
def pulse(t, period=1.0):
    return 0.5 + 0.5 * math.sin(2 * math.pi * t / period)

def mixc(c1, c2, t):
    t = clamp01(t)
    return tuple(int(round(a + (b - a) * t)) for a, b in zip(c1, c2))

def beat(t, bpm=120): return t * bpm / 60.0

# ---------------- drawing helpers ----------------
def txt(d, xy, s, font, fill, anchor="la", tracking=0):
    if tracking == 0:
        d.text(xy, s, font=font, fill=fill, anchor=anchor)
        return
    # manual tracking, anchored at start of string
    x, y = xy
    total = sum(d.textlength(ch, font=font) + tracking for ch in s) - tracking
    if anchor[0] == "m": x -= total / 2
    elif anchor[0] == "r": x -= total
    for ch in s:
        d.text((x, y), ch, font=font, fill=fill, anchor="l" + anchor[1])
        x += d.textlength(ch, font=font) + tracking

def rrect(d, box, rad, fill=None, outline=None, width=2):
    d.rounded_rectangle(box, radius=rad, fill=fill, outline=outline, width=width)

def shadowed_panel(img, box, rad=18, fill=PANEL, outline=STROKE, width=2, shadow=28):
    x0, y0, x1, y1 = box
    sh = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ds = ImageDraw.Draw(sh)
    ds.rounded_rectangle((x0 + 6, y0 + 10, x1 + 6, y1 + 10), radius=rad, fill=(0, 0, 0, 130))
    sh = sh.filter(ImageFilter.GaussianBlur(shadow / 2))
    img.alpha_composite(sh)
    d = ImageDraw.Draw(img)
    rrect(d, box, rad, fill=fill, outline=outline, width=width)

def glow_layer(img, layer, radius=18, strength=1.0):
    blur = layer.filter(ImageFilter.GaussianBlur(radius))
    if strength != 1.0:
        a = blur.split()[3].point(lambda v: int(v * strength))
        blur.putalpha(a)
    img.alpha_composite(blur)
    img.alpha_composite(layer)

def text_glow(img, xy, s, font, fill, anchor="la", radius=16, strength=1.0, tracking=0):
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    txt(d, xy, s, font, fill, anchor, tracking)
    glow_layer(img, layer, radius, strength)

def scaled_text(s, font, fill, scale=1.0, tracking=0, pad=40):
    """Render text to a tight RGBA image, then scale."""
    tmp = Image.new("RGBA", (width_guess := 2000, 400), (0, 0, 0, 0))
    d = ImageDraw.Draw(tmp)
    txt(d, (pad, pad), s, font, fill, "la", tracking)
    bbox = tmp.getbbox()
    if bbox is None:
        return Image.new("RGBA", (1, 1), (0, 0, 0, 0))
    pad2 = 4
    crop = tmp.crop((bbox[0] - pad2, bbox[1] - pad2, bbox[2] + pad2, bbox[3] + pad2))
    nw, nh = max(1, int(crop.width * scale)), max(1, int(crop.height * scale))
    return crop.resize((nw, nh), Image.LANCZOS)

def paste_center(img, im, cx, cy, alpha=1.0):
    if alpha < 1.0:
        im = im.copy()
        a = im.split()[3].point(lambda v: int(v * alpha))
        im.putalpha(a)
    img.alpha_composite(im, (int(cx - im.width / 2), int(cy - im.height / 2)))

def alpha_rect(img, box, color, alpha=255):
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rectangle(box, fill=color + (alpha,))
    img.alpha_composite(layer)

def vgradient(size, top, bottom):
    w, h = size
    grad = Image.new("RGB", (1, h))
    px = grad.load()
    for y in range(h):
        t = y / max(1, h - 1)
        px[0, y] = mixc(top, bottom, t)
    return grad.resize((w, h), Image.BILINEAR)

def noise_tile(rng, size=256):
    im = Image.new("L", (size, size))
    px = im.load()
    for y in range(size):
        for x in range(size):
            px[x, y] = rng.randint(0, 255)
    return im

# precomputed post assets
_VIGNETTE = None
_SCANLINES = None
_NOISE = None
def _init_post():
    global _VIGNETTE, _SCANLINES, _NOISE
    if _VIGNETTE is not None: return
    v = Image.new("L", (W, H), 0)
    px = v.load()
    cx, cy = W / 2, H / 2
    maxd = math.hypot(cx, cy)
    for y in range(0, H, 2):
        for x in range(0, W, 2):
            dnorm = math.hypot(x - cx, y - cy) / maxd
            val = int(255 * clamp((dnorm - 0.45) * 1.6) ** 1.4)
            px[x, y] = val
            if x + 1 < W: px[x + 1, y] = val
            if y + 1 < H:
                px[x, y + 1] = val
                if x + 1 < W: px[x + 1, y + 1] = val
    _VIGNETTE = v
    s = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ds = ImageDraw.Draw(s)
    for y in range(0, H, 3):
        ds.rectangle((0, y, W, y), fill=(0, 0, 0, 26))
    _SCANLINES = s
    _NOISE = noise_tile(random.Random(7), 256)

def post(img, t, vignette=0.55, scan=0.5, grain=0.25):
    """Apply finishing touches. img is RGB."""
    _init_post()
    out = img.convert("RGBA")
    if vignette > 0:
        v = _VIGNETTE.point(lambda p: int(p * vignette))
        overlay = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        overlay.putalpha(v)
        out = Image.alpha_composite(out, overlay)
    if scan > 0:
        s = _SCANLINES.copy()
        if scan != 1.0:
            a = s.split()[3].point(lambda p: int(p * scan))
            s.putalpha(a)
        out = Image.alpha_composite(out, s)
    if grain > 0:
        rng = random.Random(int(t * FPS * 13))
        ox, oy = rng.randrange(0, 200), rng.randrange(0, 200)
        n = Image.new("L", (W + 256, H + 256))
        for ty in range(0, H + 256, 256):
            for tx in range(0, W + 256, 256):
                n.paste(_NOISE, (tx, ty))
        n = n.crop((ox, oy, ox + W, oy + H))
        ga = n.point(lambda p: int((p - 128) * 0.18 * grain + 128))
        gr = Image.merge("RGBA", (ga, ga, ga, Image.new("L", (W, H), int(30 * grain))))
        out = Image.alpha_composite(out, gr)
    return out.convert("RGB")

# ---------------- pixel-art helpers ----------------
def draw_pixels(img, x, y, scale, rows, palette, alpha=255):
    """rows: list of strings; palette: char -> RGB or None."""
    d = ImageDraw.Draw(img)
    for j, row in enumerate(rows):
        for i, ch in enumerate(row):
            c = palette.get(ch)
            if c:
                d.rectangle((x + i * scale, y + j * scale, x + (i + 1) * scale - 1, y + (j + 1) * scale - 1),
                            fill=c + (alpha,) if len(c) == 3 else c)

def pixel_canvas(w, h, bg=(0, 0, 0, 0)):
    return Image.new("RGBA", (w, h), bg)

def upscale(im, scale):
    return im.resize((im.width * scale, im.height * scale), Image.NEAREST)

# tiny built-in 5x7 pixel font for game captions
PIXFONT = {
 'A':["01110","10001","10001","11111","10001","10001","10001"],
 'B':["11110","10001","11110","10001","10001","10001","11110"],
 'C':["01111","10000","10000","10000","10000","10000","01111"],
 'D':["11110","10001","10001","10001","10001","10001","11110"],
 'E':["11111","10000","11110","10000","10000","10000","11111"],
 'F':["11111","10000","11110","10000","10000","10000","10000"],
 'G':["01111","10000","10000","10111","10001","10001","01111"],
 'H':["10001","10001","11111","10001","10001","10001","10001"],
 'I':["11111","00100","00100","00100","00100","00100","11111"],
 'J':["00111","00010","00010","00010","00010","10010","01100"],
 'K':["10001","10010","10100","11000","10100","10010","10001"],
 'L':["10000","10000","10000","10000","10000","10000","11111"],
 'M':["10001","11011","10101","10101","10001","10001","10001"],
 'N':["10001","11001","10101","10011","10001","10001","10001"],
 'O':["01110","10001","10001","10001","10001","10001","01110"],
 'P':["11110","10001","10001","11110","10000","10000","10000"],
 'Q':["01110","10001","10001","10001","10101","10010","01101"],
 'R':["11110","10001","10001","11110","10100","10010","10001"],
 'S':["01111","10000","01110","00001","00001","10001","01110"],
 'T':["11111","00100","00100","00100","00100","00100","00100"],
 'U':["10001","10001","10001","10001","10001","10001","01110"],
 'V':["10001","10001","10001","10001","10001","01010","00100"],
 'W':["10001","10001","10001","10101","10101","11011","10001"],
 'X':["10001","10001","01010","00100","01010","10001","10001"],
 'Y':["10001","10001","01010","00100","00100","00100","00100"],
 'Z':["11111","00001","00010","00100","01000","10000","11111"],
 '0':["01110","10001","10011","10101","11001","10001","01110"],
 '1':["00100","01100","00100","00100","00100","00100","01110"],
 '2':["01110","10001","00001","00110","01000","10000","11111"],
 '3':["11111","00010","00100","00010","00001","10001","01110"],
 '4':["00010","00110","01010","10010","11111","00010","00010"],
 '5':["11111","10000","11110","00001","00001","10001","01110"],
 '6':["01110","10000","11110","10001","10001","10001","01110"],
 '7':["11111","00001","00010","00100","01000","01000","01000"],
 '8':["01110","10001","01110","10001","10001","10001","01110"],
 '9':["01110","10001","10001","01111","00001","00010","01100"],
 '.':["00000","00000","00000","00000","00000","00110","00110"],
 ':':["00000","00110","00110","00000","00110","00110","00000"],
 '-':["00000","00000","00000","11111","00000","00000","00000"],
 '/':["00001","00010","00010","00100","01000","01000","10000"],
 '!':["00100","00100","00100","00100","00100","00000","00100"],
 ' ':["00000"]*7,
}

def pixtext(img, x, y, s, scale, color, spacing=1):
    d = ImageDraw.Draw(img)
    cx = x
    for ch in s.upper():
        rows = PIXFONT.get(ch)
        if rows:
            for j, row in enumerate(rows):
                for i, v in enumerate(row):
                    if v == '1':
                        d.rectangle((cx + i * scale, y + j * scale, cx + (i + 1) * scale - 1, y + (j + 1) * scale - 1), fill=color)
            cx += (len(rows[0]) + spacing) * scale
    return cx

def pixtext_w(s, scale, spacing=1):
    return sum((len(PIXFONT.get(ch, PIXFONT[' '])[0]) + spacing) * scale for ch in s.upper()) - spacing * scale
