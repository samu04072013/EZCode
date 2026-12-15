"""Scenes 1-5: hook, UI showcase, code editor, asset montage, split preview."""
import math, random
from PIL import Image, ImageDraw, ImageFilter
from base import *
from ui import *

# ---------------------------------------------------------------- shared bits
def bg_grid(img, t, color=CYAN, alpha=16, spacing=64, drift=0.0):
    d = ImageDraw.Draw(img)
    off = int((t * 14 + drift) % spacing)
    for x in range(-spacing + off, W, spacing):
        d.line((x, 0, x, H), fill=color + (alpha,), width=1)
    for y in range(0, H, spacing):
        d.line((0, y, W, y), fill=color + (alpha,), width=1)

def bg_glow(img, cx, cy, r, color, alpha=70):
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=color + (alpha,))
    layer = layer.filter(ImageFilter.GaussianBlur(r / 2))
    img.alpha_composite(layer)

def section_tag(img, t, t0, idx, label, color=LIME, x=84, y=54, big=None):
    k = ease_out(seg(t, t0, t0 + 0.35))
    if k <= 0: return
    d = ImageDraw.Draw(img)
    off = int((1 - k) * -40)
    txt(d, (x + off, y), idx, F("mono", 26), color, "la", tracking=4)
    txt(d, (x + off + 74, y + 3), "/ " + label, F("mono", 24), MUTED, "la", tracking=6)
    d.line((x + off, y + 38, x + off + int(300 * k), y + 38), fill=color + (160,), width=3)
    if big:
        kb = ease_out(seg(t, t0 + 0.1, t0 + 0.5))
        im = scaled_text(big, F("black", 120), TXT, scale=0.5 + 0.5 * kb)
        paste_center(img, im, x + im.width / 2, y + 140)

def logo(img, cx, cy, scale=1.0, badge=LIME, word=TXT, glow=True):
    """EZCode lockup. scale 1.0 => badge ~ 150px."""
    bs = 150 * scale
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    x0, y0 = cx - bs * 1.9, cy - bs / 2
    rrect(d, (x0, y0, x0 + bs, y0 + bs), int(bs * 0.22), fill=badge)
    # inner bevel
    d.rounded_rectangle((x0 + 8, y0 + 8, x0 + bs - 8, y0 + bs - 8), radius=int(bs * 0.18), outline=(255, 255, 255, 60), width=3)
    ezf = F("black", int(bs * 0.52))
    txt(d, (x0 + bs / 2, y0 + bs / 2 - bs * 0.02), "EZ", ezf, (12, 20, 8), "mm")
    wf = F("black", int(bs * 0.62))
    d.text((x0 + bs + bs * 0.22, cy), "Code", font=wf, fill=word, anchor="lm")
    if glow:
        gl = layer.filter(ImageFilter.GaussianBlur(26))
        a = gl.split()[3].point(lambda v: int(v * 0.55))
        gl.putalpha(a)
        img.alpha_composite(gl)
    img.alpha_composite(layer)

def center_zoom(img, im, scale, cx=W/2, cy=H/2):
    if scale != 1.0:
        nw, nh = max(1, int(im.width * scale)), max(1, int(im.height * scale))
        im = im.resize((nw, nh), Image.BILINEAR)
    img.alpha_composite(im, (int(cx - im.width / 2), int(cy - im.height / 2)))

# ================================================================ S1 hook
def scene_hook(t, lt):
    img = Image.new("RGBA", (W, H), BG + (255,))
    bg_grid(img, t, color=(80, 110, 170), alpha=10, spacing=72)
    bg_glow(img, W / 2, H / 2, 620, (30, 50, 90), alpha=90)
    d = ImageDraw.Draw(img)

    # terminal typing beat
    term = ease_out(seg(lt, 0.05, 0.3))
    if term > 0:
        s = "> make game"
        n = int(clamp01((lt - 0.1) / 0.55) * len(s))
        shown = s[:n]
        col = (120, 255, 160)
        tw = d.textlength(shown, font=F("mono", 54))
        x = W / 2 - d.textlength(s, font=F("mono", 54)) / 2
        txt(d, (x, H / 2 - 200), shown, F("mono", 54), col, "la")
        if (int(lt * 8) % 2 == 0):
            d.rectangle((x + tw + 10, H / 2 - 200, x + tw + 34, H / 2 - 152), fill=col)

    # big slam words
    for word, t0, col, y in [("MAKE", 0.62, TXT, H / 2 - 120), ("GAMES.", 0.86, LIME, H / 2 - 8)]:
        k = seg(lt, t0, t0 + 0.22)
        if k > 0:
            sc = 0.8 + 0.35 * ease_out(k) - 0.15 * (1 - k) ** 3
            im = scaled_text(word, F("black", 210), col, scale=sc)
            paste_center(img, im, W / 2, y, alpha=clamp01(k * 3))

    # glitch flash + switch to THE EASY WAY
    if 1.55 < lt < 1.75:
        d = ImageDraw.Draw(img)
        for i in range(18):
            yy = random.Random(int(lt * 100) + i).randrange(0, H)
            d.rectangle((0, yy, W, yy + 6), fill=(255, 255, 255, 30))
    k2 = seg(lt, 1.75, 2.05)
    if k2 > 0:
        # wipe away old words with a band
        band = ease_io(seg(lt, 1.5, 1.85))
        if band < 1:
            alpha_rect(img, (0, 0, W, H), BG, int(255 * band * 0.85))
        im = scaled_text("THE EASY WAY.", F("black", 120), TXT, scale=0.7 + 0.3 * ease_out(k2))
        paste_center(img, im, W / 2, H / 2 - 40)
        k3 = seg(lt, 2.05, 2.35)
        if k3 > 0:
            im = scaled_text("NO ENGINEERING DEGREE REQUIRED", F("mono", 30), MUTED, scale=1)
            paste_center(img, im, W / 2, H / 2 + 66, alpha=k3)

    # floating pixel friends
    rng = random.Random(4)
    for i, (rows, pal) in enumerate([(SLIME, SLIME_PAL), (COIN, COIN_PAL), (HEART, HEART_PAL), (GHOST, GHOST_PAL)]):
        k = seg(lt, 1.7 + i * 0.12, 2.2 + i * 0.12)
        if 0 < k < 1.01:
            ang = i * 1.9 + lt * 1.2
            px = W / 2 + math.cos(ang) * (420 + i * 90) - 32
            py = H / 2 - 240 + math.sin(ang * 1.3) * 120
            spr(img, px, py, 4, rows, pal)

    # logo slam
    kl = seg(lt, 2.6, 2.9)
    if kl > 0:
        s = 0.6 + 0.6 * ease_back(kl) 
        s = min(s, 1.0 + 0.6 * (1 - ease_out(kl)))
        # ring burst
        if kl < 0.8:
            rr = int(120 + 700 * ease_out(kl))
            d.ellipse((W / 2 - rr, H / 2 + 120 - rr, W / 2 + rr, H / 2 + 120 + rr), outline=LIME + (int(160 * (1 - kl)),), width=3)
        # draw logo on temp for scaling
        tmp = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        logo(tmp, W / 2 + 120, H / 2 + 130, 0.9, glow=False)
        bbox = tmp.getbbox()
        if bbox:
            crop = tmp.crop(bbox)
            nw, nh = int(crop.width * s), int(crop.height * s)
            crop = crop.resize((nw, nh), Image.LANCZOS)
            paste_center(img, crop, W / 2, H / 2 + 130, alpha=clamp01(kl * 2))

    # zoom transition out (last 0.4s)
    kz = seg(lt, 3.6, 4.0)
    if kz > 0:
        # radial blur-ish zoom: scale whole frame up and darken edges
        s = 1 + 0.5 * ease_in(kz)
        im = img.convert("RGB").resize((int(W * s), int(H * s)), Image.BILINEAR)
        im = im.crop(((im.width - W) // 2, (im.height - H) // 2, (im.width + W) // 2, (im.height + H) // 2))
        img = im.convert("RGBA")
    return img

# ================================================================ S2 UI showcase
def scene_ui(t, lt):
    img = Image.new("RGBA", (W, H), BG + (255,))
    bg_grid(img, t, color=(90, 120, 190), alpha=12, spacing=80)
    bg_glow(img, W * 0.3, H * 0.25, 700, (28, 48, 90), alpha=100)
    bg_glow(img, W * 0.8, H * 0.8, 600, (20, 60, 70), alpha=60)
    d = ImageDraw.Draw(img)

    # camera: slow push in
    cam = 1.0 + 0.035 * ease_io(lt / 8.0)
    wx0, wy0, wx1, wy1 = 140, 130, 1780, 960

    def P(x0, y0, x1, y1, delay, dx=0, dy=0, dur=0.45):
        k = ease_out(seg(lt, delay, delay + dur))
        off = int((1 - k) * dx), int((1 - k) * dy)
        return (x0 + off[0], y0 + off[1], x1 + off[0], y1 + off[1]), k

    # main window
    wk = ease_out(seg(lt, 0.1, 0.6))
    wbox, _ = P(wx0, wy0, wx1, wy1, 0.05, dy=50, dur=0.5)
    window(img, wbox, "EZCode  -  dungeon_dash.ez", accent=LIME, title_h=56)
    # menu row
    d = ImageDraw.Draw(img)
    for i, m in enumerate(["File", "Edit", "View", "Run", "Help"]):
        txt(d, (wx0 + 150 + i * 86, wy0 + 28), m, F("mono", 19), MUTED, "lm")
    # run button in title bar
    run_glow = pulse(lt, 1.0)
    button(d, (wx1 - 220, wy0 + 12, wx1 - 120, wy0 + 44), "> RUN", LIME, True, 19)
    button(d, (wx1 - 108, wy0 + 12, wx1 - 20, wy0 + 44), "SAVE", CYAN, False, 19)

    # left: scene tree
    lbox, lk = P(160, 200, 480, 770, 0.45, dx=-90)
    if lk > 0.01:
        panel(img, lbox, "SCENE")
        rows = [("dungeon_dash", LIME, 0, "folder"), ("World", CYAN, 1, "folder"), ("Player", AMBER, 2, "file"),
                ("Enemies", AMBER, 2, "folder"), ("Slime", MUTED, 3, "file"), ("Bat", MUTED, 3, "file"),
                ("Tilemap", PURPLE, 1, "file"), ("Camera", CYAN, 1, "file"), ("UI", GREEN, 0, "folder"),
                ("HUD", MUTED, 1, "file")]
        for i, (label, col, ind, ic) in enumerate(rows):
            rk = ease_out(seg(lt, 0.6 + i * 0.05, 0.8 + i * 0.05))
            if rk > 0:
                tree_row(d, 176, 258 + i * 44, label, col, ind, selected=(label == "Player"), icon=ic)
        # add button
        button(d, (180, 724, 460, 760), "+ ADD NODE", CYAN, False, 18)

    # center viewport with live game
    vbox, vk = P(500, 200, 1360, 770, 0.3, dy=60)
    if vk > 0.01:
        d.rectangle(vbox, fill=(8, 10, 18))
        d.rectangle(vbox, outline=(60, 74, 104), width=2)
        # toolbar
        d.rectangle((vbox[0], vbox[1], vbox[2], vbox[1] + 40), fill=(22, 28, 46))
        txt(d, (vbox[0] + 14, vbox[1] + 20), "VIEWPORT", F("mono", 16), MUTED, "lm", tracking=2)
        txt(d, (vbox[2] - 16, vbox[1] + 20), "160 x 90  |  24 fps", F("mono", 15), DIM, "rm")
        vw, vh = vbox[2] - vbox[0] - 8, vbox[3] - vbox[1] - 48
        prev = preview_platformer(lt, scale=6, size=(vw, vh))
        img.alpha_composite(prev.convert("RGBA"), (vbox[0] + 4, vbox[1] + 44))
        # running badge after 6s
        if lt > 5.8:
            kb = spring(seg(lt, 5.8, 6.3))
            bw = int(160 * kb)
            d.rounded_rectangle((vbox[2] - bw - 16, vbox[1] + 54, vbox[2] - 16, vbox[1] + 92), radius=8, fill=(20, 40, 26, 230), outline=LIME, width=2)
            if kb > 0.7:
                d.ellipse((vbox[2] - bw, vbox[1] + 68, vbox[2] - bw + 10, vbox[1] + 78), fill=LIME)
                txt(d, (vbox[2] - bw + 20, vbox[1] + 73), "RUNNING", F("mono", 17), LIME, "lm")

    # right inspector
    rbox, rk = P(1380, 200, 1760, 770, 0.55, dx=90)
    if rk > 0.01:
        panel(img, rbox, "INSPECTOR")
        txt(d, (1398, 262), "Player", F("mono", 24), TXT)
        d.line((1398, 298, 1742, 298), fill=(44, 56, 82), width=2)
        slider(d, 1398, 350, 344, 0.55, CYAN, "MOVE SPEED")
        slider(d, 1398, 410, 344, 0.3, MAGENTA, "GRAVITY")
        slider(d, 1398, 470, 344, 0.75, AMBER, "JUMP POWER")
        checkbox(d, 1398, 520, True, LIME, "Animated")
        checkbox(d, 1398, 560, False, CYAN, "Flip X")
        checkbox(d, 1398, 600, True, MAGENTA, "Collision")
        # sprite preview chip
        d.rounded_rectangle((1398, 646, 1742, 746), radius=8, fill=(16, 22, 36), outline=(44, 56, 82), width=2)
        txt(d, (1414, 664), "SPRITE", F("mono", 15), MUTED, tracking=2)
        spr(img, 1440, 684, 4, HERO, HERO_PAL)
        txt(d, (1530, 692), "hero_01.png", F("mono", 17), TXT, "lm")
        txt(d, (1530, 716), "16 x 16", F("mono", 15), DIM, "lm")

    # bottom asset browser
    bbox, bk = P(160, 800, 1760, 940, 0.7, dy=70)
    if bk > 0.01:
        panel(img, bbox, "ASSETS")
        kinds = [("hero.png", HERO, HERO_PAL), ("slime.png", SLIME, SLIME_PAL), ("ghost.png", GHOST, GHOST_PAL),
                 ("coin.png", COIN, COIN_PAL), ("ship.png", SHIP, SHIP_PAL), ("heart.png", HEART, HEART_PAL)]
        for i, (name, rows, pal) in enumerate(kinds):
            ax = 180 + i * 250
            kk = ease_out(seg(lt, 0.85 + i * 0.06, 1.0 + i * 0.06))
            if kk <= 0: continue
            d.rounded_rectangle((ax, 852, ax + 230, 924), radius=8, fill=(26, 34, 54), outline=(50, 62, 90), width=2)
            spr(img, ax + 12, 860, 4, rows, pal)
            txt(d, (ax + 66, 874), name, F("mono", 16), TXT, "lm")
            txt(d, (ax + 66, 898), "16 x 16", F("mono", 14), DIM, "lm")

    # caption
    kc = seg(lt, 6.4, 6.9)
    if kc > 0:
        im = scaled_text("ONE EDITOR. EVERY TOOL.", F("black", 84), TXT, scale=0.85 + 0.15 * ease_out(kc))
        paste_center(img, im, W / 2, 1005, alpha=kc)

    # zoom out transition
    return img

# ================================================================ S3 code editor
def scene_code(t, lt):
    img = Image.new("RGBA", (W, H), (8, 11, 20, 255))
    bg_grid(img, t, color=(90, 120, 190), alpha=8, spacing=90)
    bg_glow(img, W * 0.7, H * 0.3, 700, (30, 60, 70), alpha=60)
    d = ImageDraw.Draw(img)
    section_tag(img, lt, 0.0, "02", "CODE", LIME)

    wx0, wy0, wx1, wy1 = 200, 170, 1720, 1010
    window(img, (wx0, wy0, wx1, wy1), "EZCode  -  player.lua", accent=CYAN, title_h=54)
    d = ImageDraw.Draw(img)
    # tabs
    tx = wx0 + 20
    for name, active in [("player.lua", True), ("world.lua", False), ("main.lua", False), ("sfx.lua", False)]:
        tx += tab(d, tx, wy0 + 66, name, active, LIME)
    # editor area
    ex0, ey0, ex1, ey1 = wx0 + 20, wy0 + 112, wx1 - 320, wy1 - 44
    d.rectangle((ex0, ey0, ex1, ey1), fill=(13, 17, 28), outline=(40, 50, 74), width=2)
    # right minimap/outline
    d.rectangle((ex1 + 16, ey0, wx1 - 20, ey1), fill=(15, 20, 32), outline=(40, 50, 74), width=2)
    txt(d, (ex1 + 32, ey0 + 22), "OUTLINE", F("mono", 15), MUTED, tracking=2)
    for i, (nm, col) in enumerate([("player", LIME), ("update(dt)", CYAN), ("input.axis", AMBER), ("input.pressed", AMBER), ("sfx:play", MAGENTA)]):
        txt(d, (ex1 + 32, ey0 + 60 + i * 30), nm, F("mono", 17), col)
    # minimap bars
    for i in range(24):
        rng = random.Random(i)
        wdt = rng.randrange(30, 240)
        d.rectangle((ex1 + 32, ey0 + 260 + i * 12, ex1 + 32 + wdt, ey0 + 266 + i * 12), fill=(60, 80, 80 + rng.randrange(0, 40)))

    # typing
    total = len(LUA_SNIPPET)
    type_start = 0.45
    rate = 58.0
    typed = int(clamp01((lt - type_start) * rate / total) * total)
    typed = min(total, typed)
    # autocomplete window when input. typed
    idx_ac = LUA_SNIPPET.find('input.axis')
    show_ac = idx_ac + 6 <= typed <= idx_ac + 22
    ac_t = lt - (type_start + idx_ac / rate)
    code_editor(img, (ex0 + 2, ey0 + 2, ex1 - 2, ey1 - 2), LUA_SNIPPET, typed,
                caret_on=(int(lt * 6) % 2 == 0), active_line=7, font_size=31,
                show_autocomplete=show_ac, ac_t=ac_t)

    # status bar
    d.rectangle((wx0 + 20, wy1 - 38, wx1 - 20, wy1 - 10), fill=(20, 26, 42))
    txt(d, (wx0 + 34, wy1 - 24), "Lua 5.4", F("mono", 15), MUTED, "lm")
    txt(d, (wx0 + 140, wy1 - 24), "UTF-8", F("mono", 15), MUTED, "lm")
    txt(d, (wx0 + 230, wy1 - 24), "Ln 8, Col 12", F("mono", 15), MUTED, "lm")
    ok = typed >= idx_ac + 6
    txt(d, (wx1 - 40, wy1 - 24), "0 ERRORS" if ok else "...", F("mono", 15), GREEN if ok else DIM, "rm")
    d.ellipse((wx1 - 140, wy1 - 30, wx1 - 128, wy1 - 18), fill=GREEN if ok else DIM)

    # run button click at 6.9
    run_t = 6.9
    if lt > run_t:
        k = seg(lt, run_t, run_t + 0.12)
        if k < 1:
            rr = int(20 + 240 * ease_out(k))
            d.ellipse((W - 330 - rr, 130 - rr, W - 330 + rr, 130 + rr), outline=LIME + (int(220 * (1 - k)),), width=6)
        # green flash bar
        flick = 1 - seg(lt, run_t, run_t + 0.35)
        alpha_rect(img, (0, 0, W, H), (120, 255, 140), int(26 * flick))
        d.rounded_rectangle((W - 470, 62, W - 210, 102), radius=10, fill=(20, 40, 26), outline=LIME, width=2)
        txt(d, (W - 340, 82), "RUNNING...", F("mono", 20), LIME, "mm")
        # mini preview appears bottom-right over window
        kp = ease_out(seg(lt, run_t + 0.1, run_t + 0.5))
        if kp > 0:
            pw, ph = 280, 158
            px, py = wx1 - pw - 36, wy1 - ph - 56
            d.rectangle((px - 3, py - 3, px + pw + 3, py + ph + 3), fill=(10, 14, 24), outline=LIME, width=2)
            pv = preview_platformer(lt, scale=6, size=(pw, ph))
            img.alpha_composite(pv.convert("RGBA"), (px, py))
    return img

# ================================================================ S4 asset montage
def _sprite_studio(img, t, lt, box):
    d = ImageDraw.Draw(img)
    x0, y0, x1, y1 = box
    grid_n = 16
    cell = 26
    gx, gy = x0 + 40, y0 + 90
    for j in range(grid_n):
        for i in range(grid_n):
            c = (30, 38, 56) if (i + j) % 2 == 0 else (26, 33, 50)
            d.rectangle((gx + i * cell, gy + j * cell, gx + (i + 1) * cell - 1, gy + (j + 1) * cell - 1), fill=c)
    d.rectangle((gx, gy, gx + grid_n * cell, gy + grid_n * cell), outline=(70, 86, 120), width=2)
    # paint slime pixel by pixel
    pal = {'g': (90, 220, 130), 'e': (20, 30, 25), 'h': (160, 255, 190)}
    rows = SLIME
    n = int(clamp01((lt - 0.25) / 1.3) * 64)
    k = 0
    for j, row in enumerate(rows):
        for i, ch in enumerate(row):
            if ch != ' ':
                k += 1
                if k <= n:
                    d.rectangle((gx + i * cell, gy + j * cell, gx + (i + 1) * cell - 1, gy + (j + 1) * cell - 1), fill=pal[ch])
    # brush cursor
    bx = gx + ((int(t * 6) % grid_n)) * cell
    by = gy + ((int(t * 6) // 3) % grid_n) * cell
    d.rectangle((bx, by, bx + cell, by + cell), outline=WHITE, width=2)
    # palette
    swatches = [(90, 220, 130), (20, 30, 25), (160, 255, 190), LIME, CYAN, MAGENTA, AMBER, (255, 120, 60), PURPLE, (70, 90, 130), (240, 245, 255), (10, 14, 26)]
    for i, c in enumerate(swatches):
        px = x0 + 40 + (i % 6) * 44
        py = y0 + 90 + grid_n * cell + 30 + (i // 6) * 44
        d.rounded_rectangle((px, py, px + 34, py + 34), radius=6, fill=c, outline=(80, 96, 128), width=2)
        if i == 0: d.rectangle((px - 4, py - 4, px + 38, py + 38), outline=WHITE, width=2)
    # big preview
    px = x1 - 300
    d.rounded_rectangle((px, y0 + 90, x1 - 40, y0 + 380), radius=10, fill=(18, 24, 38), outline=(56, 70, 100), width=2)
    spr(img, px + 60, y0 + 130, 10, SLIME, SLIME_PAL)
    txt(d, (px + 130, y0 + 360), "slime_01", F("mono", 18), MUTED, "mm")

def _tile_editor(img, t, lt, box):
    d = ImageDraw.Draw(img)
    x0, y0, x1, y1 = box
    n = 10
    cell = 44
    gx, gy = x0 + 60, y0 + 110
    rng = random.Random(11)
    for j in range(n):
        for i in range(n):
            K = (i + j) % 3
            c = (46, 60, 86) if K else (60, 80, 110)
            d.rectangle((gx + i * cell, gy + j * cell, gx + (i + 1) * cell - 1, gy + (j + 1) * cell - 1), fill=c, outline=(30, 38, 54))
    # painted path
    path = [(i, 5) for i in range(n)] + [(7, j) for j in range(5, 9)]
    shown = int(clamp01((lt - 0.2) / 1.2) * len(path))
    for k in range(shown):
        i, j = path[k]
        d.rectangle((gx + i * cell, gy + j * cell, gx + (i + 1) * cell - 1, gy + (j + 1) * cell - 1), fill=(120, 92, 60), outline=(150, 118, 76))
        d.rectangle((gx + i * cell + 4, gy + j * cell + 4, gx + (i + 1) * cell - 6, gy + (j + 1) * cell - 6), fill=(140, 108, 70))
    # brush cursor
    if shown > 0:
        i, j = path[min(shown, len(path) - 1)]
        d.rectangle((gx + i * cell - 2, gy + j * cell - 2, gx + (i + 1) * cell + 1, gy + (j + 1) * cell + 1), outline=AMBER, width=3)
    # tileset palette right
    px = x1 - 360
    txt(d, (px, y0 + 96), "TILESET", F("mono", 16), MUTED, tracking=2)
    for k in range(12):
        c = [(120, 92, 60), (60, 160, 100), (80, 120, 200), (200, 90, 120), (160, 140, 80), (90, 90, 110)][k % 6]
        d.rounded_rectangle((px + (k % 4) * 76, y0 + 130 + (k // 4) * 76, px + (k % 4) * 76 + 64, y0 + 130 + (k // 4) * 76 + 64), radius=6, fill=c, outline=(30, 38, 54), width=2)
        if k == 3: d.rectangle((px + 4 * 0 + 1, y0 + 130 + 76 - 4, px + 64, y0 + 130 + 76 + 60), outline=WHITE, width=3)

def _anim_editor(img, t, lt, box):
    d = ImageDraw.Draw(img)
    x0, y0, x1, y1 = box
    # big preview
    bob = int(6 * math.sin(lt * 10))
    d.rounded_rectangle((x0 + 60, y0 + 90, x0 + 460, y0 + 430), radius=12, fill=(16, 22, 36), outline=(56, 70, 100), width=2)
    # checker floor
    for j in range(10):
        for i in range(10):
            c = (28, 36, 54) if (i + j) % 2 else (24, 31, 47)
            d.rectangle((x0 + 60 + i * 40, y0 + 250 + j * 18, x0 + 60 + (i + 1) * 40 - 1, y0 + 250 + (j + 1) * 18 - 1), fill=c)
    spr(img, x0 + 200, y0 + 200 + bob, 8, HERO, HERO_PAL)
    # frame strip
    fy = y0 + 470
    txt(d, (x0 + 60, fy - 34), "WALK CYCLE", F("mono", 16), MUTED, tracking=2)
    for k in range(6):
        fx = x0 + 60 + k * 96
        active = (int(lt * 8) % 6) == k
        d.rounded_rectangle((fx, fy, fx + 84, fy + 84), radius=8, fill=(30, 38, 58) if active else (22, 28, 44), outline=LIME if active else (50, 62, 90), width=3 if active else 2)
        # walk frames: shift legs
        rows = list(HERO)
        if k % 2 == 0:
            rows[6] = " ll ll  "
            rows[7] = "  l  l  "
        else:
            rows[6] = " llll   "
            rows[7] = " l    l "
        spr(img, fx + 18, fy + 18, 6, rows, HERO_PAL)
    # onion skin note
    txt(d, (x0 + 60, fy + 108), "onion skin: ON", F("mono", 16), CYAN)
    d.rectangle((x0 + 240, fy + 112, x0 + 258, fy + 130), fill=CYAN)

def _sound_editor(img, t, lt, box):
    d = ImageDraw.Draw(img)
    x0, y0, x1, y1 = box
    # keyboard
    ky = y0 + 330
    for k in range(14):
        kx = x0 + 60 + k * 84
        white = (k % 7) not in (2, 6)
        d.rectangle((kx, ky, kx + 80, ky + 120), fill=(235, 238, 245) if white else (18, 22, 32), outline=(30, 36, 48))
        if white and int(t * 6 + k) % 7 == 0:
            d.rectangle((kx + 4, ky + 4, kx + 76, ky + 116), fill=LIME)
    # piano black keys
    for k in range(14):
        if (k % 7) in (2, 6):
            continue
        kx = x0 + 60 + k * 84 + 58
        d.rectangle((kx, ky, kx + 44, ky + 70), fill=(18, 22, 32))
        if int(t * 6 + k) % 9 == 0:
            d.rectangle((kx + 3, ky + 3, kx + 41, ky + 67), fill=CYAN)
    # waveform
    wy = y0 + 130
    for x in range(60, 900, 4):
        k = x / 900 * math.pi * 8
        amp = 70 * (0.35 + 0.65 * abs(math.sin(x * 0.01 + t * 8)))
        yv = amp * math.sin(k + t * 10)
        col = CYAN if x < 480 else MAGENTA
        d.line((x0 + x, wy - yv * 0.0 + 70, x0 + x, wy + 70 + yv), fill=col, width=3)
    d.line((x0 + 60, wy + 70, x0 + 900, wy + 70), fill=(50, 62, 90), width=2)
    # notes falling on grid
    for k in range(10):
        nx = x0 + 100 + (k * 137) % 780
        ny = y0 + 90 + ((k * 53 + t * 120) % 200)
        d.rounded_rectangle((nx, ny, nx + 26, ny + 18), radius=4, fill=AMBER)

def scene_assets(t, lt):
    img = Image.new("RGBA", (W, H), BG + (255,))
    bg_grid(img, t, color=(110, 90, 170), alpha=8, spacing=90)
    bg_glow(img, W * 0.5, H * 0.4, 800, (40, 30, 70), alpha=70)
    d = ImageDraw.Draw(img)
    section_tag(img, lt, 0.0, "03", "CREATE", MAGENTA)

    subs = [("DRAW", "SPRITE STUDIO", _sprite_studio, 0.0, 2.0),
            ("TILE", "TILEMAP PAINTER", _tile_editor, 2.0, 4.0),
            ("ANIMATE", "FRAME BY FRAME", _anim_editor, 4.0, 6.0),
            ("COMPOSE", "CHIPTUNE SYNTH", _sound_editor, 6.0, 8.0)]
    win_box = (150, 180, 1770, 980)
    if lt < 0.0: pass
    for i, (cap, sub, fn, s0, s1) in enumerate(subs):
        if not (s0 <= lt < s1):
            continue
        k_in = ease_out(seg(lt, s0, s0 + 0.22))
        k_out = seg(lt, s1 - 0.16, s1)
        scale = 0.985 + 0.015 * k_in
        # window
        window(img, win_box, "EZCode  -  " + sub.lower().replace(" ", "_"), accent=[MAGENTA, AMBER, CYAN, LIME][i], title_h=52)
        d = ImageDraw.Draw(img)
        # content
        for k in range(3):
            d.rounded_rectangle((win_box[0] + 24 + k * 140, win_box[1] + 66, win_box[0] + 150 + k * 140, win_box[1] + 100), radius=6,
                                fill=(34, 45, 70) if k == 0 else (24, 31, 48))
            txt(d, (win_box[0] + 44 + k * 140, win_box[1] + 83), ["CANVAS", "LAYERS", "EXPORT"][k], F("mono", 15), MUTED if k else TXT, "lm", tracking=1)
        fn(img, t, lt - s0, win_box)
        # caption bottom-left, pops
        kc = spring(seg(lt, s0 + 0.08, s0 + 0.4))
        if kc > 0:
            im = scaled_text(cap, F("black", 120), TXT, scale=0.6 + 0.4 * kc)
            img.alpha_composite(im, (110, 1000 - im.height))
            txt(d, (118 + im.width, 1000 - 26), sub, F("mono", 20), [MAGENTA, AMBER, CYAN, LIME][i], "ls", tracking=3)
        # quick zoom out on exit
        if k_out > 0:
            s = 1 + 0.08 * ease_in(k_out)
            im = img.convert("RGB").resize((int(W * s), int(H * s)), Image.BILINEAR)
            im = im.crop(((im.width - W) // 2, (im.height - H) // 2, (im.width + W) // 2, (im.height + H) // 2))
            img = im.convert("RGBA")
        break
    return img

# ================================================================ S5 split preview
def scene_split(t, lt):
    img = Image.new("RGBA", (W, H), BG + (255,))
    bg_grid(img, t, color=(70, 150, 170), alpha=10, spacing=80)
    bg_glow(img, W * 0.25, H * 0.5, 700, (20, 60, 70), alpha=80)
    d = ImageDraw.Draw(img)
    section_tag(img, lt, 0.0, "04", "PLAY", CYAN)

    wx0, wy0, wx1, wy1 = 150, 170, 1770, 980
    window(img, (wx0, wy0, wx1, wy1), "EZCode  -  live_preview.ez", accent=CYAN, title_h=52)
    d = ImageDraw.Draw(img)

    # split position animates in
    split = int(lerp(wx0 + 200, wx0 + 820, ease_out(seg(lt, 0.2, 0.9))))
    # left code panel
    d.rectangle((wx0 + 10, wy0 + 64, split - 8, wy1 - 10), fill=(13, 17, 28))
    # right preview
    pv_box = (split + 8, wy0 + 64, wx1 - 10, wy1 - 10)
    d.rectangle(pv_box, fill=(8, 10, 18))
    pw, ph = pv_box[2] - pv_box[0], pv_box[3] - pv_box[1]
    pv = preview_platformer(lt, scale=6, size=(pw, ph))
    img.alpha_composite(pv.convert("RGBA"), (pv_box[0], pv_box[1]))

    # divider handle
    hx = split
    d.rectangle((hx - 3, wy0 + 64, hx + 3, wy1 - 10), fill=(70, 86, 120))
    d.rounded_rectangle((hx - 22, (wy0 + wy1) / 2 - 44, hx + 22, (wy0 + wy1) / 2 + 44), radius=10, fill=(30, 38, 58), outline=CYAN, width=2)
    for k in range(3):
        d.ellipse((hx - 12 + k * 0, (wy0 + wy1) / 2 - 26 + k * 18, hx - 4, (wy0 + wy1) / 2 - 18 + k * 18), fill=MUTED)

    # labels EDIT / PLAY
    d.rounded_rectangle((wx0 + 26, wy0 + 76, wx0 + 130, wy0 + 112), radius=7, fill=(20, 30, 44), outline=LIME, width=2)
    txt(d, (wx0 + 78, wy0 + 94), "EDIT", F("mono", 17), LIME, "mm", tracking=2)
    d.rounded_rectangle((wx1 - 140, wy0 + 76, wx1 - 26, wy0 + 112), radius=7, fill=(20, 30, 44), outline=CYAN, width=2)
    txt(d, (wx1 - 83, wy0 + 94), "PLAY", F("mono", 17), CYAN, "mm", tracking=2)

    # code lines with speed highlighted
    f = F("mono", 30)
    lines = [
        ("-- live tweaks", C_COM, None),
        ("player.speed = ", C_ID, None),
        ("player.jump  = 520", C_ID, None),
        ("camera.zoom  = 1.2", C_ID, None),
        ("world.gravity = 980", C_ID, None),
    ]
    speed = 180 + (320 - 180) * ease_io(seg(lt, 1.9, 2.6))
    speed = int(round(speed))
    for i, (line, col, _) in enumerate(lines):
        yy = wy0 + 140 + i * 56
        if i == 1:
            d.rectangle((wx0 + 24, yy - 8, split - 30, yy + 40), fill=(30, 44, 50))
            txt(d, (wx0 + 34, yy), "player.speed = ", f, C_ID, "la")
            xx = wx0 + 34 + d.textlength("player.speed = ", font=f)
            txt(d, (xx, yy), str(speed), f, AMBER, "la")
            # underline the value
            vw = d.textlength(str(speed), font=f)
            d.line((xx, yy + 36, xx + vw, yy + 36), fill=AMBER, width=3)
            # drag cursor
            ck = ease_io(seg(lt, 1.9, 2.6))
            cx = xx + vw + 8
            d.polygon([(cx, yy - 2), (cx + 16, yy + 18), (cx + 6, yy + 18), (cx + 10, yy + 30), (cx + 3, yy + 32), (cx, yy + 20), (cx - 4, yy + 28), (cx - 10, yy + 22)], fill=WHITE)
        elif i == 0:
            txt(d, (wx0 + 34, yy), line, f, C_COM, "la")
        else:
            txt(d, (wx0 + 34, yy), line, f, col, "la")

    # speed gauge in preview corner
    gx, gy = pv_box[2] - 210, pv_box[1] + 26
    d.rounded_rectangle((gx, gy, gx + 180, gy + 84), radius=10, fill=(10, 16, 20, 220), outline=CYAN, width=2)
    txt(d, (gx + 16, gy + 14), "SPEED", F("mono", 14), MUTED, tracking=2)
    txt(d, (gx + 16, gy + 40), str(speed), F("mono", 30), AMBER)
    bw = int((speed - 150) / 200 * 140)
    d.rounded_rectangle((gx + 16, gy + 68, gx + 164, gy + 74), radius=3, fill=(40, 52, 70))
    d.rounded_rectangle((gx + 16, gy + 68, gx + 16 + bw, gy + 74), radius=3, fill=AMBER)
    # LIVE badge
    d.rounded_rectangle((pv_box[0] + 20, pv_box[1] + 22, pv_box[0] + 200, pv_box[1] + 58), radius=8, fill=(30, 12, 20), outline=RED, width=2)
    d.ellipse((pv_box[0] + 32, pv_box[1] + 33, pv_box[0] + 46, pv_box[1] + 47), fill=RED if pulse(lt, 0.8) > 0.35 else (80, 30, 40))
    txt(d, (pv_box[0] + 56, pv_box[1] + 40), "LIVE PREVIEW", F("mono", 16), RED, "lm", tracking=1)

    kc = seg(lt, 3.6, 4.1)
    if kc > 0:
        im = scaled_text("EDIT. SEE. INSTANTLY.", F("black", 76), TXT, scale=0.85 + 0.15 * ease_out(kc))
        paste_center(img, im, W / 2, 1025, alpha=kc)
    return img
