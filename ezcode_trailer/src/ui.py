"""EZCode interface mockup components and tiny game previews."""
import math, random
from PIL import Image, ImageDraw, ImageFilter
from base import *

# ---------------------------------------------------------------- UI chrome
def window(img, box, title, accent=CYAN, t=0.0, rad=16, fill=(16, 22, 38, 242), title_h=52, dots=True):
    x0, y0, x1, y1 = box
    shadowed_panel(img, box, rad=rad, fill=fill, outline=STROKE, width=2, shadow=36)
    d = ImageDraw.Draw(img)
    # title bar
    d.rounded_rectangle((x0, y0, x1, y0 + title_h), radius=rad, fill=(24, 32, 52, 255))
    d.rectangle((x0, y0 + title_h - rad, x1, y0 + title_h), fill=(24, 32, 52, 255))
    d.line((x0, y0 + title_h, x1, y0 + title_h), fill=(44, 56, 82), width=2)
    if dots:
        for i, c in enumerate([(255, 95, 86), (255, 189, 46), (39, 201, 63)]):
            d.ellipse((x0 + 20 + i * 26, y0 + title_h / 2 - 7, x0 + 34 + i * 26, y0 + title_h / 2 + 7), fill=c)
    f = F("mono", 22)
    txt(d, ((x0 + x1) / 2, y0 + title_h / 2), title, f, MUTED, "mm")
    # accent underline
    d.line((x0 + 12, y1 - 3, x1 - 12, y1 - 3), fill=accent + (120,), width=2)

def panel(img, box, title=None, accent=DIM, fill=(20, 27, 44, 255), rad=10):
    d = ImageDraw.Draw(img)
    rrect(d, box, rad, fill=fill, outline=(44, 56, 82), width=2)
    if title:
        x0, y0, x1, y1 = box
        d.rectangle((x0 + 2, y0 + 2, x1 - 2, y0 + 40), fill=(28, 37, 58))
        d.line((x0, y0 + 42, x1, y0 + 42), fill=(44, 56, 82), width=2)
        txt(d, (x0 + 14, y0 + 21), title.upper(), F("mono", 18), MUTED, "lm", tracking=2)

def button(d, box, label, accent=LIME, filled=True, size=20):
    if filled:
        rrect(d, box, 8, fill=accent, outline=None, width=0)
        txt(d, ((box[0] + box[2]) / 2, (box[1] + box[3]) / 2), label, F("mono", size), (10, 16, 10), "mm", tracking=1)
    else:
        rrect(d, box, 8, fill=None, outline=accent, width=2)
        txt(d, ((box[0] + box[2]) / 2, (box[1] + box[3]) / 2), label, F("mono", size), accent, "mm", tracking=1)

def slider(d, x, y, w, val, accent=CYAN, label=None):
    if label:
        txt(d, (x, y - 26), label, F("mono", 16), MUTED)
    d.rounded_rectangle((x, y, x + w, y + 6), radius=3, fill=(48, 60, 86))
    d.rounded_rectangle((x, y, x + int(w * val), y + 6), radius=3, fill=accent)
    cx = x + int(w * val)
    d.ellipse((cx - 9, y - 6, cx + 9, y + 12), fill=accent, outline=(10, 14, 24), width=2)

def checkbox(d, x, y, on=True, accent=LIME, label=None):
    rrect(d, (x, y, x + 18, y + 18), 4, fill=accent if on else None, outline=accent if not on else None, width=2)
    if on:
        d.line((x + 4, y + 9, x + 8, y + 13), fill=(10, 16, 10), width=3)
        d.line((x + 8, y + 13, x + 14, y + 4), fill=(10, 16, 10), width=3)
    if label:
        txt(d, (x + 28, y + 9), label, F("mono", 18), TXT, "lm")

def tree_row(d, x, y, label, color=TXT, indent=0, selected=False, icon="dot"):
    if selected:
        d.rounded_rectangle((x, y - 2, x + 250, y + 34), radius=6, fill=(38, 50, 78))
    ix = x + 8 + indent * 18
    if icon == "dot": d.ellipse((ix, y + 11, ix + 10, y + 21), fill=color)
    elif icon == "folder":
        d.rectangle((ix, y + 12, ix + 16, y + 22), fill=color)
        d.rectangle((ix, y + 9, ix + 8, y + 14), fill=color)
    elif icon == "file":
        d.rectangle((ix + 2, y + 9, ix + 12, y + 24), outline=color, width=2)
    txt(d, (ix + 24, y + 16), label, F("mono", 18), color, "lm")

def tab(d, x, y, label, active=False, accent=CYAN):
    w = d.textlength(label, font=F("mono", 18)) + 32
    d.rounded_rectangle((x, y, x + w, y + 34), radius=6, fill=(34, 45, 70) if active else (22, 29, 46))
    if active:
        d.rectangle((x + 8, y + 31, x + w - 8, y + 34), fill=accent)
    txt(d, (x + 16, y + 16), label, F("mono", 18), TXT if active else MUTED, "lm")
    return w + 6

# ---------------------------------------------------------------- code editor
LUA_SNIPPET = '''-- player.lua
local player = Entity.new("hero")
player.speed = 180

function player:update(dt)
  local mx = input.axis("left", "right")
  self.vx = mx * self.speed
  self.x = self.x + self.vx * dt

  if input.pressed("jump") and self.on_ground then
    self.vy = -JUMP_POWER
    sfx:play("jump")
  end
end'''

def tokenize_line(line):
    """Crude Lua tokenizer -> list of (text, color)."""
    out = []
    i = 0
    n = len(line)
    if line.strip().startswith("--"):
        return [(line, C_COM)]
    keywords = {"local", "function", "if", "then", "end", "and", "or", "not", "return", "for", "in", "do", "else", "elseif", "while"}
    while i < n:
        c = line[i]
        if c == '"':
            j = i + 1
            while j < n and line[j] != '"': j += 1
            j = min(n, j + 1)
            out.append((line[i:j], C_STR)); i = j
        elif c.isdigit():
            j = i
            while j < n and (line[j].isdigit() or line[j] == '.'): j += 1
            out.append((line[i:j], C_NUM)); i = j
        elif c.isalpha() or c == '_':
            j = i
            while j < n and (line[j].isalnum() or line[j] == '_'): j += 1
            word = line[i:j]
            if word in keywords: col = C_KEY
            elif j < n and line[j] == '(': col = C_FN
            elif word in ("self", "input", "sfx", "Entity", "dt"): col = C_VAR
            else: col = C_ID
            out.append((word, col)); i = j
        elif c == ':' and i + 1 < n and line[i + 1].isalpha():
            j = i + 1
            while j < n and (line[j].isalnum() or line[j] == '_'): j += 1
            out.append((line[i:j], C_FN)); i = j
        else:
            j = i
            while j < n and not (line[j].isalnum() or line[j] in '"_ '): j += 1
            if j == i: j = i + 1
            out.append((line[i:j], C_OP)); i = j
    return out

def code_editor(img, box, snippet, typed_chars, caret_on=True, active_line=None, font_size=30, show_autocomplete=False, ac_t=0.0, scroll=0):
    x0, y0, x1, y1 = box
    d = ImageDraw.Draw(img)
    f = F("mono", font_size)
    lh = int(font_size * 1.55)
    gutter_w = 64
    lines = snippet.split("\n")
    # visible area
    avail = (y1 - y0 - 20) // lh
    start = max(0, min(scroll, len(lines) - avail)) if len(lines) > avail else 0
    budget = typed_chars
    for i, line in enumerate(lines):
        li = i - start
        if li < 0: 
            budget -= len(line) + 1
            continue
        if li >= avail: break
        y = y0 + 10 + li * lh
        if active_line is not None and i == active_line:
            d.rounded_rectangle((x0 + 8, y - 4, x1 - 8, y + lh - 8), radius=6, fill=(28, 38, 60))
        # line number
        txt(d, (x0 + gutter_w - 18, y), str(i + 1), F("mono", int(font_size * 0.62)), DIM, "ra")
        x = x0 + gutter_w + 8
        shown = line[:max(0, budget)] if budget > 0 else ""
        budget -= len(line) + 1
        toks = tokenize_line(shown)
        for s, c in toks:
            d.text((x, y), s, font=f, fill=c)
            x += d.textlength(s, font=f)
        # caret on typed position
        if budget <= 0 and budget > -len(line) - 1 and caret_on:
            d.rectangle((x, y - 2, x + max(3, font_size // 3), y + lh - 10), fill=LIME)
    if show_autocomplete:
        ac_items = ["axis(", "pressed(", "released(", "mouse(", "touch("]
        aw, ah = 420, 52 + len(ac_items) * 44
        ax, ay = 700, 470
        pop = ease_out(seg(ac_t, 0.0, 0.14))
        if pop > 0:
            h = int(ah * pop)
            d.rounded_rectangle((ax, ay, ax + aw, ay + h), radius=10, fill=(28, 36, 56), outline=CYAN, width=2)
            if pop > 0.6:
                for k, it in enumerate(ac_items[:max(0, int((h - 52) / 44))]):
                    col = (38, 50, 78) if k == 0 else (28, 36, 56)
                    if k == 0:
                        d.rounded_rectangle((ax + 8, ay + 46 + k * 44, ax + aw - 8, ay + 46 + k * 44 + 38), radius=6, fill=col)
                    txt(d, (ax + 22, ay + 46 + k * 44 + 19), it, F("mono", 22), CYAN if k == 0 else TXT, "lm")
                    txt(d, (ax + aw - 22, ay + 46 + k * 44 + 19), "fn", F("mono", 16), DIM, "rm")

# ---------------------------------------------------------------- pixel sprites
HERO = [
 "  hh    ",
 " hhhh   ",
 " hssh   ",
 "  ss    ",
 " ses    ",
 " llll   ",
 " ll ll  ",
 " ll ll  ",
]
SLIME = [
 "        ",
 "  ggg   ",
 " gggggg ",
 "ggggggg ",
 "ggeggeg ",
 "ggggggg ",
 " ggggg  ",
 "  ggg   ",
]
GHOST = [
 "        ",
 " pppp   ",
 "pppppp  ",
 "ppeppe  ",
 "pppppp  ",
 "pppppp  ",
 "pp ppp  ",
 "        ",
]
SHIP = [
 "   c    ",
 "   cc   ",
 "  cccc  ",
 " cccccc ",
 "cc ww cc",
 " cccccc ",
 "  c  c  ",
 "        ",
]
HEART = [
 "        ",
 " rr rr  ",
 "rrrrrrr ",
 "rrrrrrr ",
 " rrrrr  ",
 "  rrr   ",
 "   r    ",
 "        ",
]
COIN = [
 "  aaa  ",
 " aaaaa ",
 "aa a aa",
 "aa a aa",
 " aaaaa ",
 "  aaa  ",
]
CAR = [
 "  cccc  ",
 " cccccc ",
 "cc ww cc",
 "cc ww cc",
 " cccccc ",
 "  cccc  ",
 "  w  w  ",
 "  w  w  ",
]
BUSH = [
 "        ",
 "  gg    ",
 " gggg   ",
 "gggggg  ",
 "ggggggg ",
 " ggggg  ",
 "        ",
 "        ",
]

def spr(img, x, y, scale, rows, pal):
    pix = Image.new("RGBA", (len(rows[0]), len(rows)), (0, 0, 0, 0))
    d = ImageDraw.Draw(pix)
    for j, row in enumerate(rows):
        for i, ch in enumerate(row):
            c = pal.get(ch)
            if c: d.point((i, j), c)
    img.alpha_composite(upscale(pix, scale), (int(x), int(y)))

HERO_PAL = {'h': (255, 120, 60), 's': (255, 205, 160), 'e': (30, 30, 40), 'l': LIME}
SLIME_PAL = {'g': (90, 220, 130), 'e': (20, 30, 25)}
GHOST_PAL = {'p': (170, 130, 255), 'e': (30, 24, 45)}
SHIP_PAL = {'c': CYAN, 'w': WHITE}
HEART_PAL = {'r': (255, 80, 110)}
COIN_PAL = {'a': AMBER}
CAR_PAL = {'c': (255, 90, 100), 'w': (240, 245, 255)}
BUSH_PAL = {'g': (60, 170, 90)}

# ---------------------------------------------------------------- game previews
PW, PH = 160, 90

def _canvas(bg):
    im = Image.new("RGBA", (PW, PH), bg + (255,))
    return im

def _stars(d, t, n=40, seed=3, speed=6.0):
    rng = random.Random(seed)
    for i in range(n):
        sx = rng.randrange(0, PW); sy = rng.randrange(0, PH); sp = rng.uniform(0.3, 1.0)
        yy = (sy + t * speed * sp) % PH
        c = int(120 + 120 * sp)
        d.point((sx, int(yy)), fill=(c, c, min(255, c + 40)))

def preview_platformer(t, scale=6, size=(960, 540)):
    im = _canvas((24, 18, 40)); d = ImageDraw.Draw(im)
    # parallax hills
    for k in range(3):
        off = (t * 14 * (k + 1)) % 160
        col = (40 + 12 * k, 26 + 10 * k, 60 + 12 * k)
        for i in range(-1, 3):
            d.ellipse((i * 120 - off, 60 + k * 10, i * 120 + 120 - off, 130 + k * 10), fill=col)
    _stars(d, t, 30)
    # ground
    for x in range(0, PW, 8):
        d.rectangle((x, 78, x + 8, 90), fill=(36, 26, 52))
        d.rectangle((x, 78, x + 7, 80), fill=(80, 56, 100))
    # platforms
    plats = [(28, 58, 30), (86, 44, 26), (124, 30, 28)]
    for (px, py, pw) in plats:
        d.rectangle((px, py, px + pw, py + 5), fill=(90, 60, 120))
        d.rectangle((px, py, px + pw, py + 1), fill=(150, 110, 180))
    # player runs and jumps across
    cycle = t % 6.0
    if cycle < 2.2:
        x = 10 + cycle * 28; y = 64
    elif cycle < 3.2:
        k = (cycle - 2.2); x = 71 + k * 15; y = 64 - 22 * math.sin(k * math.pi * 0.9)
    elif cycle < 4.6:
        x = 86 + (cycle - 3.2) * 26; y = 30
    else:
        k = cycle - 4.6; x = 123 + k * 10; y = 30 - 10 * math.sin(k * math.pi)
    if int(t * 8) % 2 == 0 and cycle < 2.2: pass
    spr(im, x, y - 8, 2, HERO, HERO_PAL)
    spr(im, 44, 66, 2, SLIME, SLIME_PAL)
    # coins
    for i, (cx, cy) in enumerate([(40, 48), (96, 34), (108, 34)]):
        bob = int(2 * math.sin(t * 4 + i))
        spr(im, cx, cy + bob, 1, COIN, COIN_PAL)
    # hearts HUD
    for i in range(3):
        spr(im, 4 + i * 9, 4, 1, HEART, HEART_PAL)
    txt_px = pixtext(im, PW - 34, 4, "12", 1, AMBER)
    return upscale(im, scale).resize(size, Image.NEAREST)

def preview_rpg(t, scale=6, size=(960, 540)):
    im = _canvas((52, 96, 60)); d = ImageDraw.Draw(im)
    # grass tiles
    rng = random.Random(5)
    for y in range(0, PH, 8):
        for x in range(0, PW, 8):
            c = (52 + rng.randrange(-6, 8), 96 + rng.randrange(-8, 8), 60 + rng.randrange(-6, 8))
            d.rectangle((x, y, x + 7, y + 7), fill=c)
    # path
    d.rectangle((0, 50, PW, 62), fill=(150, 130, 90))
    d.rectangle((0, 50, PW, 52), fill=(170, 150, 110))
    # trees
    for (tx, ty) in [(12, 12), (34, 16), (120, 10), (140, 20), (70, 8), (18, 70), (132, 68), (96, 72)]:
        spr(im, tx, ty, 2, BUSH, BUSH_PAL)
    # player walks
    walk = (t * 20) % 40
    px = 40 + (walk if int(t / 3) % 2 == 0 else -walk)
    spr(im, px, 46, 2, HERO, HERO_PAL)
    # slime follows on grid
    sx = 100 + 14 * math.sin(t * 1.5); sy = 40 + 8 * math.cos(t * 2.1)
    spr(im, sx, sy, 2, SLIME, SLIME_PAL)
    # dialog box pops periodically
    if (t % 5) > 3.0:
        k = ease_out(seg(t % 5, 3.0, 3.3))
        h = int(28 * k)
        d.rectangle((8, PH - 8 - h, PW - 8, PH - 8), fill=(20, 24, 40), outline=(230, 220, 190))
        if h > 20:
            pixtext(im, 14, PH - 8 - h + 6, "A SLIME!?", 1, (240, 235, 220))
            pixtext(im, 14, PH - 8 - h + 16, "> FIGHT  RUN", 1, (230, 220, 190))
    return upscale(im, scale).resize(size, Image.NEAREST)

def preview_shooter(t, scale=6, size=(960, 540)):
    im = _canvas((16, 12, 30)); d = ImageDraw.Draw(im)
    _stars(d, t, 50)
    # enemies
    for i in range(5):
        ex = 20 + i * 30 + 10 * math.sin(t * 2 + i)
        ey = 15 + (t * 18 + i * 9) % 40
        d.rectangle((ex - 3, ey - 2, ex + 3, ey + 2), fill=(255, 90, 110))
        d.rectangle((ex - 1, ey - 3, ex + 1, ey + 3), fill=(255, 150, 120))
        if int(t * 6 + i) % 5 == 0:
            d.rectangle((ex, ey + 4, ex, ey + 6), fill=AMBER)
    # bullets
    for i in range(10):
        bx = (i * 37 + t * 90) % PW
        by = (i * 23 + t * 70) % PH
        d.rectangle((bx, by, bx + 1, by + 3), fill=(255, 230, 120))
    # player ship dodges
    px = 80 + 34 * math.sin(t * 2.2); py = 74
    # laser
    if int(t * 10) % 2 == 0:
        d.rectangle((px + 3, 0, px + 4, py - 8), fill=(120, 255, 240))
    spr(im, px, py, 1, SHIP, SHIP_PAL)
    # explosion
    if (t % 2) < 0.3:
        k = (t % 2) / 0.3
        d.ellipse((px - 6 - 8 * k, py - 6 - 8 * k, px + 10 + 8 * k, py + 10 + 8 * k), outline=AMBER)
    pixtext(im, 4, 4, "SCORE 4200", 1, (200, 255, 220))
    return upscale(im, scale).resize(size, Image.NEAREST)

def preview_puzzle(t, scale=6, size=(960, 540)):
    im = _canvas((20, 16, 36)); d = ImageDraw.Draw(im)
    bw, bh = 8, 6
    ox, oy = 40, 8
    colors = [(70, 225, 255), (255, 80, 200), (255, 200, 80), (170, 245, 70), (160, 120, 255)]
    # grid background
    for gy in range(bh):
        for gx in range(bw):
            d.rectangle((ox + gx * 10, oy + gy * 10, ox + gx * 10 + 9, oy + gy * 10 + 9), outline=(40, 48, 70))
    # stack rises deterministically
    stack = [(gx, bh - 1) for gx in [2, 2, 4, 2, 6, 4, 2, 6, 6, 4, 2]]
    for k, (gx, gy) in enumerate(stack):
        pass
    # animated tetromino falling, rotating
    piece = [(-1, 0), (0, 0), (1, 0), (0, -1)]
    fy = (t * 3) % 4
    fx = 3 + int(math.sin(t)) 
    for dx, dy in piece:
        gx, gy = 3 + dx, int(1 + fy) + dy
        if 0 <= gx < bw and 0 <= gy < bh:
            d.rectangle((ox + gx * 10, oy + gy * 10, ox + gx * 10 + 9, oy + gy * 10 + 9), fill=colors[(int(t*2)) % 5])
    # filled rows from bottom
    for row in range(int(t * 1.5) % bh):
        for gx in range(bw):
            if (gx * 7 + row * 3 + int(t)) % 4 != 0:
                d.rectangle((ox + gx * 10, oy + (bh - 1 - row) * 10, ox + gx * 10 + 9, oy + (bh - 1 - row) * 10 + 9), fill=colors[(gx + row) % 5])
    pixtext(im, 4, 4, "LINES 12", 1, AMBER)
    return upscale(im, scale).resize(size, Image.NEAREST)

def preview_racing(t, scale=6, size=(960, 540)):
    im = _canvas((18, 14, 30)); d = ImageDraw.Draw(im)
    # road in perspective
    d.polygon([(60, 0), (100, 0), (130, PH), (30, PH)], fill=(44, 44, 58))
    for k in range(8):
        yy = ((k * 14 + t * 80) % (PH + 20)) - 10
        wdt = 2 + (yy / PH) * 3
        d.rectangle((80 - wdt / 2, yy, 80 + wdt / 2, yy + 6 + yy / 20), fill=(230, 220, 160))
    # side lights
    for k in range(10):
        yy = ((k * 12 + t * 80) % (PH + 12)) - 6
        xoff = 30 + (yy / PH) * 20
        d.rectangle((xoff - 2, yy, xoff, yy + 2), fill=CYAN)
        d.rectangle((160 - xoff - 2, yy, 160 - xoff, yy + 2), fill=MAGENTA)
    # player car
    cx = 80 + 14 * math.sin(t * 3)
    spr(im, cx - 4, PH - 22, 1, CAR, CAR_PAL)
    # rivals
    for i, off in enumerate([-18, 20, 2]):
        ry = ((t * 60 + i * 30) % (PH + 30)) - 10
        sx = 80 + off * (0.4 + ry / PH)
        spr(im, sx, ry, 1, CAR, {'c': (90 + i * 50, 200 - i * 40, 255), 'w': (240, 245, 255)})
    pixtext(im, 4, 4, "LAP 2/3", 1, (200, 255, 220))
    pixtext(im, PW - 52, 4, "98 MPH", 1, AMBER)
    return upscale(im, scale).resize(size, Image.NEAREST)

def preview_rhythm(t, scale=6, size=(960, 540)):
    im = _canvas((14, 12, 28)); d = ImageDraw.Draw(im)
    lanes = 4
    xs = [28 + i * 26 for i in range(lanes)]
    for i, x in enumerate(xs):
        d.rectangle((x, 0, x + 20, PH), fill=(24, 22, 44))
        d.line((x, 0, x, PH), fill=(40, 38, 70))
    beat = t * 2  # 120bpm eighth notes
    colors = [CYAN, MAGENTA, AMBER, LIME]
    for k in range(int(beat) - 6, int(beat) + 4):
        if k < 0: continue
        lane = (k * 7 + k // 3) % lanes
        yy = PH - (k - beat) * 26
        if -10 < yy < PH + 10:
            d.rounded_rectangle((xs[lane] + 1, yy - 10, xs[lane] + 19, yy), radius=4, fill=colors[lane])
    # hit line
    d.rectangle((0, PH - 18, PW, PH - 14), fill=(255, 255, 255, 200))
    # hit effects
    if abs(beat - round(beat)) < 0.12:
        lane = (int(round(beat)) * 7 + int(round(beat)) // 3) % lanes
        d.ellipse((xs[lane] - 4, PH - 30, xs[lane] + 25, PH - 2), outline=colors[lane], width=2)
    pixtext(im, 4, 4, "COMBO 48", 1, AMBER)
    pixtext(im, 4, 14, "ACCURACY 98%", 1, (200, 255, 220))
    return upscale(im, scale).resize(size, Image.NEAREST)

def preview_space(t, scale=6, size=(960, 540)):
    im = _canvas((10, 10, 24)); d = ImageDraw.Draw(im)
    _stars(d, t, 60, speed=10)
    # planet
    d.ellipse((110, 10, 190, 70), fill=(90, 60, 140))
    d.ellipse((116, 14, 184, 64), fill=(120, 80, 180))
    d.ellipse((126, 24, 150, 44), fill=(150, 110, 210))
    # asteroid field
    rng = random.Random(9)
    for i in range(8):
        ax = (rng.randrange(0, PW) + t * 24) % PW
        ay = rng.randrange(8, 70)
        r = rng.randrange(2, 5)
        d.ellipse((ax - r, ay - r, ax + r, ay + r), fill=(120, 104, 96))
    px = 30 + 20 * math.sin(t * 1.6)
    spr(im, px, 50, 1, SHIP, SHIP_PAL)
    # laser + hit
    d.rectangle((px + 3, 30, px + 4, 50), fill=(120, 255, 240))
    if (t % 1.4) < 0.5:
        d.ellipse((50, 24, 66, 40), outline=AMBER, width=2)
        d.ellipse((54, 28, 62, 36), fill=(255, 220, 120))
    pixtext(im, 4, 4, "SECTOR 7", 1, CYAN)
    return upscale(im, scale).resize(size, Image.NEAREST)

def preview_farm(t, scale=6, size=(960, 540)):
    im = _canvas((70, 130, 90)); d = ImageDraw.Draw(im)
    # field grid
    for gy in range(4):
        for gx in range(8):
            c = (120, 90, 60) if (gx + gy) % 2 == 0 else (130, 100, 70)
            d.rectangle((16 + gx * 17, 40 + gy * 12, 16 + gx * 17 + 16, 40 + gy * 12 + 11), fill=c)
    # crops growing
    for gy in range(4):
        for gx in range(8):
            k = (t * 1.2 + gx * 0.2 + gy * 0.3) % 3
            if k > 0.4:
                h = int(3 + 4 * min(1, k))
                cx = 16 + gx * 17 + 8; cy = 40 + gy * 12 + 8
                d.rectangle((cx - 1, cy - h, cx + 1, cy), fill=(60, 180, 80))
                d.rectangle((cx - 3, cy - h, cx + 3, cy - h + 2), fill=(90, 220, 110))
    # house
    d.rectangle((110, 8, 150, 34), fill=(180, 120, 90))
    d.polygon([(104, 10), (130, -4), (156, 10)], fill=(160, 80, 70))
    d.rectangle((124, 20, 136, 34), fill=(90, 60, 50))
    d.rectangle((112, 14, 120, 22), fill=(255, 230, 140))
    # player walks around
    px = 40 + 30 * math.sin(t * 0.8); py = 70 + 6 * math.cos(t * 1.3)
    spr(im, px, py, 2, HERO, HERO_PAL)
    # slime pet
    spr(im, px + 14, py + 6, 1, SLIME, SLIME_PAL)
    pixtext(im, 4, 4, "DAY 12", 1, (255, 245, 200))
    pixtext(im, PW - 34, 4, "$ 240", 1, AMBER)
    return upscale(im, scale).resize(size, Image.NEAREST)

PREVIEWS = [preview_platformer, preview_rpg, preview_shooter, preview_puzzle,
            preview_racing, preview_rhythm, preview_space, preview_farm]
GENRE_NAMES = ["PLATFORMER", "RPG", "SHOOTER", "PUZZLE", "RACING", "RHYTHM", "SPACE", "COZY"]

# ---------------------------------------------------------------- icons
def icon(img, cx, cy, size, kind, color=LIME, lw=6):
    d = ImageDraw.Draw(img)
    r = size / 2
    if kind == "code":
        d.line((cx - r * .7, cy - r * .5, cx - r * 1.1, cy), fill=color, width=lw)
        d.line((cx - r * 1.1, cy, cx - r * .7, cy + r * .5), fill=color, width=lw)
        d.line((cx + r * .7, cy - r * .5, cx + r * 1.1, cy), fill=color, width=lw)
        d.line((cx + r * 1.1, cy, cx + r * .7, cy + r * .5), fill=color, width=lw)
        d.line((cx + r * .25, cy - r * .7, cx - r * .25, cy + r * .7), fill=color, width=lw)
    elif kind == "sprite":
        d.rectangle((cx - r * .9, cy - r * .9, cx + r * .9, cy + r * .9), outline=color, width=lw)
        d.rectangle((cx - r * .4, cy - r * .4, cx + r * .1, cy + r * .1), fill=color)
    elif kind == "sound":
        d.line((cx - r, cy, cx + r, cy), fill=color, width=lw)
        for i, h in enumerate([.2, .7, 1.0, .5, .8, .3]):
            x = cx - r + i * (2 * r / 5)
            d.line((x, cy - r * h, x, cy + r * h), fill=color, width=lw // 2)
    elif kind == "map":
        d.rectangle((cx - r, cy - r, cx + r, cy + r), outline=color, width=lw)
        d.line((cx - r, cy, cx + r, cy), fill=color, width=lw // 2)
        d.line((cx, cy - r, cx, cy + r), fill=color, width=lw // 2)
    elif kind == "physics":
        d.ellipse((cx - r * .8, cy - r * .8, cx + r * .8, cy + r * .8), outline=color, width=lw)
        d.line((cx - r, cy + r, cx + r, cy - r), fill=color, width=lw // 2)
    elif kind == "multiplayer":
        d.ellipse((cx - r * .9, cy - r * .9, cx - r * .1, cy - r * .1), outline=color, width=lw // 2)
        d.ellipse((cx + r * .1, cy - r * .4, cx + r * .9, cy + r * .4), outline=color, width=lw // 2)
        d.arc((cx - r * .9, cy, cx + r * .1, cy + r), 180, 360, fill=color, width=lw // 2)
        d.arc((cx + r * .1, cy + r * .2, cx + r * 1.1, cy + r * 1.2), 180, 360, fill=color, width=lw // 2)
    elif kind == "export":
        d.line((cx, cy + r * .8, cx, cy - r * .8), fill=color, width=lw)
        d.line((cx - r * .6, cy - r * .2, cx, cy - r * .8), fill=color, width=lw)
        d.line((cx + r * .6, cy - r * .2, cx, cy - r * .8), fill=color, width=lw)
        d.line((cx - r * .9, cy + r * .4, cx - r * .9, cy + r), fill=color, width=lw)
        d.line((cx + r * .9, cy + r * .4, cx + r * .9, cy + r), fill=color, width=lw)
        d.line((cx - r * .9, cy + r, cx + r * .9, cy + r), fill=color, width=lw)
    elif kind == "pad":
        d.rounded_rectangle((cx - r, cy - r * .55, cx + r, cy + r * .55), radius=int(r * .4), outline=color, width=lw)
        d.line((cx - r * .55, cy, cx - r * .2, cy), fill=color, width=lw // 2)
        d.line((cx - r * .38, cy - r * .18, cx - r * .38, cy + r * .18), fill=color, width=lw // 2)
        d.ellipse((cx + r * .3, cy - r * .25, cx + r * .5, cy - r * .05), fill=color)
        d.ellipse((cx + r * .55, cy + 0, cx + r * .75, cy + r * .2), fill=color)
    elif kind == "cloud":
        d.ellipse((cx - r, cy - r * .5, cx, cy + r * .3), fill=color)
        d.ellipse((cx - r * .5, cy - r * .8, cx + r * .5, cy + r * .3), fill=color)
        d.ellipse((cx, cy - r * .4, cx + r, cy + r * .3), fill=color)
        d.rectangle((cx - r, cy, cx + r, cy + r * .3), fill=color)

ICON_KINDS = [("code", "CODE"), ("sprite", "SPRITES"), ("sound", "SOUND"),
              ("map", "MAPS"), ("physics", "PHYSICS"), ("multiplayer", "MULTIPLAYER"),
              ("export", "EXPORT"), ("pad", "GAME FEEL"), ("cloud", "CLOUD")]
