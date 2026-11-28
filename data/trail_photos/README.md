# Manual Trail Photos Manifest

Add one JSON object per line in `manifest.jsonl` to attach curated or manually-sourced photos to specific trails via `scripts/enrich_trail_photos_commons.py --manifest-extra data/trail_photos/manifest.jsonl`.

## JSONL Format

Each non-empty, non-comment (`#`) line must be a JSON object with:

- `trail_id` **or** `osm_relation`: PocketBase trail record ID (string) or OpenStreetMap relation ID (integer matching `osm:relation:<n>` in the trail description).
- `image`: HTTP(S) image URL or a local file path relative to `data/trail_photos/`.
- `author`: Photographer or rights holder name (required, stored in `photo_credits`, max 80 chars).
- `source_url`: Original webpage or source reference URL (required, stored in `photo_credits`).
- `permission`: One of the five allowed permission values below (required).
- `license` *(optional)*: Specific licence string (e.g. `"CC BY-SA 4.0"`). Defaults to `permission` if omitted.
- `source_name` *(optional)*: Human-readable source label (e.g. `"Wikimedia Commons"`, `"Flickr"`). Defaults to `"Manual"`.

Example line:

```json
{"osm_relation": 123456, "image": "piatra_craiului_creasta.jpg", "author": "Ana Pop", "source_url": "https://example.ro/foto/creasta", "permission": "written-permission", "source_name": "Ana Pop"}
```

## Permission Values

- `cc`: Published under a Creative Commons licence that allows reuse (excluding NC/ND when used commercially).
- `public-domain`: Dedicated to the public domain or out of copyright (e.g. CC0 or PDM).
- `written-permission`: The copyright holder explicitly granted written permission to publish this photo on the site.
- `own`: Original photograph taken by the site maintainer or project team.
- `unknown` = you have not asked the author; uploaded only with `--allow-unlicensed`.
