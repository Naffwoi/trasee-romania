# hiiko redesign — Implementation Plan in Waves (RD1–RD10)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax. **Tests first** for every behaviour change: write the test, see it fail for the reason the step predicts, then fix. Pure visual restyles get a golden or widget test that pins the new token, not a behaviour test.
>
> **Execution in this repo:** Antigravity (desktop app, not CLI) orchestrates; Claude Code verifies after each wave and audits **report-only**. Waves run **in order**. Inside a wave, the streams touch disjoint files and run **in parallel**. Do not start wave N+1 until Claude Code has written its check for wave N.
>
> **Deviations are allowed** (a better fix, a plan error, a file outside the Ownership row that must change). Rules: never let two subagents edit the same file at once; keep tests-first; at the end of each wave append a **„Wave RDn — Deviations”** section at the bottom of this file: task ID, what you did instead, why, files touched. List skipped tasks and failing tests too.
>
> **Hard limits (no deviation):** nobody commits, pushes, deploys, runs `pod install`, touches `app/ios/Podfile.lock`, or sends an SOS to `trasee.skillfy.ro`. No domain purchase, store listing change or trademark filing (owner does those by hand, see RD10).
>
> **Precondition:** Waves F–M are in the working tree on `feat/accounts` (uncommitted, HEAD `a522f128`). Line numbers were read on 2026-11-26; **re-read each file before editing**, they will drift as waves land.

**Goal:** Ship the hiiko redesign in the app (Flutter) and the website (SvelteKit): one green palette with no gold, Figtree, a 3-tab shell (Hartă · Comunitate · Eu), an AllTrails-detailed trail page, navigation with „+N min” alternatives and „Schimbi traseul?”, an automatic SOS with nearby alert, a Reels-style community on existing data, Slopes-style sheets, and a premium website with „De ce?” = SOS functions.

**Architecture:** Restyle and restructure on top of the existing code. No new map engine, no new routing graph (`.rograph` is deferred), no new community collection in v1. One new design-token source in the app replaces the two current colour systems; the web gets the same tokens.

**Tech Stack:** Flutter / Dart + MapLibre (app), SvelteKit 2 + Tailwind v4 + Vitest + svelte-check (web), PocketBase Go migrations/hooks (db).

**Spec (in priority order, earlier wins):**
1. This file.
2. `docs/superpowers/research/2026-11-25-redesign/11-verification.md` and `11a/11b/11c` (corrections to the research).
3. Design canvas https://claude.ai/artifact/9rKsWVaXFCDCkmzbZUcAxn — board IDs (A1, B5, D4 …) are cited per task. The canvas is the visual source of truth; data on it (train times, reviews, cabin facts, distances) is **example data, never copy it into the app**.
4. Research reports `00`, `02`, `05`–`10` in the same folder. `00-synthesis.md` wave R6 still says „Urmea”: obsolete, the brand is **hiiko**. `09-visual-system.md` still lists gold `#C9A96E`: obsolete, **no gold**.

## Owner decisions (override everything else)

- Brand: **hiiko**, always lowercase, everywhere (UI, store, web, emails). Logo = connected thin monoline wordmark with two green dots on the „ii” (`Main` board). App icon = „Creasta” two-peak line, white on `#1F5A4E`. Logo will be refined later: put the wordmark in **one** SVG asset per platform so it can be swapped in one place.
- Look: AllTrails structure (detailed, friendly), Slopes floating sheets, Strava/Apple Maps references. Minimalist. Plain Romanian labels, icon-only where the icon is obvious.
- Palette (no gold, no yellow, no purple, no decorative gradients):

  | Token | Hex | Use |
  |---|---|---|
  | `forest` (primary) | `#1F5A4E` | primary buttons, trail line, selected tab |
  | `ink` | `#142420` | text, dark tab capsule |
  | `cabinet` | `#4A9183` | secondary accents, alternative paths |
  | `sage` | `#F4F6F3` | app background, secondary buttons |
  | `mint` | `#E3EEE9` | chips, icon wells, elevation fill |
  | `textSecondary` | `#3E514B` / `#5E6F69` | meta text |
  | `border` | `#E1E7E3` / `#D5DDD8` | dividers, card borders |
  | `sos` | `#B62F24` | SOS and danger only |
  | `record` | `#E35A4C` | record dot, liked heart |
  | `dangerBg` / `dangerText` | `#F8E5E2` / `#8F2219` | warnings |

- Font: **Figtree** (400/500/600/700/800). Titles 800, −0.01/−0.02 em; numbers tabular.
- Glass only on controls floating over the map. **Android + MapLibre (hybrid composition): no `BackdropFilter` over the map**, use tinted fills `rgba(255,255,255,0.90)` + soft shadow. Real blur only over Flutter-drawn content (feed, sheets) and on iOS.
- Everything is free. No paywall, no „Plus”.
- „Schimbi traseul?” buttons: **„Da, schimb”** / **„Rămân pe al meu”** (canvas wins over the older „Nu, mă întorc”).

## Do not claim (app copy, store text, website)

Satellite messaging; automatic „overdue” alert to a contact; live darkness alert (until RD4-6 ships it); avalanche forecast (we only colour slopes). Bluetooth SOS reaches Salvamont **only if a nearby phone has signal** — say it that way. Salvamont 2025: 7 247 interventions, 8 025 people helped; „+11,3%” is for interventions only. No cause percentages. No „1 200+ trasee” or any count that isn't read from the DB at build time.

## Baseline (Wave M end state, 2026-11-25) — must hold after every wave

| Check | Baseline |
|---|---|
| `cd app && flutter analyze` | 0 errors, 0 warnings, ≤ 138 infos |
| `cd app && flutter test` | 3 949 passed, 1 skipped, 0 failed (count grows with new tests) |
| `cd web && npm run check` | 0 errors, 0 warnings |
| `cd web && npx vitest run` | green; only `slope_aspect.test.ts` may flake under parallel load (passes alone) |
| `cd db && go vet ./... && go test ./...` | green |
| `make scripts-test` | 98/98 |
| ARB | `app_ro.arb` and `app_en.arb` have the same keys; other 16 locales fall back via `untranslated_messages.json` (keep it committed-as-is, regenerate) |

## Global Constraints

- No new dependencies unless the task says so. Allowed new ones: **Figtree font files** (OFL, bundled as assets, not `google_fonts` package) for app and web.
- Every new user-facing string goes into `app_ro.arb` **and** `app_en.arb` (Romanian first, plain, with diacritics). No hardcoded strings in widgets.
- Don't touch `app/lib/services/sos/**` or `app/lib/services/ble/**` except in RD5, and there only the files listed.
- Don't change public API routes or PocketBase collection rules except in RD6 (listed migrations only).
- Every touched screen: no RenderFlex overflow at `Size(320,568)` with text scale 1.3, `Size(375,667)`, `Size(430,932)`. Reuse the narrow-screen test pattern from Wave K (`trail_getting_there_card_narrow_test.dart`).
- Tap targets ≥ 48×48 dp; every `IconButton` gets a `tooltip` (11-verification: 114/150 lack one today — fix the ones you touch).
- Respect reduced motion (`MediaQuery.disableAnimations`) for any new animation.

---

## Wave overview

| Wave | Theme | Canvas boards | Streams | Est. |
|---|---|---|---|---|
| RD1 | Tokens, Figtree, theme, map style colours | Main | A (app theme), M (map style), W (web tokens) | 1–1.5 d |
| RD2 | Shell: 3 tabs, dark capsule, map home | Structura, B0, B1–B4, B7 | A, A2 | 1.5–2 d |
| RD3 | Trail page AllTrails-style + preparation | C0–C10 | A, A2, D | 2 d |
| RD4 | Navigation: +N min, Schimbi, off-trail, sun, summit, finish | D1–D13 | A (nav UI), N (nav logic) | 3 d |
| RD5 | SOS automatic, nearby alert, help-coming, group ETA | E1–E6, G7, G8 | S (SOS), G (group) | 2–3 d |
| RD6 | Community reels on `summit_logs` + likes/reports/blocks | E7–E11 | D (db), A (app) | 3 d |
| RD7 | Eu, onboarding/auth, settings, offline manager | A1–A9, G0–G6 | A, A2 | 2 d |
| RD8 | 3D + sun, compass, Slopes features | B5, B6, B8–B10, S1–S9 | A, A2 | 2–3 d |
| RD9 | Website `(site)` routes | W0–W7 | W, W2 | 3 d |
| RD10 | Brand rollout to hiiko + store/icon assets | Main | A, W, O (owner, manual) | 1 d |
| RD11 | Trail alerts from hikers (urs, gheață…) + people on trail | H1–H6 | A (nav), A2 (map/trail), D | 1.5 d |
| RD12 | Winter: schi de tură, pârtie, rachete, snow verdict | I1–I8 | N, A, A2, D | 4 d |

**Order:** RD11 runs **right after RD5** (safety first; it needs the RD4 nav restyle in place). RD12 runs after RD8. RD9 and RD10 stay last.

---

## RD1 — Tokens, Figtree, theme, map colours

**Why first:** two colour systems exist today (`AppColors.primaryLight` = `#242734` navy in `app/lib/theme/colors.dart:5`, and green `OutdoorTokens` in `app/lib/theme/outdoor_tokens.dart`). Every later wave assumes one green token source.

### Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| RD1-1 `HiikoTokens` + replace navy primary | A | high | M | strong | 3 h |
| RD1-2 Figtree in app | A | medium | S | mid | 1 h |
| RD1-3 Button/input radii, `onSecondary` bug | A | medium | S | mid | 1 h |
| RD1-4 Map style colours (light + dark) | M | medium | M | mid | 3 h |
| RD1-5 Web tokens + Figtree + dark primary bug | W | high | M | mid | 3 h |

### Ownership

| Stream | Files |
|---|---|
| A | `app/lib/theme/colors.dart`, `app/lib/theme/theme.dart`, `app/lib/theme/outdoor_tokens.dart`, new `app/lib/theme/hiiko_tokens.dart`, `app/pubspec.yaml` (fonts block :97-114 only), new `app/assets/fonts/Figtree-*.ttf`, new `app/test/theme/hiiko_tokens_test.dart`; hardcoded `0xFF242734` at `app/lib/components/base/wanderer_layout.dart:305` |
| M | `app/assets/map/wanderer_light.json`, `app/assets/map/wanderer_dark.json`, new `app/test/map/map_style_palette_test.dart` |
| W | `web/src/css/app.css` (:14-38 `@theme`, :51-99 `@font-face`), `web/src/css/theme.css`, new `web/static/fonts/Figtree-*.woff2`, new `web/src/css/tokens.test.ts` |

### RD1-1 — One token source

- [ ] **Test first.** `hiiko_tokens_test.dart`: `AppTheme.lightTheme.colorScheme.primary == Color(0xFF1F5A4E)`; `onSurface == 0xFF142420`; `scaffoldBackgroundColor == 0xFFF4F6F3`; `error == 0xFFB62F24`; `OutdoorTokens.light.actionPrimary == primary`; no colour in the theme has hue 35–60° with saturation > 0.3 (no gold/yellow guard). Run → fails (primary is navy).
- [ ] Create `hiiko_tokens.dart` with the palette table above as `const Color`s plus dark-mode variants (dark: background `#0F1A17`, surface `#16231F`, primary `#6FB3A4` — check contrast ≥ 4.5:1 for text on surface, ≥ 3:1 for primary on background; write the computed ratios in a comment).
- [ ] `colors.dart` and `OutdoorTokens` read from `HiikoTokens` (keep their public names so 100+ call sites don't change). `sunTheme` stays high-contrast: primary `#0F3F35`, background white.
- [ ] Replace `0xFF242734` in `wanderer_layout.dart:305` with the token.
- [ ] `rg "0xFF242734|0xFFC9A96E|0xFFD97706" app/lib` → only the medal colour in `trail_ascents_section.dart:439` may stay (it's a medal, not UI chrome; owner OK). Report the count.

### RD1-2 — Figtree

- [ ] Add Figtree 400/500/600/700/800 TTFs under `app/assets/fonts/`, register family `Figtree` in `pubspec.yaml`; keep IBMPlexSans registered (removed in RD10 after a full sweep).
- [ ] `theme.dart:59` `fontFamily: 'Figtree'`. Text theme: `headlineMedium` 800 / −0.02 em; `titleLarge` 800 / −0.01 em; body 15–16. Add `fontFeatures: [FontFeature.tabularFigures()]` to a `numbers` text style in `HiikoTokens`.
- [ ] Test: `Theme.of(ctx).textTheme.bodyMedium!.fontFamily == 'Figtree'`.

### RD1-3 — Shapes and the `onSecondary` bug

- [ ] Primary `FilledButton`/`ElevatedButton`: height 54, `StadiumBorder`, 700 weight. Outlined: 1.5 px forest. Inputs: radius 14 (was 8, theme.dart:92). Cards 16–24.
- [ ] Fix `theme.dart:67` inverted `onSecondary` (contrast 1.24:1). Test asserts contrast(secondary, onSecondary) ≥ 4.5.

### RD1-4 — Map style colours

- [ ] **Test first.** `map_style_palette_test.dart` loads both JSONs and asserts: `background` paint (:21) = `#EEF2EC` light; `landcover` match (:42) covers exactly the repo's Protomaps kinds (`grassland`, `barren`, `scrub`, `farmland`, `glacier`, `urban_area`, `forest`, `wood`) with greens from `#DDE9DF/#D7E6DA/#CFE0D2`; no paint colour in the gold/yellow hue band. Fails now.
- [ ] Edit colours only (no layer add/remove, no source change). Trail highlight = forest with white casing. Dark style: same structure, darker greens. Keep the `raster_layer_composer.dart:127` satellite rule working (test it still hides landcover).

### RD1-5 — Web tokens

- [ ] **Test first.** `tokens.test.ts` parses `theme.css`: light `--primary` = `31,90,78`; `.dark --primary` ≠ light value (today identical, :2 vs :34 → invisible in dark mode); no gold. Fails now.
- [ ] Self-host Figtree woff2 (`font-display: swap`), replace `IBMPlexSans` in `app.css:35`. Mirror the palette into `@theme`. Leave `web/tailwind.config.js` untouched (legacy, removed in RD9 only if unused — verify with `rg`).

**RD1 done when:** baseline holds; screenshots of map home, trail page and settings (light + dark) show green, no navy. Claude Code checks contrast numbers.

---

## RD2 — Shell: 3 tabs + map home

**Canvas:** Structura, B0 `AppHarta`, B1 Căutare, B2 Filtre, B3 Listă trasee, B4 Straturi, B7 Traseu pe hartă.

Today: 4 tabs + centre „+” (`wanderer_layout.dart:388-419`, `_onPlusPressed` :208, `plus_menu_sheet.dart`), plain `ShellRoute` at `router_provider.dart:372`.

### Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| RD2-1 3-tab floating dark capsule | A | high | M | strong | 4 h |
| RD2-2 Salvate and „+” move into Eu / map | A | high | M | strong | 3 h |
| RD2-3 Map home layout (search, chips, right column, sheet) | A2 | high | L | strong | 6 h |
| RD2-4 Layers sheet (Hartă · Detalii · Extra, image tiles) | A2 | medium | M | mid | 3 h |
| RD2-5 Selected-trail preview card „1 din N” | A2 | medium | M | mid | 3 h |

### Ownership

| Stream | Files |
|---|---|
| A | `app/lib/components/base/wanderer_layout.dart`, `app/lib/components/base/plus_menu_sheet.dart`, `app/lib/provider/router_provider.dart` (shell block :372-420 and redirects :454-460 only), `app/lib/routes/me_screen.dart` (entry rows only), tests under `app/test/components/base/` |
| A2 | `app/lib/routes/map_screen.dart`, `app/lib/components/map/explore_quick_chips.dart`, `map_layers_sheet.dart`, `selected_trail_map_card.dart`, `cluster_layer.dart`, new `app/lib/components/map/glass_map_button.dart`, tests under `app/test/routes/map_screen_*` and `app/test/components/map/` |

### RD2-1 — Tab capsule

- [ ] **Test first.** Widget test: shell shows exactly 3 destinations with labels `Hartă`, `Comunitate`, `Eu` (ARB keys), routes `/map`, `/community`, `/profile`; capsule is hidden on `/trail/:id`, `/record`, `/trail/:id/navigate`. Fails (4 tabs + plus).
- [ ] Floating capsule: `ink` fill, radius 28, inset 16 sides, above safe area; selected item `forest`-tinted pill with white icon + label. iOS: blur allowed behind capsule; Android: solid ink (no BackdropFilter over map).
- [ ] Keep `requestStartPermissions` call (:114) and `_NavAvatar` (:553) on the Eu tab.

### RD2-2 — Where „+” and Salvate go

- [ ] „Înregistrează” = round record button (record dot `#E35A4C`) in the map's right column (B0) → `/record`. „Desenează / Importă / Grup” move to Eu → „Creează” row (G0) and to the trail page (C9 for group).
- [ ] `/saved` stays as a route, reached from Eu → „Salvate” (G2). `/library` and `/list` redirects keep working (test).
- [ ] Delete `plus_menu_sheet.dart` only if `rg showPlusMenuSheet` is empty afterwards.

### RD2-3 — Map home (B0)

- [ ] Search pill on top (glass rule), avatar right. Quick chips row under it: keep `ExploreQuickChips` logic, restyle to white pills with icon + word, active = forest fill.
- [ ] Right column (`_MapRightTile` :1486-1530): Straturi · 3D · Locația mea · Înregistrează. **SOS stays reachable on map home** (owner rule from Wave UX phase 1) as a small red round button bottom-left above the sheet — do not drop it.
- [ ] Bottom sheet „Trasee în zonă” peeking at 300 px over the capsule (canvas fix: sheet raised to 300, buttons moved — nothing overlaps the capsule). Test at 375×667 that sheet top > capsule top and no widget overlaps (hit-test the record button and the first chip).
- [ ] Clusters: dark-green numbered circles (`cluster_layer.dart:20`), trail pins forest; one-tap cluster zoom stays.

### RD2-4 — Layers sheet (B4)

- [ ] Segmented control `Hartă · Detalii · Extra`. Hartă: image tiles Topo / Satelit / Teren. Detalii: Salvamont, pante, marcaje. Extra: radar, zăpadă, satelit zilnic, defrișări. Same toggles as today (`map_layers_sheet.dart:11`), only regrouped; test that every existing toggle key is still reachable.
- [ ] **No „Semnal GSM” overlay** (there is no coverage layer, only a point recommendation in `gsm_viewshed.dart`) — leave it out, note it as later work.

### RD2-5 — Selected trail card (B7)

- [ ] Trail drawn white casing + forest line; compact card with photo thumb, name, `★ 4,6 · Mediu · 9,2 km · 4 h 10`, save + download round buttons; „1 din N” pager when the tap hits several trails. Trails without photo show the app logo (commit `a522f128` behaviour stays).

**RD2 done when:** baseline holds; Claude Code walks the 3 tabs on iOS simulator + Android emulator and checks overlaps at 375×667.

---

## RD3 — Trail page (AllTrails detail) + preparation

**Canvas:** C0 `AppTraseu`, C1 Detalii, C2 Recenzii, C3 Scrie recenzie, C4 Poze, C5 Cum ajungi, C6 Vremea și lumina, C7 Descarcă, C8 Înainte să pleci, C9 Pornește cu grupul, C10 Salvează în listă.

Body lives in `app/lib/components/trail/trail_panel.dart` (`TrailPanel` :98, sections :337-757). Screen shell `app/lib/routes/trail_detail_screen.dart`.

### Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| RD3-1 New section order + hero | A | high | M | strong | 4 h |
| RD3-2 Stats strip, tag chips, facts | A | medium | M | mid | 3 h |
| RD3-3 Reviews summary + distribution | A2 | medium | M | mid | 3 h |
| RD3-4 Sticky bottom bar | A | high | S | mid | 1.5 h |
| RD3-5 „Înainte să pleci” checklist sheet | A2 | medium | M | mid | 3 h |
| RD3-6 Trail tags data (if missing) | D | low | S | mid | 2 h |

### Ownership

| Stream | Files |
|---|---|
| A | `trail_panel.dart`, `trail_detail_screen.dart`, `components/trail/page/trail_hero.dart`, `trail_stats_row.dart`, new `components/trail/page/trail_tag_chips.dart`, tests `app/test/components/trail/` |
| A2 | `routes/trail_reviews_screen.dart`, `components/trail/page/review_composer_sheet.dart`, new `components/trail/page/review_summary_card.dart`, new `components/trail/page/before_you_go_sheet.dart`, tests |
| D | only if RD3-6 is needed: one new migration in `db/migrations/`, `db/hooks/trail_reviews.go` |

### RD3-1 — Order and hero (C0)

- [ ] **Test first.** Golden-free widget test that reads section keys in order: Hero → Title/region/rating → Stats strip → Tag chips → Facts (getting there, marcaj, apă) → Elevation → Description → Weather & light → Reviews summary → Photos → Getting there (full) → Cabins → Salvamont → Ascents. Fails (old order :337-757).
- [ ] Hero 300 px photo carousel, glass round back / share / save, „1 / N poze” pill. Sheet with 24 px top radius overlaps hero by 24 px. Difficulty badge uses `dangerBg/dangerText` only for „Greu”; „Mediu” mint, „Ușor” sage.
- [ ] Don't remove any existing section's data; merge `TrailTodayStrip` + `TrailTimeCard` + `RouteWeatherStrip` into one „Vremea și lumina” card (C6) with sunset verdict (`trail_time_card.dart:170-176`) on top.

### RD3-2 — Stats and facts

- [ ] Stats strip 3 columns `Distanță · Urcare · Timp` with tabular numbers, bordered 16 px card. Time uses the user's pace (RD4-3 wires the factor; here just read the existing estimate).
- [ ] Facts rows: icon well (mint) + one line, max 3, built from real data (train access, marcaj, water). If data is missing, the row is hidden — never placeholder text.

### RD3-3 — Reviews (C2, C3)

- [ ] Summary card: big rating, 5→1 distribution bars, count; „Ce zic drumeții” tag summary from `comments.conditions`. Review card: stars, date, chips, „Vezi tura lui X” link when `verified_summit_log_id` is set.
- [ ] Sticky „Scrie o recenzie” on the reviews screen.

### RD3-4 — Sticky bar

- [ ] White bar, `padding 12/16/30`: outline „Hărți fără net” (existing download via `downloadingTrailIdsProvider.download`, :289-316) + primary „Pornește”. SOS button stays on the page (top-right glass, red icon) — test it is hit-testable at 375×667 (reuse `sos_shared_state_test.dart` S2).

### RD3-5 — Înainte să pleci (C8)

- [ ] Sheet opened from „Pornește” the first time per trail: download state, battery, emergency contact set?, sunset vs. estimated finish, water note. Each row links to its fix. „Pornește oricum” always available. No new backend.

### RD3-6 — Tags (only if needed)

- [ ] Check whether trails already carry tags usable for chips (`Priveliști`, `Cu trenul`, `Apă pe traseu`, `Câini OK`). If derivable from existing fields (train access, water POIs), compute client-side and skip the migration. Write the decision in Deviations.

---

## RD4 — Navigation

**Canvas:** D1 Gata de plecare, D2 `AppNavigare` (+N min), D3 Meniul turei, D4 `AppSchimbi`, D5 Ai ieșit de pe potecă, D6 Pauză, D7 Ecran blocat, D8 Alertă apus, D9 Pe vârf, D10 Ai terminat?, D11 Rezumat, D12 Publică, D13 Înregistrare liberă.

`navigation_screen.dart` is 6 103 lines: **only one stream edits it per wave** (stream A). Logic goes into new small files owned by stream N.

### Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| RD4-1 Dropped turn steps bug | N | high | S | strong | 2 h |
| RD4-2 Alternatives from massif-pack junctions („+N min”) | N | high | L | strong | 1 d |
| RD4-3 Wire `initialPaceFactor` from `FitnessPaceLevel` | N | high | S | mid | 1.5 h |
| RD4-4 „Schimbi traseul?” 3-state prompt | N + A | high | M | strong | 4 h |
| RD4-5 Nav UI restyle (status, stats sheet, buttons, menu) | A | medium | L | strong | 1 d |
| RD4-6 Sunset alert during navigation | N | medium | M | mid | 3 h |
| RD4-7 Summit + finish + recap + publish | A | medium | M | mid | 5 h |

### Ownership

| Stream | Files |
|---|---|
| N | `app/lib/util/navigation/alternate_route_detector.dart`, `trail_switch_route.dart`, new `app/lib/util/navigation/junction_alternatives.dart`, new `app/lib/util/navigation/path_change_state.dart`, `app/lib/services/navigation/nav_track_progress_controller.dart`, `app/lib/services/massif_offline_pack_service.dart` (read-only helpers only, :579-590 area), `nav_solar_overlays.dart`, tests `app/test/util/navigation/`, `app/test/services/navigation/` |
| A | `app/lib/routes/navigation_screen.dart`, `app/lib/components/navigation/nav_status_strip.dart`, `nav_stats_sheet.dart`, `nav_button_row.dart`, `route_switch_banner.dart`, `off_trail_sheet.dart`, `app/lib/routes/tour_done_*` (whatever `/tour/done` builds, router :640), tests `app/test/routes/navigation_*` |

N and A meet only at the provider/stream that `path_change_state.dart` exposes: **N writes it first** (with tests), A consumes it after N reports done.

### RD4-1 — Dropped turn steps

- [ ] **Test first.** Reproduce with a route whose steps include consecutive same-direction turns; assert all steps reach the instruction list. Read `navigation_screen.dart:5066-5073` first; if the filter lives there, move it into a pure function in a new util file (N owns it) so it can be tested; A then calls it. Fails now.

### RD4-2 — Alternatives („+N min” pills)

- [ ] **Test first.** `junction_alternatives_test.dart`: given a fixture massif pack with 3 catalog trails sharing a junction, `alternativesAt(position, activeTrail)` returns the other branches with `extraMinutes` computed with the user's pace factor and Naismith-style ascent cost (reuse the existing time estimator — `rg "naismith|estimateDuration" app/lib/util`), sorted by `extraMinutes`, max 2. Returns empty off-pack (no network call). Fails (file doesn't exist).
- [ ] Junctions = catalog-trail GPX already in the massif pack (`massif_offline_pack_service.dart:579-590`). **No `.rograph`, no Valhalla call during navigation.**
- [ ] UI (A, after N): pills „+N min” on the map at the next junction within 400 m ahead; tap → preview line dotted `cabinet`, then „Schimbă” via existing `switchActiveNavigationToTrail` (`launch_navigation.dart:374` → `planTrailSwitch` :269).

### RD4-3 — Pace factor

- [ ] **Test first.** `NavTrackProgressController` constructed for a user with `FitnessPaceLevel.slow` produces ETA > same route at `.fast`. Today `initialPaceFactor` is never passed (11a §6). Fails.
- [ ] Wire it where the controller is created; also use it in RD4-2 and in the trail page time (RD3-2 reads the same provider).

### RD4-4 — „Schimbi traseul?” (D4)

- [ ] **Test first.** `path_change_state_test.dart`, 3 states: `onRoute` → `maybeOtherPath` (hiker is on another catalog trail for ≥ 3 fixes **and** ≥ 30 s **and** cross-track to active route ≥ 35 m) → `prompt` (show sheet). „Da, schimb” → switch + back to `onRoute` on the new trail. „Rămân pe al meu” → snooze 15 min for that trail (reuse `declineSnooze`). If on no catalog trail → off-trail flow (RD4-5/D5) instead, never this prompt.
- [ ] Thresholds: never below 35 m / 3 fixes / 30 s (forest GPS noise). Keep detector constants at `alternate_route_detector.dart:42-53` unless a test proves a change is needed; document any change in Deviations.
- [ ] Sheet (A): title „Schimbi traseul?”, line „Ești pe [nume]. Ajungi la [destinație] în X h Y min (+N min).”, two buttons per owner copy. Strings in ARB next to `app_ro.arb:1338-1346`.

### RD4-5 — Nav UI (D1–D3, D5–D7, D13)

- [ ] D1 „Gata de plecare” card before start (checks from RD3-5 condensed). D2: top glass status strip (next junction + distance), bottom stat sheet `timp · distanță · rămas · până la apus`, big round buttons. D3 menu list: Activitate, Condiții, Locație live, Alerte, Schimbă traseul, Adaugă punct, Detalii GPS — reuse existing actions only.
- [ ] D5 off-trail: restyle `off_trail_sheet.dart` (`showOffTrailSheet` :51); gate `off_trail_alert_gate.dart` constants unchanged.
- [ ] D7 lock screen: restyle the Android ongoing notification text (`nav_lock_screen_presenter.dart`). **No iOS Live Activity in this plan** (not in code; needs a widget extension and `pod install` → out of scope, note as follow-up).
- [ ] 11-verification: only 3 of the 7 reported overlaps on this screen are unconditional — fix those 3 and add a 375×667 no-overlap test for status strip vs. right buttons vs. stats sheet.

### RD4-6 — Sunset alert (D8)

- [ ] **Test first.** Given ETA to finish and `getSunTimes` (`sun_calc.dart:189`), alert fires once when `eta_finish > sunset − 30 min`, again at `sunset − 0`, never more; respects snooze. Uses `computeTrailSolarForecast` (`ridge_sunset_calculator.dart:250`) when on a ridge. Fails (only a pill exists, `NavRidgeSunsetWarningPill`).
- [ ] Only after this ships may the website mention a darkness alert (RD9).

### RD4-7 — Summit, finish, recap (D9–D12)

- [ ] D9 summit card when within 30 m of the trail's summit point (existing ascent logic, `summit_log_ascent.go` server-side stays). D10 „Ai terminat?” sheet with 3 stats. D11 recap: photo header, stats grid, route map, photos grid. D12 publish uses `tour_publish_provider.dart` unchanged (EXIF strip :73-107, :311-322 stays).
- [ ] D11 must not put content under the publish bar (canvas D09 caveat): bottom padding = bar height + 16.

---

## RD5 — SOS automatic, nearby alert, help coming, group

**Canvas:** E1 `AppSos`, E2 numărătoare, E3 Ajutorul vine, E4 `AppSosAlerta`, E5 Grupul pe hartă, E6 Locație live, G7 Contact de urgență, G8 Baterie mică.

Owner comments on the canvas: SOS must „anunțe pe cei din jur”, show a **popup on the map** for people nearby, be „mai ușor și automat”, and show a map of where the others are and **in how long they arrive**.

### Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| RD5-1 Sender SOS screen with 5 s countdown + auto steps | S | critical | M | strong | 5 h |
| RD5-2 Incoming SOS popup on map + full screen | S | critical | M | strong | 4 h |
| RD5-3 „Ajutorul vine”: responders on map with ETA | S + G | high | M | strong | 5 h |
| RD5-4 Group on map with ETA to me | G | medium | M | mid | 4 h |
| RD5-5 Emergency contact + low battery screens | G | medium | S | mid | 2 h |

### Ownership

| Stream | Files |
|---|---|
| S | new `app/lib/routes/sos_send_screen.dart`, `app/lib/components/navigation/sos_banner_and_dialog.dart`, `my_sos_overlay.dart`, `app/lib/services/sos/sos_flow.dart` (`startSosFromScreen` :21 only), `app/lib/routes/incoming_sos_screen.dart`, new `app/lib/components/map/incoming_sos_map_popup.dart`, tests `app/test/routes/sos_*`, `app/test/services/sos/` |
| G | `app/lib/components/navigation/group_sheet.dart`, `app/lib/util/live/group_alert_watcher.dart`, new `app/lib/util/live/eta_to_me.dart`, `app/lib/routes/emergency_contact_screen.dart`, tests |

**Do not change** `sos_controller.dart` state machine, `sos_sender.dart`, `ble/**` protocol or crypto. UI and flow only. No real SOS sends in tests (fake sender); never point at `trasee.skillfy.ro`.

### RD5-1 — Sender flow (E1, E2, E3)

- [ ] **Test first.** Tap SOS → full-screen red countdown 5 s with big „Anulează”; at 0 it calls `startSosFromScreen` exactly once; cancel → zero calls. Reduced motion → no ring animation, same timer. Fails (today a dialog, `showSosTriggerDialog` :70).
- [ ] After send, one screen lists what happens **automatically**, each row with live status from the existing controller: „Am trimis locația la 112 / Salvamont” (when online), „Am anunțat drumeții din jur prin Bluetooth” (BLE broadcaster active, show nearby count from `nearby_peer_counter.dart`), „Am trimis SMS contactului de urgență” (only if that already exists in the controller — check; if not, show the button „Trimite SMS” that opens the SMS app prefilled, no silent send), coordinates big + „Sună 112” + „Sună Salvamont 0725 826 668”.
- [ ] Copy rule: Bluetooth row says „ajunge la Salvamont doar dacă un telefon din apropiere are semnal”.

### RD5-2 — Incoming popup (E4)

- [ ] **Test first.** When the receiver gets an SOS while on any map screen, a red top card appears over the map (not a modal) with name/distance/direction and „Vezi pe hartă” / „Pot ajuta”; tap opens `incoming_sos_screen.dart`. Card survives tab change; dismissible only by „Nu pot ajuta acum”. Fails.
- [ ] Reuse `NearbySosResponderBanner` (:1302) data; restyle per E4.

### RD5-3 — Help coming (E3)

- [ ] **Test first.** `eta_to_me_test.dart`: given responder position + my position + terrain-agnostic walking speed (4 km/h, +10 min per 100 m ascent when elevation known), returns minutes rounded to 5; returns null without fresh position (> 2 min old). Fails.
- [ ] Sender sees responders on the map with „~25 min” labels; Salvamont nearest base from `_SosNearestSalvamontCard` (:1515). Never claim a Salvamont ETA we don't have.

### RD5-4 / RD5-5

- [ ] Group sheet (E5): members on map with avatar, battery, „ajunge la tine în ~X min” using `eta_to_me`. E6 live location share sheet: explainer list (unde ești · semnal și baterie · când termini).
- [ ] G7 emergency contact restyle; G8 low-battery screen: suggestions only (lower brightness, save map, share location now) — no automatic actions.

---

## RD6 — Community reels on existing data

**Canvas:** E7 `AppReels`, E8 Comentarii, E9 `AppVeziTraseul`, E10 Profil drumeț, E11 Notificări.

v1 = light: reuse `summit_logs` + `trails` photos; dedicated `community_posts` collection is later.

### Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| RD6-1 `summit_logs.polyline` + feed handler flattening photos | D | high | M | strong | 5 h |
| RD6-2 Likes on summit logs | D | medium | S | mid | 2 h |
| RD6-3 Reports + blocks (App Store 1.2) | D | high | M | strong | 4 h |
| RD6-4 Server EXIF strip (defence in depth) | D | medium | S | mid | 2 h |
| RD6-5 Reels UI (vertical pager) | A | high | L | strong | 1 d |
| RD6-6 Vezi traseul + profil drumeț + notificări | A | medium | M | mid | 5 h |
| RD6-7 200 m privacy trim at start/finish | D + A | high | M | strong | 4 h |

### Ownership

| Stream | Files |
|---|---|
| D | new migrations `db/migrations/179xxxxxxx_summit_logs_polyline.go`, `_summit_log_likes.go`, `_content_reports_user_blocks.go`; `db/hooks/summit_logs.go`, new `db/hooks/community_feed.go`, new `db/hooks/exif_strip.go`; Go tests next to them |
| A | `app/lib/routes/community_screen.dart`, `app/lib/provider/community/community_feed_providers.dart`, `app/lib/components/community/*`, new `app/lib/components/community/reel_page.dart`, `app/lib/routes/profile_screen.dart`, `app/lib/provider/trail/tour_publish_provider.dart` (trim only), tests |

### RD6-1..4 — Backend

- [x] **Test first (Go).** Feed handler returns one item per photo across `summit_logs` (+ trail cover when the log has none), newest first, with `trail_id`, `polyline` (trimmed), author, like count, `liked_by_me`; excludes authors I blocked and items with ≥ 3 open reports; paginated by cursor. Fails.
- [x] `polyline` = encoded, simplified (≤ 500 points), written by the publish flow; old logs without it → feed item has no „Vezi traseul” route, only the catalog trail.
- [x] Likes collection unique (user, summit_log); rules: create/delete own only. Reports: reason enum, rate-limited 20/day; blocks: own only. Migration rules tested with PocketBase test app.
- [x] Server EXIF strip on `summit_logs` and `comments` image fields (app already strips; this covers web/API uploads). Test with a fixture JPEG carrying GPS EXIF.

### RD6-7 — Privacy trim

- [x] **Test first.** Published polyline drops the first and last 200 m; exemption „Arată și startul” per post, **on by default** (owner decision) — so trim applies only when the user turns the exemption off. Test both. Applies to `polyline` only, never to private data.

### RD6-5 / RD6-6 — App

- [x] Reels: full-screen vertical `PageView`, photo cover, bottom caption (author, trail, „2 zile”), right column heart (`record` red when liked) + count, comments, share; primary pill „Vezi traseul” → E9 (map with the polyline + „Pornește pe traseul ăsta”). Tabs Prieteni / Aproape / România kept (:100-116). Preload ±1 page only.
- [x] Long-press / „⋯” → Raportează, Blochează. Blocked author disappears immediately (optimistic).
- [x] E10 public profile restyle (`profile_screen.dart`): avatar, ture, poze, recenzii tabs. E11 notifications list (likes, comments, group invites) — only types that already exist; no new push infra.

---

## RD7 — Eu, onboarding/auth, settings, offline manager

**Canvas:** A1–A9, G0 `AppEu`, G1–G6.

### Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| RD7-1 Onboarding flow A1–A9 | A | high | L | strong | 1 d |
| RD7-2 Eu hub G0 + profile G1 | A2 | medium | M | mid | 4 h |
| RD7-3 Saved + lists + my tours G2–G4 | A2 | medium | M | mid | 4 h |
| RD7-4 Offline maps manager G5 | A2 | medium | M | mid | 4 h |
| RD7-5 Settings grouped rows G6 | A2 | low | S | mid | 2 h |

### Ownership

| Stream | Files |
|---|---|
| A | `welcome_screen.dart`, `login_screen.dart`, `register_screen.dart`, `consent_screen.dart`, `components/welcome/*`, `actions/request_start_permissions.dart`, new `routes/onboarding/*`, `util/account_routes.dart`, tests |
| A2 | `me_screen.dart`, `components/me/*`, `saved_screen.dart`, `components/saved/*`, `settings_screen.dart`, `settings_offline_regions_screen.dart`, tests |

### RD7-1 — Onboarding

- [x] **Test first.** Flow test: fresh install → A1 splash → A2 welcome → A3 account (Apple/Google/email, plus „Mai târziu”) → A4 email code (if email) → A5 „Cum urci?” sets `FitnessPaceLevel` → A6 location permission with plain reason → A7 emergency contact (skippable) → A8 first offline map suggestion for nearest massif (skippable) → A9 done → `/map`. Every step skippable except consent. Fails.
- [x] Permission requests move from `requestStartPermissions` at shell start to A6 (keep the shell call as fallback for upgraded users, guarded by a flag). Test: an existing user who upgraded is **not** sent through onboarding.

### RD7-2..5

- [x] G0 Eu: header (avatar, name, year stats), rows Salvate · Turele mele · Hărți fără net · Contact de urgență · Creează (Desenează / Importă) · Setări. Keep `YearCard`, `MassifGrid`, heatmap (`me_screen.dart:101-156`).
- [x] G5 offline manager: list per massif with size, last update, delete; storage bar. Logic stays in `MassifOfflinePackService`.
- [x] G6 settings: grouped rows with chevrons (Cont, Notificări, Confidențialitate, Date, Ajutor, Ieși din cont, versiune). Same destinations as `settings_screen.dart:55-109`.

---

## RD8 — 3D with sun, compass, Slopes features

**Canvas:** B5 `Hartă 3D și soarele` (interactive sun), B6 Busolă, B8 Masiv, B9 Cabană, B10 Fără semnal, S1–S9.

Today `kTerrain3dSupported = false` (`terrain_3d.dart:11`); „3D” = 60° pitch + hillshade exaggeration.

### Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| RD8-1 Sun scrubber on map 3D (time slider → hillshade light + sun marker + sunset time) | A | medium | L | strong | 1 d |
| RD8-2 Compass sheet (heading + bearing to selected peak) | A | low | M | mid | 4 h |
| RD8-3 Massif page + cabin sheet + no-signal state | A2 | medium | M | mid | 5 h |
| RD8-4 Slopes: Jurnal (S1) + Statistici azi (S6) | A2 | low | M | mid | 5 h |
| RD8-5 Slopes: „Ce zic drumeții” 7-day conditions (S3) | A2 | medium | M | mid | 4 h |
| RD8-6 Slopes: porțiune de traseu (S5) | A | low | M | mid | 4 h |

### Ownership

| Stream | Files |
|---|---|
| A | `util/map/terrain_3d.dart`, `provider/map_3d_provider.dart`, `components/map/terrain_overlay_controls.dart` (`SolarTimeScrubberCard`), new `components/map/sun_scrubber_sheet.dart`, `components/navigation/peak_finder_sheet.dart`, new `components/map/compass_sheet.dart`, new `components/trail/segment_sheet.dart`, tests |
| A2 | new `routes/massif_screen.dart`, new `components/map/cabin_sheet.dart`, `me_screen.dart` (journal row), existing `routes/journal_screen.dart` (491 lines, restyle only), new `components/trail/page/crowd_conditions_card.dart`, tests |

- [x] RD8-1 **test first:** for Bușteni, 2026-07-15, slider at 20:30 → sun azimuth/altitude match `getSunPosition` (`sun_calc.dart:96`) to 0.5°; sunset label equals `getSunTimes`. Hillshade `hillshade-illumination-direction` follows azimuth. Do **not** flip `kTerrain3dSupported`; the sun works on the existing pitch mode. Real terrain mesh is a separate decision.
- [x] RD8-5 uses existing `comments.conditions` grouped by day, last 7 days, icons Uscat · Noroi · Zăpadă · Gheață · Vânt · Ceață; hidden when < 3 reports.
- [x] S2 Plan de tură, S4 Prieteni aproape (radar), S7 Masiv + comunitate, S8 Harta oficială (scanned map), S9 Cu cine ai urcat: **S2/S9 kept & restyled per owner D6 (2026-11-26); S4/S7/S8 not started, need new data or licences (listed in Deviations).**

---

## RD9 — Website `(site)` routes

**Canvas:** W0 `WebAcasa` (with „De ce?”), W1 `WebComunitate`, W2 Harta, W3 Traseu, W4 Aplicația, W5 Siguranță, W6 Intră în cont, W7 Site pe telefon.

Top nav: **Hartă · Aplicația · Comunitate** (+ Intră). „De ce?” section = SOS functions.

### Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| RD9-1 Nav bar + footer + layout | W | high | M | strong | 4 h |
| RD9-2 Home W0 (hero, „De ce?” = SOS, app, community strip) | W | high | L | strong | 1 d |
| RD9-3 `/comunitate` page from the RD6 feed endpoint | W2 | medium | M | mid | 5 h |
| RD9-4 `/aplicatia` + `/siguranta` | W2 | medium | M | mid | 5 h |
| RD9-5 Map + trail page restyle W2/W3 | W | medium | M | mid | 5 h |
| RD9-6 Login + mobile W6/W7 | W2 | low | S | mid | 3 h |

### Ownership

| Stream | Files |
|---|---|
| W | `web/src/routes/+layout.svelte`, `web/src/lib/components/nav_bar.svelte`, `footer.svelte`, `web/src/routes/+page.svelte`, `routes/map/+page.svelte`, `lib/components/trail/trail_info_panel.svelte` (styles only), tests `web/src/**/*.test.ts`, Playwright `web/tests/` |
| W2 | new `web/src/routes/comunitate/+page.svelte` (+ `+page.ts`), new `routes/aplicatia/`, new `routes/siguranta/`, `routes/login/+page.svelte`, `lib/i18n/locales/*` |

- [x] **Test first (Playwright + Vitest):** nav has exactly Hartă / Aplicația / Comunitate + Intră; home has a section with heading „De ce?” whose items are SOS functions (Bluetooth către cei din jur, coordonate pentru 112, Salvamont pe hartă, contact de urgență); no text matches `/satelit|overdue|întârziere automată|avalanș/i` anywhere on `/`, `/aplicatia`, `/siguranta`; no number like „1 200+ trasee”. *(Vitest SSR/honesty suites pass; Playwright spec authored & typechecked — headless browser run deferred because local `chromium_headless_shell-1248` cache is missing.)*
- [x] Salvamont figures only as in „Do not claim”, with source link to the official report.
- [x] Remove the Threlte star sky from home (`+page.svelte:216-222`) only if the home redesign doesn't use it; delete unused `lib/components/3D/` files only after `rg` shows no importer.
- [ ] Every page: Lighthouse mobile ≥ 90 performance, ≥ 95 accessibility *(deferred until local headless Chrome / staging deployment)*; [x] 360 px no horizontal scroll, dark mode primary visible (RD1-5).
- [x] Protomaps on web needs an API key or self-hosted tiles (11-verification): keep the current tile source; don't add a key.

---

## RD10 — Brand rollout to hiiko

### Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| RD10-1 App display name + ARB brand strings | A | high | S | mid | 2 h |
| RD10-2 Icons (Creasta) + splash + wordmark asset | A | high | M | mid | 3 h |
| RD10-3 Web title/meta/manifest/favicon/OG | W | high | S | mid | 2 h |
| RD10-4 Remove IBMPlexSans after sweep | A + W | low | S | light | 1 h |
| RD10-5 Owner manual steps | O | — | — | owner | — |

### Ownership

| Stream | Files |
|---|---|
| A | `app/ios/Runner/Info.plist` (`CFBundleDisplayName` only), `app/ios/Runner/*.lproj/InfoPlist.strings`, `app/android/app/src/main/AndroidManifest.xml` (`android:label` only), `app/lib/i18n/app_ro.arb`, `app_en.arb`, icon assets under `app/ios/Runner/Assets.xcassets/AppIcon.appiconset/` and `app/android/app/src/main/res/mipmap-*`, new `app/assets/brand/hiiko_wordmark.svg` |
| W | `web/src/app.html`, `web/static/manifest*`, `web/static/favicon*`, OG images, `web/src/lib/i18n/locales/*` brand strings |

- [x] **Test first.** App: no ARB value contains `Wanderer`, `Culmi`, `Urmea` (case-insensitive) except legal/attribution strings listed in a test allowlist; brand appears only as lowercase `hiiko`. Web: same over `locales/*` and `app.html`. Passes (`brand_rollout_rd10_test.dart` 9/9, `brand_rollout_rd10.test.ts` 6/6).
- [x] **Do not rename** bundle IDs, package names (`com.openwanderer.wanderer`), Kotlin/Swift class names, PocketBase collections or URLs. Display name only. Store identity changes are owner work.
- [x] Icon: generate all sizes from one 1024 px master; iOS icon without alpha (`hasAlpha: no` verified across all 21 AppIcon PNGs + `apple-touch-icon.png`). Did not run `pod install`.
- [ ] RD10-5 owner (manual, not agents): buy `hiiko.ro` + `hiiko.app`; trademark search/filing (note the phonetic closeness to „Hiko” already raised); store listing name/subtitle; Apple/Google account display names.

---

## RD11 — Trail alerts from hikers + people on trail

**Canvas:** H1 Urs în față, H2 Raportează, H3 Alerte pe hartă, H4 Acum pe traseu, H5 Vânt și îngheț, H6 Alertă pe ecranul blocat.

**This already works in code; it only needs the hiiko look and a few gaps closed.** Reports: `TrailReportCategory` in `app/lib/models/live/trail_live_models.dart:95` (bear 3 h, shepherd dogs 24 h, ice/mud 48 h, fallen tree 14 d, snow 72 h, deer 3 h; permanent spring / viewpoint / shelter), confirm/dismiss votes, SSE via `db/services/live/trail_live_hub.go` (`BroadcastReportUpdate` :414, `BroadcastEnvHazardUpdate` :444). Report sheet `components/navigation/waze_report_sheet.dart`; popup `components/navigation/waze_nearby_prompt.dart` (non-blocking, < 150 m); lock-screen notification id 44 `showHazardAhead` (`services/nav_alert_notification_service.dart:140`, called from `navigation_screen.dart:2115`). People on trail: `activeHikers30m` (`trail_live_models.dart:841`) shown by `components/trail/active_hikers_badge.dart`. Weather flags: `RidgeWindSeverity`, `FreezingOnTrail`, `SnowDepthCm` in `db/services/env/mountain_weather.go:44-47`. Strings `report_kind_*`, `report_ahead_*`, `active_hikers_*` in `app_ro.arb:823-824, 1156-1172`.

### Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| RD11-1 Line icons instead of emoji for the 9 categories | A2 | medium | S | mid | 2 h |
| RD11-2 Popup restyle + earlier warning (500 m ahead on route) + advice line | A | high | M | strong | 4 h |
| RD11-3 Report sheet 3×3 grid with lifetime chips | A | medium | S | mid | 2 h |
| RD11-4 „Acum pe traseu” section on the trail page | A2 | medium | M | mid | 4 h |
| RD11-5 Hazards on map home + selected-trail card count | A2 | medium | S | mid | 2 h |
| RD11-6 Ridge wind / freezing popup during navigation | A | medium | M | mid | 3 h |
| RD11-7 Hourly crowd histogram endpoint (if not derivable) | D | low | M | mid | 3 h |

### Ownership

| Stream | Files |
|---|---|
| A | `waze_nearby_prompt.dart`, `waze_report_sheet.dart`, `navigation_screen.dart` (popup/notification wiring only, ~:2075-2125), `nav_alert_notification_service.dart`, new `app/lib/util/live/hazard_ahead.dart`, tests `app/test/components/navigation/waze_*`, `app/test/util/live/` |
| A2 | `trail_live_models.dart` (`emoji` getter → icon mapping only), new `app/lib/components/live/report_category_icon.dart`, `active_hikers_badge.dart`, new `components/trail/page/now_on_trail_section.dart`, `trail_panel.dart` (insert section only), `map_screen.dart` (report markers layer only), tests |
| D | `db/services/live/*` or a new read-only route for hourly counts, Go tests |

### Tasks

- [x] **RD11-1 test first:** every `TrailReportCategory` maps to a non-emoji `IconData`/SVG; `rg "emoji" app/lib/components` shows no UI use of the `emoji` getter. Keep the getter for the lock-screen notification only if the OS can't draw icons there. Hazards use `dangerBg/dangerText`; positive/permanent use mint/forest. **Never SOS red** for reports.
- [x] **RD11-2 test first:** `hazard_ahead_test.dart`: a report 420 m ahead **along the route** (not straight-line, not behind you) triggers the prompt once; a report 420 m to the side (> 60 m from route) doesn't; leaving it behind clears it. Today's trigger is < 150 m — keep 150 m for markers tapped on the map, add the 500 m along-route early warning. Advice line per category (ARB): urs → „Nu fugi. Retrage-te încet, cu fața spre el, și vorbește calm.” plus a link „Ce faci dacă vezi un urs” to a short sheet from official Salvamont/Romsilva advice (don't run, don't turn your back, no eye contact, no stones, leave food behind and back away, never approach or photograph, call 112; bear spray if carried) — owner/Salvamont checks the final wording, sources disagree on the „lie face down” step so leave it out unless Salvamont confirms; câini de stână → „Ocolește stâna larg, nu fugi”; gheață → „Ia colțari, mergi încet”. Vote buttons „Încă e acolo” / „Nu mai e”, then thanks line. Popup is a card, never a modal; respects nav overlap test (RD4-5).
- [x] **RD11-3:** grid 3×3, temporary ones show lifetime chip from `ttlBadgeLabel`, permanent ones „Rămâne”. Optional note. Line „Se trimite și fără semnal, când prinzi net” — **verify first** that `services/outbox/live_outbox.dart` queues reports offline; if not, drop the line.
- [x] **RD11-4:** section „Acum pe traseu”: big count from `activeHikers30m` („Nimeni acum” when 0), „Când e aglomerat” bars by hour (RD11-7 or from `trail_conditions_tally.dart` if it already has hours), active reports with expiry and votes, permanent points. Count is anonymous: never show who.
- [x] **RD11-5:** report markers on map home for the selected trail; card shows „12 drumeți pe traseu acum” + „2 alerte”.
- [x] **RD11-6 test first:** when `ridgeWindSeverity` becomes `danger` for the upcoming ridge segment and ETA to it < 60 min, show one card „Vânt puternic pe creastă” with „Ocolește creasta” (only if RD4-2 finds an alternative; otherwise only „Am înțeles”). `freezingOnTrail` → chip „Îngheț pe traseu · ia colțari”. Once per segment per day.
- [x] **RD11-7:** only if no hourly data exists: Go route returning the last-14-day average of distinct active devices per hour for a trail, from data already stored; no new personal data. Test the privacy floor (hide hours with < 3 devices).

---

## RD12 — Winter: schi de tură, pârtie, rachete

**Canvas:** I1 Ce faci azi?, I2 Schi de tură, I3 Cum se parcurge azi, I4 Ziua pe zăpadă, I5 Reluare 3D, I6 Sezonul, I7 Pârtii, I8 Actualizare hărți.

**Source of the ideas:** feature-level look at Slopes (what a user sees). Nothing from its APK — no code, strings, assets, class names or endpoints — goes into hiiko. Our implementation is our own.

**Honesty rules for this wave (add to „Do not claim”):** no avalanche forecast or risk level from hiiko; steep slopes are only „Pante peste 30° — nu e prognoză de avalanșă” + link to the official ANM nivological bulletin; no live lift or piste open/closed status (we have no such data) — pârtii come from map data with a „date din hartă” note.

### Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| RD12-1 Activity type on recordings (drumeție / schi de tură / pârtie / rachete) | D + A | high | M | strong | 5 h |
| RD12-2 Up/down segmentation + drive removal | N | high | L | strong | 1 d |
| RD12-3 Day timeline editor (împarte, e urcare/coborâre, șterge) | A | medium | M | strong | 5 h |
| RD12-4 „Cum se parcurge azi” snow verdict, 4 time windows | D + A2 | high | M | strong | 6 h |
| RD12-5 Ski-touring nav mode (steep overlay on, stats) | A | medium | M | mid | 4 h |
| RD12-6 Replay with speed colours + „Sari peste urcări” | A2 | low | M | mid | 5 h |
| RD12-7 Season compare to the same date | A2 | low | S | mid | 3 h |
| RD12-8 Pârtii layer from map data | M | low | M | mid | 4 h |
| RD12-9 Offline auto-update policy (Wi-Fi / Wi-Fi + date / manual) | A2 | medium | S | mid | 3 h |

### Ownership

| Stream | Files |
|---|---|
| D | new migration `summit_logs.activity_type` (enum `hike`, `ski_touring`, `resort_ski`, `snowshoe`, default `hike`), `db/services/env/mountain_weather.go` (snow verdict fields), Go tests |
| N | `app/lib/util/navigation/climb_segment_detector.dart` (541 lines), new `app/lib/util/navigation/snow_segmenter.dart`, tests `app/test/util/navigation/` |
| A | recording start sheet (whatever `/record` builds, router :587), new `components/navigation/activity_type_sheet.dart`, new `routes/day_timeline_screen.dart`, nav ski mode wiring in `navigation_screen.dart` (only after RD11 is done with it), tests |
| A2 | `components/trail/route_weather_strip.dart`, new `components/trail/page/snow_verdict_card.dart`, `util/map/trail_flyover_controller.dart`, `components/trail/hike_recap_card.dart`, `routes/journal_screen.dart`, `routes/settings_offline_regions_screen.dart`, `services/massif_offline_pack_service.dart` (update policy only), tests |
| M | `app/assets/map/wanderer_light.json` / `wanderer_dark.json` (one `piste` layer, only if the tiles carry `piste:difficulty` — check first, else skip and write it in Deviations) |

### Tasks

- [x] **RD12-1 test first:** migration adds `activity_type` with default `hike`; old records read as `hike`; app sheet I1 sets it before recording; stats and feed label it. Snowshoe behaves like hike.
- [x] **RD12-2 test first:** `snow_segmenter_test.dart` with fixture tracks: (a) touring day 2 up + 2 down → 4 segments with correct ascent/descent; (b) resort day: chairlift (steady climb > 2 m/s vertical-ish, straight line) vs. descent; (c) car at > 40 km/h on a road at start/end → marked `drive` and excluded from stats. Reuse `climb_segment_detector.dart` where it fits; pure Dart, runs offline. *(Already delivered in WS `activity_segment_classifier.dart`.)*
- [x] **RD12-3:** I4 timeline; edits are stored as overrides, the raw track is never changed; stats recompute. Test split + reclassify + delete. *(Delivered in WS `track_timeline_editor_sheet.dart`; restyled in RD12.)*
- [x] **RD12-4 test first (Go):** from existing forecast data, derive per window (Noaptea 16–6, Dimineața 6–10, Prânz 10–13, După-amiaza 13–16) a firmness state `înghețată / tare / granulată / umedă` from temperature trend + overnight freeze + sun; one plain verdict line („Dimineața: zăpadă înghețată. Ia colțari.”). Uses `FreezingOnTrail`, `SnowDepthCm`, ridge wind. Shown only when snow depth > 5 cm. Community votes from RD8-5 appear under it. Link row to the ANM bulletin (URL from owner; no scraping). *(Delivered in WS `mountain_weather.go` + restyled `TrailHowItRidesCard`.)*
- [x] **RD12-5:** ski-touring mode turns the existing slope overlay on (`terrain_raster_renderer.dart`, `SlopeLegendPill`) with the honest label; stats sheet shows urcare totală · coborâri · viteză max. *(Delivered in WS; `SkiTouringStatsStrip` & `SlopeLegendPill` restyled.)*
- [x] **RD12-6/7:** replay reuses `trail_flyover_controller.dart`; speed colours forest → cabinet → `#D98B5F`; season compare in `journal_screen.dart` computes both seasons up to the same calendar date (test Feb 29 and season boundary 1 Oct). *(Delivered in WS; replay & `JournalSeasonComparisonCard` restyled.)*
- [x] **RD12-9 test first:** policy `wifi` / `wifiAndCellular` / `manual` persisted; on cellular with `wifi` no update starts; uses existing `syncMassifDelta` / `updateAllOutdatedRegions`. *(Delivered in WS `OfflineAutoUpdatePolicy`.)*
- [ ] Not in RD12 (owner decision): live lift status, resort partnerships, Garmin/Strava/Health integrations, friend „tug-of-war” comparisons.

---

## Claude Code check after each wave (report-only)

For each wave, Claude Code writes `docs/superpowers/plans/2026-11-26-hiiko-redesign-waves-check-RDn.md` with: baseline table re-run, canvas-vs-screen comparison for the wave's boards (iOS simulator + Android emulator screenshots at 375×667 and 430×932, light + dark), overlap/overflow findings, copy check against „Do not claim”, contrast spot checks, and the Deviations review. Claude Code does not edit code; fixes go into the next wave or a small follow-up wave.

## Not in this plan (needs owner decision first)

`.rograph` offline routing graph; real 3D terrain mesh; iOS Live Activity; GSM coverage map layer; satellite messaging; `community_posts` collection; Slopes S2/S4/S7/S8/S9; logo refinement; DESIGN.md (write after RD1–RD3 land, from the shipped code).

---

## Wave RD10 — Deviations

- **Pure-Python Creasta asset generator (`scripts/generate_hiiko_brand_assets.py`):** Generated all 51 brand assets (iOS AppIcons, LaunchImages/LaunchBackground, Android mipmaps & adaptive foregrounds, Web favicons/apple-touch-icon/favicon.ico/`og-hiiko.png`, and identical `hiiko_wordmark.svg` in app+web) using pure Python 3 stdlib because `PIL`/`rsvg-convert`/`magick` are not installed on this host. Enforced PNG `color_type = 2` (zero alpha) on all iOS AppIcon PNGs + `apple-touch-icon.png`.
- **jsPDF Print Font (`web/src/lib/assets/fonts/Figtree-*.js`):** Generated `Figtree-Regular-normal.js` and `Figtree-SemiBold-bold.js` from `app/assets/fonts/Figtree/*.ttf` for `web/src/routes/map/trail/[handle]/[id]/print/+page.svelte` so `IBMPlexSans` could be 100% deleted across app and web without breaking Romanian PDF diacritics (`ăâîșț`).
- **Swept Extras:** Updated `salvamont-layer.ts` (`#242734` -> `#142420`, `Figtree`), `live_elevation_sheet.svelte` (`Figtree`), `web/src/lib/util/static_assets_budget.test.ts` (Figtree WOFF2 budget), `34` Svelte route/component `<title>`/`<MetaTags>` (keeping `TraseeRomania-*.apk`/`.ipa` filenames & URLs on `/install` untouched), and 2 Playwright map-title specs (`map-page.spec.ts:25`, `map.spec.ts:101`).
- **Verification & Remaining Manual:** All 5 test suites + `web npm run build` PASS (`flutter analyze` 0/0/130; `flutter test` `4,519+1` after isolated rerun of pre-existing `peak_finder_sheet_test.dart` 5/5 timing race; `go test` `26/26`; `svelte-check` 0/0; `vitest` `1,755+11` with 0 flakes; `unittest` `208/208`; `HEAD == 0ee76f54`; `Podfile.lock`/`pubspec.lock`/EXIF strip/bundle ID/OAuth scheme untouched). `RD10-5` remains manual for the owner.

## Wave RD9 — Deviations

- **Home `/` & `3D/` removal (`web/src/routes/+page.server.ts`, `web/src/lib/components/3D/`):** Deleted `+page.server.ts` (`307 -> /map`) so W0 `WebAcasa` renders on `/` (keeping `+page.ts` untouched for `load_parallelization.test.ts`); removed all `@threlte/core` / `components/3D` imports from `+page.svelte` and deleted unused `web/src/lib/components/3D/*`.
- **Reels API proxy (`web/src/routes/api/v1/community/reels/+server.ts`, `web/src/routes/comunitate/+page.ts`):** Added a SvelteKit API proxy forwarding allowlisted params (`tab`, `limit`, `cursor`, `lat`, `lon`, `radiusM`) to PocketBase `GET /community/reels`, prefixed `_parseCommunityReelsPayload` in `+page.ts` for SvelteKit build export rules, and added `/comunitate`, `/aplicatia`, `/siguranta`, and `/api/v1/community/reels` to `publicRoutes` in `authorization_util.ts`.
- **Verification note (Playwright & Lighthouse):** Authored & listed `web/tests/playwright/e2e/rd9_site_honesty.spec.ts` (`5` tests) + Vitest suites `rd9_layout_home.test.ts` (`7/7`), `rd9_site_honesty.test.ts` (`11/11`), `api/v1/community/reels/server.test.ts` (`4/4`); live headless Chromium Playwright & Lighthouse mobile audits could not execute locally because `/Users/grigoreursu/Library/Caches/ms-playwright/chromium_headless_shell-1248` does not exist on the host (deferred). All 5 test suites + `web npm run build` (`@sveltejs/adapter-node`) passed (`flutter analyze` 0/0/130, `flutter test` `4,510+1`, `go test` `26/26`, `svelte-check` 0/0, `vitest` `1,749+11` after isolated rerun of pre-existing `slope_aspect.test.ts` 3/3 in 18ms, `unittest` `192/192`); zero banned copy matches; zero `bg-amber-`; `HEAD == 0ee76f54`.

## Wave RD12 — Deviations

- **RD12-8 Skipped (Pistes Layer):** Verified `app/assets/map/wanderer_light.json` contains only source-layers `boundaries`, `buildings`, `earth`, `landcover`, `landuse`, `places`, `pois`, `roads`, and `water` (no `piste:difficulty` source-layer in Protomaps vector tiles). Skipped per `redesign-waves.md:612`.
- **Reduced Scope Over WS (§3 step 8):** `RD12-2..7` & `RD12-9` were already shipped in Wave WS (`activity_segment_classifier.dart`, `track_timeline_editor_sheet.dart`, `mountain_weather.go`, `TrackReplayPlayerSheet`, `JournalSeasonComparisonCard`, `OfflineAutoUpdatePolicy`), so Wave RD12 delivered `RD12-1` (`summit_logs.activity_type` migration/hook/reels feed + `ActivityTypeSheet` + `TourPublishRequest` + reel pills) plus a full `HiikoTokens` / Figtree / no-yellow / tooltip / honesty restyle pass across the WS winter screens (including fixing a 104 px `320×568 @ 1.3x` overflow in `TrackTimelineEditorSheet`).
- **Verification note:** `web` `vitest` hit one transient timing flake on `src/lib/navigation/slope_aspect.test.ts` (74.97 ms vs `< 35 ms`) and passed 3/3 (17 ms) on isolated rerun (`1,727+11` effective; `svelte-check` 0/0; `flutter analyze` 0/0/130; `flutter test` `4,510+1`; `go test` `26/26`; `unittest` `190/190`); `tour_publish_provider.dart` EXIF strip untouched; `HEAD == 0ee76f54`.

## Wave RD8 — Deviations

- **Owner Decision D6 — Keep S2 (`PlannedTripsScreen`) & S9 (`CompareActivitiesScreen`):** Kept existing `planned_trips_screen.dart` and `compare_activities_screen.dart` functionality and restyled both to `HiikoTokens` light/dark, Figtree, `HiikoTokens.numbers`, and tooltipped `IconButton`s. Deferred **S4** (nearby radar), **S7** (massif community overlay), and **S8** (official scanned map) — not started, need new data or licences / owner decision.
- **RD8-3 (`app/lib/provider/router_provider.dart`):** Registered `GoRoute(path: '/massif/:id', ...)` for `MassifScreen` without modifying any existing redirects.
- **RD8-5 (`app/lib/components/trail/trail_panel.dart`):** Mounted `CrowdConditionsCard` inside `KeyedSubtree(key: const ValueKey('trail-conditions'), ...)` right below `TrailConditionsSection` so `trail_page_layout_test.dart`'s `orderedKeys` stays intact.
- **Analyze cleanup (`app/test/components/map/explore_quick_chips_via_ferrata_test.dart:12`):** Removed pre-existing unused import `nearby_sort.dart`, restoring `flutter analyze` to **0 errors, 0 warnings** (`130` infos).
- **Verification note:** `web` `vitest` hit one transient loopback `ECONNRESET` on `src/lib/server/request_body.node.test.ts`, which passed 10/10 (41 ms) on isolated rerun (`1,727+11` effective; `svelte-check` 0/0; `flutter test` `4,484+1`; `go test` `26/26`; `unittest` `190/190`; `kTerrain3dSupported == false`).

## Wave RD7 — Deviations

- **BT-PWR Exception & Guard (`app/lib/services/ble/ble_mesh_engine.dart`, `request_start_permissions.dart`):** Explicitly added `AdapterPower`, `getAdapterPower()`, and `requestEnableAdapter()` per Master Plan §2/§3 (`BT-PWR` absorbed into RD7-1) + `markStartPermissionsHandledByOnboarding()` so onboarding A6 avoids double-asking on the same cold start while upgraded users retain shell-start permissions.
- **RD7-1 (`WelcomeScreen` preserved):** Added `/onboarding` (`OnboardingFlowScreen` A1–A9) and `shouldShowOnboarding(...)` guard while keeping `WelcomeScreen`'s existing 3 buttons & redirect behavior intact so `welcome_screen_test.dart` and router guest/consent tests pass unchanged.
- **RD7-5 (`SettingsScreen` test compatibility):** Preserved the exact section header texts (`Account`, `Map and app`, `Offline maps`, `About`) and destinations required by `settings_screen_sections_test.dart`.
- **Verification note:** `flutter analyze` has 0 errors and 1 pre-existing warning (`unused_import` at `app/test/components/map/explore_quick_chips_via_ferrata_test.dart:12:8`, untouched by RD7); `web` `slope_aspect.test.ts` flaked once under full parallel Vitest CPU startup (52.06 ms vs `< 35 ms`) and passed 3/3 (16 ms) on isolated rerun. All 5 suites + Kotlin/Swift checks green (`flutter test` `4,430+1`, `go test` `26/26`, `vitest` `1,725+11`, `unittest` `180/180`).

## Wave RD6 — Deviations

- **RD6-1 (`db/routes/community_feed.go` vs `db/hooks/community_feed.go`):** Placed the `/community/reels` & `/community/summit-log-like` HTTP handlers in `db/routes/community_feed.go` (matching existing `db/routes/moderation.go`) rather than `db/hooks/`.
- **RD6-5 (`CommunityScreen` view toggle & `app/test/components/community/moderation_ui_test.dart`):** Added `Key('community-view-mode-toggle')` in `CommunityScreen` header (defaulting to vertical Reels `PageView.builder`, allowing switch to card list) and granted `rd6-a` exclusive edit ownership of `app/test/components/community/moderation_ui_test.dart` + `community_screen_test.dart` so both Reels moderation and S0-12 list-card block/report behaviors remain 100% tested without relaxing assertions.
- **RD6-6 (`NotificationsScreen` tooltip key):** Used existing `l10n.trail_action_back` on the back `IconButton` because `AppLocalizations` has no `back` getter.
- **RD6-3:** Already completed and verified in Wave S0-12 (`db`, Flutter, Web); skipped duplicate migration (`1794000000_content_reports_user_blocks.go` already exists).
- **Verification notes:** All 5 sequential checks passed 100% cleanly on first run (`flutter analyze` 0/0/130, `flutter test` `4,378+1`, `go test` `26/26`, `svelte-check` 0/0 + `vitest` `1,725+11` with zero flake, `unittest` `176/176`); `tour_publish_provider.dart` photo EXIF strip untouched; `HEAD == 0ee76f54`.

## Wave RD11 — Deviations

- **RD11-7 (`db/routes/trail_live_public.go`):** Registered `GET /trail/{id}/crowd` on both the internal `/live` group and public `/api/v1/live` group inside `db/routes/trail_live_public.go` because `registerTrailLiveRouterGroups` lives there rather than `trail_live.go`.
- **RD11-3 (`app/test/services/trail_live_models_test.dart:485`):** Updated the legacy pre-RD11 test assertion (`expect(find.textContaining('3h'), findsNothing)`) to verify the RD11-3 `3h` TTL chips on bear/deer tiles while keeping `expiră automat` absent.
- **RD11-4 (`app/lib/components/trail/trail_panel.dart`):** Mounted `NowOnTrailSection` inside `ValueKey('trail-conditions')` directly above `TrailConditionsSection` and set the header `ActiveHikersBadge.showWhenZero = false` so `"Nimeni acum"` renders once while keeping `trail_page_layout_test.dart` (`orderedKeys`) and `trail_conditions_test.dart` green.
- **S0-12 Clock-Drift Fix (`db/hooks/moderation_test.go:222`):** Anchored `ModerationNow` to `time.Now().UTC().Truncate(time.Second)` instead of hardcoded `2026-11-26 12:00 UTC`, which failed once real UTC wall-clock passed `13:00 UTC` (because PocketBase's `AutodateField` stamps real UTC `created` in SQLite). Re-verified `go test -count=1 ./hooks/...` -> `ok` (all 26/26 Go test packages green).
- **Verification notes:** The 4 BLE/SOS files shown in `git diff HEAD` (`ble_mesh_protocol.dart`, `sos_crypto_and_outbox.dart`, `sos_controller.dart`, `sos_sender.dart`) are untouched from Wave S0-2 (`11:23` mtimes); `web` `npm run test:integration` (Playwright) could not execute due to missing local `chromium_headless_shell-1248` cache, while `svelte-check` (0/0) and `vitest` (`1,723+11` after isolated rerun of pre-existing `request_body.node.test.ts` ECONNRESET) passed cleanly (`flutter analyze` 0/0/130, `flutter test` `4,340+1`, `go test` 26/26, `unittest` `162/162`).

## Wave RD1 — Deviations

- **RD1-1..3 (`HiikoTokens`, `AppTheme`, `OutdoorTokens`):**
  - Replaced `OutdoorTokens.dark.statusWarning` (`0xFFFBBF24`) with `#F4926E` (7.10:1 on `#16231F`) and set light/sun `statusWarning` to `#A63A14` / `#9A2B0E` so every theme passes the no-gold/yellow hue guard (`35°–60°`, sat `> 0.3`); set `darkOnPrimary = #0F1A17` (7.5:1 on `#6FB3A4`).
  - Ran a dedicated `rd1-sweep` stream in parallel to replace all 48 remaining `0xFF242734`/`0xFFC9A96E`/`0xFFD97706` occurrences across 34 `app/lib/` files (plus `sos_calm_screen_test.dart:311` and `peak_finder_sheet_test.dart:285` for `HiikoTokens.sos`), leaving only `app/lib/components/trail/page/trail_ascents_section.dart:439` (medal gold).
- **RD1-4 (Map styles):** Added explicit `forest`/`wood` `match` branches in `landcover` paint in `wanderer_light.json` and `wanderer_dark.json` so all 8 Protomaps kinds are styled explicitly without adding/removing layers.
- **RD1-5 (Web tokens & Figtree):** Bundled 10 Figtree WOFF2 files (`latin-ext` + `latin`, weights 400–800) while preserving `IBMPlexSans` until RD10-4 so `static_assets_budget.test.ts` remains green.
- **Skipped tasks / failing tests:** None. (Pre-existing `web/src/lib/navigation/slope_aspect.test.ts` flaked once under parallel CPU load and passed 3/3 isolated.)

## Wave RD2 — Deviations

- **RD2-2 (`plus_menu_sheet.dart`, `/saved`, `/trail/create`):** Kept `plus_menu_sheet.dart` intact (updated to `HiikoTokens` light/dark) instead of deleting it because `trail_source_select_screen.dart` and `me_screen.dart` (`Creează` row) invoke `showPlusMenuSheet`; moved `/saved` and `/trail/create` outside `ShellRoute`.
- **RD2-3 (`sos_shared_state_test.dart`):** Updated lines 500–525 (`#102` cleared) from right-column SOS placement to bottom-left above-sheet placement + non-overlap assertions.

## Wave RD3 — Deviations

- **RD3-6 (Trail tags):** Skipped the PocketBase DB migration for `trails.tags` (explicitly allowed by RD3-6) and derived tags purely client-side in `trail_tag_chips.dart` (`deriveTrailTagChips(Trail)`) from existing `trainAccessible`, `railStationName`, `isLoop`, `isWaterGorge`, `tags`, `summaryTags`, `expand.tags`, and `expand.waypointsViaTrail`.
- **RD3-5 (`BeforeYouGoSeenStore`):** Used `path_provider` + `atomicWriteString` (with in-memory fallback) under key `'hiiko_before_you_go_seen_v1_<trailId>'` instead of `shared_preferences`, because `shared_preferences` is not in `pubspec.yaml` and no new dependencies are allowed.
- **RD3-1, RD3-2, RD3-4 (Tokens & legacy assertions):** Also updated `trail_getting_there_card.dart` (`0xFF2563EB` → `tokens.actionPrimary`), added `showLoopChip = true` on `TrailStatsRow` (`false` in `TrailPanel`), updated `trail_page_layout_test.dart` `orderedKeys` for RD3-1 (`trail-weather` wrapping `trail-time`), and updated `sos_shared_state_test.dart:528-551` (`trail page: SOS`) for RD3-4 floating SOS placement above `TrailStickyCtaBar`.
- **Skipped / unverified:** PocketBase `trails.tags` migration (client derivation used); simulator screenshots deferred to Claude Code report-only audit. All 5 suites passed sequentially with 0 failures and 0 flakes (`flutter analyze` 0 err/warn, `flutter test` 4215+1 skip, `go test` 26/26, `vitest` 1723+11 skip, `unittest` 148/148).

## Wave RD4 — Deviations

- **RD4-5 (D7 Lock Screen):** Kept Android ongoing notification only (`nav_lock_screen_presenter.dart`, removed `"Wanderer"`, applied `HiikoTokens.forest`). No iOS Live Activity widget extension was added (out of scope, requires widget extension + `pod install`).
- **RD4-3 (`FitnessPaceLevel`):** Used existing `FitnessPaceLevel.relaxed` (`1.28`) since the enum has no `.slow` member.
- **RD4-1 & RD4-4 (`effectiveNavManeuvers`, `route_switch_banner_test.dart`):** Preserved optional `hasSynthesizedAlternateManeuvers = false` on `effectiveNavManeuvers` so `nav_maneuvers_after_replace_test.dart` G3.2 contracts stay intact; updated `route_switch_banner_test.dart:38-39` to owner D4 copy (`"Da, schimb"` / `"Rămân pe al meu"`).
- **Model triage:** Ran `rd4-n`, `rd4-a2`, `rd4-a`, `rd4-verifier` on `gemini-4-neon-xhigh` to conserve remaining Claude Opus 5.5 quota (`10%`) for Wave RD5 SOS safety work.
- **Skipped / unverified:** Simulator screenshots deferred to Claude Code report-only audit; 2 pre-existing non-RD4 files (`nav_map_marker_layers.dart:203` untouched since HEAD, and `sos_banner_and_dialog.dart` owned by RD5) still contain pre-existing HEAD hexes outside RD4 scope. All 5 suites passed sequentially with 0 failures and 0 flakes (`flutter analyze` 0 err/warn/135 info, `flutter test` 4259+1 skip, `go test` 26/26, `vitest` 1723+11 skip, `unittest` 153/153).

## Wave RD5 — Deviations

- **D1 / D2 / D3 Owner Decisions Applied:** Honest SOS wording only (`"Alertă trimisă grupului și drumeților activi din zonă"`, mandatory BLE Salvamont caveat), medical notes included in SOS payload ONLY with GDPR art. 9 `emergency_data` consent (via `buildSosPayloadMessage`), and manual `"Trimite SMS"` (`sms:` URI) button for emergency contacts.
- **RD5-1 Timer & Test Harness Compatibility:** Used discrete `Timer.periodic(1s)` ticks + 220 ms ring transition (`Duration.zero` under `disableAnimations`) on `SosSendScreen` so existing SOS tests calling `pumpAndSettle()` don't fire the 5 s countdown prematurely; updated `sos_outside_navigation_test.dart`, `map_screen_sos_button_test.dart:436`, `sos_screen_scan_hold_test.dart:289-294`, and `sos_flow_test.dart:138` (`SosTriggerDialog` -> `SosSendScreen`).
- **Model Fallback:** `rd5-s` launched on `gemini-4-neon-high` instead of requested `claude-opus-5-5-high`.
- **Token Cleanup & Skipped:** Also eliminated yellow hexes (`sos_banner_and_dialog.dart:1573,1581,1743`), `#242734`/`#1F2330` (`group_sheet.dart`), emojis in SOS widgets, and fixed `group_alert_watcher.dart` lints. 2 pre-existing HEAD ARB keys (`sos_banner_offline_ble` 📡, `sos_banner_battery_tip` 🔋) remain untouched. All 5 suites green (`flutter analyze` 0/0/130, `flutter test` 4306+1 skip, `go test` 26/26, `vitest` 1723+11 skip after isolated rerun of pre-existing `request_body.node.test.ts` ECONNRESET flake, `unittest` 153/153).

---

## Wave RD2 — Deviations

- **RD2-2 (`plus_menu_sheet.dart` & `/saved`):** Kept `plus_menu_sheet.dart` intact (restyled to `HiikoTokens` light/dark) because `trail_source_select_screen.dart` and `MeScreen` ("Creează" row) still invoke `showPlusMenuSheet`; moved `/saved` and `/trail/create` outside `ShellRoute` (wrapping `/saved` in a themed `Scaffold` + `AppBar` with tooltipped back button) while keeping `/library` → `/saved?tab=mine` and `/list` → `/saved?tab=collections`.
- **RD2-3 (`sos_shared_state_test.dart`):** Updated lines 500–525 (`#102` cleared) from pre-RD2 right-column SOS placement assertions to bottom-left above-sheet placement + non-overlap assertions (preserving 56dp/red/hit-test/compass assertions).
- **Skipped tasks / failing tests:** None. (During parallel RD2 integration, pre-existing `app/test/util/navigation/nav_fix_pipeline_test.dart` and `web/src/lib/navigation/slope_aspect.test.ts` each flaked once under CPU contention and passed 3/3 on isolated reruns.)
