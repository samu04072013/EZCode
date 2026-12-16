# Static level catalog (GitHub Pages)

EZCode's Online Levels browser can read a catalog over HTTPS. Browsing and
downloading levels does **not** need a server: GitHub Pages serves the
catalog and the `.ezp` payloads, and `.github/workflows/levels-pages.yml`
rebuilds and deploys them on every change.

A server is only required for features static hosting cannot do:

- uploading a level from inside EZCode (needs an authenticated write API)
- shared like counts across devices (needs a datastore)
- moderation / takedowns

## Publishing a level

1. Create `web/levels/<your-level>/`.
2. Put your project payload there as `<your-level>.ezp`.
3. Add `level.json`:

```json
{
  "id": "my_level",
  "title": "My Level",
  "author": "your_name",
  "category": "Arcade",
  "description": "One or two sentences players will read in the browser.",
  "tags": ["Arcade", "Short"],
  "likes": 0,
  "version": "1.0",
  "updated": "2026-12-16"
}
```

4. Open a pull request. When it merges, the Action regenerates
   `web/public/catalog.json` and deploys the site.

## Using it from EZCode

Point the client at the deployed site root, either:

```bash
EZCODE_LEVELS_URL=https://<user>.github.io/EZCode/ godot --path .
```

or set `catalog_url` in `user://online_levels.cfg`. The browser fetches
`<root>/catalog.json` and downloads payloads relative to the same root.

Enable Pages once in the repository settings: **Settings -> Pages -> Build
and deployment -> Source: GitHub Actions**.

## Local check

```bash
python3 web/build_catalog.py     # writes web/public/
python3 -m http.server -d web/public 8000
```
