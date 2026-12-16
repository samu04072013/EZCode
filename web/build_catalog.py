#!/usr/bin/env python3
"""Build the static level catalog served by GitHub Pages.

Layout:
  web/levels/<folder>/level.json   metadata (id, title, author, description, ...)
  web/levels/<folder>/<id>.ezp     project payload

Output:
  web/public/catalog.json         consumed by EZCode's Online Levels browser
  web/public/levels/<id>.ezp      downloadable payloads
  web/public/index.html           tiny human-readable listing

Run: python3 web/build_catalog.py
"""
import datetime
import json
import pathlib
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent
LEVELS = ROOT / "levels"
PUBLIC = ROOT / "public"
REQUIRED = ["id", "title", "author", "description"]


def read_meta(folder: pathlib.Path) -> dict:
    meta_path = folder / "level.json"
    if not meta_path.exists():
        print(f"skip {folder.name}: no level.json")
        return {}
    try:
        meta = json.loads(meta_path.read_text())
    except json.JSONDecodeError as exc:
        sys.exit(f"{folder.name}: invalid level.json: {exc}")
    for key in REQUIRED:
        if not meta.get(key):
            sys.exit(f"{folder.name}: level.json is missing '{key}'")
    return meta


def find_payload(folder: pathlib.Path, level_id: str) -> pathlib.Path:
    exact = folder / f"{level_id}.ezp"
    if exact.exists():
        return exact
    candidates = sorted(folder.glob("*.ezp"))
    if not candidates:
        sys.exit(f"{folder.name}: no .ezp payload")
    return candidates[0]


def index_page(entries: list[dict]) -> str:
    rows = "\n".join(
        f'<li><b>{e["title"]}</b> by {e["author"]} - '
        f'<a href="levels/{e["id"]}.ezp">download</a> '
        f'<span class="tag">{e["category"]}</span></li>'
        for e in entries
    ) or "<li>No levels published yet.</li>"
    return f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>EZCode levels</title>
<style>
 body {{ background:#0a0d16; color:#e9edf8; font:15px/1.6 ui-sans-serif,system-ui,sans-serif; max-width:760px; margin:48px auto; padding:0 20px; }}
 a {{ color:#20e3b2; }} h1 {{ letter-spacing:-0.5px; }} li {{ margin:8px 0; }}
 .tag {{ font:11px ui-monospace,monospace; color:#0a0d16; background:#5ed4ff; padding:2px 7px; border-radius:99px; }}
 code {{ background:#121826; padding:2px 6px; border-radius:6px; }}
</style></head><body>
<h1>EZCode <span style="color:#20e3b2">levels</span></h1>
<p>Static community catalog. In EZCode set
<code>EZCODE_LEVELS_URL</code> (or <code>catalog_url</code> in
<code>user://online_levels.cfg</code>) to this site's root.</p>
<ul>
{rows}
</ul>
<p style="color:#8d97b0">Machine-readable catalog: <a href="catalog.json">catalog.json</a></p>
</body></html>
"""


def main() -> None:
    PUBLIC.mkdir(exist_ok=True)
    out_levels = PUBLIC / "levels"
    if out_levels.exists():
        shutil.rmtree(out_levels)
    out_levels.mkdir(parents=True)

    entries = []
    for folder in sorted(p for p in LEVELS.iterdir() if p.is_dir()):
        meta = read_meta(folder)
        if not meta:
            continue
        level_id = str(meta["id"]).strip()
        payload = find_payload(folder, level_id)
        dest = out_levels / f"{level_id}.ezp"
        shutil.copyfile(payload, dest)
        entries.append({
            "id": level_id,
            "title": meta["title"],
            "author": meta["author"],
            "category": meta.get("category", "Homebrew"),
            "description": meta["description"],
            "tags": meta.get("tags", []),
            "likes": int(meta.get("likes", 0)),
            "size_kb": max(1, round(dest.stat().st_size / 1024)),
            "updated": meta.get("updated", datetime.date.today().isoformat()),
            "version": str(meta.get("version", "1.0")),
            "payload": f"levels/{level_id}.ezp",
        })

    catalog = {
        "format": 1,
        "source": "github-pages",
        "note": "Static community catalog. Payloads are relative to the catalog URL.",
        "levels": entries,
    }
    (PUBLIC / "catalog.json").write_text(json.dumps(catalog, indent="\t") + "\n")
    (PUBLIC / "index.html").write_text(index_page(entries))
    print(f"catalog: {len(entries)} level(s) -> {PUBLIC / 'catalog.json'}")


if __name__ == "__main__":
    main()
