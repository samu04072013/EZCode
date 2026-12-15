"""Timeline, frame renderer and encoder for the EZCode trailer."""
import argparse, os, subprocess, sys, time, json
from multiprocessing import Pool
from PIL import Image
from base import *
from scenes_a import scene_hook, scene_ui, scene_code, scene_assets, scene_split
from scenes_b import scene_genres, scene_community, scene_icons, scene_title

SCENES = [
    (0.0,  4.0,  "Hook",          scene_hook),
    (4.0,  12.0, "UI Showcase",   scene_ui),
    (12.0, 20.0, "Lua Editor",    scene_code),
    (20.0, 28.0, "Asset Montage", scene_assets),
    (28.0, 34.0, "Split Preview", scene_split),
    (34.0, 42.0, "Genre Cuts",    scene_genres),
    (42.0, 47.0, "Community",     scene_community),
    (47.0, 52.0, "Feature Icons", scene_icons),
    (52.0, 60.0, "Title Card",    scene_title),
]

def scene_at(t):
    for (a, b, name, fn) in SCENES:
        if a <= t < b:
            return name, fn, t - a
    return SCENES[-1][2], SCENES[-1][3], t - SCENES[-1][0]

def render_frame(i):
    t = i / FPS
    name, fn, lt = scene_at(t)
    img = fn(t, lt)
    if img.mode != "RGBA":
        img = img.convert("RGBA")
    out = post(img, t, vignette=0.5, scan=0.45, grain=0.22)
    return out.tobytes()

def render_stills(times, outdir):
    os.makedirs(outdir, exist_ok=True)
    paths = []
    for t in times:
        name, fn, lt = scene_at(t)
        img = fn(t, lt).convert("RGBA")
        out = post(img, t)
        p = os.path.join(outdir, f"still_{t:05.2f}_{name.replace(' ','_')}.png")
        out.save(p)
        paths.append(p)
        print("wrote", p)
    return paths

def render_video(out_path, workers=8, preview_scale=1):
    total = int(DUR * FPS)
    w, h = W, H
    cmd = ["ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
           "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{w}x{h}", "-r", str(FPS), "-i", "-",
           "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p",
           "-movflags", "+faststart", out_path]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    t0 = time.time()
    with Pool(workers) as pool:
        for k, buf in enumerate(pool.imap(render_frame, range(total), chunksize=2)):
            proc.stdin.write(buf)
            if k % 48 == 0:
                el = time.time() - t0
                print(f"[render] {k}/{total} frames  {el:5.1f}s elapsed  {k/max(el,0.01):5.2f} fps", flush=True)
    proc.stdin.close()
    proc.wait()
    print(f"[render] done in {time.time()-t0:.1f}s -> {out_path}")

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--stills", nargs="*", type=float)
    ap.add_argument("--video", type=str)
    ap.add_argument("--workers", type=int, default=8)
    ap.add_argument("--outdir", type=str, default=os.path.join(ROOT, "frames"))
    args = ap.parse_args()
    if args.stills:
        render_stills(args.stills, args.outdir)
    elif args.video:
        render_video(args.video, args.workers)
    else:
        ap.print_help()
