# Wave VF audit summary and proposals (2026-11-27)

Sources (same folder): `app-A.md` (onboarding, map home), `app-B.md` (trail, navigation, after-tour), `app-C.md` (alerts, SOS, community, Eu), `app-D.md` (journal, massif, slopes, winter, leftovers), `web.md` (site), `simplify-app.md`, `simplify-web-db.md`. Screenshot pairs: `shots/{A,B,C,D,W}/<Board>_canvas.png` next to `<Board>_app.png` / `<Board>_site.png`.

## Counts

| Area | Boards | Matches | Partial | Different | Missing | Not reachable (code read) |
|---|---|---|---|---|---|---|
| App A (onboarding, map) | 30 | 0 | 12 | 11 | 3 | 4 |
| App B (trail, navigation) | 30 | 0 | 6 | 11 | 3 | 10 |
| App C (alerts, SOS, community, Eu) | 32 | 0 | 7 | 19 | 2 | 4 |
| App D (journal, massif, slopes, winter) | 17 | 0 | 7 | 1 | 5 | 4 |
| **App total** | **109** | **0** | **32** | **42** | **13** | **22** |
| Site | 16 | 0 | 5 | 11 | 0 | 0 |

Why: RD1–RD8 rebuilt logic and tokens but kept the old screen structures. Many new widgets exist with no entry point (onboarding, massif page, activity picker, segment sheet, planned trips).

## Causes shared by many screens (fix once, many boards improve)

1. One Romanian formatter: `9,5 km`, `1 420 m`, `2 h 38`. Today there are two decimals with a dot and four duration shapes (`app/lib/util/format.dart`).
2. Map colours: blue trail `#3549BB`, blue user dot `#4285F4`, Material green start, rainbow elevation profile. They should be forest with white casing.
3. One hiiko map style everywhere: the app's navigation and mini maps use a generic road style, and the site uses `ofm.json`. A dark style is also missing.
4. Tab bar: icons and a forest active pill. The canvas has text only and a white active pill, and `extendBody` covers the lists and sheets.
5. Old controls on the map: the +/− box, scale bar and round red record button.
6. Raw errors: `DioException`, `RegionCatalogException 401` in English, and the old clipboard illustration.
7. Mixed icons (FontAwesome, Material) and Material AppBars on every pushed page.
8. Site: English is the default locale, `[CONTACT_EMAIL]` sits in the footer, old navy `#242734` appears in 11 files, and the header and footer are not the canvas ones.

## Proposals, in order

### Phase 0: visible bugs and leftovers (about 1.5 days, low risk)
| # | What | Where |
|---|---|---|
| 0.1 | Cluster tap: cap zoom at about 15.5, then open a list of the trails in the bubble | `map_screen.dart:1077-1114` |
| 0.2 | Tab bar over list, sheets and gate sheets: one shared bottom clearance value | `wanderer_layout.dart:275`, `map_screen.dart:1303`, `account_gate.dart:123` |
| 0.3 | Site footer `[CONTACT_EMAIL]`; Romanian as the default site locale; missing keys; "Login" and `/register` in Romanian | `footer.svelte`, `locales.ts:25` |
| 0.4 | Friendly errors in Romanian with retry (offline maps for guests, map list) | `wanderer_error.dart`, `region_provider.dart` |
| 0.5 | iOS permission texts in Romanian | `Info.plist`, `ro.lproj/InfoPlist.strings` |
| 0.6 | Guest: hide Cont ("NU / null") and Deconectare | `settings_account_screen.dart`, `settings_screen.dart` |
| 0.7 | One Romanian formatter, routed to all call sites | `util/format.dart` (+ about 80 sites), web `format` |
| 0.8 | Map colours: forest trail with casing, dot, start/finish markers, single-colour profile, walk line | `trail_layer.dart`, `location_marker_layer.dart`, `trail_endpoint_markers.dart`, `elevation_profile.dart` |
| 0.9 | Site: `#242734` to tokens in 11 files; deploy the new logo | list in `web.md` |

### Phase 1: global shell (about 3 days)
Tab bar as in the canvas; one line-icon set; header and footer on the site; hiiko map style in navigation, mini maps and the site map, with RO labels and forest clusters; dark map style; replace Material AppBars with the canvas header.

### Phase 2: the screens people see most (about 9 days, one screen at a time with a screenshot pair)
1. Map home B0: no +/−, scale bar or profile; Straturi; dark "Înregistrează" pill; SOS on the right above the sheet; sheet "N trasee în zonă · Listă" with photo cards; Filtre as a sheet; search as in B01.
2. Trail page C0/C01: photo header "1 / N"; chip, massif and rating; stats box; three fact lines; clean profile; "Despre traseu"; "Ce zic drumeții"; SOS off the content.
3. Navigation D2: three big numbers, Pauză/Termină, one chip at a time, a single sunset warning.
4. Eu G0: "Hărți fără net", Salvate and Turele mele tiles, Grupul meu, Contact de urgență.
5. Comunitate E7: tabs and the white "Vezi traseul" button, post comments.
6. SOS E1–E4 (critical tier, code and tests first): white card with mini map and Fluier, countdown, incoming alert as a sheet over the map. Plus VF-12 (`locationAgeSec`, `hasLocation=false`).

### Phase 3: site pages (about 6 days)
Home W0/W6, Map W2 (left panel, speed: style and sprite cache, Cloudflare Cache Rule), Trail W3, Siguranță W5, Aplicația W4, Comunitate W1, Login W6 (split layout).

### Phase 4: missing or unwired screens (about 8 days)
Onboarding reachable with A10 consent and A11 notification pre-prompt; download sheet C07; after-tour D08–D10 with publish; weather screen; Salvate lists; G07 multi-contact; Jurnal on the map; massif page; activity picker; settings restyled; the 5 missing S/I boards. Live Activity (D05/H06) needs a new Xcode target: a separate decision.

### Phase 5: simplification (about 33 h for the cheap set)
Delete dead code (about 3900 lines, owner yes first); one card and one chip; colours through a theme extension; remove dead web dependencies; Google Places cache and rate limit before the key goes on.

## Decisions for the owner
1. Tab bar: text only as in the canvas (default) or keep the icons?
2. Who implements: Claude directly, phase by phase, or Antigravity from this plan?
3. Site login: the canvas shows Apple, Google and an email code. Is that a product change or only the look for now?
4. Delete the unused new widgets, or wire them (massif, activity picker, segment, planned trips)?
5. Live Activity on the lock screen: now or after launch?
