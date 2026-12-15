#!/usr/bin/env python3
"""Assemble a blind A/B/C judging set from labelled images.

Usage:
  tools/blind_set.py --out judging/p2-r1 --title "Code editor" \
    --question "Which is better for writing Lua on a console?" \
    --image ours=evidence/p2/code.png \
    --image smilebasic=reference/raw/smilebasic/eshop_gallery_1.jpg \
    --image pico8=reference/raw/pico8/p8_tracker.gif

Copies every image into <out>/ as A.png, B.png, C.png in random order and
writes <out>/BRIEF.md. The answer key goes to .judge_keys/<out-name>.json
and must never be shown to the critic.
"""
import argparse
import json
import math
import pathlib
import random
import subprocess
import datetime

ROOT = pathlib.Path(__file__).resolve().parent.parent


def ffprobe_duration(p):
    try:
        out = subprocess.run(
            ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(p)],
            capture_output=True, text=True, check=True).stdout.strip()
        return float(out) if out else 0.0
    except Exception:
        return 0.0


def ffprobe_size(p):
    try:
        out = subprocess.run(
            ["ffprobe", "-v", "error", "-select_streams", "v:0",
             "-show_entries", "stream=width,height", "-of", "csv=p=0", str(p)],
            capture_output=True, text=True, check=True).stdout.strip().split(",")
        return int(out[0]), int(out[1])
    except Exception:
        return 0, 0


def convert(src: pathlib.Path, dst: pathlib.Path) -> tuple[int, int]:
    """Normalize to PNG, take a mid-animation frame, upscale tiny pixel art."""
    dur = ffprobe_duration(src) if src.suffix.lower() in (".gif", ".webp", ".mp4", ".webm") else 0.0
    cmd = ["ffmpeg", "-y", "-loglevel", "error"]
    if dur and dur > 0.2:
        cmd += ["-ss", f"{dur / 2:.2f}"]
    cmd += ["-i", str(src)]
    w, h = ffprobe_size(src)
    if w and w < 640:
        factor = min(3, math.ceil(640 / w))
        cmd += ["-vf", f"scale=iw*{factor}:ih*{factor}:flags=neighbor"]
    cmd += ["-frames:v", "1", str(dst)]
    subprocess.run(cmd, check=True)
    return ffprobe_size(dst)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True, help="judging set directory")
    ap.add_argument("--title", required=True)
    ap.add_argument("--question", required=True)
    ap.add_argument("--image", action="append", required=True, metavar="LABEL=PATH")
    ap.add_argument("--seed", type=int, default=None)
    ap.add_argument("--notes", default="")
    args = ap.parse_args()

    items = []
    for raw in args.image:
        label, _, path = raw.partition("=")
        p = pathlib.Path(path)
        if not p.is_absolute():
            p = ROOT / p
        if not p.exists():
            raise SystemExit(f"missing image: {p}")
        items.append((label.strip(), p))
    if not (2 <= len(items) <= 5):
        raise SystemExit("provide 2-5 images")

    out = pathlib.Path(args.out)
    if not out.is_absolute():
        out = ROOT / out
    out.mkdir(parents=True, exist_ok=True)
    for old in out.glob("*.png"):
        old.unlink()

    seed = args.seed if args.seed is not None else random.randrange(1_000_000)
    rng = random.Random(seed)
    rng.shuffle(items)
    letters = "ABCDE"[:len(items)]

    rows = []
    key = {"title": args.title, "seed": seed, "created": datetime.datetime.now().isoformat(timespec="seconds"), "map": {}}
    for letter, (label, p) in zip(letters, items):
        dst = out / f"{letter}.png"
        w, h = convert(p, dst)
        rows.append((letter, w, h))
        key["map"][letter] = {"label": label, "source": str(p.relative_to(ROOT)) if p.is_relative_to(ROOT) else str(p)}

    keys_dir = ROOT / ".judge_keys"
    keys_dir.mkdir(exist_ok=True)
    key_name = "-".join(out.relative_to(ROOT).parts) if out.is_relative_to(ROOT) else out.name
    (keys_dir / f"{key_name}.json").write_text(json.dumps(key, indent=2))

    table = "\n".join(f"| {l} | {w}x{h} |" for l, w, h in rows)
    notes = f"\n{args.notes}\n" if args.notes else ""
    brief = f"""# Blind judging - {args.title}

You are judging blind. Do NOT try to identify the products or the sources.
Judge only what you can see in the images, against the question below.
Do not read files outside this folder. Do not search the web or the repository.

## Images

All images were normalized to PNG. Animated captures show one representative frame.
Small pixel screens may have been upscaled with nearest-neighbor.

| Image | Size |
| --- | --- |
{table}
{notes}
## Question

{args.question}

## Deliverable (write it in your report)

1. One paragraph per image: what it shows, what works, what hurts. Ground every
   claim in something visible - layout, density, hierarchy, affordances, legibility.
2. Winner: exactly one letter.
3. The single biggest gap for each non-winner.
4. For the winner: the three changes that would most increase its lead.
5. End with a fenced JSON verdict:

```json
{{"winner": "A", "confidence": 0.0, "biggest_gap": {{"A": "...", "B": "...", "C": "..."}}}}
```

Be harsh. Praise is not useful. Judge UX for the stated question only, at a
1280x720 console screen distance, controller in hand.
"""
    (out / "BRIEF.md").write_text(brief)
    print(f"blind set -> {out}  ({len(items)} images, key in .judge_keys/{out.name}.json)")


if __name__ == "__main__":
    main()
