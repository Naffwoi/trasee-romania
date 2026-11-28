# 11b — Verification of reports 05 (name/domains), 06 (logo), 09 (visual system)

Verifier: Claude (report-only). Date: 2026-11-26 (checks run 2026-11-25 22:08-22:11 UTC). Owner decision applied: the name is **hiiko**, lowercase, always. Anything in 05/06 that recommends Urmea / Culmi / Urcam is superseded.

Brief: `docs/superpowers/plans/2026-11-25-redesign-research-plan.md` sections R2 (l.74), R3 (l.121), R6 (l.180).

## 0. Verdict in brief

| Report | Verdict |
|---|---|
| 05 | Does not treat hiiko as decided (written before the decision). The hiiko conflict check, meaning/pronunciation, hiiko.com ownership and taglines are missing. Its only hiiko evidence is one row in addendum section 10 (`05:359`) that says "0/0 app store conflicts", which is not a real check and is contradicted below. Gap-filled in section 3. |
| 06 | Entirely about Urmea/Culmi/Urcam (5 concepts). Nothing is about hiiko. The construction rules, platform specs and font evaluation are reusable. Concepts and case recommendation (Titlecase) must be redone for lowercase "hiiko". |
| 09 | Strong and mostly accurate. All 78 table contrast ratios recomputed match, except 2 ratios in a Sun Mode note and 2 "pure yellow" ratios in section 4.3. The Protomaps-v4 style spec is partly not feasible as written: it names source-layer kinds and attributes that the tile schema does not provide. Flutter APIs are supported by the project's Flutter. |

## 1. Coverage per brief step

### R2 (05). Owner decision removes steps 1, 2, 5, 6. Remaining requirement: hiiko-only checks.

| Requirement | Status | Note |
|---|---|---|
| Long list, filter, 12-domain matrix, scoring, recommendation | Covered, but obsolete | Skipped by decision. 05 contains them for Urmea etc. |
| Domain check method (`.ro` via registrar EPP, Verisign RDAP, Google RDAP, EURid WHOIS, calibration with google.*) | Covered, good method | Calibration table `05:126-134`. Not applied to hiiko in the main matrix. |
| hiiko domains (.ro/.app/.eu free, .com taken) | Partial | Only in `05:359` (FREE/FREE/FREE, "inactive"). Not re-verified here with timestamps in a hiiko section. My re-check agrees on .ro/.app/.eu; "inactive" for .com is wrong (see 3.2). |
| hiiko conflict check: App Store, Google Play | Missing | `05:359` "0 / 0" has no method or URL. Contradicted: apps named "Hiko" exist (3.1). |
| EUIPO / OSIM / TMview for hiiko | Missing | 05 section 6.2 covers only the Top 5 names. |
| Hiko outdoor/climbing brand check | Missing | |
| Social handles @hiiko, @hiikoapp, @hiiko.ro | Missing | Only "likely free" guesses for other names. |
| Meaning/pronunciation RO/EN/HU/DE/JP | Missing | |
| hiiko.com owner / for sale / asking price | Missing | |
| 5 RO + 3 EN taglines | Missing | 05 has taglines for other names only. |
| hiiko.eu "check on eurid.eu" | Partial | `05:359` says FREE, but the check was not logged for hiiko. Verified in 3.2. |

### R3 (06)

| Step | Status | Note |
|---|---|---|
| 1. Describe current logo and what is wrong | Covered | `06:21-49`. I confirmed 22 `<path>` elements in `app/assets/svgs/logo_mark_light.svg`. |
| 2. 10 reference logos, 16 px / mono behaviour | Covered but weakly sourced | `06:51-76`. Each row cites a URL, but the claims "ships iOS 26 Liquid Glass", exact icon hex values (#5CE554, #577328, #FC5200...) and "visually verified from the live 512x512 icon" cannot be checked from the text. Treat as unverified opinion. |
| 3. 3 concepts for the recommended name + 1 per backup | Covered, wrong name | U1/U2/U3 (Urmea), B1 (Culmi), B2 (Urcam). None for hiiko. |
| 4. Construction, palette, wordmark fonts (3 options), iOS 26 layered icon, favicon, mono | Covered | Per concept plus shared sections 3 and 5. Reusable. |
| 5. Recommend one | Covered, wrong name | U2 "Peak Paw" 28/30. Invalid for hiiko. |
| Optional inline SVG sketches | Covered | Valid-looking `viewBox 0 0 100 100`. |

### R6 (09)

| Step | Status | Note |
|---|---|---|
| 1. Palette: full light + dark token set, contrast for every pair, gold rules | Covered | Section 1.2-1.4. Tokens requested in the brief are all present (background, surface, raised, glass fill/stroke, ink, muted, primary, accent, success, warning, danger, info, map-route, map-route-alt, map-user-location). Contrast recomputed in section 4. |
| 2. Liquid Glass: HIG research, Flutter recipe, pub.dev packages with maintenance, Android M3 Expressive/RenderEffect, rules, fallback, MapLibre perf budget | Covered | Sections 2.1-2.5. pub.dev likes/points not verifiable offline. |
| 3. Motion spec: durations, spring params, reduced motion | Covered | Section 3. I verified one spring row arithmetically: stiffness 420, mass 1, ratio 0.82 gives damping 33.61 (matches). |
| 4. Map style: mobile equivalent, light+dark spec, ONE shared style source, overlays read tokens, 6 reference maps | Covered, with feasibility problems | Section 4. See 5 below. |
| 5. Typography: keep Plex or switch, 2-3 alternatives, diacritics | Covered | Section 5. Binary cmap claims plausible. |
| "Sunlight legibility" evidence | Partial | No sourced sunlight test. Judged by x-height and weight only. |

## 2. Report 06 for hiiko: reusable principles and fit

### 2.1 Reusable principles (my judgment)

| Principle in 06 | Where | Judgment |
|---|---|---|
| At most 5 solid primitives, fills not strokes | `06:70` | Sound and standard for 16 px survival. Keep. |
| Minimum gap between shapes of 5 units on a 100x100 grid (0.8 px at 16 px) | `06:71` | Arithmetic is right (5/100*16 = 0.8). Anti-aliasing can still blur 0.8 px, so I would use 6-8 units for the wordmark dots. Keep as a floor. |
| Do not rely on colour alone, so 1-colour must read | `06:72` | Sound. |
| Separate 16 px micro-master (fewer parts than the big mark) | `06:412` area, U2 note | Sound. Matches practice; for hiiko this is the standalone "ii" glyph or a single peak. |
| iOS 26: one layered `.icon` bundle from Icon Composer, no baked masks/shadows, background + midground + accent layers, appearances Default/Dark/Mono (Clear/Tinted) | `06:82-91` | Consistent with Apple's Icon Composer workflow (WWDC25 sessions 361 and 220, which it cites). Layer opacity "88-94%" is the author's own number, uncited. |
| Safe zone 720/1024 = 70.3% | `06:90` | Arithmetic right. The number 720 is the report's choice, not an Apple figure that I could confirm. Treat as a conservative guideline. |
| Android adaptive: 108 dp canvas, 66 dp safe circle, separate monochrome layer for Android 13+ | `06:93-97` | Matches the Android adaptive-icon spec. Repo currently has a 338 px PNG icon (`app/flutter_launcher_icons.yaml`), so this is a real upgrade. |
| Contrast guardrail for gold in the logo (gold only on dark forest, steps to `accent-mid`/`accent-dark` on light) | `06:99-106` | Numbers re-checked: 3.41, 4.74, 7.34 are correct. Good rule, reuse. |
| Font candidates (all with ș ț cmap check): Fraunces, Bricolage Grotesque, Plus Jakarta Sans, IBM Plex Sans | `06:333-360` | Candidate list is fine. Fraunces (soft serif) is a poor fit for a friendly lowercase "hiiko" if the wordmark must read "tech-friendly"; its soft axis can look bookish. Bricolage Grotesque or Plus Jakarta Sans fit lowercase better. All three are on Google Fonts, but the "cmap verified 10/10" claim needs a script I did not re-run. |
| Case: Titlecase recommended, lowercase "only with Bricolage" | `06:349-357` | Overridden: hiiko is lowercase. 06's own table says lowercase signals "casual, friend-to-friend", which matches the app's tone anyway. The Titlecase argument ("safety-credible on SOS screens") does not apply because the owner chose lowercase. |
| Production checklist (SVG masters, naming `*_on_light` / `*_on_dark` to fix the inverted naming bug, `.icon` bundle, adaptive layers, replace `home_screen.dart` semantics label, `app.html` favicon links) | `06:412-428` | Reusable almost verbatim after replacing "Urmea" with "hiiko". I did not verify the line references in it. |

### 2.2 Concepts that could be adapted to a lowercase "hiiko" wordmark

None of 06's concepts fits as-is: U2 (bear paw) is tied to Urmea/Ursu, B2 to the breve on "urcam". Ideas I would carry over, all fitting the "≤5 solid primitives" rule:

1. **Two i-dots as peaks / trail marks.** Lowercase "hiiko" has two adjacent i's. Replace each tittle with a small solid triangle (peak) or the Romanian trail-blaze shapes (06 U1's triangle/dot/bar idea). Gold dot or triangle on forest letters. Reads at 16 px if the mark is only "ii" with two dots.
2. **"ii" as two hikers / two trekking poles.** Two vertical stems of different heights with round heads (the dots) give two people walking up a slope. Also a "pair/together" message, matching the Romanian tagline "împreună".
3. **Dot-and-stem as a trail marker.** The painted blaze on a white field (06 U1) maps onto one "i": stem = white bar, dot = coloured blaze.
4. **Ridge connecting the two dots.** A single thin arc from dot to dot reads as a ridge or a rope between two people. Keep it a solid shape, not a stroke.
5. **Single "h" with a peak counter** (h's arch as a mountain). Works as an app icon but is generic; lowest priority.

Risk: the unusual double "ii" is the identity, so the wordmark must make the double i obvious (wider spacing, matching dots) or readers will see "hiko" or "hilko" (this is also the phonetic risk in 3.1).

## 3. hiiko conflict check (gap-fill)

All checks run by me. Times are UTC, 2026-11-25. "Not verified" means I could not reach an authoritative source, not that the result is clear.

### 3.1 Apps, brands, trademarks

| Check | Result | Source / time |
|---|---|---|
| Apple App Store, exact term "hiiko" (iTunes Search API, storefronts RO, US, DE, entity software) | 0 results in RO and DE. US results are unrelated fuzzy matches. No app named hiiko. | `https://itunes.apple.com/search?term=hiiko&country=ro&entity=software` (also `us`, `de`), 22:11Z |
| Apple App Store, term "hiko" (same API) | Hits that matter: **"Hiko - Collect summits"**, seller Les Nants, Lifestyle, released 2026-07-27, a hiking summit-collecting app (GPS summit stamps, ranges, friends leaderboard). **"Hiko-3D徒步轨迹与记录"**, seller Chongqing Xinzhi Space Technology, Navigation (hiking tracks), 2026-05-27. **"HIKO"**, HIKO GLOBAL LIMITED, Social Networking, 2026-07-17. | same API, `term=hiko`, 22:11Z. App page: https://appgoblin.info/apps/6776288227 |
| Google Play search "hiiko" | No app named hiiko in the visible results. Closest: "HIKO" (Korean developer), "HiKO Live", "Higo", "Hicoo". Page content was truncated, so incomplete. | https://play.google.com/store/search?q=hiiko&c=apps&hl=en, 22:11Z |
| Web search "hiiko" brand/company/app | No exact brand named Hiiko found. Similar: HiKOKI (power tools, Japan), HIKO Software (Shopify partner), Hiketron. | web search, 22:10Z |
| "Hiko" outdoor / climbing apparel brand (the unverified rumour in the brief) | **Not found.** No Central-European outdoor/climbing apparel brand "Hiko" surfaced. US trademark records exist for HIKO (reg. 6259198 stylised, reg. 6304716 word), goods/owner not visible in the snippet. The only hiking-related "Hiko" found is the app above. | https://trademark.justia.com/887/03/hiko-88703130.html and https://trademarks.justia.com/900/35/hiko-90035235.html (search results only, not opened in detail) |
| UK trademark journal | A class 9 UK entry for **"HiiKoala"** exists (different word, broad electronics/software goods). | https://www.ipo.gov.uk/t-tmj/tm-journals/2026-027/WO0000001910800.html (search hit, not read in full) |
| EUIPO eSearch / TMview / OSIM for "hiiko" and "hiko" | **Not verified.** TMview API and EUIPO eSearch are blocked/JS-only for automated fetch (request rejected). OSIM not reachable. A human or an IP attorney must run: EUIPO eSearch plus (https://euipo.europa.eu/eSearch/), TMview (https://www.tmdn.org/tmview/), OSIM (https://osim.ro), classes 9, 39, 42, searching "hiiko", "hiko", "hiikoo", "hico". | attempted 22:12Z |
| Instagram / TikTok / Facebook / X handles @hiiko, @hiikoapp, @hiiko.ro | **Not verified.** The sites return HTTP 200 to every URL, including non-existent ones (login/JS wall), so that signal is useless. Check manually while logged in, and reserve @hiiko, @hiikoapp, @hiiko.ro. | curl 22:11Z |

**Assessment.** The exact string "hiiko" is clear in the app stores. The real risk is phonetic: in English the double i is read like "hee-ko", i.e. the same sound as **Hiko**, and there are at least two live hiking/navigation apps called Hiko (one new, English-language, Les Nants, summit tracking, directly in our category) plus a US "HIKO" registration. Under EU trademark practice (EUIPO), phonetic similarity within the same goods class (class 9 software, 42, 39) is enough for an opposition, so this needs a lawyer's clearance search before spending on branding. The brief's guess of a Central-European "Hiko" apparel brand is not supported by anything I could find.

### 3.2 Domains

| Domain | Result | Method / time |
|---|---|---|
| hiiko.ro | **Free** ("No entries found for the selected source(s)"). Calibration google.ro returned a registered record (Domain Status UpdateProhibited). | `whois -h whois.rotld.ro hiiko.ro`, 22:09:27Z, 22:10:38Z; 26 s pause between queries |
| hiiko.app | **Free** (RDAP HTTP 404 "hiiko.app not found"). | https://pubapi.registry.google/rdap/domain/hiiko.app, 22:08Z |
| hiiko.dev | **Free** (RDAP 404). Extra. | https://pubapi.registry.google/rdap/domain/hiiko.dev, 22:08Z |
| hiiko.eu | **AVAILABLE** (EURid WHOIS, "Status: AVAILABLE"). Note hiko.eu is registered (not disclosed). | `whois -h whois.eu hiiko.eu`, 22:08Z |
| hiiko.com | **Taken, and not abandoned.** Registered 1999-07-15, expires **2027-07-15** (renewed), last changed 2026-05-11, registrar eName Technology Co., Ltd. (Chinese registrar, IANA 1331), nameservers DNS1/DNS2.DNBIZ.COM, status client delete/transfer prohibited. Contradicts 05:359 "inactive/unreachable". | https://rdap.verisign.com/com/v1/domain/hiiko.com, 22:08Z |
| hiiko.com content / for sale | Does not resolve (fetch error "ENOTFOUND"; no site). Registrant is redacted. No marketplace listing or asking price found (search surfaced only unrelated BrandBucket pages). Status: **held, probably by an investor or Chinese reseller; sale unknown.** To get a price, use the registrar's broker route (eName / DNBIZ-linked marketplace) or a domain broker; expect four to five figures. That figure is my guess, not a data point. | web search 22:10Z |
| Others from the brief (hiikoapp.com, gethiiko.com, same on .app) | Not re-checked by me. | |

Recommended set: hiiko.ro + hiiko.app + hiiko.eu (+ hiiko.dev), all free and cheap now. Register them before announcing. Use hiikoapp.com / gethiiko.com only as defensive extras.

### 3.3 Meaning and pronunciation

| Language | Finding |
|---|---|
| EN | Reads as "hee-ko" or "high-ko". Evokes "hike"; positive. Ambiguity between the two readings is the main issue. |
| RO | Romanians will likely read "hi-i-ko" (three syllables, hiatus) or "hi-ko". The double "ii" is unusual in Romanian orthography (compare "pii", "fii"). Decide and publish the intended pronunciation. No negative meaning known. |
| HU | No meaning known to me. Native-speaker check not done. |
| DE | No meaning known to me. Reads "hee-ko". Native-speaker check not done. |
| JP | Looks Japanese but "hiiko" is not a standard word that I could verify. Related real words: "hiko" appears in Japanese given names (written with kanji 彦 or 比古) and 飛行 is read "hikō" (flight); I did not verify these against a dictionary in this session. Treat the JP associations as unverified. |
| Other | Māori **hīkoi** means to walk, stride, hike (https://maoridictionary.co.nz/word/h%c4%abkoi): a nice, positive echo of "hike/walk", but only a coincidence. |

No negative meaning found in RO/EN/HU/DE. Verification by native speakers is still needed for HU, DE, JP.

### 3.4 Taglines (friendly, short)

Romanian:
1. „Hai pe munte.”
2. „Pas cu pas, spre culme.”
3. „Muntele, mai aproape de tine.”
4. „Urcăm împreună.”
5. „Drum bun, oriunde pe potecă.”

English:
1. "Hike happy."
2. "Find your way up."
3. "Your pocket trail friend."

Note: "Urcăm împreună" doubles with the "ii = two hikers" idea in 2.2.

## 4. Report 09: contrast recomputation

Script: WCAG 2.1 relative luminance (threshold 0.03928, CR = (L1+0.05)/(L2+0.05)), run over every row of 09 tables 1.3 A and 1.3 B (lines 97-170), plus section 1.4 text, section 1.1 baseline rows, section 1.3 C (alpha composites), section 4.3-4.4 map colour claims and the 06 guardrail numbers. Tolerance 0.015.

Result: **78 of 78 table ratios in 1.3 A/B match.** One row (`09:168`, alt route / off-route on `#1B2E26`) has two ratios in one cell that my parser skipped; I computed them by hand: 4.77 and 7.02, both match. Section 1.3 C alpha-composited glass: all 9 composites (effective background hex and ink/primary/muted ratios) match. Section 1.1 baseline claims (3.70, 3.53, 4.55, 6.14) match. 1.4 text claims (2.13, 3.23, 4.60, 4.36) match. 06's 3.41, 4.74, 7.34 and 15.83 match.

### Mismatches

| Location | Claim | Actual | Comment |
|---|---|---|---|
| `09:87` Sun Mode note, `#17463D` on `#FFFFFF` | 10.52:1 | **10.61:1** | 06 (`06:106`) says 10.61, so the two reports disagree with each other. 10.61 is right. |
| `09:87` Sun Mode note, `#991B1B` on `#FFFFFF` | 7.33:1 | **8.31:1** | Wrong by about 1.0, but in the safe direction (it passes AAA either way). |
| `09:496` (yellow trail mark), "pure yellow `#EAB308` is 2.27:1 on white and 1.74:1 on meadow" | `#EAB308` | `#EAB308` is 1.92 / 1.47. The quoted 2.27 / 1.74 are the values for the harmonised `#D9A414` (2.27 on white, 1.74 on `#DAE5D3`). | Colour label is wrong: the numbers belong to the replacement colour, not to pure yellow. The rule built on it (always add a dark casing; `#3B2E08` on `#D9A414` is 5.87:1) is still sound. |
| `09:495-497` other trail-mark values (red 5.50 / 4.23 / 4.03, blue 5.76 / 4.42 / 5.12) | | All match. | |
| `09:473` forest-route claims 5.17 and 5.68 | | Match. | |

Design flags on the contrast set (not arithmetic errors):
- `border` `#C7D2CC` on background is 1.40:1; the report itself marks it decorative. Fine, but any input outline must use `border-strong` (3.40:1, passes the 3:1 UI rule).
- The alt-route line `#4F746A` on meadow is 3.99:1: passes the 3:1 UI rule, but is weak for a line that carries a "+N min" decision. Consider a darker alt colour or the pill carrying the information.
- Muted text on light glass over dark satellite is 3.52:1 (report says "UI only"); the report's own rule of switching to the elevated fill is correct.

## 5. Report 09: technical claims

### 5.1 Flutter APIs (checked against the repo's SDK and its git history)

Project: `app/pubspec.yaml:7` has `sdk: ^3.13.0` (Dart). There is **no `.fvmrc`** and fvm is not installed. The Flutter on this machine is **3.47.8 stable (Dart 3.13.7)** at `/Volumes/SSD extern/.sdk/flutter` (via `flutter --version`). Not pinned by an fvm file, so another machine could differ, but `^3.13.0` already implies a very recent Flutter.

| API | Introduced (from the SDK git history) | Supported by project? |
|---|---|---|
| `BackdropGroup`, `BackdropFilter.grouped` | commit c4c545215ad, 2024-10-25, first stable tag **3.29.0** (release blog: https://flutter.dev/blog/whats-new-in-flutter-3-29) | Yes. Both exist in `packages/flutter/lib/src/widgets/basic.dart:674` of the local SDK. |
| `ClipRSuperellipse` (widget) | commit 0357b453372, 2025-03-04, first stable tag **3.32.0** | Yes. Exists at `basic.dart:1125`. |
| Currently used in app | `grep` for `BackdropFilter`, `ClipRSuperellipse`, `BackdropGroup` in `app/lib`: no matches | New code, nothing to migrate. |

Caveat the report does not make: `ClipRSuperellipse` is rendered natively on Impeller; on Skia fallback and web, behaviour is an approximation (not checked). The `maplibre: 0.3.7` map is a platform view (`app/pubspec.yaml:48`), and the report's note about hybrid-composition constraints for blur over the map (`09:373`) is the real risk and should be tested on a device before the design is locked.

### 5.2 Map style claims

| Claim | Verified | Result |
|---|---|---|
| `app/assets/map/wanderer_light.json` has 72 layers | Yes | 72 (41 line, 15 fill, 14 symbol, 1 background, 1 hillshade). Size 266,389 B. |
| `wanderer_dark.json` 72 layers, 268,727 B | Yes | |
| `web/static/styles/ofm.json` 209 layers | Yes | 209 (134 line, 57 symbol, 16 fill, background, hillshade). Source `https://tiles.openfreemap.org/planet`, glyphs from openfreemap, sprite from api.maptiler.com. |
| Same Mapterhorn DEM source on both, minzoom 7, maxzoom 12 | Yes | Identical `hillshadeSource` in both files. |
| Contours absent in both | Yes | No contour layer or source in either. |
| Mobile already uses Protomaps v4 tiles | Yes | `web/src/routes/api/v1/map/style-sources/+server.ts` returns `https://api.protomaps.com/tiles/v4/...?key=PROTOMAPS_API_KEY` unless `TILE_SERVER_URL` is set, and sprite `.../sprites/v4`. Mobile style uses `__TILE_URL__`, `__GLYPH_URL__`, `__SPRITE_URL__` placeholders. |
| `+server.ts` allows unauthenticated GET when `TILE_SERVER_URL` is set | Yes | Condition is `!authStore.record && !customTileUrl` (about line 44; report cites 41). Minor line drift. |
| "~76-layer Protomaps style minifies to 42-50 KB, under the 95 KB web budget" | Plausible, not measured | 266 KB pretty-printed 72 layers minifies much smaller; the figure is an estimate with no measurement. The 95,000 B budget test exists in `web/src/lib/util/static_assets_budget.test.ts` (not opened by me). |
| Unifying web onto Protomaps v4 | **Feasible but not free.** | Needs a tile source for the web: either a paid Protomaps API key, or self-hosted PMTiles via `TILE_SERVER_URL`. Web currently uses free OpenFreeMap. The report mentions both but does not price the key or the hosting. |

**Feasibility problems with the layer spec (`09:464-488`).** The repo's existing Protomaps style shows the real tile schema in use:
- `landcover` kinds actually used: `grassland`, `barren`, `urban_area`, `farmland`, `glacier`, `scrub`, default (forest). The report's table keys on kinds `meadow`, `heath`, `wood`, `rock`, `scree` which are OpenMapTiles/OSM-style words and will match nothing in Protomaps v4. Needs remapping to the real kinds; "scree" and "rock" would fall under `barren`.
- "Hiking paths split by `sac_scale` T1-T2 vs T3-T6" on `roads`: the existing Protomaps style filters paths only by `kind in (other, path)` and `kind_detail`. No `sac_scale` appears in the tile-layer filters. `sac_scale` exists elsewhere in the repo (Valhalla response in `web/src/lib/models/api/valhalla_trace_attributes_schema.ts:20`, `app/lib/util/route/route_surface_waytype_analyzer.dart:171`), but not as a tile attribute that I could see. I could not confirm against the Protomaps v4 schema docs whether it is present, so treat the T1-T6 styling as unverified and likely needing a custom tile build.
- Peaks via `pois` kind `peak`: the existing style already does this, so it is fine. `alpine_hut`, `wilderness_hut`, `spring` kinds: not used in the repo style, not confirmed.
- Contours: Protomaps basemaps have no contour layer. The report proposes `maplibre-contour` on web and generating its own contour tiles for mobile via `db/services/tiles/generator.go`; this is a real piece of backend work (new tile build, offline size) that the report treats as a bullet. I did not open `generator.go`.
- Marked-trail colours (red/yellow/blue band/cross/triangle/dot) are not in basemap tiles at all; they must come from the app's own trail layer. The report's section 4.3 only discusses styling and harmonisation (HG 77/2003); the data path is not specified here.

### 5.3 Font claims (`09:543`, repo `app/pubspec.yaml:97-114`)

| Claim | Result |
|---|---|
| Lines 97-114 declare IBMPlexSans plus Noto Sans Regular | Correct: `fonts:` at line 97, IBMPlexSans block 98-110, Noto Sans Regular family 112-114. |
| 6 static weights declared (Thin 100, Light 300, Regular 400, Medium 500, SemiBold 600, Bold 700) | Correct (Regular has no weight key, as shown at line 100). |
| `app/assets/fonts/IBMPlexSans/` holds 14 TTF files, ~2.54 MB | 14 files confirmed. Directory total is 2.4 MB (`du`), about 2.54 MB if counted in MiB-decimal; close enough. |
| Cleanup win "~1.8 MB" by deleting 8 unused + pruning Thin/Light | Plausible, not measured (unused files are not bundled anyway, so it saves repo size, not app size, which the report partly acknowledges). |
| Tabular digits default (all 0-9 advance 600) | Not re-run. Consistent with IBM Plex Sans being tabular-default, but I did not read the binary. |

## 6. Invented numbers and uncited claims (flags)

05:
- `05:359` "0 / 0 App Store / Play" for Hiiko with no method; contradicted by 3.1 (close "Hiko" apps).
- "Inactive/unreachable" for hiiko.com: wrong (renewed to 2027, changed May 2026).
- Prices and sale amounts (e.g. urcam.com at $29,888, muntio $4,888) are quoted from aftermarket pages; I did not re-verify them. Prices change.
- Scores 34/35, 32/35, 31/35 are the author's judgment, no basis. Moot after the name decision.

06:
- Every "verified from live App Store icon" statement and the icon hex values (AllTrails #5CE554 / #22301C, komoot #577328, Strava #FC5200, Mapy #1DC400...) cannot be checked from the text. In particular "AllTrails, komoot, Strava already ship iOS 26 Liquid Glass icons" is stated as fact with no source.
- Scoring matrix (28/30 etc.) is subjective.
- "HG 77/2003" as the legal basis of Romanian trail markings is cited via Wikipedia RO and Salvamont, not checked by me. It is repeated in 09 (`09:489`).
- Layer opacity "88-94%", the "5 units" gap rule and the "≤5 primitives" rule are the author's design heuristics presented as "distilled rules"; fine as guidance, not facts.

09:
- pub.dev numbers ("~909 likes · 40/160 pts", "~80 likes", "~347 likes · 150/160", "~536 likes · 160/160") are unverifiable offline and time-sensitive. I did not check them.
- File sizes in KB for minified styles ("~42 KB", "~38-52 KB", "95 KB total") are estimates, not measurements.
- Performance budget values in section 2.5 ("≤ 3 BackdropFilter regions", blur radius caps) are the author's recommendations with no benchmark behind them.
- Motion token durations: spring maths is internally consistent (checked one row), but the specific stiffness values are chosen, not sourced from Apple/Material specs.
- Section 1.1 "Cabinet HUB" baseline colours (e.g. `#4A9183`, `#27685D`, `#C9A96E`) are taken from the plan; I did not re-verify them against a source file in this session.

## 7. What to do next (suggestions, report-only)

1. Redo 06 for hiiko: 3 lowercase wordmark concepts around the "ii" (section 2.2), reuse the platform and production sections as is.
2. Update 05 (or supersede it) with section 3 here; register hiiko.ro / .app / .eu now.
3. Commission the phonetic clearance: EUIPO / TMview / OSIM searches for "hiiko" and "hiko", classes 9/39/42, with special attention to "Hiko - Collect summits" (Les Nants). Decide the pronunciation before the wordmark is drawn.
4. Fix the 4 contrast statements in 09 (Sun Mode note; yellow label) before the tokens are generated.
5. Rework the 09 map layer table to the real Protomaps v4 kinds, drop or separately scope `sac_scale` styling and contours, and decide the tile hosting cost before committing to web migration.
