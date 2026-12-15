#!/usr/bin/env python3
"""Render progress.html from progress.json (the live status page)."""
import json
import pathlib
import html

ROOT = pathlib.Path(__file__).resolve().parent.parent

STATE_COLORS = {
    "queued": "#5b657f",
    "research": "#5ed4ff",
    "building": "#ffc857",
    "critique": "#a78bfa",
    "revising": "#ff8f5d",
    "won": "#20e3b2",
    "blocked": "#ff5c5c",
}


def esc(s):
    return html.escape(str(s))


def piece_card(p):
    state = p.get("state", "queued")
    color = STATE_COLORS.get(state, "#5b657f")
    rnd = p.get("round", 0)
    round_tag = f'<span class="rnd">R{rnd}</span>' if rnd else ""
    return f"""
    <div class="piece" style="--c:{color}">
      <div class="prow"><span class="pid">{esc(p.get('id',''))}</span>
        <span class="pstate">{esc(state)}</span>{round_tag}</div>
      <div class="pname">{esc(p.get('name',''))}</div>
      <div class="pnote">{esc(p.get('note',''))}</div>
    </div>"""


def bench_card(b):
    state = b.get("state", "research")
    color = STATE_COLORS.get(state, "#5ed4ff")
    return f"""
    <div class="bench" style="--c:{color}">
      <div class="bname">{esc(b.get('name',''))}</div>
      <div class="bdetail">{esc(b.get('detail',''))}</div>
    </div>"""


def event_row(e):
    return f'<li><span class="etime">{esc(e.get("time",""))}</span><span>{esc(e.get("text",""))}</span></li>'


def gallery_card(g):
    if not g.get("img"):
        return ""
    return f"""
    <figure class="shot">
      <img src="{esc(g['img'])}" alt="{esc(g.get('caption',''))}" loading="lazy">
      <figcaption>{esc(g.get('caption',''))}</figcaption>
    </figure>"""


def main():
    data = json.loads((ROOT / "progress.json").read_text())
    pct = int(data.get("overall_pct", 0))
    pieces = "".join(piece_card(p) for p in data.get("pieces", []))
    benches = "".join(bench_card(b) for b in data.get("benchmarks", []))
    events = "".join(event_row(e) for e in reversed(data.get("events", [])))
    gallery = "".join(gallery_card(g) for g in data.get("gallery", []))
    gallery_html = f'<section><h2>Screens</h2><div class="gallery">{gallery}</div></section>' if gallery else ""

    page = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta http-equiv="refresh" content="8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{esc(data.get('title','EZCode'))} · progress</title>
<style>
  :root {{
    --bg:#0a0d16; --panel:#121826; --line:#26314b; --text:#e9edf8;
    --dim:#8d97b0; --mint:#20e3b2; --cyan:#5ed4ff; --pink:#ff5d8f; --amber:#ffc857;
  }}
  * {{ box-sizing:border-box; }}
  body {{ margin:0; background:radial-gradient(1200px 600px at 20% -10%, #16203a 0%, var(--bg) 55%);
    color:var(--text); font:15px/1.55 ui-sans-serif, system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; }}
  main {{ max-width:1120px; margin:0 auto; padding:40px 24px 80px; }}
  header {{ display:flex; align-items:flex-end; justify-content:space-between; gap:24px; flex-wrap:wrap; }}
  h1 {{ font-size:34px; margin:0; letter-spacing:-0.5px; }}
  h1 .dot {{ color:var(--mint); }}
  .sub {{ color:var(--dim); margin-top:4px; }}
  .phase {{ font:600 12px/1 ui-monospace, monospace; letter-spacing:1.5px; text-transform:uppercase;
    color:var(--bg); background:var(--mint); padding:8px 12px; border-radius:999px; }}
  .updated {{ color:var(--dim); font:12px ui-monospace, monospace; }}
  .bar {{ height:10px; background:#0c1220; border:1px solid var(--line); border-radius:999px;
    margin:26px 0 8px; overflow:hidden; }}
  .bar > i {{ display:block; height:100%; width:{pct}%; border-radius:999px;
    background:linear-gradient(90deg, var(--mint), var(--cyan)); }}
  .barlabel {{ display:flex; justify-content:space-between; color:var(--dim); font:12px ui-monospace, monospace; }}
  h2 {{ font-size:13px; letter-spacing:2px; text-transform:uppercase; color:var(--dim); margin:44px 0 14px; }}
  .pieces {{ display:grid; grid-template-columns:repeat(auto-fill, minmax(300px, 1fr)); gap:12px; }}
  .piece {{ background:var(--panel); border:1px solid var(--line); border-left:3px solid var(--c);
    border-radius:12px; padding:14px 16px; }}
  .prow {{ display:flex; align-items:center; gap:8px; }}
  .pid {{ font:700 12px ui-monospace, monospace; color:var(--c); }}
  .pstate {{ font:600 10px ui-monospace, monospace; text-transform:uppercase; letter-spacing:1px;
    color:var(--c); background:color-mix(in srgb, var(--c) 14%, transparent); padding:3px 8px; border-radius:999px; }}
  .rnd {{ margin-left:auto; font:11px ui-monospace, monospace; color:var(--dim); }}
  .pname {{ font-weight:650; margin-top:8px; }}
  .pnote {{ color:var(--dim); font-size:13px; margin-top:3px; }}
  .benches {{ display:grid; grid-template-columns:repeat(auto-fill, minmax(320px, 1fr)); gap:12px; }}
  .bench {{ background:var(--panel); border:1px solid var(--line); border-radius:12px; padding:14px 16px;
    border-top:2px solid var(--c); }}
  .bname {{ font-weight:650; }}
  .bdetail {{ color:var(--dim); font-size:13px; margin-top:2px; }}
  .events {{ list-style:none; padding:0; margin:0; border-left:1px solid var(--line); }}
  .events li {{ position:relative; padding:0 0 14px 20px; color:var(--text); font-size:14px; }}
  .events li::before {{ content:""; position:absolute; left:-4px; top:9px; width:7px; height:7px;
    border-radius:50%; background:var(--mint); }}
  .etime {{ font:11px ui-monospace, monospace; color:var(--dim); margin-right:10px; }}
  .gallery {{ display:grid; grid-template-columns:repeat(auto-fill, minmax(280px, 1fr)); gap:14px; }}
  .shot {{ margin:0; background:var(--panel); border:1px solid var(--line); border-radius:12px; overflow:hidden; }}
  .shot img {{ width:100%; display:block; aspect-ratio:16/9; object-fit:cover; }}
  .shot figcaption {{ padding:10px 12px; color:var(--dim); font-size:12px; }}
  footer {{ margin-top:56px; color:#3f4860; font:11px ui-monospace, monospace; }}
</style>
</head>
<body>
<main>
  <header>
    <div>
      <h1>{esc(data.get('title','EZCode'))}<span class="dot">.</span></h1>
      <div class="sub">{esc(data.get('subtitle',''))}</div>
    </div>
    <div style="display:flex;align-items:center;gap:14px">
      <span class="updated">updated {esc(data.get('updated',''))}</span>
      <span class="phase">{esc(data.get('phase',''))}</span>
    </div>
  </header>

  <div class="bar"><i></i></div>
  <div class="barlabel"><span>overall progress</span><span>{pct}%</span></div>

  <h2>Pieces</h2>
  <div class="pieces">{pieces}</div>

  <h2>Benchmarks</h2>
  <div class="benches">{benches}</div>

  <h2>Timeline</h2>
  <ul class="events">{events}</ul>

  {gallery_html}

  <footer>EZCode · Godot + Lua · page auto-refreshes every 8s · generated from progress.json</footer>
</main>
</body>
</html>
"""
    (ROOT / "progress.html").write_text(page)
    print("wrote progress.html")


if __name__ == "__main__":
    main()
