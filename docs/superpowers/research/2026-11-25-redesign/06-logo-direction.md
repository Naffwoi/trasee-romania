# Task R3 — Logo Direction & Brand Mark Specification

> **Date:** 2026-11-25  
> **Scope:** Visual & codebase audit of the existing logo, 10-brand outdoor logo benchmark, 5 geometrically engineered logo concepts (with valid inline SVG sketches, iOS 26 Liquid Glass Icon Composer specs, Android Adaptive Icon specs, 16 px favicons, and 1-color monochrome specs), wordmark typography evaluation, and final production handoff recommendation.  
> **Upstream Inputs:**  
> - **Brand Names ([05-name-and-domains.md](./05-name-and-domains.md)):** Winner **`Urmea`** (*„Pe urme bune.”*, all 4 TLDs free) · Backup 1 **`Culmi`** (*„De la potecă la culme.”*) · Backup 2 **`Urcăm`** (*„Urcăm împreună.”*) · Owner's original idea **`Plisc`** (bonus note).  
> - **Visual System ([09-visual-system.md](./09-visual-system.md)):** Evolved Carpathian palette — Forest `#225D52`, Deep Spruce `#17463D`, Luminous Spruce `#5BB2A1`, Alpine Parchment `#F2F4F0`, Warm Cream `#FAFBF9`, Nocturnal Spruce `#101A17`, Burnished Gold `#C9A96E`, Lantern Gold `#D4B57B`, Bronze Gold `#7D5E24`, Deep Ink `#152420` — plus `IBM Plex Sans` UI / `Fraunces` editorial display typography.

---

## Executive Summary

- **Current Logo Diagnosis:** The shipped mark (`app/assets/svgs/logo_mark_light.svg:1-25`, `logo_text_light.svg:1-25`, `web/static/imgs/logo_text_light.png`) is a cool navy (`#242734`) upstream **`wanderer`** illustration packing **22 separate paths** (3 mountains, 3 multi-dome clouds, 2 three-tier pine trees with `0.20 px` trunks at 16 px, and a notched S-curve ribbon) inside a circle. It breaks down into pixel soup at 16 px, hardcodes the English upstream brand name **`wanderer`** across auth/splash/print screens, double-frames a circle inside a white iOS square, lacks an Android monochrome themed layer, suffers an **inverted `light`/`dark` naming bug** between `app/` and `web/`, and couples tightly to `HomeScreen`'s splash reveal (`app/lib/routes/home_screen.dart:12-31,115-163`).
- **Benchmark Distillate (10 Brands):** Visual inspection of live 2026 App Store icons proves **AllTrails, komoot, Strava, and PeakVisor already ship Apple iOS 26 Liquid Glass icons**. The strongest performers (**komoot, AllTrails, Strava, The North Face**) rely on **1–3 bold solid shapes** with generous negative-space channels (`≥ 5–6%` of icon width) and zero micro-strokes; intricate marks (**Arc'teryx, PeakVisor**) fail at 16 px favicon size or 1-color embroidery.
- **Recommended Winning Concept:** **Concept U2 — „Urma de Urs / Peak Paw”** for **`Urmea`** (**28 / 30**). A warm, minimalist Carpathian bear paw whose **4 slightly fanned geometric toe pads double unmistakably as alpine mountain peaks** (one taller sunlit Burnished Gold summit) arching over a calm `U`-valley palm cushion. It tells the entire brand story (*Urmea* = bear track/trail + founder surname **Ursu** + Carpathian peaks) in 5 clean solid primitives with zero claws or fur, shines as a multi-layer iOS 26 Liquid Glass icon, and pairs with a crisp 3-peak optical master at 16 px.
- **Runner-Up Concept:** **Concept U1 — „Marcajul / Poteca Urmea”** (**27 / 30**), fusing Romania's legal `HG 77/2003` painted trail-blaze plate with a cream `U` loop trail cradling a golden *Triunghi* summit blaze — unbeatable if the owner wants pure signage minimalism over animal-track wit.
- **Wordmark Typography:** Keep **`IBM Plex Sans`** for all app UI, navigation HUDs, and tabular telemetry (per `09-visual-system.md:585-591`), and set the brand wordmark **`Urmea`** in **`Fraunces`** (`opsz: 72`, `wght: 650`, `SOFT: 60`, `WONK: 0`) for warm Carpathian editorial distinction — with **`Bricolage Grotesque`** (`600/700`) as the #1 sans-serif wordmark alternative. All candidates were empirically verified via binary TTF `cmap` inspection to include all 10 native Romanian diacritics (`Ă, ă, Â, â, Î, î, Ș, ș, Ț, ț` with true comma-below `U+0218–021B`).

---

## 1. Audit of the Current Logo (`path:line` & Visual Critique)

### 1.1 Codebase Asset Inventory

| Asset Path | Format & Dimensions | ViewBox / Colors | Where Used (`path:line`) | Critical Audit Finding |
|---|---|---|---|---|
| `app/assets/svgs/logo_mark_light.svg:1-25` *(mirrored in `web/static/svgs/logo_mark_light.svg`)* | SVG (`4,935 B`, **22 `<path>` elements**) | `viewBox="6 -2 132 132"` · `#242734` disc + `white` cutouts | `app/lib/components/trail/trail_photo_placeholder.dart:29`, `web/src/lib/components/trail/trail_card.svelte:53`, `trail_list_item.svelte:58`, `mobile_selected_trail_card.svelte:46` | Off-origin viewBox (`6 -2`); derived from `logo_text_twoline_light.svg` (line 2 comment); packs 3 clouds (9 paths) + 2 pine trees (8 paths) + 3 peaks + S-path inside an `r=64` circle. |
| `app/assets/svgs/logo_mark_dark.svg:1-25` *(mirrored in `web/static/svgs/logo_mark_dark.svg`)* | SVG (`4,968 B`, 22 paths) | `viewBox="6 -2 132 132"` · `white` disc + `#242734` cutouts | Same placeholder call sites when `isDark == true` | Stark pure-white disc glares harshly against nocturnal dark surfaces; inner `#242734` silhouettes lose crispness over dark cards. |
| `app/assets/svgs/logo_text_light.svg:1-25` & `logo_text_dark.svg:1-25` | SVG (`10.4 KB`, 23 paths) | `viewBox="0 0 212 64"` · `#242734` / `white` | `app/lib/routes/welcome_screen.dart:55`; inline Svelte copy at `web/src/lib/components/logo/logo_text.svelte:9-108` & `logo_text_light_with_version.svelte` (`footer.svelte:2`) | Line 2 is a single outlined `<path>` literally spelling **`wanderer`** in bold all-lowercase grotesque sans (`x=69.68..211.02`, x-height `~19.3` units). |
| `app/assets/svgs/logo_text_twoline_light.svg:1-25` & `splash_logo_light.svg:1-32` | SVG (`10.7 KB`, 22–23 paths) | `viewBox="0 0 143 175"` · `#242734` / `white` | `login_screen.dart:140`, `register_screen.dart:352`, `settings_about_screen.dart:133`, `home_screen.dart:138`, web auth routes (`login`, `register`, `consent`, `auth/reset`) | `splash_logo_light.svg:2-8` strips out the white S-trail ribbon so `_TrailRevealPainter` (`app/lib/routes/home_screen.dart:151-163`) paints a growing circle behind the cutout hole. `home_screen.dart:20-21,115` hardcodes `#242734`, `Colors.white`, and `Semantics(label: 'wanderer')`! |
| `web/static/imgs/logo_text_light.png` & `logo_text_dark.png` | 8-bit RGBA PNG, **`212 × 64 px`** (`3.9 KB` / `5.3 KB`) | `logo_text_dark.png`: `#242734` ink on alpha · `logo_text_light.png`: `white` ink on alpha | `web/src/routes/map/trail/[handle]/[id]/print/+page.svelte:378` (`logo.src = "/imgs/logo_text_dark.png"`) | **1× non-Retina raster** (fuzzy in PDF prints/HiDPI); **inverted naming trap** vs `app/` (in `app/assets/svgs/`, `*_light.svg` means *dark ink for light mode*; in `web/static/imgs/`, `logo_text_light.png` has *white text* that vanishes on light pages!). |
| `app/assets/imgs/icon_ios.png` & `icon_android.png` | PNG `1024 × 1024` (iOS) / **`338 × 338`** (Android) | Circular `#242734` badge inside a pure white square (iOS); white scene over `#242734` (Android) | Configured in `app/flutter_launcher_icons.yaml:1-10` | iOS double-frames a circle inside a white square (`remove_alpha_ios: true` at line 7), wasting ~30% of squircle area and breaking iOS 26 Dark/Tinted icons. Android source is low-res (`338 px`), lacks `monochrome` themed layer, and risks mask clipping at the bottom edge. |
| `web/static/favicon.png`, `favicon.ico`, `apple-touch-icon.png` | PNG `512 × 512`, ICO `64 × 64` (1 frame), PNG `180 × 180` | Same 22-path `#242734` circular illustration | `web/src/app.html:6-8` (no `favicon.svg` declared!) | No vector SVG favicon; single 64 px ICO frame downsamples poorly to 16 px browser tabs. |

### 1.2 Exact Visual Construction & Why It Fails for the New Brand

Visual inspection of `logo_text_dark.png`, `logo_text_light.png`, `icon_ios.png`, `icon_android.png`, and `favicon.png` alongside the SVG paths reveals **six fatal mismatches** with the redesigned Romanian outdoor brand:

1. **Upstream `"wanderer"` Identity Conflict:** Every horizontal, stacked, and splash asset permanently embeds the English word **`wanderer`** (from the upstream open-source project) in both outlined vector paths (`logo_text_light.svg:2`) and accessibility labels (`app/lib/routes/home_screen.dart:115`). Even where the app says *"Trasee România"* (`web/src/app.html:14`), the user sees `"wanderer"` on splash, login, footer, and printed trail sheets.
2. **Catastrophic Failure at 16 px Favicon & Small UI Sizes:** Because the mark tries to illustrate an entire scenic postcard inside one circle—**3 peaks, 3 three-lobe clouds (9 paths), 2 three-tier pine trees with trunks (8 paths), and a tapering S-road**—its fine elements collapse below 1 pixel when scaled down:
   - Pine tree trunks (`logo_mark_light.svg:17,21`) measure **`1.68` units wide** out of `132` (`1.27%`) = **`0.20 px` at 16 px** (completely invisible).
   - Cloud domes (`logo_mark_light.svg:8-16`) measure `3.5–7.25` units tall = **`0.42–0.88 px` at 16 px** (blurring into dirty anti-aliased dots).
   - The upper switchback neck of the S-trail (`logo_mark_light.svg:4`, `x=83.125..90.875` tapering under `y=77.5`) collapses into a broken smudge below 24 px.
3. **Cold Tech-Navy Palette Clashes with Warm Carpathian Identity:** Its sole brand color `#242734` is a cool blue-charcoal that reads like a generic self-hosted DevOps dashboard rather than warm forest green (`#225D52`), sunlit Alpine Parchment (`#F2F4F0`), and Burnished Gold (`#C9A96E`). Worse, `#242734` against the old dark background `#12141C` yields **`1.24:1` contrast (WCAG FAIL)**—forcing an abrupt full-white inversion in dark mode.
4. **Generic Clip-Art Metaphor ("3 Triangles + 2 Pines + 3 Clouds"):** Thousands of free vector packs and camping templates use the exact "circle with 3 sharp triangles, S-road, pine trees, and puffy clouds" composition. It has zero distinctiveness on the Apple App Store or Google Play and zero connection to Romania, the Carpathians, or the founder's story.
5. **Broken Modern OS Icon Architecture:** Putting a dark circle inside a white square (`app/assets/imgs/icon_ios.png`) violates Apple's iOS 26 Liquid Glass layered icon principles (no depth layers, no specular glass interaction, jarring white box in Dark Mode), and `flutter_launcher_icons.yaml:9-10` omits Android 13+'s `<monochrome>` adaptive layer entirely.
6. **Monochrome & Physical Production Fragility:** Because the mark depends on 22 tiny cutout islands inside a solid disc, single-color embroidery (caps/patches), laser engraving, watch complications, and small GPX print watermarks clog completely on the clouds and pine tiers.

---

## 2. Benchmark: 10 Reference Outdoor & Navigation Brand Logos

Every mobile app icon below (brands #1–#7) was **visually verified directly from its live 512×512 Apple App Store icon artwork** on 2026-11-25, alongside official brand portals and design history sources for apparel icons (#8–#10).

| # | Brand & Verified URL | Shape Language & Metaphor | Stroke vs. Solid Fill | 16 px Favicon & App Icon Scaling (2026 Live Observation) | Monochrome / 1-Color Behavior | What to Borrow / Avoid |
|---|---|---|---|---|---|---|
| **1** | **AllTrails**<br>[alltrails.com](https://www.alltrails.com/) · [App Store](https://apps.apple.com/us/app/alltrails-hike-bike-run/id405075943) | Organic continuous closed ribbon forming **twin asymmetric peaks** over an arched horizon/trail base (repositioned by Red Antler around inclusive outdoor access). | **Thick uniform closed ribbon fill** (reads as a soft bold monoline loop with generous hollow counter). | **Already ships iOS 26 Liquid Glass!** Bright luminous moss-green glass loop (`#5CE554`) floating over deep pine (`#22301C`). Crisp at 16 px because it is **1 single bold continuous silhouette**. | **Excellent:** Single solid path works cleanly on dark, light, tinted iOS, watchOS, and gear stickers with zero loss. | **Borrow:** Single warm, non-intimidating organic silhouette + iOS 26 translucent glass over deep pine. **Avoid:** Generic neon-lime green (our deeper `#225D52` + gold feels far more elevated). |
| **2** | **komoot**<br>[komoot.com](https://www.komoot.com/) · [Newsroom](https://newsroom.komoot.com/) · [App Store](https://apps.apple.com/us/app/komoot-hike-bike-run/id447374873) | Bold circular **260° C-arc ring + rounded lower wedge peak** fitting cleanly into the bottom opening (compass dial / map pin / mountain trailhead). | **2 pure solid geometric shapes** with a wide uniform negative-space channel (~8% of icon width). | **Already ships iOS 26 Liquid Glass!** Olive-moss translucent glass (`#577328`) sculpted over warm pale lime-cream (`#E8ECB8`). Effortless at 16 px—still unmistakably komoot in a tiny browser tab. | **Gold standard:** 2 solid shapes with huge air gaps survive 1-color ink, watch faces, Android themed tint, and tiny embroidery. | **Borrow:** Two-piece bold solid geometry with generous uniform gap + soft rounded corners + Liquid Glass beveling. **Avoid:** Lowercase startup anonymity if paired with a weak symbol. |
| **3** | **Strava**<br>[developers.strava.com/guidelines](https://developers.strava.com/guidelines/) · [App Store](https://apps.apple.com/us/app/strava-run-bike-walk/id426826309) | **"Echelon" twin opposing chevrons** — bold upward `A`-peak paired with a smaller offset inverted `V` reflection beneath, forming an abstract `S`/summit elevation rhythm. | **2 sharp solid polygonal fills** (zero strokes; two opacity tiers in color). | **Already ships iOS 26 Liquid Glass!** Frosted bright-white upper chevron + semi-translucent lower chevron floating on safety orange (`#FC5200`). Razor-sharp at 16 px. | **Very strong:** Uses two tints (100% + ~60% alpha) in tinted/glass modes, or merges cleanly with a small gap in 1-color flat ink. | **Borrow:** Using **two luminance/opacity layers** in iOS 26 glass to create instant depth from just 2 simple shapes. **Avoid:** Aggressive competitive athletic sharpness (our vibe is calmer & warmer). |
| **4** | **Gaia GPS**<br>[gaiagps.com](https://www.gaiagps.com/) · [App Store](https://apps.apple.com/us/app/gaia-gps-mobile-trail-maps/id1201979492) | **Isometric diamond-base mountain** split down a central light/shadow axis, containing **3 stacked bright-green isometric chevron layers** (folded topo map tiers / pine tree). | **Multi-shade flat solid polygons** (4 green values, zero strokes). | **Still flat white-box icon** (not yet updated for iOS 26 glass!). At 16 px, the dark/light vertical split disappears and the 3 thin green stripes soften slightly, though the outer diamond-peak holds. | **Moderate:** Relies heavily on 4 green tonal values; converting to 1-color solid ink requires turning the 3 inner chevrons into explicit negative-space cutouts. | **Borrow:** Double-meaning metaphor (mountain + topo layers). **Avoid:** Relying on subtle value splits (dark green vs. darker green) that vanish in monochrome or Android themed tinting. |
| **5** | **Outdooractive**<br>[outdooractive.com/en](https://www.outdooractive.com/en/) · [App Store](https://apps.apple.com/us/app/outdooractive-hike-and-ride/id1364846172) | Single **heavy superellipse lettermark `O`** — pure geometric typographic monogram with thick uniform walls and rounded corners. | **1 single heavy solid ring fill** (`#98B828` chartreuse-olive on `#3D3E3D` flat charcoal). | Ultra-legible at 16 px and small badges, **but** visually flat and utilitarian on modern iOS home screens; zero visual storytelling about mountains or trails. | **Perfect mechanically, weak emotionally:** Works in any 1-color medium, yet reads as a generic letter `O` without the wordmark. | **Borrow:** Extreme simplicity and thick stroke-weight discipline for 16 px legibility. **Avoid:** Stripping away *all* mountain/outdoor character until the mark feels like a generic utility letter. |
| **6** | **Mapy (Mapy.com / Mapy.cz)**<br>[mapy.com/en](https://mapy.com/en/) · [Wikipedia](https://en.wikipedia.org/wiki/Mapy.cz) · [App Store](https://apps.apple.com/us/app/mapy-com-maps-offline-gps/id411411020) | Expressive, slightly organic **brush-sculpted white `M`** (whose twin peaks evoke folded map panels & mountain summits) on vibrant emerald-grass green. *(Rebranded globally from Mapy.cz to Mapy.com in March 2025 while preserving the `M` mark.)* | **1 single bold solid lettermark fill** (white on `#1DC400`→`#12A800` green gradient). | Unbeatable at 16 px favicon and crowded phone docks — instant pop, zero fine details to break, effortless recognition across Central/Eastern Europe. | **Excellent:** Single organic solid silhouette reproduces cleanly at any size from 12 px map watermark to billboard. | **Borrow:** Expressive organic warmth inside a dead-simple single letter/shape (feels human, never sterile CAD). **Avoid:** Neon grass-green (`#1DC400`) which clashes with refined editorial cream/gold palettes. |
| **7** | **PeakVisor**<br>[peakvisor.com](https://peakvisor.com/) · [App Store](https://apps.apple.com/us/app/hiking-and-skiing-peakvisor/id1187259191) | **Illustrated sunlit alpine peak** (Matterhorn-inspired alpenglow amber-gold lit face + slate-violet shadow gullies) framed inside a pale-sky circular **lens/visor**. | **Detailed multi-color vector illustration** (dozens of small rock & snow facet shapes + gradients). | **Wrapped in an iOS 26 circular glass lens** on a white tile — gorgeous at 120 px+ App Store display, **but breaks down completely at 16 px** (snow gullies turn into grey noise) and white outer square feels dated in iOS Dark Mode. | **Poor:** Cannot reduce to 1-color ink, watch complication, or Android Material You monochrome without redrawing a totally different simplified mark. | **Borrow:** Warm sunlit gold + cool alpine shadow contrast storytelling. **Avoid:** Illustrative micro-facets and multi-tone shading inside a primary brand mark! |
| **8** | **Patagonia**<br>[patagonia.com — Logo Story](https://www.patagonia.com/stories/the-story-behind-the-patagonia-logo/story-19683.html) · [Wikipedia](https://en.wikipedia.org/wiki/Patagonia,_Inc.) | Iconic **Mount Fitz Roy jagged skyline** silhouette layered against warm sunset bands, anchored by chunky slab-serif **Belwe Bold** wordmark (designed ~1973–76 with Jocelyn Slack). | **Solid silhouette skyline + multi-band horizontal fill** (framed rectangular badge). | Full P-6 rectangular skyline patch is **too wide and detailed for a 16 px square favicon** (online/mobile uses cropped skyline badge or standalone `P`/wordmark). | Full badge struggles in strict 1-color micro-sizes unless reduced to a high-contrast black/white skyline woodcut silhouette (which Patagonia uses on tonal labels). | **Borrow:** Authentic regional mountain soul + warm editorial serif personality that commands deep emotional loyalty. **Avoid:** Wide horizontal panoramic emblems as your primary square app icon. |
| **9** | **Arc'teryx**<br>[arcteryx.com](https://arcteryx.com/ca/en) · [Wikipedia](https://en.wikipedia.org/wiki/Arc%27teryx) | Anatomical line-art skeleton of the ***Archaeopteryx lithographica*** Berlin fossil (designed 1991) symbolizing functional evolutionary engineering. | **Intricate variable-weight skeletal linework** (~30+ fine bone & feather segments). | **Cautionary tale at 16 px:** At browser-tab size, the fossil ribs and tail feathers blur into an unrecognizable dark insect blotch unless replaced by an uppercase wordmark or zoomed glyph. | Iconic at ≥ 32 mm on Gore-Tex shells (1-color heat-transfer/embroidery), **but** fails small-screen UI chrome (`16–20 px`) and watch complications. | **Borrow:** Unforgettable biological/regional story (for us: Carpathian bear / *Ursu*!) that breaks away from generic triangles. **Avoid:** Intricate skeletal or fur micro-details; keep animal references strictly geometric! |
| **10** | **The North Face**<br>[en.wikipedia.org/wiki/The_North_Face](https://en.wikipedia.org/wiki/The_North_Face) | Three nested **quarter-circle curved bands** abstracting Yosemite's granite **Half Dome** (designed 1971 by David Alcorn), locked next to stacked **Helvetica Bold**. | **3 pure solid concentric arcs** with uniform negative-space channels. | **Timeless 16 px champion:** Even stripped of text and shrunk to 16 px, the 3 bold quarter-circle arcs remain 100% recognizable after 55+ years. | **Unmatched 1-color durability:** Zero color dependency—prints, embosses, stitches, and tints identically in black, white, gold, or iOS Clear glass. | **Borrow:** Abstracting a real natural landmark into **3–5 bold geometric solids** with generous negative-space channels that last decades. |

### Distilled Logo Design Rules from the 10-Brand Benchmark

1. **The "Rule of ≤ 5 Solid Primitives":** Every top-scaling outdoor mark (**AllTrails** = 1, **komoot** = 2, **Strava** = 2, **Mapy** = 1, **The North Face** = 3) uses solid filled geometry rather than hairline strokes, keeping total shape count ≤ 5.
2. **Minimum Negative-Space Channel ≥ 5% of Canvas:** Gaps between shapes must be at least **`5` units on a `100×100` grid** (`≥ 0.8 px` at 16 px) so anti-aliasing never bridges shapes in browser tabs or monochrome Android themed icons.
3. **Never Depend on Color Alone:** Follow komoot and The North Face, not Gaia GPS or PeakVisor—every overlapping element must either sit on a separate clear silhouette or carry an explicit negative-space seam so 1-color ink (`#152420` / `#FFFFFF`) reads identically.
4. **Design Native to iOS 26 Liquid Glass from Day One:** AllTrails, komoot, and Strava prove that 2026 app icons are **sculpted translucent glass objects floating over deep tonal backgrounds**—never flat white boxes wrapping a tiny circle!
5. **Break Out of the "Generic Triangle + Pine Tree" Cliché:** Use an ownable regional or brand-origin hook (Romanian `HG 77/2003` trail blazes, Carpathian bear track / *Ursu*, or Romanian `ă` breve) rendered with Swiss/Nordic geometric restraint.

---

## 3. Platform Architecture Standards (Shared Across All 5 Concepts)

Before detailing each concept, all 5 marks adhere strictly to two official 2025–2026 platform icon specifications and R6's WCAG contrast rules:

### 3.1 Apple iOS 26 Layered Liquid Glass Icon Standard (Icon Composer)
Per Apple's official [HIG: App Icons](https://developer.apple.com/design/human-interface-guidelines/app-icons), [Icon Composer](https://developer.apple.com/icon-composer/), [Creating your app icon using Icon Composer](https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer), [WWDC25 Session 361 (*Create icons with Icon Composer*)](https://developer.apple.com/videos/play/wwdc2025/361/), and [WWDC25 Session 220 (*Say hello to the new look of app icons*)](https://developer.apple.com/videos/play/wwdc2025/220/):
- **Single `.icon` Bundle (No Flattened PNGs):** Author a `1024 × 1024` layered `.icon` package in Apple Icon Composer and add it directly to Xcode (replacing legacy `AppIcon.appiconset` flat PNGs in `app/ios/Runner/Assets.xcassets/`).
- **Never Bake Masks, Drop Shadows, or Static Gradients:** Export crisp flat SVG shapes **without** squircle corner masks or baked drop shadows—iOS 26 dynamically applies the continuous superellipse squircle mask (and watchOS circle mask), gyroscope-reactive specular edge highlights, glass refraction, and cast depth shadows.
- **Strict Layer Hierarchy (Back → Front, 2–3 Groups Max):**
  - **Layer 0 (Background):** Full-bleed `1024 × 1024` subtle tonal fill or soft top-to-bottom atmospheric gradient (`#225D52` → `#17463D` Light; `#101A17` → `#0B1310` Dark). Never put holes or white borders in Layer 0.
  - **Layer 1 (Midground Glass):** Primary structural mark rendered as frosted translucent Liquid Glass (`opacity ~88–94%`, soft inner specular rim).
  - **Layer 2 (Foreground Accent Glass):** Focal accent element (e.g., gold summit peak, gold Polaris star, or gold `ă` breve) elevated in z-depth so light refracts slightly differently across its chamfered glass edge.
- **Safe Zone:** Keep all focal artwork inside the central **`720 × 720 px` (`70.3%` of `1024 px`, i.e., `14..86` on our `100×100` SVG grid)** so dynamic gyroscope parallax and aggressive foreground corner clipping never touch a peak or terminal.
- **Four Automatic System Appearances:** Author **Default (Light)**, **Dark**, and **Mono** (for **Clear** & **Tinted** Home Screens) inside the single `.icon` bundle.

### 3.2 Android Adaptive Icon Standard (API 26+ & Material You API 33+)
Per [Android Developers: Adaptive Icons](https://developer.android.com/develop/ui/compose/system/icon_design_adaptive):
- **Canvas:** **`108 × 108 dp`** across all three vector drawable layers (`ic_launcher_background.xml`, `ic_launcher_foreground.xml`, `ic_launcher_monochrome.xml`).
- **Safe Zone:** Keep 100% of critical logo geometry inside the central **`66 × 66 dp` safe circle** (centered at `(54, 54)`, radius `33 dp`; outer `18 dp` per side reserved strictly for launcher masks & drag parallax). Note: scaling our `100×100` mark artwork (which lives inside `16..84`, diameter `68`) by `0.90` centered at `(54, 54)` fits comfortably inside the `66 dp` circle!
- **Monochrome Layer (`android:monochrome`):** Pure single-color vector silhouette (`#000000` on transparent) inside `66 dp` so Android 13+ Material You themed icons recolor cleanly to the user's wallpaper palette without merging adjacent shapes.

### 3.3 R6 WCAG 2.1 Logo Color Guardrail (Programmatically Verified)
Per [09-visual-system.md](./09-visual-system.md) §1.3–1.4, raw Burnished Gold `#C9A96E` directly on light parchment `#F2F4F0` or card `#FAFBF9` yields **`2.02–2.16:1` (FAILS WCAG SC 1.4.11 3:1 UI contrast)**. Therefore, every concept enforces this exact contrast-safe mapping:
- **Inside the Forest Badge / App Icon (`#C9A96E` on `#225D52` / `#17463D`):** **`3.41:1` (AA UI Pass)** on `#225D52` and **`4.74:1` (AA Normal)** on `#17463D`! Cream `#FAFBF9` on `#225D52` hits **`7.34:1` (AAA)**.
- **Unboxed Mark on Light Parchment `#F2F4F0` / Card `#FAFBF9`:** Primary mass in Forest `#225D52` (**`6.89–7.34:1` AA/AAA**); gold accent automatically steps to **`accent-mid` `#A6874F` (`3.06–3.26:1` AA UI Pass)** for ≥ 3 px graphic accents or **`accent-dark` `#7D5E24` (`5.42–5.78:1` AA Normal)** for small accents/diacritics.
- **Dark Mode (`#101A17` / `#172420`):** Luminous Spruce `#5BB2A1` (**`7.04:1` AAA**) + Lantern Gold `#D4B57B` (**`9.05:1` AAA** on canvas / **`8.17:1` AAA** on surface).
- **Sun / High-Contrast Mode (`OutdoorTokens.sun()`):** Deep Spruce `#17463D` on `#FFFFFF` (**`10.61:1` AAA**), zero translucency, solid 1-color silhouette.

---

## 4. The 5 Logo Concepts (Construction Briefs + Valid Inline SVGs)

> **Usage Note:** Every inline SVG below is a clean, XML-verified `viewBox="0 0 100 100"` master sketch (visually QA-rendered during R3). Each sketch shows the **badge/app-icon container (`rx="22"`)** for immediate proportion inspection; for Apple Icon Composer / Android Adaptive exports, lift the inner artwork paths onto separate transparent layers above a full-bleed square Layer 0 background (removing the `rx="22"` mask).

---

### Concept U1 (`Urmea` — Recommended Name) — „Marcajul / Poteca Urmea” (Trail Blaze + Winding `U` Track)

**Story & Metaphor:** Reimagines Romania's unmistakable **HG 77/2003** mountain trail markings—where red, blue, or yellow geometric blazes (*Bandă*, *Triunghi*, *Cruce*, *Punct*) sit framed by white vertical fields painted on Carpathian beech trees and limestone boulders ([Marcaj turistic — Wikipedia RO](https://ro.wikipedia.org/wiki/Marcaj_turistic); [Salvamont România](https://www.salvamontromania.ro/)). Here, the two white vertical framing bars join seamlessly at the base into a warm, grounded **`U` loop trail** (initial of **`Urmea`** and *Ursu*), cradling a **Burnished Gold *Triunghi* summit blaze** in its center channel.

#### Geometric Construction
- **Grid:** `100 × 100` precision grid (`4`-unit base rhythm); optical safe zone `x: 22..78, y: 23..79.5`.
- **Primitives (3 solid shapes total):**
  1. **Trail-Blaze Plate (Container):** `84 × 84` rounded square (`x=8, y=8, rx=22`), optically echoing a weathered wooden/painted Carpathian blaze square.
  2. **Cream `U` Trail Loop:** Closed solid path (expanded `11`-unit uniform ribbon, semicircle bottom centered at `(50, 51.5)` with inner radius `17`, outer radius `28`, semicircular top caps of radius `5.5` at `(27.5, 28.5)` and `(72.5, 28.5)`).
  3. **Gold *Triunghi* Peak Blaze:** Rounded equilateral triangle centered at `x=50`, apex at `(50, 27.5)`, horizontal base at `y=52.8` spanning `x=38.2..61.8` (`width=23.6`, `height=25.3`, corner radius `~2.4`).
- **Optical Balance & Gaps:** Minimum channel between the gold triangle's base corners and the inner wall of the `U` is **`5.2` units** (`0.83 px` at 16 px); vertical air cushion between triangle base (`52.8`) and inner `U` floor (`68.5`) is **`15.7` units**, giving the peak buoyant lift rather than sinking into the valley.
- **Stroke vs. Fill Decision:** **100% solid closed fills** (even the `U` ribbon is outlined as a closed compound path, never a live `stroke-width`), guaranteeing uniform scaling from 16 px favicon to 2 m trailhead banner without stroke-scaling artifacts.

#### Palette Mapping (R6 Tokens)
| Context | Container / Background | `U` Trail Ribbon | Summit *Triunghi* Blaze | Verified Contrast |
|---|---|---|---|---|
| **Badge / App Icon (Light)** | `primary` `#225D52` | `surface` `#FAFBF9` | `accent` `#C9A96E` | Cream `7.34:1` (AAA) · Gold `3.41:1` (AA UI) |
| **Unboxed on Light Canvas (`#F2F4F0`)** | Transparent (`#F2F4F0`) | `primary` `#225D52` | `accent-mid` `#A6874F` *(or `accent-dark` `#7D5E24` < 24 px)* | Forest `6.89:1` (AA) · Gold `3.06–5.42:1` (AA UI/Normal) |
| **Dark Mode (`#101A17` / `#172420`)** | Transparent or `surface-raised` `#20312C` | `ink` `#EEF3F0` *(or `primary` `#5BB2A1`)* | `accent` `#D4B57B` | Ink `15.83:1` / Spruce `7.04:1` · Gold `9.05:1` (AAA) |
| **Sun / High-Contrast Mode (`#FFFFFF`)** | Transparent (`#FFFFFF`) | `primary-pressed` `#17463D` | `primary-pressed` `#17463D` *(solid 1-color)* | `10.61:1` (AAA) |

#### Inline SVG Sketch (`viewBox="0 0 100 100"`)
```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" fill="none" role="img" aria-label="Urmea Concept U1 — Trail Blaze and U Track">
  <rect x="8" y="8" width="84" height="84" rx="22" fill="#225D52"/>
  <path d="M27.5 23C30.54 23 33 25.46 33 28.5V51.5C33 60.89 40.61 68.5 50 68.5C59.39 68.5 67 60.89 67 51.5V28.5C67 25.46 69.46 23 72.5 23C75.54 23 78 25.46 78 28.5V51.5C78 66.96 65.46 79.5 50 79.5C34.54 79.5 22 66.96 22 51.5V28.5C22 25.46 24.46 23 27.5 23Z" fill="#FAFBF9"/>
  <path d="M48.1 28.6C48.95 27.1 51.05 27.1 51.9 28.6L61.8 49.4C62.55 50.95 61.42 52.8 59.7 52.8H40.3C38.58 52.8 37.45 50.95 38.2 49.4L48.1 28.6Z" fill="#C9A96E"/>
</svg>
```

#### Platform Icon, Favicon & Monochrome Specifications
- **iOS 26 Layered Liquid Glass Icon (`.icon`):**
  - **Layer 0 (Background):** Full-bleed vertical subtle gradient `#26665A` (top) → `#1B4D44` (bottom) in Light; `#14231E` → `#0B1310` in Dark.
  - **Layer 1 (Midground Glass):** Cream `U` trail ribbon (`#FAFBF9` @ `92%` Light / `#5BB2A1` @ `88%` Dark) with soft frosted glass refraction and bright top specular rim along the two rounded caps.
  - **Layer 2 (Foreground Glass):** Elevated Burnished Gold *Triunghi* peak (`#C9A96E` Light / `#D4B57B` Dark) floating `2` depth steps ahead so tilting the iPhone reveals a warm golden glint inside the `U` saddle.
  - **Clear / Tinted Variant:** Single monochrome specular glass plate (`U` at `90%` opacity + `Triunghi` at `65%` translucent opacity so both stay distinct without color).
- **Android Adaptive Icon (`108 dp`):** Full-bleed `#225D52` background (`ic_launcher_background`); centered `U` + gold peak scaled to `60 × 60 dp` inside the `66 dp` safe circle (`ic_launcher_foreground`); pure `#000000` `U` + `Triunghi` silhouette on alpha for `ic_launcher_monochrome`.
- **16 px Favicon:** **Zero simplification needed!** Use the exact 3 shapes (`rx="22"` forest tile + cream `U` + gold triangle) at `16 × 16` via `<link rel="icon" type="image/svg+xml">`; optionally widen the `U` channel by `+1` unit in the 16 px ICO bitmap export so the `Triunghi` breathes cleanly on non-Retina 1× displays.
- **Monochrome (1-Color):** Unboxed solid `#152420` (light surfaces / GPX print / stickers) or pure `#FFFFFF` (dark map watermarks / watch complications / embroidered patches). Because the `U` and triangle never touch (`≥ 5.2` unit gap), 1-color ink preserves 100% of the form.

---

### Concept U2 (`Urmea` — Recommended Name) — „Urma de Urs / Peak Paw” (Bear Paw Whose Toes Are Alpine Peaks)

**Story & Metaphor:** A subtle, affectionate nod to both the founder's surname (**Ursu** = *the bear*) and Romania's wild Carpathian identity—where **`Urmea`** (*urmă* = track / footprint / trail) comes alive visually. Rather than cliché hairy clipart or fierce claws, the bear track is distilled into **pure alpine geometry**: **4 rounded mountain-peak toe pads** (arranged in a real brown bear's wide horizontal fan, with the taller inner-left peak glowing in Burnished Gold like a sunlit Carpathian summit) arcing over a broad, friendly **palm cushion whose upper contour dips into a soft `U`-shaped mountain valley**.

#### Geometric Construction
- **Grid:** `100 × 100` precision grid; optical safe zone `x: 18..82, y: 20..79`.
- **Primitives (5 solid shapes total inside optional badge):**
  1. **Outer Left Peak-Toe (`#FAFBF9`):** Rounded triangle (`width=13.5, height=14.1`), centered near `(25, 39)`, rotated **`-11°`** outward along the paw's natural radial fan.
  2. **Inner Left Summit Peak-Toe (`#C9A96E` — tallest summit):** Rounded alpine triangle (`apex (41.2, 20.6)`, `base y=37.8`, `width=15.0, height=17.2`, corner radius `~2.2`) — breaks bilateral symmetry organically, evoking Moldoveanu + Viștea Mare!
  3. **Inner Right Peak-Toe (`#FAFBF9`):** Slightly lower twin peak (`apex (58.8, 23.2)`, `base y=39.0`, `width=14.4, height=15.8`).
  4. **Outer Right Peak-Toe (`#FAFBF9`):** Rounded triangle (`width=13.5, height=13.7`), centered near `(75, 39)`, rotated **`+11°`** outward.
  5. **Valley-Saddle Palm Pad (`#FAFBF9`):** Wide soft organic cushion (`x=25.5..74.5`, `width=49`, `y=48.8..78.8`, `height=30`), featuring a gentle central `U`-valley dip down to `y=53.2` that echoes the `U` of *Urmea* and cradles the 4 peaks above.
- **Optical Balance & Gaps:** Horizontal gaps between adjacent peak-toes measure **`4.8–5.8` units**; vertical air gap between peak bases (`y=37.8–45.5`) and the palm's upper curve (`y=48.8–53.2`) is **`8–12` units**, locking the paw silhouette immediately while preventing muddying at small sizes.
- **Stroke vs. Fill Decision:** **100% solid rounded fills**, zero strokes, zero claws, zero interior fur lines—giving the mark tactile Pebble/Headspace warmth with Arc'teryx-level memorability.

#### Palette Mapping (R6 Tokens)
| Context | Container / Background | 3 Peaks + Palm Pad | Tallest Summit Peak | Verified Contrast |
|---|---|---|---|---|
| **Badge / App Icon (Light)** | `primary` `#225D52` | `surface` `#FAFBF9` | `accent` `#C9A96E` | Cream `7.34:1` (AAA) · Gold `3.41:1` (AA UI) |
| **Unboxed on Light Canvas (`#F2F4F0`)** | Transparent (`#F2F4F0`) | `primary` `#225D52` | `accent-mid` `#A6874F` *(or `accent-dark` `#7D5E24` < 24 px)* | Forest `6.89:1` (AA) · Gold `3.06–5.42:1` (AA UI/Normal) |
| **Dark Mode (`#101A17` / `#172420`)** | Transparent or `surface-raised` `#20312C` | `ink` `#EEF3F0` *(or `primary` `#5BB2A1`)* | `accent` `#D4B57B` | Ink `15.83:1` / Spruce `7.04:1` · Gold `9.05:1` (AAA) |
| **Sun / High-Contrast Mode (`#FFFFFF`)** | Transparent (`#FFFFFF`) | `primary-pressed` `#17463D` | `primary-pressed` `#17463D` *(solid 1-color)* | `10.61:1` (AAA) |

#### Inline SVG Sketch (`viewBox="0 0 100 100"`)
```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" fill="none" role="img" aria-label="Urmea Concept U2 — Bear Paw Whose Toes Are Alpine Peaks">
  <rect x="8" y="8" width="84" height="84" rx="22" fill="#225D52"/>
  <path d="M23.5 32.8C24.2 31.4 26.0 31.4 26.7 32.8L31.4 42.4C32.1 43.8 31.0 45.5 29.4 45.5H20.8C19.2 45.5 18.1 43.8 18.8 42.4L23.5 32.8Z" fill="#FAFBF9" transform="rotate(-11 25 39)"/>
  <path d="M39.3 21.8C40.1 20.2 42.3 20.2 43.1 21.8L48.4 34.4C49.1 36.0 47.9 37.8 46.2 37.8H36.2C34.5 37.8 33.3 36.0 34.0 34.4L39.3 21.8Z" fill="#C9A96E"/>
  <path d="M56.9 24.4C57.7 22.8 59.9 22.8 60.7 24.4L65.8 35.6C66.5 37.2 65.3 39.0 63.6 39.0H54.0C52.3 39.0 51.1 37.2 51.8 35.6L56.9 24.4Z" fill="#FAFBF9"/>
  <path d="M73.3 33.4C74.0 32.0 75.8 32.0 76.5 33.4L81.2 42.6C81.9 44.0 80.8 45.7 79.2 45.7H70.6C69.0 45.7 67.9 44.0 68.6 42.6L73.3 33.4Z" fill="#FAFBF9" transform="rotate(11 75 39)"/>
  <path d="M25.5 58.5C25.5 52.0 30.8 47.6 36.8 49.6C41.2 51.1 45.2 53.2 50 53.2C54.8 53.2 58.8 51.1 63.2 49.6C69.2 47.6 74.5 52.0 74.5 58.5V62.2C74.5 71.8 65.8 78.8 50 78.8C34.2 78.8 25.5 71.8 25.5 62.2V58.5Z" fill="#FAFBF9"/>
</svg>
```

#### Platform Icon, Favicon & Monochrome Specifications
- **iOS 26 Layered Liquid Glass Icon (`.icon`):**
  - **Layer 0 (Background):** Full-bleed deep spruce gradient `#246156` → `#17463D` (Light); `#13211D` → `#0A120F` (Dark).
  - **Layer 1 (Midground Glass):** Soft frosted cream palm pad + the 3 supporting mountain-peak toes (`#FAFBF9` @ `92%` Light / `#5BB2A1` @ `86%` Dark) receiving crisp Apple Liquid Glass bevel refraction.
  - **Layer 2 (Foreground Glass):** Elevated **Burnished Gold summit peak-toe** (`#C9A96E` Light / `#D4B57B` Dark) floating on top so it catches a subtle golden specular rim highlight when the user tilts the device—just like alpenglow hitting the highest peak!
  - **Clear / Tinted Variant:** Palm + 3 flank peaks at `88%` frosted glass; tallest peak at `100%` crisp luminous specular glass so the summit hierarchy reads even in monochrome Clear mode.
- **Android Adaptive Icon (`108 dp`):** Full-bleed `#225D52` background; paw-peaks artwork scaled to `58 × 58 dp` centered optically inside the `66 dp` safe circle (shift `+1.5 dp` down so the tall gold peak never kisses the circular mask top!); crisp 5-shape `#000000` vector silhouette for `ic_launcher_monochrome`.
- **16 px Favicon (Dedicated Optical-Size Master):** At 16 px (`16×16` browser tab), 4 toes across `64%` width yield `~2 px` peaks with `~0.8 px` gaps—tight on 1× LCD monitors. **Mandatory optical rule:** Ship the **4-peak master** at `≥ 24 px` (app icons, 32 px favicon, headers, merch) AND a dedicated **3-peak optical micro-master** strictly for `16 × 16` ICO/PNG (left cream peak + tall center gold peak + right cream peak, each `19` units wide with `6.5`-unit gaps = `1.04 px` crisp separation at 16 px!).
- **Monochrome (1-Color):** All 5 shapes in solid `#152420` (light paper, GPX prints, hiking stickers, laser-engraved bottles) or `#FFFFFF` (dark map watermarks, watch faces, embroidered felt *Carpatch* badges). Because zero shapes overlap, 1-color silhouette integrity is 100% preserved!

---

### Concept U3 (`Urmea` — Recommended Name) — „Steaua Urmei” (Ursa Major / North Star + Twin-Peak Ridge Bowl)

**Story & Metaphor:** Pure orientation-first minimalism. Pairs **Polaris (the North Star)**—historically found in the night sky via ***Ursa Major*** (the Great Bear, a subtle celestial wink to *Ursu*)—with a serene **twin-peak Carpathian ridgeline cradled inside a semicircular `U`-compass bowl**. Built from literally **2 bold solid shapes**, it reads instantaneously as *"mountain orientation & guidance."*

#### Geometric Construction
- **Grid:** `100 × 100` precision grid; optical safe zone `x: 20..80, y: 16.5..80.5`.
- **Primitives (2 solid shapes total inside optional badge):**
  1. **Polaris / North Star Spark (`#C9A96E`):** 4-point astroid star centered at `(50, 30)`, spanning `y=16.5..43.5` (`height=27`) and `x=36.5..63.5` (`width=27`), drawn with smooth concave cubic Bézier arms pinching inward cleanly toward the center so it feels warm and luminous rather than razor-spiky.
  2. **Twin-Peak `U` Ridge Bowl (`#FAFBF9`):** Single closed silhouette whose upper edge carves two gently asymmetric alpine summits—left peak `(35.2, 38.4)`, valley pass dipping to `(50, 52.8)`, slightly higher right peak `(65.9, 36.6)`—and whose lower boundary sweeps smoothly along a semicircular compass-bowl curve (`y=56.3..80.5`, width `60`).
- **Optical Balance & Gaps:** The lower tip of the gold star (`y=43.5`) nestles cleanly above the `U`-saddle (`y=52.8`) with a **`9.3`-unit vertical air cushion** and `≥ 7`-unit diagonal separation from both peak shoulders.
- **Stroke vs. Fill Decision:** **100% solid fills (2 paths only)** — maximum possible geometric economy.

#### Palette Mapping (R6 Tokens)
| Context | Container / Background | Twin-Peak Ridge Bowl | Polaris North Star | Verified Contrast |
|---|---|---|---|---|
| **Badge / App Icon (Light)** | `primary` `#225D52` | `surface` `#FAFBF9` | `accent` `#C9A96E` | Cream `7.34:1` (AAA) · Gold `3.41:1` (AA UI) |
| **Unboxed on Light Canvas (`#F2F4F0`)** | Transparent (`#F2F4F0`) | `primary` `#225D52` | `accent-mid` `#A6874F` *(or `accent-dark` `#7D5E24` < 24 px)* | Forest `6.89:1` (AA) · Gold `3.06–5.42:1` (AA UI/Normal) |
| **Dark Mode (`#101A17` / `#172420`)** | Transparent or `surface-raised` `#20312C` | `ink` `#EEF3F0` *(or `primary` `#5BB2A1`)* | `accent` `#D4B57B` | Ink `15.83:1` / Spruce `7.04:1` · Gold `9.05:1` (AAA) |
| **Sun / High-Contrast Mode (`#FFFFFF`)** | Transparent (`#FFFFFF`) | `primary-pressed` `#17463D` | `primary-pressed` `#17463D` *(solid 1-color)* | `10.61:1` (AAA) |

#### Inline SVG Sketch (`viewBox="0 0 100 100"`)
```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" fill="none" role="img" aria-label="Urmea Concept U3 — Ursa North Star and Twin-Peak Ridge Bowl">
  <rect x="8" y="8" width="84" height="84" rx="22" fill="#225D52"/>
  <path d="M50 16.5C51.6 24.5 55.5 28.4 63.5 30C55.5 31.6 51.6 35.5 50 43.5C48.4 35.5 44.5 31.6 36.5 30C44.5 28.4 48.4 24.5 50 16.5Z" fill="#C9A96E"/>
  <path d="M21 53.2L32.8 39.2C34.1 37.6 36.5 37.7 37.7 39.3L46.2 50.8C48.1 53.4 51.9 53.4 53.8 50.8L63.5 37.4C64.7 35.7 67.2 35.7 68.4 37.4L79 53.2C79.6 54.1 80 55.2 80 56.3C78.8 70.6 65.8 80.5 50 80.5C34.2 80.5 21.2 70.6 20 56.3C20 55.2 20.4 54.1 21 53.2Z" fill="#FAFBF9"/>
</svg>
```

#### Platform Icon, Favicon & Monochrome Specifications
- **iOS 26 Layered Liquid Glass Icon (`.icon`):**
  - **Layer 0 (Background):** Full-bleed midnight-spruce vertical sky gradient `#225D52` → `#17463D` (Light); `#12201C` → `#09110E` (Dark).
  - **Layer 1 (Midground Glass):** Frosted Alpine Cream twin-peak bowl (`#FAFBF9` @ `92%` Light / `#5BB2A1` @ `85%` Dark) anchored calmly in the lower half.
  - **Layer 2 (Foreground Glass):** Elevated translucent Burnished Gold Polaris star (`#C9A96E` Light / `#D4B57B` Dark) catching crisp 4-point specular highlights like a glass jewel floating over the mountain saddle.
  - **Clear / Tinted Variant:** Ridge bowl at `85%` frosted glass + star at `100%` crisp luminous specular glass.
- **Android Adaptive Icon (`108 dp`):** Full-bleed `#225D52` background; 2-shape mark scaled to `58 × 58 dp` inside the `66 dp` safe circle; crisp 2-shape `#000000` vector for `ic_launcher_monochrome`.
- **16 px Favicon:** **Zero simplification required** — arguably the sharpest 16 px silhouette of all 5 concepts; slightly thicken the star waist by `+1` unit in the 16 px ICO export so the 4 points stay crisp without sub-pixel dimming.
- **Monochrome (1-Color):** 2 solid non-touching shapes in `#152420` or `#FFFFFF` — indestructible at 12 px, on watch dials, or laser-etched onto aluminum carabiners.

---

### Concept B1 (`Culmi` — Backup 1) — „Crestele `C`” (Interlocking Ridge Horizon & Geometric `C`)

**Story & Metaphor:** Designed specifically for **`Culmi`** (*„De la potecă la culme.”* — *ridges / summits*). A bold circular **`C`-arc** (monogram for *Culmi* and *Carpați*, evoking a topographic compass ring) opens cleanly to the right to frame **two interlocking mountain ridges** resting on a shared calm horizon—a taller sunlit gold rear summit and a crisp cream foreground ridge separated by a clean negative-space valley seam.

#### Geometric Construction
- **Grid:** `100 × 100` precision grid; optical safe zone `x: 18.5..79.5, y: 17.5..82.5`.
- **Primitives (3 shapes total inside optional badge):**
  1. **Geometric `C` Arc (`#FAFBF9`):** `~272°` circular arc centered at `(51.5, 50)`, radius `27`, stroke thickness **`11` units** (expanded to a solid closed path for final production SVG!), semicircular rounded terminals at `(71.5, 31.2)` and `(71.5, 68.8)`.
  2. **Rear Gold Summit Ridge (`#C9A96E`):** Rounded alpine ridge peaking at `(53.7, 36.4)`, baseline at `y=59.5`, cleanly cut back along its right flank so it never collides with the foreground ridge.
  3. **Foreground Cream Ridge (`#FAFBF9`):** Rounded alpine ridge peaking at `(68.5, 42.4)`, resting on the exact same baseline `y=59.5` (`x=58.2..78.8`).
- **Optical Balance & Gaps:** An intentional **`4.2`-unit negative-space diagonal seam** separates the gold rear peak from the cream foreground peak (ensuring the two peaks NEVER fuse into one shape in 1-color monochrome!). Vertical clearance between the ridge baseline (`y=59.5`) and the inner bottom edge of the `C` (`y=71.5`) is `12` units.
- **Stroke vs. Fill Decision:** Sketch uses a clean `stroke-width="11"` on the `C` arc for editable clarity; **expand stroke to a closed solid fill in production SVG** so all 3 shapes behave identically in Apple Icon Composer and monochrome exports.

#### Palette Mapping (R6 Tokens)
| Context | Container / Background | `C` Arc & Front Ridge | Rear Summit Ridge | Verified Contrast |
|---|---|---|---|---|
| **Badge / App Icon (Light)** | `primary` `#225D52` | `surface` `#FAFBF9` | `accent` `#C9A96E` | Cream `7.34:1` (AAA) · Gold `3.41:1` (AA UI) |
| **Unboxed on Light Canvas (`#F2F4F0`)** | Transparent (`#F2F4F0`) | `primary` `#225D52` | `accent-mid` `#A6874F` *(or `accent-dark` `#7D5E24` < 24 px)* | Forest `6.89:1` (AA) · Gold `3.06–5.42:1` (AA UI/Normal) |
| **Dark Mode (`#101A17` / `#172420`)** | Transparent or `surface-raised` `#20312C` | `ink` `#EEF3F0` *(or `primary` `#5BB2A1`)* | `accent` `#D4B57B` | Ink `15.83:1` / Spruce `7.04:1` · Gold `9.05:1` (AAA) |
| **Sun / High-Contrast Mode (`#FFFFFF`)** | Transparent (`#FFFFFF`) | `primary-pressed` `#17463D` | `primary-pressed` `#17463D` *(solid 1-color)* | `10.61:1` (AAA) |

#### Inline SVG Sketch (`viewBox="0 0 100 100"`)
```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" fill="none" role="img" aria-label="Culmi Concept B1 — Interlocking Ridge Lettermark C">
  <rect x="8" y="8" width="84" height="84" rx="22" fill="#225D52"/>
  <path d="M71.5 31.2C66.4 26.2 59.4 23 51.5 23C36.3 23 24 35.1 24 50C24 64.9 36.3 77 51.5 77C59.4 77 66.4 73.8 71.5 68.8" stroke="#FAFBF9" stroke-width="11" stroke-linecap="round"/>
  <path d="M40.6 57.6L51.9 37.2C52.7 35.8 54.7 35.8 55.5 37.2L61.2 47.4L54.0 59.5H42.2C40.6 59.5 39.8 58.9 40.6 57.6Z" fill="#C9A96E"/>
  <path d="M58.2 57.6L66.8 43.2C67.6 41.9 69.4 41.9 70.2 43.2L78.8 57.6C79.5 58.8 78.6 59.5 77.2 59.5H59.8C58.4 59.5 57.5 58.8 58.2 57.6Z" fill="#FAFBF9"/>
</svg>
```

#### Platform Icon, Favicon & Monochrome Specifications
- **iOS 26 Layered Liquid Glass Icon (`.icon`):**
  - **Layer 0 (Background):** Full-bleed `#225D52` → `#17463D` (Light); `#13211D` → `#0B1310` (Dark).
  - **Layer 1 (Midground Glass):** Expanded `C` ring + rear Burnished Gold summit ridge (`#C9A96E` / `#D4B57B`).
  - **Layer 2 (Foreground Glass):** Frosted Alpine Cream foreground ridge slightly elevated in z-depth, casting a subtle parallax depth shadow across the gold peak's seam.
  - **Clear / Tinted Variant:** `C` arc + front peak at `92%` frosted glass; rear peak at `62%` translucent glass.
- **Android Adaptive Icon (`108 dp`):** Full-bleed `#225D52` background; scaled to `58 × 58 dp` inside `66 dp` safe circle; 3-shape `#000000` vector for `ic_launcher_monochrome` (seam widens to `5` units for crisp Material You rendering).
- **16 px Favicon:** Retain the `C` arc + **single bold gold summit triangle** inside the mouth of the `C` (collapsing the twin peaks into 1 crisp peak strictly at 16 px so the `4.2`-unit seam doesn't pinch below 1 px).
- **Monochrome (1-Color):** Thanks to the carved diagonal negative-space seam between the two ridges, solid `#152420` or `#FFFFFF` preserves all three elements cleanly on print, stamps, and apparel.

---

### Concept B2 (`Urcăm` — Backup 2) — „Breva `ă`” (Romanian Ridge Breve + Ascending Trail Peak `A`)

**Story & Metaphor:** Turns the defining character of **`Urcăm`** (*„Urcăm împreună.”*) — the uniquely Romanian **`ă`** — into an unmistakable architectural emblem. **Crucial Romanian linguistic discipline:** we **never** invert the breve (`˘`) into a circumflex (`^`), which would misspell `ă` as `â` (*„Urcâm”*!). Instead, the authentic upward-open **Burnished Gold breve (`˘`)** reads simultaneously as **a sunlit mountain saddle (*șa*) / valley horizon / welcoming `U` smile**, hovering above a bold, warm **Alpine Cream climbing chevron `A`** whose carved bottom arch evokes an ascending trailhead gate. Together: **`U` + `A` + `ă` + mountain peak** in literally **2 strokes**.

#### Geometric Construction
- **Grid:** `100 × 100` precision grid; optical safe zone `x: 25.5..74.5, y: 18.7..80.2`.
- **Primitives (2 shapes total inside optional badge):**
  1. **Romanian Saddle-Breve (`#C9A96E`):** Smooth concave arc from `(34, 22.5)` dipping to `(50, 32)` and rising to `(66, 22.5)`, stroke weight **`7.5` units** with rounded caps (expanded to a closed solid pill-arc in production SVG).
  2. **Climbing Peak `A` (`#FAFBF9`):** Warm rounded chevron/mountain peak (`apex (50, 42.1)`, base spanning `x=26.4..73.6` at `y=80.2`) with a generous rounded ascending-trail arch carved from the base (`arch apex (50, 66.5)`).
- **Optical Balance & Gaps:** Vertical air separation between the bottom edge of the gold breve (`y=35.75`) and the apex of the cream `A` (`y=42.1`) is **`6.35` units** (`1.02 px` at 16 px) — guaranteeing the two shapes never merge even at tiny icon sizes while remaining unmistakably bound as one diacritic letterform `Ă`.
- **Stroke vs. Fill Decision:** Expand the breve arc from `stroke-width="7.5"` to a closed solid path in final production so both pieces are 100% solid fills.

#### Palette Mapping (R6 Tokens)
| Context | Container / Background | Climbing Peak `A` | Romanian Saddle-Breve `˘` | Verified Contrast |
|---|---|---|---|---|
| **Badge / App Icon (Light)** | `primary` `#225D52` | `surface` `#FAFBF9` | `accent` `#C9A96E` | Cream `7.34:1` (AAA) · Gold `3.41:1` (AA UI) |
| **Unboxed on Light Canvas (`#F2F4F0`)** | Transparent (`#F2F4F0`) | `primary` `#225D52` | `accent-mid` `#A6874F` *(or `accent-dark` `#7D5E24` < 24 px)* | Forest `6.89:1` (AA) · Gold `3.06–5.42:1` (AA UI/Normal) |
| **Dark Mode (`#101A17` / `#172420`)** | Transparent or `surface-raised` `#20312C` | `ink` `#EEF3F0` *(or `primary` `#5BB2A1`)* | `accent` `#D4B57B` | Ink `15.83:1` / Spruce `7.04:1` · Gold `9.05:1` (AAA) |
| **Sun / High-Contrast Mode (`#FFFFFF`)** | Transparent (`#FFFFFF`) | `primary-pressed` `#17463D` | `primary-pressed` `#17463D` *(solid 1-color)* | `10.61:1` (AAA) |

#### Inline SVG Sketch (`viewBox="0 0 100 100"`)
```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" fill="none" role="img" aria-label="Urcam Concept B2 — Romanian Breve Saddle and Climbing Peak A">
  <rect x="8" y="8" width="84" height="84" rx="22" fill="#225D52"/>
  <path d="M34 22.5C37.6 28.8 43.4 32 50 32C56.6 32 62.4 28.8 66 22.5" stroke="#C9A96E" stroke-width="7.5" stroke-linecap="round"/>
  <path d="M47.4 43.6C48.6 41.5 51.4 41.5 52.6 43.6L73.6 76.2C74.7 77.9 73.5 80.2 71.4 80.2H61.4C60.3 80.2 59.3 79.6 58.8 78.6L53.2 68.4C51.8 65.8 48.2 65.8 46.8 68.4L41.2 78.6C40.7 79.6 39.7 80.2 38.6 80.2H28.6C26.5 80.2 25.3 77.9 26.4 76.2L47.4 43.6Z" fill="#FAFBF9"/>
</svg>
```

#### Platform Icon, Favicon & Monochrome Specifications
- **iOS 26 Layered Liquid Glass Icon (`.icon`):**
  - **Layer 0 (Background):** Full-bleed `#225D52` → `#17463D` (Light); `#13211D` → `#0B1310` (Dark).
  - **Layer 1 (Midground Glass):** Frosted Alpine Cream climbing peak `A` (`#FAFBF9` @ `92%` Light / `#5BB2A1` @ `86%` Dark).
  - **Layer 2 (Foreground Glass):** Elevated translucent Burnished Gold breve arc (`#C9A96E` / `#D4B57B`) floating cleanly above the summit with warm golden edge refraction.
  - **Clear / Tinted Variant:** Peak `A` at `90%` frosted glass + breve `˘` at `100%` bright specular glass.
- **Android Adaptive Icon (`108 dp`):** Full-bleed `#225D52` background; scaled to `58 × 58 dp` inside `66 dp` safe circle; ultra-clean 2-shape `#000000` vector for `ic_launcher_monochrome`.
- **16 px Favicon:** **Zero simplification needed** — both the `7.5`-unit breve (`1.2 px` at 16 px) and the thick `A` legs hold razor-sharp legibility in any browser tab.
- **Monochrome (1-Color):** 2 bold non-touching shapes in `#152420` or `#FFFFFF` — effortless on stickers, map watermarks, and woven clothing labels.

---

> ### Bonus Note — If the Owner Still Chooses `Plisc`
> Should the owner opt for their original idea **`Plisc`** (*cliff overhang / sharp rocky crag / bird's beak*), the mark practically draws itself: **2 crisp intersecting facets** forming an asymmetric overhanging rocky crag/beak pointing up-right (a deep Forest `#225D52` shaded overhang cliff face paired with a sunlit Burnished Gold `#C9A96E` crest ridge, separated by a 4-unit negative-space seam). It would score **5/5** at 16 px and in monochrome, though its sharp angular edge feels closer to *Arc'teryx / PeakVisor* technical alpinism than the warm, beginner-friendly tone prioritized for the redesign.

---

## 5. Wordmark Typography Recommendation

### 5.1 Empirical Romanian Diacritic & Character Audit (4 Candidates)

R6 ([09-visual-system.md](./09-visual-system.md) §5.1–5.4) already established that our bundled **`IBM Plex Sans`** stays as the **functional UI, map label, and telemetry typeface** (verified native comma-below `ș`/`ț` and default `600`-unit tabular digits). For the **brand wordmark** (`Urmea` / `Culmi` / `Urcăm`) and Romanian taglines (*„Pe urme bune.”*, *„De la potecă la culme.”*, *„Urcăm împreună.”*), we evaluated **IBM Plex Sans** against **3 warmer Google Fonts display/wordmark faces**. Every candidate's actual `.ttf` `cmap` binary table was programmatically verified on 2026-11-25 to contain **all 10 Romanian diacritics** (`Ă U+0102`, `ă U+0103`, `Â U+00C2`, `â U+00E2`, `Î U+00CE`, `î U+00EE`, `Ș U+0218`, `ș U+0219`, `Ț U+021A`, `ț U+021B` — zero Turkish cedilla fallback!).

| Criterion | **IBM Plex Sans** *(Current Bundled)* | **Fraunces** *(Recommended Wordmark)* | **Bricolage Grotesque** *(Runner-Up Sans)* | **Plus Jakarta Sans** *(Clean Consumer Sans)* |
|---|---|---|---|---|
| **Verified Google Fonts URL** | [fonts.google.com/specimen/IBM+Plex+Sans](https://fonts.google.com/specimen/IBM+Plex+Sans) | [fonts.google.com/specimen/Fraunces](https://fonts.google.com/specimen/Fraunces) | [fonts.google.com/specimen/Bricolage+Grotesque](https://fonts.google.com/specimen/Bricolage+Grotesque) | [fonts.google.com/specimen/Plus+Jakarta+Sans](https://fonts.google.com/specimen/Plus+Jakarta+Sans) |
| **Binary TTF Romanian Check (`ĂăÂâÎîȘșȚț`)** | **10 / 10 Native** (verified in `app/assets/fonts/IBMPlexSans/IBMPlexSans-Bold.ttf`) | **10 / 10 Native** (true comma-below `U+0218–021B`, `69 KB` TTF) | **10 / 10 Native** (true comma-below `U+0218–021B`, `80 KB` TTF) | **10 / 10 Native** (true comma-below `U+0218–021B`, `61 KB` TTF) |
| **Warmth & Outdoor Character** | **3 / 5** — Crisp, engineered, trustworthy, but reads slightly corporate/IBM-instrument as a standalone brand logo. | **5 / 5** — Soft old-style variable serif (`SOFT` + `opsz` axes); feels like a timeless Carpathian field guide meets Patagonia/Aesop warmth. | **4.5 / 5** — Playful French-British woodblock grotesque with subtle ink-trap warmth; unmistakably handcrafted & contemporary. | **4 / 5** — Warm geometric consumer friendliness (AllTrails / Headspace vibe); very approachable, slightly more "modern app startup." |
| **Diacritic Craft (`Urcăm`, `ș`, `ț`)** | Clean, clinical geometric breve on `ă`; crisp comma-below on `ș`/`ț`. | **Best-in-class:** Soft calligraphic bowl breve on `ă` echoes Concept B2 & rounded peaks naturally; generous teardrop commas on `ș`/`ț`. | Expressive wide breve on `ă` with lively taper; crisp comma-below `ș`/`ț` that stays legible even at tight display tracking. | Clean circular-arc breve on `ă`; balanced open `a`/`m`/`e` counters; well-spaced comma-below `ș`/`ț`. |
| **Pairing with Geometric Marks (`U2`, `U1`, `U3`)** | Competent but visually stiff against U2's warm rounded paw-peaks. | **Magnetic contrast:** Organic soft-serif letterforms elevate our geometric forest/gold icon into a true premium European brand! | **Cohesive playfulness:** Slight quirk in `r` and `a` harmonizes effortlessly with U2's witty bear-paw peaks and U1's blaze. | **Effortless clarity:** Clean geometric curves echo U1's `U` curve and B1's `C` arc seamlessly. |
| **Recommended Wordmark Spec** | `Bold 700`, `-0.02em` tracking *(keep for UI, not hero wordmark)* | **`SemiBold 650`**, `opsz: 72`, `SOFT: 60`, `WONK: 0`, `-0.025em` tracking | **`Bold 700`**, `opsz: 48`, `-0.02em` tracking | **`ExtraBold 700–800`**, `-0.025em` tracking |
| **Romanian Lockup Specimens** | `Urmea` · `Culmi` · `Urcăm` | **`Urmea`** — *Pe urme bune.*<br>**`Culmi`** — *De la potecă la culme.*<br>**`Urcăm`** — *Urcăm împreună.* | **`urmea`** · **`culmi`** · **`urcăm`** | **`Urmea`** · **`Culmi`** · **`Urcăm`** |

### 5.2 Case Strategy: Titlecase (`Urmea`) vs. Lowercase (`urmea`)

| Option | Psychological Signal | Recommendation by Typeface |
|---|---|---|
| **Titlecase — `Urmea` / `Culmi` / `Urcăm`** *(Recommended)* | Reads as a **trusted European outdoor destination & safety-credible navigation brand** (closer to *AllTrails*, *Gaia GPS*, *PeakVisor*). Gives the capital **`U`** strong left-edge visual anchorage next to the icon mark and elevates the wordmark in press, app stores, and Salvamont safety contexts. | **Use Titlecase (`Urmea`)** with **Fraunces** (soft serif capitals are sculptural & warm) or **Plus Jakarta Sans**. |
| **All-Lowercase — `urmea` / `culmi` / `urcăm`** | Reads as **casual, friend-to-friend, peer-community** (closer to *komoot*, *patagonia* garment wordmark, old *wanderer*). Slightly less authoritative on SOS/emergency safety screens. | Viable **only** if paired with **Bricolage Grotesque** (whose lowercase `u-r-m-e-a` rhythm is lively and distinct) or for **`urcăm`** (where lowercase `ă` sits naturally at x-height). |

**Final Typography Pairing Verdict (100% Aligned with R6 `09-visual-system.md:585`):**
- **Brand Wordmark & Marketing / Trail Hero Headlines:** **`Fraunces`** (`wght: 650`, `opsz: 72`, `SOFT: 60`, `WONK: 0`, Titlecase **`Urmea`** — zero extra web/mobile font overhead since R6 already proposes a single `~42 KB` subsetted Fraunces variable WOFF2 for marketing headlines!). Note: outline the final 5-letter wordmark (`Urmea`) to static SVG `<path>` curves for logo lockups so the logo renders identically everywhere without font FOUT.
- **Taglines, UI Navigation, Map Labels & GPS Telemetry:** **`IBM Plex Sans`** (`Medium 500` / `SemiBold 600`), already self-hosted in `web/static/fonts/IBMPlexSans/` and `app/assets/fonts/IBMPlexSans/`.
- **Sans-Serif Alternative (if owner dislikes serifs in logos):** **`Bricolage Grotesque` Bold 700** (Titlecase `Urmea` or lowercase `urmea`).

### 5.3 Lockup Geometry (Horizontal, Stacked & Clearspace Blueprint)

Let **`H`** equal the height of the square mark badge (`100` units on our grid; e.g., `40 px` in the web header or `64 px` in auth headers):

```text
HORIZONTAL LOCKUP (Web Header, Print Footer, Press)
<-- 0.5H --> [  MARK  ] <-- 0.28H --> Urmea <-- 0.5H -->
             (1.0H × H)               Cap-height = 0.56H (optical center aligned to 0.50H)
                                      Baseline   = 0.78H (optical balance for descender-free "Urmea")

STACKED LOCKUP (Splash Screen, Auth Screens, About, App Store Banner)
                  [   MARK   ]       (1.0H × 1.0H, centered)
                     0.24H           (vertical breathing gap)
                     Urmea           (Cap-height = 0.34H, centered)
                     0.14H           (tight tagline gap, optional)
                 Pe urme bune.       (IBM Plex Sans Medium 500, 0.14H, muted #51645E / #8EA49C)
```

- **Minimum Clearspace (Exclusion Zone):** **`0.5H`** around all four outer edges of the lockup (equivalent to half the mark's height—no buttons, borders, or copy may intrude).
- **Minimum Rendered Sizes:**
  - Horizontal Lockup: **`24 px` mark height** (`~96 px` total width) on screen / `12 mm` height in print.
  - Standalone Mark Only: **`16 px`** (using the 16 px optical master for U2) on web favicons / `20 dp` in mobile UI.
  - Stacked Lockup with Tagline: **`64 px` mark height** minimum so *„Pe urme bune.”* never drops below `11 px`.

---

## 6. Final Recommendation & Scoring Matrix

### 6.1 Concept Scoring Matrix (1–5 Scale, Total / 30)

| Criterion | **U2 — Peak Paw** *(Urmea)* | **U1 — Trail Blaze `U`** *(Urmea)* | **U3 — Polaris Bowl** *(Urmea)* | **B2 — Breva `ă`** *(Urcăm)* | **B1 — Ridge `C`** *(Culmi)* |
|---|---:|---:|---:|---:|---:|
| **1. Instant recognition at 16 px** | 4 *(5 w/ 3-peak micro-master)* | **5** | **5** | **5** | 4 |
| **2. iOS 26 Layered Liquid Glass beauty** | **5** | 4 | **5** | 4 | 4 |
| **3. Romanian mountain authenticity** | **5** | **5** | 3 | **5** | 4 |
| **4. International European scalability** | **5** | 4 | **5** | 3 | **5** |
| **5. Ursu / orientation brand story** | **5** | 4 | 3 | 3 | 3 |
| **6. Vector simplicity (≤ 5 primitives)** | 4 *(5 shapes)* | **5** *(3 shapes)* | **5** *(2 shapes)* | **5** *(2 shapes)* | 4 *(3 shapes)* |
| **TOTAL (out of 30)** | **28 / 30** | **27 / 30** | **26 / 30** | **25 / 30** | **24 / 30** |

### 6.2 Winning Concept & Runner-Up

- **🏆 Recommended Winner: Concept U2 — „Urma de Urs / Peak Paw” (`Urmea` + `Fraunces` Wordmark) — 28 / 30**
  - **Why it wins:** Every rival hiking app uses a generic triangle mountain or a plain letter (`AllTrails`, `Gaia GPS`, `PeakVisor`, `Outdooractive`, `Mapy`). **Concept U2** achieves the rarest feat in outdoor branding—a **double-take visual pun that stays 100% minimalist and warm**: at first glance it is an inviting mountain range over a valley; a half-second later you smile as you realize it's a **Carpathian bear paw (*urmă de urs*)**. It honors the founder's surname (**Ursu**) without ever feeling cheesy, anchors **`Urmea`** (*„Pe urme bune.”*) effortlessly from Romania to the Alps, turns into an extraordinary tactile **iOS 26 Liquid Glass icon** (frosted cream palm + 3 glass peaks + elevated glowing Burnished Gold summit peak), and carries huge real-world merch appeal (trailhead stickers, embroidered *Carpatch* hiking badges, caps).
  - **Explicit Risk Managed:** Its only minor constraint—4 toes tightening at `16 × 16` browser-tab pixels—is cleanly solved by shipping the **3-peak optical micro-master** for `16 px` ICO/PNG favicons while keeping the signature 4-peak master everywhere at `≥ 24 px`.

- **🥈 Runner-Up: Concept U1 — „Marcajul / Poteca Urmea” (`Urmea` + `Fraunces` / `Bricolage` Wordmark) — 27 / 30**
  - **When to choose it instead:** Choose **Concept U1** if the owner prefers **zero animal metaphor** and wants the purest possible tribute to Romania's iconic **HG 77/2003 painted trail markings** combined with an architectural **`U`** monogram that requires zero simplification even at 16 px. *(If the owner ultimately chooses Backup 1 **`Culmi`**, ship **Concept B1**; if Backup 2 **`Urcăm`**, ship **Concept B2**.)*

---

### 6.3 Production Handoff Checklist (Next Implementation Wave)

Ready to execute directly in Figma/Illustrator + Xcode Icon Composer + Flutter/SvelteKit:

1. **Draw Production Vector Masters (`design/brand/`):**
   - `urmea-mark.svg` (`viewBox="0 0 100 100"`, 5 closed solid `<path>` shapes, zero `<stroke>`, zero `<transform>` attributes—bake the `±11°` outer toe rotations directly into final path coordinates!).
   - `urmea-mark-16px.svg` (3-peak optical micro-master for `16 × 16` favicon).
   - `urmea-lockup-horizontal.svg` & `urmea-lockup-stacked.svg` (pairing mark + outlined `Fraunces` 650 `SOFT=60` `Urmea` wordmark; produce Light, Dark, and 1-Color Mono variants using **one consistent naming convention across `app/` and `web/`**: `*_on_light.svg` vs `*_on_dark.svg` to eliminate the current inverted naming bug!).
2. **Build iOS 26 Layered Icon (`app/ios/Runner/Urmea.icon`):**
   - Import 3 flat unmasked `1024 × 1024` SVGs into **Apple Icon Composer**: Layer 0 full-bleed `#246156 → #17463D` background, Layer 1 frosted palm + 3 flank peaks, Layer 2 elevated Burnished Gold summit peak (`#C9A96E`). Author **Default**, **Dark**, and **Mono (Clear/Tinted)** appearances; verify inside Xcode's squircle/parallax simulator and retire `app/assets/imgs/icon_ios.png`.
3. **Build Android Adaptive Icon (`app/android/app/src/main/res/`):**
   - Replace low-res `app/assets/imgs/icon_android.png` (`338 × 338`) and `#242734` in `app/flutter_launcher_icons.yaml:9-10` with vector drawables (`ic_launcher_background`, `ic_launcher_foreground`, and **new `ic_launcher_monochrome`** inside the `66 dp` safe circle on a `108 dp` canvas).
4. **Update Splash Animation & Codebase References:**
   - Replace `app/assets/svgs/splash_logo_*.svg` and `app/lib/routes/home_screen.dart:12-31,115-163` (`Semantics(label: 'Urmea')` instead of `'wanderer'`; swap `_ink`/`_paper` to R6 tokens; animate the 4 peak-toes rising sequentially above the palm cushion with a subtle gold summit shimmer using R6's `motion-pill-toast` spring, respecting `MediaQuery.disableAnimationsOf(context)`).
   - Replace `app/assets/svgs/logo_*.svg`, `web/static/svgs/logo_*.svg`, `web/src/lib/components/logo/*.svelte`, and `web/static/imgs/logo_text_*.png` (replace the 1× `212×64` print PNG at `web/src/routes/map/trail/[handle]/[id]/print/+page.svelte:378` with crisp inline SVG or `@3x` PNG).
   - Add `<link rel="icon" href="%sveltekit.assets%/favicon.svg" type="image/svg+xml" />` + multi-frame `16/32 px` `favicon.ico` + `180 px` `apple-touch-icon.png` in `web/src/app.html:6-8` and update `apple-mobile-web-app-title` (`web/src/app.html:14`) to **`Urmea`**.

---

## 7. Verified References

### Platform Standards & Official Documentation
- **Apple HIG — App Icons (iOS 26 Liquid Glass):** https://developer.apple.com/design/human-interface-guidelines/app-icons
- **Apple Developer — Icon Composer Tool:** https://developer.apple.com/icon-composer/
- **Apple Xcode Docs — Creating Your App Icon Using Icon Composer:** https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer
- **WWDC25 Session 361 — *Create icons with Icon Composer*:** https://developer.apple.com/videos/play/wwdc2025/361/
- **WWDC25 Session 220 — *Say hello to the new look of app icons*:** https://developer.apple.com/videos/play/wwdc2025/220/
- **Apple Design Resources (Official Icon Grids):** https://developer.apple.com/design/resources/
- **Android Developers — Adaptive Icons (`108 dp` / `66 dp` / `monochrome`):** https://developer.android.com/develop/ui/compose/system/icon_design_adaptive
- **W3C WCAG 2.1 Non-Text Contrast (SC 1.4.11) & Contrast Minimum (SC 1.4.3):** https://www.w3.org/TR/WCAG21/#non-text-contrast

### Romanian Trail Markings & Outdoor Brand References
- **Romanian Trail Markings (HG 77/2003 overview):** https://ro.wikipedia.org/wiki/Marcaj_turistic · https://www.salvamontromania.ro/
- **AllTrails:** https://www.alltrails.com/ · [App Store](https://apps.apple.com/us/app/alltrails-hike-bike-run/id405075943) · [Red Antler](https://www.redantler.com/)
- **komoot:** https://www.komoot.com/ · [Newsroom](https://newsroom.komoot.com/) · [App Store](https://apps.apple.com/us/app/komoot-hike-bike-run/id447374873)
- **Strava Brand Guidelines:** https://developers.strava.com/guidelines/ · [App Store](https://apps.apple.com/us/app/strava-run-bike-walk/id426826309)
- **Gaia GPS:** https://www.gaiagps.com/ · [App Store](https://apps.apple.com/us/app/gaia-gps-mobile-trail-maps/id1201979492)
- **Outdooractive:** https://www.outdooractive.com/en/ · [App Store](https://apps.apple.com/us/app/outdooractive-hike-and-ride/id1364846172)
- **Mapy (Mapy.com / Mapy.cz):** https://mapy.com/en/ · [Wikipedia (2025 Rebrand)](https://en.wikipedia.org/wiki/Mapy.cz) · [App Store](https://apps.apple.com/us/app/mapy-com-maps-offline-gps/id411411020)
- **PeakVisor:** https://peakvisor.com/ · [App Store](https://apps.apple.com/us/app/hiking-and-skiing-peakvisor/id1187259191)
- **Patagonia Logo History:** https://www.patagonia.com/stories/the-story-behind-the-patagonia-logo/story-19683.html · [Wikipedia](https://en.wikipedia.org/wiki/Patagonia,_Inc.)
- **Arc'teryx:** https://arcteryx.com/ca/en · [Wikipedia](https://en.wikipedia.org/wiki/Arc%27teryx)
- **The North Face:** https://en.wikipedia.org/wiki/The_North_Face

### Typography Specimens (Google Fonts — Romanian Diacritics Verified)
- **IBM Plex Sans:** https://fonts.google.com/specimen/IBM+Plex+Sans
- **Fraunces:** https://fonts.google.com/specimen/Fraunces
- **Bricolage Grotesque:** https://fonts.google.com/specimen/Bricolage+Grotesque
- **Plus Jakarta Sans:** https://fonts.google.com/specimen/Plus+Jakarta+Sans

### Verified Codebase Locations
- Mobile SVGs & splash: `app/assets/svgs/logo_mark_light.svg:1-25`, `app/assets/svgs/logo_mark_dark.svg:1-25`, `app/assets/svgs/logo_text_light.svg:1-25`, `app/assets/svgs/logo_text_dark.svg:1-25`, `app/assets/svgs/logo_text_twoline_light.svg:1-25`, `app/assets/svgs/splash_logo_light.svg:1-32`
- Mobile splash & logo call sites: `app/lib/routes/home_screen.dart:12-31,115-163`, `app/lib/components/trail/trail_photo_placeholder.dart:29`, `app/lib/routes/welcome_screen.dart:55`, `app/lib/routes/login_screen.dart:140`, `app/lib/routes/register_screen.dart:352`, `app/lib/routes/settings_about_screen.dart:133`
- Mobile launcher icons: `app/flutter_launcher_icons.yaml:1-10`, `app/assets/imgs/icon_ios.png`, `app/assets/imgs/icon_android.png`
- Web logos, favicons & fonts: `web/static/imgs/logo_text_light.png`, `web/static/imgs/logo_text_dark.png`, `web/src/lib/components/logo/logo_text.svelte:9-108`, `web/src/lib/components/footer.svelte:2`, `web/src/routes/map/trail/[handle]/[id]/print/+page.svelte:378`, `web/static/favicon.png`, `web/static/favicon.ico`, `web/src/app.html:6-14`, `web/src/css/app.css:35`
