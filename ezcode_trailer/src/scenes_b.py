"""Scenes 6-9: genre rapid cuts, community, icons, closing title."""
import math, random
from PIL import Image, ImageDraw, ImageFilter
from base import *
from ui import *
from scenes_a import section_tag, bg_grid, bg_glow, logo

# ================================================================ S6 genre rapid cuts
def scene_genres(t, lt):
    idx = min(7, int(lt))
    fn = PREVIEWS[idx]
    img = fn(lt, scale=12, size=(W, H)).convert("RGBA")
    d = ImageDraw.Draw(img)
    # darken lower band
    band = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    db = ImageDraw.Draw(band)
    for i in range(240):
        a = int(150 * (i / 240) ** 1.5)
        db.rectangle((0, H - 240 + i, W, H - 240 + i + 1), fill=(5, 6, 12, a))
    img.alpha_composite(band)
    # top progress ticks
    for k in range(8):
        x = W / 2 - (8 * 44) / 2 + k * 44
        col = LIME if k == idx else (255, 255, 255, 70)
        d.rounded_rectangle((x, 54, x + 30, 62), radius=4, fill=col)
    # genre caption
    k = spring(seg(lt % 1.0, 0.02, 0.3))
    name = GENRE_NAMES[idx]
    im = scaled_text(name, F("black", 130), WHITE, scale=0.72 + 0.28 * k)
    img.alpha_composite(im, (90, H - 170 - im.height))
    d = ImageDraw.Draw(img)
    txt(d, (94, H - 152), f"{idx + 1:02d}", F("mono", 24), LIME, "la", tracking=2)
    txt(d, (94 + 60, H - 149), "GENRE", F("mono", 24), (255, 255, 255, 170), "la", tracking=6)
    # corner chip
    d.rounded_rectangle((W - 330, H - 128, W - 90, H - 84), radius=8, fill=(10, 12, 22, 200), outline=(255, 255, 255, 40), width=2)
    txt(d, (W - 300, H - 106), "MADE IN EZCODE", F("mono", 18), (255, 255, 255, 190), "lm", tracking=2)

    # final overlay on last clip
    ko = seg(lt, 7.15, 7.45)
    if ko > 0:
        alpha_rect(img, (0, 0, W, H), (6, 8, 16), int(170 * ko))
        im = scaled_text("ANY GENRE.", F("black", 170), LIME, scale=0.8 + 0.2 * ease_out(ko))
        paste_center(img, im, W / 2, H / 2 - 40, alpha=ko)
        im2 = scaled_text("IF YOU CAN IMAGINE IT, YOU CAN BUILD IT.", F("mono", 30), TXT, scale=1)
        paste_center(img, im2, W / 2, H / 2 + 90, alpha=ko)
    # flash on each cut
    ff = 1 - seg(lt % 1.0, 0.0, 0.14)
    if idx > 0 and ff > 0:
        alpha_rect(img, (0, 0, W, H), (255, 255, 255), int(60 * ff ** 2))
    return img

# ================================================================ S7 community
CARD_TITLES = ["neon drift", "slime farm", "dungeon dash", "star chef", "bit garden", "rocket run"]
CARD_AUTHORS = ["mika", "juno", "pip", "ari", "kai", "rue"]
AVATAR_COLS = [(255, 120, 90), (90, 220, 130), (90, 180, 255), (255, 200, 80), (200, 120, 255), (120, 240, 220)]

def _avatar(d, x, y, col, seed):
    rng = random.Random(seed)
    d.rounded_rectangle((x, y, x + 30, y + 30), radius=6, fill=(30, 38, 58), outline=col, width=2)
    d.rectangle((x + 6, y + 8, x + 24, y + 24), fill=col)
    ex = x + 10 + rng.randrange(0, 6)
    d.rectangle((ex, y + 14, ex + 3, y + 17), fill=(15, 18, 26))
    d.rectangle((ex + 7, y + 14, ex + 10, y + 17), fill=(15, 18, 26))
    d.rectangle((x + 12, y + 20, x + 19, y + 22), fill=(15, 18, 26))

def scene_community(t, lt):
    img = Image.new("RGBA", (W, H), (9, 12, 22, 255))
    bg_grid(img, t, color=(120, 100, 200), alpha=8, spacing=90)
    bg_glow(img, W * 0.5, H * 0.3, 800, (35, 28, 70), alpha=80)
    d = ImageDraw.Draw(img)
    section_tag(img, lt, 0.0, "05", "SHARE", PURPLE)

    cw, ch = 440, 250
    gx, gy = 120, 80
    positions = [(gx + (i % 3) * (cw + 40), 250 + (i // 3) * (ch + 40)) for i in range(6)]
    # remix links
    for (a, b) in [(0, 1), (1, 2), (2, 4), (4, 5), (3, 4)]:
        k = ease_out(seg(lt, 1.2 + a * 0.1, 1.8 + a * 0.1))
        if k <= 0: continue
        xa, ya = positions[a][0] + cw / 2, positions[a][1] + ch / 2
        xb, yb = positions[b][0] + cw / 2, positions[b][1] + ch / 2
        mx, my = (xa + xb) / 2, (ya + yb) / 2 - 40
        # bezier
        pts = []
        steps = 40
        for i in range(steps + 1):
            tt = i / steps
            px = (1 - tt) ** 2 * xa + 2 * (1 - tt) * tt * mx + tt ** 2 * xb
            py = (1 - tt) ** 2 * ya + 2 * (1 - tt) * tt * my + tt ** 2 * yb
            pts.append((px, py))
        pts = pts[:int(len(pts) * k)]
        if len(pts) > 2:
            d.line(pts, fill=PURPLE + (150,), width=3)
            d.ellipse((pts[-1][0] - 5, pts[-1][1] - 5, pts[-1][0] + 5, pts[-1][1] + 5), fill=PURPLE)

    for i in range(6):
        t0 = 0.25 + i * 0.14
        k = ease_out(seg(lt, t0, t0 + 0.4))
        if k <= 0: continue
        x, y = positions[i]
        y += int((1 - k) * 40)
        alpha = int(255 * k)
        card = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
        dc = ImageDraw.Draw(card)
        rrect(dc, (0, 0, cw - 1, ch - 1), 14, fill=(22, 29, 47, 255), outline=(52, 64, 94), width=2)
        # thumbnail
        thumb = PREVIEWS[i](lt + i * 2.0, scale=3, size=(cw - 24, 150)).convert("RGBA")
        card.alpha_composite(thumb, (12, 12))
        dc = ImageDraw.Draw(card)
        _avatar(dc, 18, 180, AVATAR_COLS[i], i)
        txt(dc, (60, 187), CARD_TITLES[i], F("mono", 22), TXT)
        txt(dc, (60, 211), "by " + CARD_AUTHORS[i], F("mono", 16), MUTED)
        # hearts count up
        hv = int(ease_out(seg(lt, t0 + 0.2, t0 + 0.8)) * [128, 342, 96, 511, 203, 87][i])
        spr(card, cw - 150, 186, 2, HEART, HEART_PAL)
        txt(dc, (cw - 128, 192), f"{hv}", F("mono", 18), MUTED)
        # download arrow
        dc.rectangle((cw - 60, 190, cw - 56, 204), fill=CYAN)
        dc.polygon([(cw - 66, 200), (cw - 50, 200), (cw - 58, 210)], fill=CYAN)
        if i == 2:
            dc.rounded_rectangle((cw - 132, 12, cw - 16, 44), radius=6, fill=(30, 12, 20, 230), outline=RED, width=2)
            txt(dc, (cw - 74, 28), "TRENDING", F("mono", 15), RED, "mm", tracking=1)
        if alpha < 255:
            a = card.split()[3].point(lambda v: int(v * alpha / 255))
            card.putalpha(a)
        img.alpha_composite(card, (x, y))

    kc = seg(lt, 2.2, 2.7)
    if kc > 0:
        im = scaled_text("SHARE. REMIX. PLAY.", F("black", 86), TXT, scale=0.85 + 0.15 * ease_out(kc))
        paste_center(img, im, W / 2, 1025, alpha=kc)
    return img

# ================================================================ S8 icons
def scene_icons(t, lt):
    img = Image.new("RGBA", (W, H), (8, 10, 20, 255))
    bg_grid(img, t, color=(110, 90, 170), alpha=8, spacing=90)
    bg_glow(img, W / 2, H / 2, 700, (30, 34, 70), alpha=90)
    d = ImageDraw.Draw(img)
    section_tag(img, lt, 0.0, "06", "FEATURES", AMBER)

    cols = [LIME, CYAN, MAGENTA, AMBER, PURPLE, GREEN, ORANGE, CYAN, LIME]
    cell, gap = 210, 46
    total = 3 * cell + 2 * gap
    ox, oy = (W - total) / 2, (H - total) / 2 + 30
    for k, (kind, label) in enumerate(ICON_KINDS):
        t0 = 0.12 + k * 0.25
        kk = seg(lt, t0, t0 + 0.3)
        if kk <= 0: continue
        s = 0.5 + 0.5 * ease_back(kk)
        cx = ox + (k % 3) * (cell + gap) + cell / 2
        cy = oy + (k // 3) * (cell + gap) + cell / 2
        col = cols[k]
        sz = int(150 * s)
        if sz < 4: continue
        tile = Image.new("RGBA", (cell, cell), (0, 0, 0, 0))
        dt = ImageDraw.Draw(tile)
        rrect(dt, (cell / 2 - sz / 2, cell / 2 - sz / 2, cell / 2 + sz / 2, cell / 2 + sz / 2), int(sz * 0.24),
              fill=(18, 24, 40), outline=col, width=max(2, int(4 * s)))
        icon(tile, cell / 2, cell / 2 - 10, sz * 0.56, kind, col, lw=max(2, int(7 * s)))
        if kk > 0.6:
            a = seg(lt, t0 + 0.18, t0 + 0.34)
            txt(dt, (cell / 2, cell - 32), label, F("mono", 16), mixc(MUTED, TXT, a), "mm", tracking=1)
        img.alpha_composite(tile, (int(ox + (k % 3) * (cell + gap)), int(oy + (k // 3) * (cell + gap))))

    # caption
    kc = seg(lt, 0.5, 0.9)
    if kc > 0:
        im = scaled_text("EVERY TOOL YOU NEED", F("black", 66), TXT, scale=0.9 + 0.1 * ease_out(kc))
        paste_center(img, im, W / 2, 990, alpha=kc)

    # converge + zoom out transition (last 0.7s)
    kz = seg(lt, 4.3, 5.0)
    if kz > 0:
        s = 1 - 0.35 * ease_in(kz)
        im = img.convert("RGB").resize((int(W * s), int(H * s)), Image.BILINEAR)
        canvas = Image.new("RGB", (W, H), (8, 10, 20))
        canvas.paste(im, ((W - im.width) // 2, (H - im.height) // 2))
        # fade to white flash
        white = ease_in(seg(lt, 4.7, 5.0))
        if white > 0:
            canvas = Image.blend(canvas, Image.new("RGB", (W, H), (240, 255, 235)), white)
        img = canvas.convert("RGBA")
    return img

# ================================================================ S9 title
def _floor_grid(img, t, horizon=0.55):
    d = ImageDraw.Draw(img)
    hy = int(H * horizon)
    for i in range(-14, 15):
        x_bottom = W / 2 + i * 160
        d.line((W / 2 + i * 12, hy, x_bottom, H), fill=(50, 220, 255, 22), width=2)
    for j in range(1, 14):
        k = j / 14
        y = hy + (H - hy) * (k ** 1.8)
        d.line((0, y, W, y), fill=(50, 220, 255, int(10 + 30 * k)), width=2)

def scene_title(t, lt):
    img = Image.new("RGBA", (W, H), (7, 9, 16, 255))
    bg_glow(img, W / 2, H * 0.42, 760, (24, 48, 60), alpha=110)
    bg_glow(img, W / 2, H * 0.42, 380, (36, 70, 70), alpha=70)
    _floor_grid(img, t)
    d = ImageDraw.Draw(img)
    # drifting sprites
    rng = random.Random(12)
    for i, (rows, pal) in enumerate([(SLIME, SLIME_PAL), (COIN, COIN_PAL), (GHOST, GHOST_PAL), (HEART, HEART_PAL), (SHIP, SHIP_PAL), (HERO, HERO_PAL)]):
        x = rng.randrange(80, W - 80) + 20 * math.sin(t * 0.6 + i)
        y = rng.randrange(90, H - 120) + 14 * math.cos(t * 0.5 + i * 1.3)
        spr(img, x, y, 3, rows, pal)

    # logo slam
    kl = seg(lt, 0.1, 0.45)
    if kl > 0:
        s = 0.5 + 0.5 * ease_back(kl)
        tmp = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        logo(tmp, W / 2 + 130, H / 2 - 120, 1.35, glow=False)
        bbox = tmp.getbbox()
        if bbox:
            crop = tmp.crop(bbox)
            sc = min(s, 1.0 + 0.4 * (1 - ease_out(kl)))
            crop = crop.resize((max(1, int(crop.width * sc)), max(1, int(crop.height * sc))), Image.LANCZOS)
            paste_center(img, crop, W / 2, H / 2 - 120, alpha=clamp01(kl * 2.5))
        if kl < 0.9:
            rr = int(160 + 760 * ease_out(kl))
            d.ellipse((W / 2 - rr, H / 2 - 120 - rr, W / 2 + rr, H / 2 - 120 + rr), outline=LIME + (int(180 * (1 - kl)),), width=4)
    # glow pulse behind logo
    gp = 0.5 + 0.5 * pulse(lt, 2.0)
    bg_glow(img, W / 2, H / 2 - 120, 240 + 40 * gp, (120, 220, 80), alpha=26)

    # tagline
    kt = seg(lt, 0.9, 1.25)
    if kt > 0:
        txt(d, (W / 2, H / 2 - 6), "MAKE GAMES. EASY.", F("mono", 34), MUTED, "mm", tracking=10)

    # date words pop
    date = "COMING APRIL 1ST, 2027"
    kd = seg(lt, 1.6, 2.2)
    if kd > 0:
        words = date.split(" ")
        widths = [d.textlength(w + " ", font=F("mono", 38)) for w in words]
        total = sum(widths)
        x = W / 2 - total / 2
        for i, w in enumerate(words):
            kk = seg(lt, 1.6 + i * 0.1, 1.8 + i * 0.1)
            if kk > 0:
                col = LIME if w in ("APRIL", "2027") else TXT
                d.text((x, H / 2 + 100 + int((1 - ease_out(kk)) * 16)), w, font=F("mono", 38), fill=col + (int(255 * kk),), anchor="la")
            x += widths[i]

    # FREE badge stamp
    kf = seg(lt, 3.1, 3.35)
    if kf > 0:
        s = 0.4 + 0.6 * ease_back(kf, 2.2)
        tmp = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        dt = ImageDraw.Draw(tmp)
        bw, bh = 380, 130
        dt.rounded_rectangle((W / 2 - bw / 2, H / 2 + 240 - bh / 2, W / 2 + bw / 2, H / 2 + 240 + bh / 2), radius=20, fill=LIME)
        dt.rounded_rectangle((W / 2 - bw / 2 + 8, H / 2 + 240 - bh / 2 + 8, W / 2 + bw / 2 - 8, H / 2 + 240 + bh / 2 - 8), radius=14, outline=(15, 25, 10, 160), width=3)
        txt(dt, (W / 2, H / 2 + 240), "FREE", F("black", 86), (12, 20, 8), "mm")
        crop = tmp.crop(tmp.getbbox())
        crop = crop.resize((int(crop.width * s), int(crop.height * s)), Image.LANCZOS).rotate(-5, expand=True, resample=Image.BICUBIC)
        paste_center(img, crop, W / 2, H / 2 + 240, alpha=clamp01(kf * 2))
        # impact shake on stamp
        if kf < 0.35:
            amp = (1 - kf / 0.35) * 10
            shake = Image.new("RGBA", (W, H), (0, 0, 0, 0))
            shake.alpha_composite(img)
            img = Image.new("RGBA", (W, H), (7, 9, 16, 255))
            img.alpha_composite(shake, (int(math.sin(lt * 90) * amp), int(math.cos(lt * 77) * amp)))

    # sub caption
    ks = seg(lt, 4.0, 4.4)
    if ks > 0:
        txt(d, (W / 2, H - 96), "NO SUBSCRIPTION. NO CATCH.", F("mono", 22), DIM, "mm", tracking=6)

    # final fade
    kend = seg(lt, 7.4, 8.0)
    if kend > 0:
        alpha_rect(img, (0, 0, W, H), (0, 0, 0), int(255 * kend))
    # opening flash
    k0 = 1 - seg(lt, 0.0, 0.18)
    if k0 > 0:
        alpha_rect(img, (0, 0, W, H), (235, 255, 230), int(140 * k0))
    return img
