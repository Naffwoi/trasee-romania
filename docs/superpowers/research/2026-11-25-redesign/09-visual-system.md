# 09 — Visual System Specification: Palette, Liquid Glass, Motion, Map Style & Typography

Date: 2026-11-25
Scope: Unified visual design system across Flutter mobile (`app/`) and SvelteKit 3 + Tailwind 4 web (`web/`).
Builds on: [03-web-audit.md](./03-web-audit.md) (Section 5: Map style on web) and [04-mobbin-patterns.md](./04-mobbin-patterns.md) (Section 5: Glass controls).

---

## Executive Summary

Today, both surfaces carry upstream `wanderer` cool charcoal-navy styling (`#242734` in `web/src/css/theme.css:2,34` and `app/lib/theme/colors.dart:5`), hardcoded Matplotlib route blue (`#3549bb` in `app/lib/components/map/trail_layer.dart:13` and `web/src/lib/components/trail/map_with_elevation_maplibre.svelte:170-177`), and two completely divergent MapLibre vector schemas (OpenMapTiles on web vs. Protomaps on mobile). Meanwhile, Flutter already introduced a solid `ThemeExtension` foundation (`OutdoorTokens` with `.light()`, `.dark()`, and high-glare `.sun()` at `app/lib/theme/outdoor_tokens.dart:10-70`).

This report specifies a single, outdoor-calibrated visual system evolved from **Cabinet HUB**'s brand DNA—**warmer, slightly darker, mountain-ready, sunlight-legible, and paired with a deep spruce-charcoal dark mode**:

1. **Color & Token System (Light + Dark + Sun Mode):** Evolves Cabinet HUB (`#4A9183` / `#27685D` / `#E7F0ED` / `#F7FAF9` / `#C9A96E`) into warmer parchment-sage surfaces (`#F2F4F0` / `#FAFBF9` / `#E3EAE5`), a deeper WCAG-AAA interactive forest primary (`#225D52` light / `#5BB2A1` dark), burnished gold (`#C9A96E` / `#D4B57B`) with strict mathematically proven contrast guardrails, and an earthy Salvamont crimson (`#B62F24`) harmonized with spruce green.
2. **Liquid Glass Governance & Engineering:** Adopts Apple iOS 26 Liquid Glass strictly on the **floating navigation/control chrome** (never content cards or SOS sheets), implements a lightweight native-grade Flutter `<BrandGlassSurface>` using `BackdropGroup` + `ClipRSuperellipse` + `BackdropFilter.grouped` (no fragile third-party shader dependency), defines the Material 3 Expressive + Android `RenderEffect` equivalent with API < 31 and low-RAM fallbacks, and enforces a strict MapLibre performance budget.
3. **Physics-Driven Motion System:** Unifies Apple HIG spring dynamics and Material 3 Expressive Spatial/Effects spring tokens with exact `SpringDescription` parameters and mathematically solved CSS `linear()` trajectories—plus strict reduced-motion fallbacks.
4. **Unified Map Style (Web + Mobile):** Eliminates the OpenMapTiles vs. Protomaps split via ONE canonical template + token compiler emitting minified Light and Dark styles (`< 95 KB` on web) and generated shared overlay tokens for Dart and TypeScript, incorporating best practices from 6 benchmark outdoor maps and legally recognizable Romanian trail markings (`HG 77/2003`).
5. **Typography:** Empirically verifies our bundled `IBMPlexSans` binaries (native comma-below `ș`/`ț`, **tabular numerals by default** across `0–9`, `0.516` x-height) against **Plus Jakarta Sans**, **Inter**, and **Bricolage Grotesque**, recommending **IBM Plex Sans** for all UI/map/navigation data plus an optional **Fraunces** soft-serif editorial display pairing for marketing & trail hero titles.

---

## 1. Complete Color Palette & Token System (Light + Dark)

### 1.1 Evolution from Cabinet HUB Brand DNA

Cabinet HUB's starting palette establishes an unmistakable botanical-professional identity, but programmatic WCAG 2.1 luminance testing exposes three outdoor-readability gaps when applied directly to a Carpathian hiking app:

| Role | Cabinet HUB Base | Exact WCAG Finding | Evolved Mountain Token (Light) | Rationale for Adjustment |
|---|---|---|---|---|
| **Canvas** | `#F7FAF9` (Cool mint-cream) | High glare in alpine sun; cool cyan cast (~160° hue) | **`#F2F4F0`** (Alpine Parchment) | Shifted warmer (~90° limestone/linen undertone) and ~3% darker to cut harsh sunlight reflection while preserving soft organic cream. |
| **Sage Surface** | `#E7F0ED` | Muted `#5F6F6B` on `#E7F0ED` sits barely at `4.55:1` | **`#E3EAE5`** (Grounded Sage) | Slightly deeper and warmer sage-linen so nested cards (`#FAFBF9`) separate crisply without heavy drop shadows. |
| **Primary Interactive** | `#4A9183` (Brand green) / `#27685D` (Forest) | `#4A9183` with white text is **`3.70:1` (FAILS AA Normal)**; `#4A9183` on `#F7FAF9` is **`3.53:1` (FAILS AA Normal)** | **`#225D52`** (Carpathian Forest) | Deepened one step past Cabinet HUB's `#27685D` so white text hits **`7.25:1` (AAA)** and primary icons/links on canvas hit **`6.89:1` (AA Normal)**. Mid-spruce `#4A9183` DNA lives on in dark mode's lifted `#5BB2A1` and trail overlays. |
| **Ink / Muted** | `#1C302C` / `#5F6F6B` | Good indoors, loses edge in direct sunlight | **`#152420`** / **`#51645E`** | Deepened spruce ink (`14.54:1` on canvas) and moss muted (`5.69:1` on canvas, `5.15:1` on sage) for glare-resilient legibility. |
| **Gold Accent** | `#C9A96E` / `#A6874F` / `#FDF9F2` | `#C9A96E` on `#F7FAF9` = **`2.13:1` (FAIL)**; `#A6874F` on `#F7FAF9` = **`3.23:1` (UI/Large only)** | **`#C9A96E`** (preserved!) / **`#7D5E24`** (`accent-dark`) / **`#F7EFE0`** (`accent-light`) | Preserves Cabinet HUB's signature `#C9A96E` verbatim for icons, gold pills (`on-accent #152420` = **`7.19:1` AAA**), borders, and peaks; adds true AA-Normal bronze-gold `#7D5E24` (**`5.42:1`**) whenever gold text appears on light cream. |
| **SOS Danger** | *(none in Cabinet HUB)* | Raw Tailwind `#DC2626` / `#FF0000` clashes harshly with organic sage | **`#B62F24`** (Salvamont Crimson) | Earthy, iron-oxide crimson—harmonizes visually with forest `#225D52` and gold `#C9A96E` while keeping unmistakable emergency urgency (`6.14:1` with white, `5.91:1` on card). |

**Dark Mode Philosophy:** Instead of cold blue-black (`#12141C` currently in `web/src/css/theme.css:39` and `app/lib/theme/outdoor_tokens.dart:43`), dark mode is grounded in **deep nocturnal spruce** (`#101A17` -> `#172420` -> `#20312C`). This eliminates the current web bug where `--primary: #242734` disappears on `--background: #12141C` (`web/src/css/theme.css:34,39`), preserves night-adapted vision inside tents/refuges, and makes luminous spruce (`#5BB2A1`) and lantern gold (`#D4B57B`) glow warmly without halation.

---

### 1.2 Master Semantic Token Table (Light & Dark)

Every token is specified in Hex, RGB triplet (`r, g, b` for Tailwind 4 CSS custom properties `rgb(var(--token) / <alpha>)` per `web/src/css/app.css:14-34`), and Flutter ARGB (`Color(0xAARRGGBB)` for `OutdoorTokens` at `app/lib/theme/outdoor_tokens.dart:10`).

| Token | Light Hex / Alpha | Light RGB Triplet | Light Flutter `Color` | Dark Hex / Alpha | Dark RGB Triplet | Dark Flutter `Color` | Usage Role |
|---|---|---|---|---|---|---|---|
| `background` | `#F2F4F0` | `242, 244, 240` | `Color(0xFFF2F4F0)` | `#101A17` | `16, 26, 23` | `Color(0xFF101A17)` | App & page canvas |
| `surface` | `#FAFBF9` | `250, 251, 249` | `Color(0xFFFAFBF9)` | `#172420` | `23, 36, 32` | `Color(0xFF172420)` | Trail cards, list tiles, opaque sheets |
| `surface-raised` | `#FFFFFF` | `255, 255, 255` | `Color(0xFFFFFFFF)` | `#20312C` | `32, 49, 44` | `Color(0xFF20312C)` | Modals, popovers, opaque glass fallback (`@ 96%`) |
| `surface-sunken` | `#E3EAE5` | `227, 234, 229` | `Color(0xFFE3EAE5)` | `#0B1310` | `11, 19, 16` | `Color(0xFF0B1310)` | Search inputs, recessed metric wells, sage bands |
| `glass-fill` | `#F4F6F2` @ `74%` | `244, 246, 242` (`0.74`) | `Color(0xBDF4F6F2)` | `#162420` @ `76%` | `22, 36, 32` (`0.76`) | `Color(0xC2162420)` | Floating tab bar, map rail, search pill |
| `glass-fill-elevated` | `#FAFBF8` @ `84%` | `250, 251, 248` (`0.84`) | `Color(0xD6FAFBF8)` | `#1F302B` @ `86%` | `31, 48, 43` (`0.86`) | `Color(0xDB1F302B)` | Nav maneuver pill, active toast, glass over satellite |
| `glass-stroke` | `#152420` @ `12%` | `21, 36, 32` (`0.12`) | `Color(0x1F152420)` | `#EEF3F0` @ `14%` | `238, 243, 240` (`0.14`) | `Color(0x24EEF3F0)` | 1 px outer glass edge hairline |
| `glass-highlight` | `#FFFFFF` @ `65%` | `255, 255, 255` (`0.65`) | `Color(0xA6FFFFFF)` | `#EEF3F0` @ `22%` | `238, 243, 240` (`0.22`) | `Color(0x38EEF3F0)` | Top-left specular inner rim gradient |
| `ink` | `#152420` | `21, 36, 32` | `Color(0xFF152420)` | `#EEF3F0` | `238, 243, 240` | `Color(0xFFEEF3F0)` | Primary headlines, body copy, active icons |
| `ink-secondary` | `#354A44` | `53, 74, 68` | `Color(0xFF354A44)` | `#C3D2CC` | `195, 210, 204` | `Color(0xFFC3D2CC)` | Descriptions, secondary trail metadata |
| `muted` | `#51645E` | `81, 100, 94` | `Color(0xFF51645E)` | `#8EA49C` | `142, 164, 156` | `Color(0xFF8EA49C)` | Timestamps, axis labels, placeholders, inactive tabs |
| `primary` | `#225D52` | `34, 93, 82` | `Color(0xFF225D52)` | `#5BB2A1` | `91, 178, 161` | `Color(0xFF5BB2A1)` | Primary buttons, active tab lozenge, links, focus rings |
| `primary-pressed` | `#17463D` | `23, 70, 61` | `Color(0xFF17463D)` | `#479989` | `71, 153, 137` | `Color(0xFF479989)` | Pressed / hover state of `primary` |
| `primary-subtle` | `#DAE8E2` | `218, 232, 226` | `Color(0xFFDAE8E2)` | `#1B3730` | `27, 55, 48` | `Color(0xFF1B3730)` | Selected filter chips, soft badges, active tab wash |
| `on-primary` | `#F7FAF8` | `247, 250, 248` | `Color(0xFFF7FAF8)` | `#0A1714` | `10, 23, 20` | `Color(0xFF0A1714)` | Text & icons on `primary` / `primary-pressed` |
| `accent` | `#C9A96E` | `201, 169, 110` | `Color(0xFFC9A96E)` | `#D4B57B` | `212, 181, 123` | `Color(0xFFD4B57B)` | Gold fills, hero CTA pill ("Pornește"), peaks, Bravo burst |
| `accent-mid` *(UI)* | `#A6874F` | `166, 135, 79` | `Color(0xFFA6874F)` | `#A6874F` | `166, 135, 79` | `Color(0xFFA6874F)` | Cabinet HUB dark gold; icons & ≥ 18 pt display only on light |
| `accent-dark` | `#7D5E24` | `125, 94, 36` | `Color(0xFF7D5E24)` | `#A6874F` | `166, 135, 79` | `Color(0xFFA6874F)` | AA-Normal gold text on light cream/cards; muted gold on dark |
| `accent-light` | `#F7EFE0` | `247, 239, 224` | `Color(0xFFF7EFE0)` | `#2C2518` | `44, 37, 24` | `Color(0xFF2C2518)` | Tinted gold badge/banner background |
| `on-accent` | `#152420` | `21, 36, 32` | `Color(0xFF152420)` | `#161108` | `22, 17, 8` | `Color(0xFF161108)` | Text & icons on filled `accent` gold buttons/pills |
| `success` | `#246C48` | `36, 108, 72` | `Color(0xFF246C48)` | `#5BC48F` | `91, 196, 143` | `Color(0xFF5BC48F)` | Open huts, synced offline regions, gentle grade |
| `success-subtle` | `#E1F0E7` | `225, 240, 231` | `Color(0xFFE1F0E7)` | `#173325` | `23, 51, 37` | `Color(0xFF173325)` | Positive status pill background |
| `warning` | `#9E5B0B` | `158, 91, 11` | `Color(0xFF9E5B0B)` | `#E8AA4D` | `232, 170, 77` | `Color(0xFFE8AA4D)` | Off-trail alerts, weather advisories, sunset warning |
| `warning-subtle` | `#FBF0DC` | `251, 240, 220` | `Color(0xFFFBF0DC)` | `#352814` | `53, 40, 20` | `Color(0xFF352814)` | Advisory banner background |
| `danger` | `#B62F24` | `182, 47, 36` | `Color(0xFFB62F24)` | `#EA675C` *(text)* / `#B62F24` *(SOS fill)* | `234, 103, 92` / `182, 47, 36` | `Color(0xFFEA675C)` / `Color(0xFFB62F24)` | SOS emergency, Salvamont alert, closed trails, destructive CTA |
| `danger-subtle` | `#FBE8E6` | `251, 232, 230` | `Color(0xFFFBE8E6)` | `#381A18` | `56, 26, 24` | `Color(0xFF381A18)` | Emergency notice / closed-hut pill background |
| `info` | `#216178` | `33, 97, 120` | `Color(0xFF216178)` | `#6BB9D1` | `107, 185, 209` | `Color(0xFF6BB9D1)` | Water springs, train access, informational notices |
| `info-subtle` | `#E1EEF3` | `225, 238, 243` | `Color(0xFFE1EEF3)` | `#162E38` | `22, 46, 56` | `Color(0xFF162E38)` | Transit / spring info chip background |
| `border` | `#C7D2CC` | `199, 210, 204` | `Color(0xFFC7D2CC)` | `#2F433C` | `47, 67, 60` | `Color(0xFF2F433C)` | Decorative card borders, subtle section frames |
| `border-strong` | `#748881` | `116, 136, 129` | `Color(0xFF748881)` | `#607A71` | `96, 122, 113` | `Color(0xFF607A71)` | Interactive input outlines, checkboxes, toggles (WCAG SC 1.4.11 ≥ 3:1) |
| `divider` | `#D8E1DC` | `216, 225, 220` | `Color(0xFFD8E1DC)` | `#22332D` | `34, 51, 45` | `Color(0xFF22332D)` | Stat strip hairlines, list separators |
| `scrim` | `#0F1C18` @ `48%` | `15, 28, 24` (`0.48`) | `Color(0x7A0F1C18)` | `#060C0A` @ `68%` | `6, 12, 10` (`0.68`) | `Color(0xAD060C0A)` | Modal backdrop, community feed bottom readability gradient |
| `map-route` | `#1E5B4F` | `30, 91, 79` | `Color(0xFF1E5B4F)` | `#5BB2A1` | `91, 178, 161` | `Color(0xFF5BB2A1)` | Active trail/route polyline (4–4.5 px) |
| `map-route-casing` | `#FAFBF8` | `250, 251, 248` | `Color(0xFFFAFBF8)` | `#0C1714` | `12, 23, 20` | `Color(0xFF0C1714)` | Active route casing (7.5 px) |
| `map-route-alt` | `#4F746A` | `79, 116, 106` | `Color(0xFF4F746A)` | `#799C93` | `121, 156, 147` | `Color(0xFF799C93)` | Alternative route polyline (3.5 px, paired with `+N min` pill) |
| `map-route-alt-casing` | `#EEF3EE` | `238, 243, 238` | `Color(0xFFEEF3EE)` | `#13201C` | `19, 32, 28` | `Color(0xFF13201C)` | Alternative route casing (6 px) |
| `map-user-location` | `#197362` *(puck)* / `#197362` @ `16%` *(halo)* | `25, 115, 98` | `Color(0xFF197362)` / `Color(0x29197362)` | `#58C4AE` *(puck)* / `#58C4AE` @ `20%` *(halo)* | `88, 196, 174` | `Color(0xFF58C4AE)` / `Color(0x3358C4AE)` | Replaces Google-blue `#4285F4` (`location_marker_layer.dart:12`); 3 px white/dark ring + directional cone |
| `map-off-route` | `#B5630D` | `181, 99, 13` | `Color(0xFFB5630D)` | `#E8AA4D` | `232, 170, 77` | `Color(0xFFE8AA4D)` | Dashed `[2.5, 2]` off-trail / reconnect vector (amber warning, never alarm red) |

> **Sun Mode (`OutdoorTokens.sun()` harmonization):** Existing high-glare Sun Mode (`app/lib/theme/outdoor_tokens.dart:57-70`, suggested automatically between 10:00–16:59 or `≥ 10,000 lux` at `outdoor_tokens.dart:197-209`) should keep pure `#FFFFFF` canvas, `#000000` ink, `1.5 px` borders (`outdoor_tokens.dart:97`), disable all glass blur, and align `actionPrimary` to `#17463D` (`primary-pressed`, `10.52:1` on white) and `statusDanger` to `#991B1B` (`7.33:1` on white) so Sun Mode remains inside the brand forest family.

---

### 1.3 Programmatic WCAG 2.1 Contrast Verification Matrix

All ratios below were programmatically calculated with the official W3C WCAG 2.1 relative luminance formula (`L = 0.2126·R + 0.7152·G + 0.0722·B`, threshold `0.03928`, `CR = (L1 + 0.05) / (L2 + 0.05)`) per [W3C WCAG 2.1 §1.4.3](https://www.w3.org/TR/WCAG21/#contrast-minimum), [§1.4.11](https://www.w3.org/TR/WCAG21/#non-text-contrast), and [Relative Luminance Definition](https://www.w3.org/TR/WCAG21/#dfn-relative-luminance).

Thresholds: **AAA** `≥ 7.0:1` · **AA Normal** `≥ 4.5:1` · **AA Large/UI** `≥ 3.0:1` (≥ 18 pt / 14 pt bold text, icons, non-text UI) · **FAIL** `< 3.0:1`.

#### A. Light Mode Pairs

| Context / Pair | Foreground | Background | Exact Ratio | WCAG 2.1 Verdict |
|---|---|---|---|---|
| Primary text on canvas (`ink` / `background`) | `#152420` | `#F2F4F0` | **14.54:1** | **AAA** |
| Primary text on card (`ink` / `surface`) | `#152420` | `#FAFBF9` | **15.50:1** | **AAA** |
| Primary text on raised sheet (`ink` / `surface-raised`) | `#152420` | `#FFFFFF` | **16.09:1** | **AAA** |
| Primary text on sage sunken (`ink` / `surface-sunken`) | `#152420` | `#E3EAE5` | **13.15:1** | **AAA** |
| Secondary text on canvas (`ink-secondary` / `background`) | `#354A44` | `#F2F4F0` | **8.57:1** | **AAA** |
| Secondary text on card (`ink-secondary` / `surface`) | `#354A44` | `#FAFBF9` | **9.14:1** | **AAA** |
| Muted text on canvas (`muted` / `background`) | `#51645E` | `#F2F4F0` | **5.69:1** | **AA Normal** |
| Muted text on card (`muted` / `surface`) | `#51645E` | `#FAFBF9` | **6.07:1** | **AA Normal** |
| Muted text on sage sunken (`muted` / `surface-sunken`) | `#51645E` | `#E3EAE5` | **5.15:1** | **AA Normal** |
| Primary link/icon on canvas (`primary` / `background`) | `#225D52` | `#F2F4F0` | **6.89:1** | **AA Normal** |
| Primary link/icon on card (`primary` / `surface`) | `#225D52` | `#FAFBF9` | **7.34:1** | **AAA** |
| Selected chip label (`primary` / `primary-subtle`) | `#225D52` | `#DAE8E2` | **6.03:1** | **AA Normal** |
| Primary button label (`on-primary` / `primary`) | `#F7FAF8` | `#225D52` | **7.25:1** | **AAA** |
| Primary button pressed (`on-primary` / `primary-pressed`) | `#F7FAF8` | `#17463D` | **10.09:1** | **AAA** |
| **Gold accent on Cabinet HUB cream (baseline audit)** | `#C9A96E` | `#F7FAF9` | **2.13:1** | **FAIL** |
| **Gold accent on light canvas (`accent` / `background`)** | `#C9A96E` | `#F2F4F0` | **2.02:1** | **FAIL** |
| **Gold accent on light card (`accent` / `surface`)** | `#C9A96E` | `#FAFBF9` | **2.16:1** | **FAIL** |
| Cabinet HUB dark gold on canvas (`accent-mid` / `background`) | `#A6874F` | `#F2F4F0` | **3.06:1** | **AA Large/UI** |
| Cabinet HUB dark gold on card (`accent-mid` / `surface`) | `#A6874F` | `#FAFBF9` | **3.26:1** | **AA Large/UI** |
| Text-safe bronze gold on canvas (`accent-dark` / `background`) | `#7D5E24` | `#F2F4F0` | **5.42:1** | **AA Normal** |
| Text-safe bronze gold on card (`accent-dark` / `surface`) | `#7D5E24` | `#FAFBF9` | **5.78:1** | **AA Normal** |
| Gold badge label (`accent-dark` / `accent-light`) | `#7D5E24` | `#F7EFE0` | **5.25:1** | **AA Normal** |
| Gold CTA pill label (`on-accent` / `accent`) | `#152420` | `#C9A96E` | **7.19:1** | **AAA** |
| Success text on card (`success` / `surface`) | `#246C48` | `#FAFBF9` | **6.11:1** | **AA Normal** |
| Success pill (`success` / `success-subtle`) | `#246C48` | `#E1F0E7` | **5.38:1** | **AA Normal** |
| White on success badge (`#FFFFFF` / `success`) | `#FFFFFF` | `#246C48` | **6.34:1** | **AA Normal** |
| Warning text on card (`warning` / `surface`) | `#9E5B0B` | `#FAFBF9` | **5.12:1** | **AA Normal** |
| Warning banner (`warning` / `warning-subtle`) | `#9E5B0B` | `#FBF0DC` | **4.70:1** | **AA Normal** |
| SOS danger text on card (`danger` / `surface`) | `#B62F24` | `#FAFBF9` | **5.91:1** | **AA Normal** |
| SOS danger banner (`danger` / `danger-subtle`) | `#B62F24` | `#FBE8E6` | **5.20:1** | **AA Normal** |
| White on SOS button (`#FFFFFF` / `danger`) | `#FFFFFF` | `#B62F24` | **6.14:1** | **AA Normal** |
| Info text on card (`info` / `surface`) | `#216178` | `#FAFBF9` | **6.64:1** | **AA Normal** |
| Info chip (`info` / `info-subtle`) | `#216178` | `#E1EEF3` | **5.82:1** | **AA Normal** |
| Interactive input border (`border-strong` / `background`) | `#748881` | `#F2F4F0` | **3.40:1** | **AA Large/UI** |
| Interactive input border on card (`border-strong` / `surface`) | `#748881` | `#FAFBF9` | **3.62:1** | **AA Large/UI** |
| Decorative card hairline (`border` / `background`) | `#C7D2CC` | `#F2F4F0` | **1.40:1** | **FAIL** *(decorative only; never sole affordance)* |
| Active route on meadow / forest / casing | `#1E5B4F` | `#DAE5D3` / `#C4D6C4` / `#FAFBF8` | **6.05 / 5.17 / 7.59:1** | **AA Normal / AAA** |
| Alt route on meadow / alt casing | `#4F746A` | `#DAE5D3` / `#EEF3EE` | **3.99 / 4.63:1** | **AA Large/UI / AA Normal** |
| User location puck on white ring | `#197362` | `#FFFFFF` | **5.72:1** | **AA Normal** |
| Off-route line on meadow | `#B5630D` | `#DAE5D3` | **3.39:1** | **AA Large/UI** |

#### B. Dark Mode Pairs

| Context / Pair | Foreground | Background | Exact Ratio | WCAG 2.1 Verdict |
|---|---|---|---|---|
| Primary text on canvas (`ink` / `background`) | `#EEF3F0` | `#101A17` | **15.83:1** | **AAA** |
| Primary text on card (`ink` / `surface`) | `#EEF3F0` | `#172420` | **14.29:1** | **AAA** |
| Primary text on raised sheet (`ink` / `surface-raised`) | `#EEF3F0` | `#20312C` | **12.17:1** | **AAA** |
| Primary text on sunken well (`ink` / `surface-sunken`) | `#EEF3F0` | `#0B1310` | **16.79:1** | **AAA** |
| Secondary text on canvas (`ink-secondary` / `background`) | `#C3D2CC` | `#101A17` | **11.34:1** | **AAA** |
| Secondary text on card (`ink-secondary` / `surface`) | `#C3D2CC` | `#172420` | **10.24:1** | **AAA** |
| Muted text on canvas / card / raised (`muted`) | `#8EA49C` | `#101A17` / `#172420` / `#20312C` | **6.72 / 6.06 / 5.17:1** | **AA Normal** |
| Primary link/icon on canvas / card (`primary`) | `#5BB2A1` | `#101A17` / `#172420` | **7.04 / 6.36:1** | **AAA / AA Normal** |
| Selected chip label (`primary` / `primary-subtle`) | `#5BB2A1` | `#1B3730` | **5.09:1** | **AA Normal** |
| Primary button label (`on-primary` / `primary`) | `#0A1714` | `#5BB2A1` | **7.27:1** | **AAA** |
| Primary button pressed (`on-primary` / `primary-pressed`) | `#0A1714` | `#479989` | **5.40:1** | **AA Normal** |
| Lantern gold on canvas / card (`accent`) | `#D4B57B` | `#101A17` / `#172420` | **9.05 / 8.17:1** | **AAA** |
| Lantern gold on raised / gold-subtle (`accent`) | `#D4B57B` | `#20312C` / `#2C2518` | **6.96 / 7.72:1** | **AA Normal / AAA** |
| Dark gold on canvas (`accent-dark` / `background`) | `#A6874F` | `#101A17` | **5.24:1** | **AA Normal** |
| Gold pill label (`on-accent` / `accent`) | `#161108` | `#D4B57B` | **9.57:1** | **AAA** |
| Success text on card / subtle | `#5BC48F` | `#172420` / `#173325` | **7.44 / 6.34:1** | **AAA / AA Normal** |
| Warning text on card / subtle | `#E8AA4D` | `#172420` / `#352814` | **7.86 / 7.02:1** | **AAA** |
| Danger text on card / subtle | `#EA675C` | `#172420` / `#381A18` | **5.03 / 4.96:1** | **AA Normal** |
| White on SOS danger button (`#FFFFFF` / `#B62F24`) | `#FFFFFF` | `#B62F24` | **6.14:1** | **AA Normal** |
| Info text on card / subtle | `#6BB9D1` | `#172420` / `#162E38` | **7.24 / 6.40:1** | **AAA / AA Normal** |
| Interactive input border (`border-strong` / canvas & card) | `#607A71` | `#101A17` / `#172420` | **3.82 / 3.45:1** | **AA Large/UI** |
| Active route on dark canvas / dark forest / casing | `#5BB2A1` | `#131E1B` / `#1B2E26` / `#0C1714` | **6.77 / 5.68 / 7.25:1** | **AA Normal / AAA** |
| Alt route / Off-route on dark forest (`#1B2E26`) | `#799C93` / `#E8AA4D` | `#1B2E26` | **4.77 / 7.02:1** | **AA Normal / AAA** |
| User puck on dark casing (`#0C1714`) | `#58C4AE` | `#0C1714` | **8.64:1** | **AAA** |

#### C. Alpha-Composited Glass Over Map Terrain (Worst-Case Audit)

Assuming linear sRGB alpha compositing of the glass fill over live map pixels:

| Glass Surface & Underlying Map Terrain | Effective Composited Bg | `ink` Contrast | `primary` Contrast | `muted` Contrast | Compliance Rule |
|---|---|---|---|---|---|
| Light `glass-fill` (`#F4F6F2` @ `74%`) over light map canvas (`#EFF3EE`) | `#F3F5F1` | **14.67:1** (AAA) | **6.95:1** (AA) | **5.74:1** (AA) | Passes all text roles |
| Light `glass-fill` (`74%`) over alpine meadow (`#DAE5D3`) | `#EDF2EA` | **14.17:1** (AAA) | **6.71:1** (AA) | **5.55:1** (AA) | Passes all text roles |
| Light `glass-fill` (`74%`) over spruce forest (`#C4D6C4`) | `#E8EEE6` | **13.64:1** (AAA) | **6.46:1** (AA) | **5.34:1** (AA) | Passes all text roles |
| Light `glass-fill` (`74%`) over dark satellite pine (`#24332A`) | `#BEC3BE` | **8.99:1** (AAA) | **4.26:1** (UI only) | **3.52:1** (UI only) | **Auto-switch to dark glass OR `glass-fill-elevated` (`84%`)** on satellite! |
| Light `glass-fill-elevated` (`#FAFBF8` @ `84%`) over dark satellite pine (`#24332A`) | `#D8DBD7` | **11.52:1** (AAA) | **5.46:1** (AA) | **4.51:1** (AA) | Restores full AA Normal even on dark imagery |
| Dark `glass-fill` (`#162420` @ `76%`) over dark map (`#131E1B`) | `#15231F` | **14.48:1** (AAA) | **6.45:1** (AA) | **6.15:1** (AA) | Passes all text roles |
| Dark `glass-fill` (`76%`) over dark alpine rock (`#293330`) | `#1B2824` | **13.60:1** (AAA) | **6.05:1** (AA) | **5.77:1** (AA) | Passes all text roles |
| Dark `glass-fill` (`76%`) over bright snow satellite (`#DDE6E5`) | `#46534F` | **7.17:1** (AAA) | **3.19:1** (UI only) | **3.04:1** (UI only) | Use `ink` (`7.17:1`) for labels on glass over snow/satellite; `glass-fill-elevated` (`86%`) lifts `ink` to **`8.43:1`**. |

---

### 1.4 Gold Usage Governance Rules (`#C9A96E` / `#A6874F` / `#7D5E24`)

Programmatic WCAG proof establishes why raw Cabinet HUB gold **cannot** be used for body text on light surfaces:
- `#C9A96E` on Cabinet HUB `#F7FAF9` = **`2.13:1` (FAIL)**; on our warm `#F2F4F0` = **`2.02:1` (FAIL)**; on `#FAFBF9` = **`2.16:1` (FAIL)**.
- `#A6874F` on `#F7FAF9` = **`3.23:1`**; on `#F2F4F0` = **`3.06:1`** (passes 3.0:1 UI/Large only—**still fails 4.5:1 AA Normal**).
- Even `#8C6D32` achieves `4.60:1` on `#F7FAF9` but drops to **`4.36:1` (FAIL)** on warmer `#F2F4F0`—which is why our text-safe `accent-dark` token is **`#7D5E24`** (**`5.42:1`** on canvas, **`5.78:1`** on card, **`5.25:1`** on `accent-light`).

| Gold Token | Allowed Uses | Forbidden Uses |
|---|---|---|
| **`accent` (`#C9A96E` Light)** | Filled primary hero CTA pills with **`on-accent` (`#152420`, `7.19:1` AAA)** text (e.g., *"Pornește traseul"*, *"Descarcă aplicația"*); decorative hairlines & Carpathian Passport seals; peak/hut map markers with dark/white halo; double-tap Bravo heart burst; active star fills with dark outline. | **NEVER** small text, links, captions, input labels, or sole icon affordances on `#F2F4F0` / `#FAFBF9` / `#FFFFFF` (`2.02–2.16:1` FAIL). |
| **`accent-mid` (`#A6874F`)** | Non-text UI graphics ≥ 2 px stroke (`≥ 3.06:1`), difficulty indicator dots paired with text, large display numbers ≥ 24 px bold on light cards (`3.26:1`). | **NEVER** body text, button labels, or captions `< 18 pt` on light backgrounds. |
| **`accent-dark` (`#7D5E24`)** | Small gold-toned metadata text, Passport rank labels, warm eyebrow headers, and text inside `accent-light` (`#F7EFE0`) pills (`5.25–5.78:1` AA Normal). | Avoid using as large flat background fills (looks muddy brown rather than gold). |
| **`accent` (`#D4B57B` Dark)** | Fully accessible in Dark Mode for headings, badges, icons, stats, and large/normal text on `#101A17` (**`9.05:1` AAA**) and `#172420` (**`8.17:1` AAA**), plus filled pills with `#161108` (`9.57:1` AAA). | Never pair with white text (`#FFFFFF` on `#D4B57B` fails); always use dark `on-accent` `#161108`. |

---

## 2. Liquid Glass Specification (iOS 26 + Flutter + Android Equivalent)

### 2.1 Apple iOS 26 Liquid Glass Official Guidance

Apple introduced **Liquid Glass** across iOS 26, iPadOS 26, macOS 26, and watchOS 26 as a dynamic translucent material combining optical lensing/refraction with fluid physics—documented in Apple's [Human Interface Guidelines: Materials](https://developer.apple.com/design/human-interface-guidelines/materials), [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass), [SwiftUI `glassEffect(_:in:)`](https://developer.apple.com/documentation/swiftui/view/glasseffect(_:in:)), [WWDC25 Session 356 — Get to know the new design system](https://developer.apple.com/videos/play/wwdc2025/356/), and [WWDC25 Session 219 — Build a SwiftUI app with the new design](https://developer.apple.com/videos/play/wwdc2025/219/).

Five architectural rules from Apple's guidelines directly govern our design:
1. **Navigation & Control Layer Only:** Liquid Glass forms a distinct functional layer floating *above* content (floating tab bar, toolbars, map controls, compact maneuver pills). Apple explicitly prohibits applying Liquid Glass to the **content layer** (lists, cards, feeds, standard app backgrounds) because glass-over-text destroys contrast and creates optical clutter.
2. **Never Stack Glass on Glass:** Two overlapping translucent glass surfaces compound blur and muddle edges. When a bottom sheet expands over the map, its body is **opaque** (`surface`), reserving glass strictly for the floating grabber header or detached control chrome.
3. **Concentric Corner Radii:** Nested rounded elements share a geometric center rhythm (`innerRadius = max(minRadius, outerRadius - padding)`—implemented natively in SwiftUI via `ConcentricRectangle`). For our floating capsule tab bar (`outerRadius = 28 dp`, `padding = 4 dp`), the active tab lozenge uses `innerRadius = 24 dp`; for floating map pill groups (`outerRadius = 22 dp`, `padding = 4 dp`), nested circular buttons use `18 dp`.
4. **Adaptive Tinting over Maps & Photography:** Liquid Glass dynamically adapts its luminance and specular rim depending on whether bright terrain (snow, light cream basemap) or dark imagery (satellite pine forest, dark basemap) passes behind it. When satellite mode is enabled, map chrome automatically switches to **dark glass (`glass-fill` dark or `glass-fill-elevated`)** regardless of system theme so icons remain ≥ `7:1`.
5. **Optical Specular Rim & Lensing Feel:** Real Liquid Glass is not flat grey blur—it combines Gaussian blur with a thin luminous top-left specular highlight (`glass-highlight`), subtle cool-to-warm perimeter hairline (`glass-stroke`), and soft ambient shadow separating it from topographic contours below.

> **Mobbin Pro Visual Verification (iOS 26 Live Benchmarks — see [`04-mobbin-patterns.md`](./04-mobbin-patterns.md) §9.2):** Direct visual inspection of 2026 iOS apps confirms our governance rules in production: **Luma** ([Mobbin](https://mobbin.com/screens/fb378b19-93e3-4cac-b862-fd3208c4c59e)) proves the clean 3-tab floating glass capsule over maps; **Polarsteps** ([Mobbin](https://mobbin.com/screens/462bfe97-115b-467e-bf74-c2808062d426)) & **corner** ([Mobbin](https://mobbin.com/screens/00c73901-08fa-4929-9426-40a8425f3765)) show how a detached circular action button beside a floating glass capsule removes bulky center `+` humps; **AllTrails** ([Mobbin](https://mobbin.com/screens/ddc08833-f506-4604-9ace-c77b5a011b69)) validates grouped glass pills (`Layers/Search`, `Tap|Draw`) over rocky satellite maps; and **Apple Maps Dark Mode** ([Mobbin](https://mobbin.com/screens/fa3e962f-5b20-4705-b9ee-853017b9c8b4) vs. [Look Around](https://mobbin.com/screens/86b1ffd6-f6f7-43eb-8e4e-46cbe8fb0571)) proves why light frosted trays glare at night while dark-tinted glass (`#162420 @ 76%`) preserves mountain night vision and opaque dark maneuver cards protect turn legibility.

---

### 2.2 Flutter Implementation Recipe & `pub.dev` Package Evaluation

#### `pub.dev` Liquid Glass Ecosystem Audit

| Package | `pub.dev` URL | Signals (Likes / Points) | Rendering Approach | Impeller & MapLibre Trade-offs | Verdict |
|---|---|---|---|---|---|
| **`liquid_glass_renderer`** | https://pub.dev/packages/liquid_glass_renderer | ~909 likes · 40/160 pts *(dev release)* | Custom Impeller fragment shaders for edge refraction, chromatic glint & shape blending; falls back to `FakeGlass` on web/Skia | Requires Impeller (fails back on Android OpenGLES fallback devices); early dev release (`40/160` pub score) creates upgrade risk on Dart `^3.13.0` (`app/pubspec.yaml:7`); heavy shader pass over live 60 fps MapLibre frames | **Do not adopt as core dependency yet** (optional experimental eye-candy later only if stable 1.x ships) |
| **`oc_liquid_glass`** | https://pub.dev/packages/oc_liquid_glass | ~80 likes | Impeller GPU droplet/refraction fragment shader | Small maintainer surface; shader-only; higher GPU fill-rate over full-screen map platform views | **Skip** |
| **`cupertino_native`** | https://pub.dev/packages/cupertino_native | ~347 likes · 150/160 pts | Platform Views bridging real iOS 26 UIKit/SwiftUI controls (`UIVisualEffectView` / `TabView`) | Authentic iOS 26 glass, **but** nesting native Platform Views *on top of* MapLibre's native Platform View (`MapLibreMap`) introduces z-order synchronization bugs, breaks unified cross-platform styling on Android, and forces UIKit styling divergence | **Skip for map overlays** (monitor only for native iOS settings controls if ever needed) |
| **`glassmorphism`** | https://pub.dev/packages/glassmorphism | ~536 likes · 160/160 pts | Thin wrapper around standard `BackdropFilter` + linear gradient border | Does not support `BackdropGroup` / `BackdropFilter.grouped` or `ClipRSuperellipse`; trivial ~70-line widget you should own directly | **Skip** |

**Recommendation: Build ONE first-party `<BrandGlassSurface>` widget in `app/lib/components/base/brand_glass_surface.dart`.**
Flutter's built-in engine primitives—[`BackdropGroup`](https://api.flutter.dev/flutter/widgets/BackdropGroup-class.html), [`BackdropFilter.grouped`](https://api.flutter.dev/flutter/widgets/BackdropFilter-class.html), and [`ClipRSuperellipse`](https://api.flutter.dev/flutter/widgets/ClipRSuperellipse-class.html) (Apple-style continuous squircle corners)—deliver 90% of the Liquid Glass visual fidelity with zero third-party maintenance risk, deterministic WCAG contrast, automatic shared-pass GPU batching on [Impeller](https://docs.flutter.dev/perf/impeller), and clean fallback switching.

#### Canonical Flutter Recipe (`<BrandGlassSurface>`)

```dart
// Hoisted static filter — NEVER allocate inside build() or animate sigma per frame.
const _kGlassBlur = ImageFilter.blur(
  sigmaX: 16.0,
  sigmaY: 16.0,
  tileMode: TileMode.clamp,
);

// Parent map/nav Stack wraps all floating glass chrome in ONE BackdropGroup:
//   BackdropGroup(child: Stack(children: [searchPill, rightRail, bottomCapsule]))
Widget buildGlassSurface({
  required BuildContext context,
  required double radius,
  required Widget child,
  bool elevated = false,
  bool forceDarkGlass = false, // true over satellite imagery or photo feed
}) {
  final tokens = OutdoorTokens.of(context);
  final reduceTransparency = shouldDisableGlass(context); // §2.4

  if (reduceTransparency) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: tokens.surfaceRaised.withValues(alpha: 0.96),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: tokens.border, width: tokens.borderWidth),
        ),
        shadows: _ambientGlassShadow(tokens),
      ),
      child: child,
    );
  }

  return RepaintBoundary(
    child: DecoratedBox(
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
        shadows: _ambientGlassShadow(tokens),
      ),
      child: ClipRSuperellipse( // Clip FIRST, filter SECOND
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter.grouped( // Shares single backdrop pass via parent BackdropGroup
          filter: _kGlassBlur,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: elevated ? tokens.glassFillElevated : tokens.glassFill,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  tokens.glassHighlight,                 // Specular top-left sheen
                  Colors.transparent,
                  tokens.glassStroke.withValues(alpha: 0.06),
                ],
                stops: const [0.0, 0.42, 1.0],
              ),
              border: Border.all(color: tokens.glassStroke, width: 1.0),
              borderRadius: BorderRadius.circular(radius),
            ),
            child: child,
          ),
        ),
      ),
    ),
  );
}
```

**Web CSS Equivalent (`.glass` / `.glass-elevated`):**
```css
.glass {
  background: rgb(var(--glass-fill) / 0.74);
  backdrop-filter: blur(16px) saturate(140%);
  -webkit-backdrop-filter: blur(16px) saturate(140%);
  border: 1px solid rgb(var(--glass-stroke) / 0.12);
  box-shadow:
    inset 0 1px 0 rgb(var(--glass-highlight) / 0.65),
    0 8px 24px -6px rgb(15 28 24 / 0.14);
}
@media (prefers-reduced-transparency: reduce), (prefers-contrast: more) {
  .glass {
    background: rgb(var(--surface-raised) / 0.96);
    backdrop-filter: none;
    -webkit-backdrop-filter: none;
  }
}
```

---

### 2.3 Android Equivalent: Material 3 Expressive & `RenderEffect`

Google's **Material 3 Expressive (2025)** design update ([Material 3 Motion & Expressive Overview](https://m3.material.io/styles/motion/overview), [Building with M3 Expressive](https://m3.material.io/blog/building-with-m3-expressive)) takes a complementary approach to iOS 26 Liquid Glass: instead of pervasive refractive lensing, Android expresses floating hierarchy through **tonal surface elevation, expressive pill/squircle shape morphing, physics-driven springs**, and **selective GPU blur**.

On Android, hardware-accelerated blur is backed natively by [`RenderEffect.createBlurEffect()`](https://developer.android.com/reference/android/graphics/RenderEffect) (introduced in **Android 12 / API 31**; see [Android RenderEffect Guide](https://developer.android.com/develop/ui/views/graphics/render-effect)), which runs on the GPU `RenderNode` / `RenderThread` without CPU bitmap readbacks.

**Cross-Platform Android Strategy inside Flutter:**
- **Android 12+ (API ≥ 31), non-low-RAM devices (`!ActivityManager.isLowRamDevice`):** Render `<BrandGlassSurface>` with slightly tighter blur (`sigma: 12.0` instead of `16.0` on iOS) and `+4%` higher fill tint (`78%` light / `80%` dark) so it pairs smoothly with M3 Expressive tonal pills while staying 60–120 fps over MapLibre.
- **Android < 12 (API < 31) OR low-RAM / budget GPUs (`ActivityManager.isLowRamDevice == true`):** Automatically bypass `BackdropFilter` and fall back to **Material 3 tonal elevation**: opaque tinted `surface-raised` at `96%` opacity + `1 px` `border` + subtle elevation shadow. Visually cohesive with M3 Expressive, zero frame drops.

---

### 2.4 Strict Glass Governance & Accessibility Fallbacks

| Allowed ONLY on (Floating Navigation & Map Chrome) | Forbidden on (Must Stay Crisp & Opaque) |
|---|---|
| 1. Floating bottom tab bar capsule (`inset 12–16 dp`, active green lozenge) | 1. Trail cards, list items, search result rows (`surface` opaque) |
| 2. Map floating controls (single vertical right rail: layers / 3D / locate; top search pill; *"Caută în zona asta"* pill; `+N min` alternative route pills) | 2. Elevation charts (`ElevationProfile`), weather/conditions cards, Salvamont info cards |
| 3. Bottom sheet floating grabber / collapsed peek header chrome | 3. Expanded bottom sheet content body & text-heavy descriptions |
| 4. Active navigation top-left maneuver chip, compact bottom status strip & non-modal *"Schimbi traseul?"* / *"Ai ieșit de pe traseu"* toast | 4. **SOS emergency sheet, 112/Salvamont call buttons, coordinates/altitude readout card** (life-safety legibility demands 100% opaque high-contrast surfaces!) |
| 5. Desktop web sticky top header & hero photo trail caption chip (`Comunitate` feed) | 5. Forms, settings pages, login/consent flows |

**Mandatory Automatic Opaque Fallback Trigger (`shouldDisableGlass(context)`):**
Disable `BackdropFilter` and swap seamlessly to `surface-raised @ 96%` + `1 px border` (`1.5 px` in Sun Mode) whenever **ANY** of these conditions hold:
1. `OutdoorTokens.of(context).isSunMode == true` (`app/lib/theme/outdoor_tokens.dart:94` — direct alpine sunlight)
2. `MediaQuery.highContrastOf(context) == true` (iOS Increase Contrast / Android High Contrast)
3. iOS **Reduce Transparency** (`UIAccessibility.isReduceTransparencyEnabled` exposed via lightweight MethodChannel or Flutter accessibility flag)
4. Android **API < 31** or `ActivityManager.isLowRamDevice == true`
5. User preference toggle *"Efect de sticlă (Liquid Glass)"* disabled in Appearance settings (battery-saver override)

---

### 2.5 Quantitative Performance Budget over MapLibre

MapLibre redraws continuously at 60–120 fps during pan, zoom, and live GPS follow. Unbounded `BackdropFilter` usage over a native map view is the #1 source of mobile raster-thread jank.

| Constraint | Quantitative Budget | Technical Reason |
|---|---|---|
| **Max simultaneous `BackdropFilter` regions on screen** | **≤ 3 regions** (Explore: search pill + right rail + tab capsule; Active Nav: maneuver chip + right rail + status strip), ALL wrapped in **1 shared `BackdropGroup`** using `BackdropFilter.grouped` | Shares a single backdrop texture capture pass per frame under Impeller instead of 3× full-screen GPU copies ([`BackdropGroup`](https://api.flutter.dev/flutter/widgets/BackdropGroup-class.html)). |
| **Max blurred viewport area** | **≤ 18%** of screen pixels (Explore) · **≤ 12%** (Active GPS Navigation) | Keeps GPU convolution fill-rate within < 1.8 ms/frame on mid-tier Adreno 619 / Apple A13 GPUs. |
| **Blur `sigma` ceiling & animation rule** | **iOS: `16.0` · Android: `12.0` · Web: `16px`** · **NEVER animate `sigmaX`/`sigmaY` per frame** | Mutating sigma invalidates the blur shader kernel every frame; animate container `Opacity` or `Scale` instead. |
| **Widget isolation** | Every glass container wrapped in `RepaintBoundary` + clipped via `ClipRSuperellipse` *outside* `BackdropFilter` | Unclipped `BackdropFilter` blurs the entire framebuffer; `RepaintBoundary` prevents map camera ticks from dirtying static child text/icons. |
| **Impeller vs. Skia / OpenGLES** | Primary target: **Impeller** (Metal on iOS, Vulkan on Android API 29+). If device falls back to Skia/OpenGLES on older Android, auto-trigger opaque fallback | Impeller eliminates shader compilation jank ([Flutter Impeller Docs](https://docs.flutter.dev/perf/impeller)); Skia `BackdropFilter` over platform views incurs severe pipeline stalls. |
| **Android `SurfaceView` (`hc`) vs. `TextureView` (`tlhc_hc`) Caveat** | **Critical repo constraint:** Full-screen interactive maps in this codebase explicitly use **`SurfaceView` + `ml.AndroidPlatformViewMode.hc`** (`app/lib/components/base/trail_map.dart:223-253`, `app/lib/routes/navigation_screen.dart:4900`, `app/lib/routes/route_planner_screen.dart:804`) because `TextureView` measured **76% of a CPU core** on `TextureViewRend` during panning (`trail_map.dart:225-227`). **Caveat:** Flutter's `BackdropFilter` **cannot sample pixels from an Android `SurfaceView`** (it blurs only Flutter layers behind it, producing a flat tint over the map hole unless the map is a `TextureView` or **Hybrid Composition++** is enabled on Android 14+ Vulkan via `io.flutter.embedding.android.EnableHcpp`; see [MapLibre Flutter Android Views](https://flutter-maplibre.pages.dev/getting-started/android-views/)). | **Engineering rule:** On Android full-screen `SurfaceView` (`hc`) maps below API 34 HCPP, treat floating map controls as **M3 Expressive translucent tinted surfaces (`surface-raised @ 88%` + specular hairline, NO `BackdropFilter`)**—avoiding both the 76%-core `TextureView` tax and broken empty blurs! On iOS (Metal `UiKitView` compositor) and Android 14+ HCPP (after profiling), enable full live `BackdropFilter.grouped`. On embedded static maps (`embedded: true`, already `TextureView + tlhc_hc` at `trail_map.dart:250-252`), live blur works out of the box. |

---

## 3. Motion Specification

### 3.1 Reference Frameworks

Our motion language synthesizes two 2025–2026 platform standards:
- **Apple HIG Motion** ([developer.apple.com/design/human-interface-guidelines/motion](https://developer.apple.com/design/human-interface-guidelines/motion)): Physics-based spring motion driven by gesture velocity, direct 1:1 finger tracking, purposeful brevity, and tightening/fading transitions when Reduce Motion is active.
- **Material 3 Expressive Motion** ([m3.material.io/styles/motion/overview](https://m3.material.io/styles/motion/overview)): Replaces static cubic-beziers with a **Spatial vs. Effects** spring split (`mass = 1.0`):
  - **Spatial springs** (position, size, sheet snap, capsule morph, heart burst) allow subtle natural overshoot (`ζ < 1.0`). Official M3 Expressive tokens: `fastSpatial` (`ζ=0.6, k=800`), `defaultSpatial` (`ζ=0.8, k=380`), `slowSpatial` (`ζ=0.8, k=200`).
  - **Effects springs** (color, opacity, elevation chart scrubber, scrim fade) are **critically damped (`ζ = 1.0`, zero bounce)**. Official M3 tokens: `fastEffects` (`ζ=1.0, k=3800`), `defaultEffects` (`ζ=1.0, k=1600`), `slowEffects` (`ζ=1.0, k=800`).

---

### 3.2 Duration & Spring Token Table (Flutter + Web CSS)

All damping coefficients (`c = 2·ζ·√(k·m)`), settle times (within `0.2%` of target), and 13-stop CSS `linear()` trajectories below were solved directly from the damped harmonic oscillator differential equation for `mass = 1.0`, matching Flutter's [`SpringDescription.withDampingRatio`](https://api.flutter.dev/flutter/physics/SpringDescription-class.html).

| Token & Interaction | Category | `m` | `k` (Stiffness) | `ζ` (Ratio) | `c` (Damping) | Settle Time | Peak Overshoot | Flutter `SpringDescription` | Web CSS `linear()` & Fallback `cubic-bezier()` |
|---|---|---|---|---|---|---|---|---|---|
| **`motion-micro`**<br>Button press (`scale 0.96`), filter chip select, map control tap | Spatial (Fast) | `1.0` | `800` | `0.72` | `40.73` | `265 ms` | `1.038` (+3.8%) | `SpringDescription.withDampingRatio(mass: 1, stiffness: 800, ratio: 0.72)` | `265ms linear(0, 0.143, 0.415, 0.671, 0.857, 0.969, 1.022, 1.038, 1.035, 1.025, 1.015, 1.007, 1)`<br>Fallback: `200ms cubic-bezier(0.2, 0.9, 0.3, 1.04)` |
| **`motion-burst`**<br>Community double-tap gold heart ("Bravo") burst + haptic | Spatial (Expressive) | `1.0` | `650` | `0.52` | `26.51` | `475 ms` | `1.139` (+13.9%) | `SpringDescription.withDampingRatio(mass: 1, stiffness: 650, ratio: 0.52)` | `475ms linear(0, 0.341, 0.843, 1.11, 1.139, 1.069, 1.004, 0.979, 0.982, 0.994, 1.001, 1.003, 1)`<br>Fallback: `380ms cubic-bezier(0.22, 1.28, 0.36, 1)` |
| **`motion-tab-morph`**<br>Floating tab bar capsule active lozenge morph & search-pill morph | Spatial (Medium) | `1.0` | `480` | `0.78` | `34.18` | `361 ms` | `1.019` (+1.9%) | `SpringDescription.withDampingRatio(mass: 1, stiffness: 480, ratio: 0.78)` | `360ms linear(0, 0.153, 0.43, 0.678, 0.851, 0.952, 1.001, 1.018, 1.019, 1.015, 1.009, 1.005, 1)`<br>Fallback: `300ms cubic-bezier(0.2, 0.9, 0.25, 1.02)` |
| **`motion-sheet-snap`**<br>Bottom sheet transitions (peek ↔ half ↔ full), inheriting fling velocity | Spatial (M3 Default) | `1.0` | `380` | `0.80` | `31.19` | `411 ms` | `1.015` (+1.5%) | `SpringDescription.withDampingRatio(mass: 1, stiffness: 380, ratio: 0.80)` | `410ms linear(0, 0.155, 0.432, 0.677, 0.846, 0.945, 0.994, 1.012, 1.015, 1.012, 1.008, 1.004, 1)`<br>Fallback: `360ms cubic-bezier(0.22, 1, 0.36, 1)` |
| **`motion-feed-snap`**<br>Community vertical full-screen swipe feed page snap | Spatial (Controlled) | `1.0` | `320` | `0.86` | `30.77` | `447 ms` | `1.005` (+0.5%) | `SpringDescription.withDampingRatio(mass: 1, stiffness: 320, ratio: 0.86)` | `445ms linear(0, 0.152, 0.416, 0.649, 0.812, 0.912, 0.966, 0.992, 1.002, 1.005, 1.005, 1.003, 1)`<br>Fallback: `380ms cubic-bezier(0.25, 1, 0.5, 1)` |
| **`motion-pill-toast`**<br>`+6 min` / `-4 min` alternative route pills & *"Schimbi traseul?"* / *"Ai ieșit de pe traseu"* toast | Spatial (Gentle) | `1.0` | `420` | `0.82` | `33.61` | `394 ms` | `1.011` (+1.1%) | `SpringDescription.withDampingRatio(mass: 1, stiffness: 420, ratio: 0.82)` | `395ms linear(0, 0.156, 0.431, 0.672, 0.839, 0.937, 0.986, 1.006, 1.011, 1.01, 1.007, 1.004, 1)`<br>Fallback: `320ms cubic-bezier(0.2, 0.95, 0.3, 1.01)` |
| **`motion-route-scrubber`**<br>Elevation scrubber dot sync on mini-map + route preview draw-in | Effects (Default) | `1.0` | `1600` | `1.00` | `80.00` | `211 ms` | `1.000` (0%) | `SpringDescription.withDampingRatio(mass: 1, stiffness: 1600, ratio: 1.0)` *(route draw: 650 ms `Curves.easeOutCubic`)* | `210ms linear(0, 0.157, 0.41, 0.623, 0.771, 0.866, 0.923, 0.957, 0.976, 0.987, 0.993, 0.996, 1)`<br>Fallback: `200ms cubic-bezier(0.2, 0, 0, 1)` |
| **`motion-effects-fast`**<br>Color/tint state change, chip border fade, hover highlight | Effects (Fast) | `1.0` | `3800` | `1.00` | `123.29` | `137 ms` | `1.000` (0%) | `SpringDescription.withDampingRatio(mass: 1, stiffness: 3800, ratio: 1.0)` | `140ms ease-out` |
| **`motion-effects-slow`**<br>Scrim reveal, light/dark map theme cross-fade, web scroll reveal | Effects (Slow) | `1.0` | `800` | `1.00` | `56.57` | `299 ms` | `1.000` (0%) | `SpringDescription.withDampingRatio(mass: 1, stiffness: 800, ratio: 1.0)` | `300ms ease-out` *(web landing reveal: `500ms cubic-bezier(0.2, 0.8, 0.2, 1)`, translate `16px`)* |

#### Interaction Choreography Details
- **Route drawing & elevation scrubber:** Initial trail polyline reveal animates from start to finish in `650 ms` (`easeOutCubic`, skipped if > 1,500 simplified vertices or reduced-motion). Touching/dragging `ElevationProfile` (`app/lib/components/trail/elevation_profile.dart:273-303`) tracks the finger **1:1 with zero lag** (`duration: Duration.zero` already set at `elevation_profile.dart:785`), while releasing snaps the scrub indicator out via `motion-effects-fast` (`137 ms`) and fires `HapticFeedback.selectionClick()` on peak/waypoint detents.
- **Community feed vertical snap + double-tap gold heart:** Vertical `PageView` uses custom `SpringDescription(mass: 1, stiffness: 320, ratio: 0.86)` physics so cards settle decisively without seasick rebound. Double-tapping pops a gold (`#C9A96E`) heart at touch coordinates using `motion-burst` (`scale 0.4 -> 1.14 -> 1.0`, subtle `±8°` random tilt, `HapticFeedback.mediumImpact()`), holding `180 ms`, then drifting up `24 dp` + fading out over `220 ms` (`motion-effects-fast`).
- **`+N min` alternative route pills & *"Schimbi traseul?"* toast:** Alternative pills scale from `0.85 -> 1.0` + fade in (`motion-pill-toast`, staggered by `45 ms` per alternate) anchored to the midpoint of each alternate line; tapping morphs the tapped pill to solid `primary` while the old route recedes to `map-route-alt`. Off-trail / shortcut toast (*„Schimbi traseul? · −6 min spre Cabana Bâlea”*) drops `16 dp` from the top safe area via `motion-pill-toast` with a `10 s` circular countdown stroke on the `×` dismiss icon; auto-dismiss reverses cleanly in `200 ms` (`motion-effects-fast`).

### 3.3 Reduced-Motion Behavior (Mandatory A11y Contract)

Currently `web/` has **zero** `prefers-reduced-motion` handling ([03-web-audit.md](./03-web-audit.md) §3.7). Both platforms must enforce:
- **Flutter:** Gate every spring and hero transition with `final reduceMotion = MediaQuery.disableAnimationsOf(context);`. When `true`:
  - Replace all Spatial springs (`motion-sheet-snap`, `motion-tab-morph`, `motion-pill-toast`, `motion-burst`) with `120–150 ms` opacity **cross-fade only** (`Curves.linear`), zero overshoot, zero scale zoom.
  - Bottom sheets snap **instantly** to peek/half/full detents upon release (`0 ms` settle) while preserving direct drag tracking.
  - Disable hero image parallax, route draw-in sweep, and camera flyover animations (`jumpCamera` instead of `safeAnimateCamera` in `app/lib/util/map/terrain_3d.dart:54`).
- **Web CSS:**
  ```css
  @media (prefers-reduced-motion: reduce) {
    *, *::before, *::after {
      animation-duration: 0.01ms !important;
      animation-iteration-count: 1 !important;
      transition-duration: 120ms !important;
      transition-timing-function: linear !important;
      scroll-behavior: auto !important;
    }
    .reveal { opacity: 1 !important; transform: none !important; }
  }
  ```

---

## 4. Unified Map Style Specification (Web + Mobile)

### 4.1 Codebase Audit: Current Web vs. Mobile Map Stack

Inspecting both codebases reveals a **critical architectural split** that must be closed so web and mobile share ONE visual map style:

| Dimension | Web (`web/`) | Mobile (`app/`) | Finding / Action |
|---|---|---|---|
| **Base Style Asset** | `web/static/styles/ofm.json` (`90,191 B`, **209 layers**, minified) — default `"OpenFreeMap"` in `web/src/lib/vendor/maplibre-layer-manager/layers.ts:53,597` | `app/assets/map/wanderer_light.json` (`266,389 B`, **72 layers**, unminified) & `app/assets/map/wanderer_dark.json` (`268,727 B`, **72 layers**, unminified) — loaded in `app/lib/provider/map_style_json_provider.dart:98-100` | **Schema mismatch!** Web uses **OpenMapTiles** (`tiles.openfreemap.org/planet`); mobile uses **Protomaps Basemaps** (`__TILE_URL__` -> `/api/v1/map/style-sources` at `web/src/routes/api/v1/map/style-sources/+server.ts:47-53`). |
| **Dark Mode Map Support** | **None.** Always renders light `ofm.json` even when `.dark` is active ([03-web-audit.md](./03-web-audit.md) §5). | Switches between `wanderer_light.json` and `wanderer_dark.json` via `effectiveBrightness(mode)` (`map_style_json_provider.dart:97-105`), though dark palette uses cold navy (`#14161b`, `#2e3248`). | Both web and mobile must switch automatically between `brand-light.json` and `brand-dark.json`. |
| **Hillshade DEM** | `hillshadeSource`: Mapterhorn `https://tiles.mapterhorn.com/tilejson.json` (`minzoom: 7, maxzoom: 12`), exaggeration `0` @ z7.5 → `0.5` @ z9.5 | **Identical** `hillshadeSource` (Mapterhorn `tilejson.json`, `minzoom: 7, maxzoom: 12`), exaggeration `0` @ z7.5 → `0.5` @ z9.5; boosted to `0.8` in 2.5D tilted mode (`app/lib/util/map/terrain_3d.dart:11,83`). | Already aligned! Offline proxy caps DEM at z12 (`app/lib/util/region/proxy_style_rewriter.dart:21,72-77`) and vector at z14 (`proxy_style_rewriter.dart:15,78-82`). |
| **Contour Lines** | **Absent** in `ofm.json` (0 contour layers). | **Absent** in `wanderer_light.json` / `wanderer_dark.json` (0 contour layers). | Biggest outdoor cartography gap on both platforms! Must add 20 m minor + 100 m major contours from Mapterhorn DEM. |
| **Hiking Paths (`roads_other`)** | Default OSM Liberty thin dashes. | Single orange-brown dashed layer `roads_other` (`#b35c1e` light / `#c47a35` dark, `line-dasharray: [3, 2]`, width `0.3` @ z10 → `1.2` @ z14) merging `other` and `path`. | Needs visual hierarchy separating forest roads (`track`), standard hiking paths (`footway`/`path`), and exposed alpine trails (`sac_scale`). |
| **Size Guard Test** | `web/src/lib/util/static_assets_budget.test.ts:43-49` enforces `< 95,000` bytes & `version: 8` on static style JSON. | No size test; pretty-printed JSON wastes ~200 KB per file (`266 KB` raw minifies to ~45 KB!). | Minified 72–85 layer Protomaps style easily lands at **~38–52 KB**, passing the `< 95 KB` budget with > 40 KB headroom! |
| **Hardcoded Overlay Colors** | `layers.ts:372-460` (`#000000`, `#e6c100`), `map_with_elevation_maplibre.svelte:170-177` (`#3549bb` Matplotlib 8-color array), `report_markers.ts` (44 hex), `salvamont-layer.ts` (28 hex), `elevationprofile.ts` (14 hex). | `trail_layer.dart:13` (`#3549bb`), `trail_layer.dart:124,268` (`#ffffff`), `trail_layer.dart:332,336` (`greenAccent`/`redAccent`), `cluster_layer.dart:47,56` (`#242734`), `trail_view_layer.dart:37-38` (`#16A34A`/`#0EA5E9`), `route_segment_layer.dart:119,158,178` (`#3549bb`/`#EF5350`/`#D97706`), `location_marker_layer.dart:12` (`#4285F4` Google blue), `salvamont_map_layer.dart:79,82,98` (`#334155`/`#C8261B`), `nav_map_marker_layers.dart:202-203` (`#DC2626`/`#F59E0B`), `trail_marking_badge.dart:18-24` (raw Tailwind), `elevation_profile.dart:564,613,740` (`#94A3B8`/`#F97316`/`#888899`), `route_switch_banner.dart:121` (`#3549bb`). | All runtime map overlays on both platforms must pull from ONE generated token file (`design_tokens.gen.ts` / `design_tokens.gen.dart`). |

---

### 4.2 Benchmark Study: 6 Outdoor Map Styles & Carpathian Takeaways

| Reference Map | Verified URL | Defining Cartographic Strength | What We Borrow for Carpathian Hiking |
|---|---|---|---|
| **1. komoot** | https://www.komoot.com/features | Ultra-clean route-first visual hierarchy; distinguishes paved, gravel forest road (`drum forestier`), singletrack, and rocky alpine trail by stroke rhythm; suppresses urban clutter. | Keep background low-saturation so active forest-green routes & community highlights jump instantly; visually separate forest tracks from singletrack paths. |
| **2. Mapy.com Outdoor** *(formerly Mapy.cz)* | https://mapy.com/ | Gold-standard Central/Eastern European hiking clarity: official color-coded blazes (red/blue/yellow/green) with high-contrast casing, dense mountain POIs (springs, shelters, passes, benches), warm paper ground + crisp contours. | Borrow the warm sunlit parchment ground, dark-cased yellow trail legibility, and unmistakable peak/hut/spring symbol prioritization. |
| **3. Outdooractive** | https://www.outdooractive.com/en/maps.html | Multi-layer alpine safety system: clean vector base engineered to host steep-slope (`> 30°` avalanche) and winter overlays without muddy color collisions. | Keep our base landcover muted (`≤ 22%` saturation) so `avalancheSlope` (`layers.ts:237-261`), `solarShadows`, and `snowCover` overlays stay readable on top. |
| **4. swisstopo National Maps** | https://www.swisstopo.admin.ch/en/national-maps | Global benchmark for alpine terrain reading: surface-coded contours (warm brown on soil/meadow, charcoal on scree/rock, glacial blue on snow/ice), subtle NW hillshade illumination, razor-sharp typography halos. | Borrow surface-harmonized contour tinting, NW-illuminated green-slate hillshade shadow (never muddy black!), and high-altitude rock/scree separation above 1,800 m (Făgăraș, Retezat, Piatra Craiului). |
| **5. OpenTopoMap** | https://www.opentopomap.org/about | Classic topographic clarity from pure OSM + DEM: 100 m bold index contours with inline elevation labels (`1800 m`), unmistakable forest vs. alpine clearing boundaries, SAC-scale dashed path hierarchy. | Borrow 20 m minor / 100 m bold labeled index contours and distinct `sac_scale` dash rhythms (`T1–T2` steady dashes vs. `T3–T6` tight alpine dots). |
| **6. MapTiler Outdoor** | https://www.maptiler.com/maps/outdoor/ | High-DPI vector crispness across zoom 6–18; smooth exponential width ramps; native light & dark vector parity with upright labels during heading-up rotation. | Borrow clean vector-native scaling, crisp cream/spruce label halos for heading-up GPS navigation, and synchronized Light + Dark style compilation. |

---

### 4.3 Unified Light & Dark Map Style Specification (Layer-by-Layer)

Designed around our evolved Cabinet HUB spruce/cream/gold identity so the map feels like a physical extension of the app chrome, never a pasted third-party widget.

| Layer Group | Protomaps / Vector Source Layer | Light Style Spec (`brand-light.json`) | Dark Style Spec (`brand-dark.json`) | Cartographic Notes (Carpathians) |
|---|---|---|---|---|
| **Background / Earth** | `background` / `earth` | `#EEF2EC` (warm alpine stone-cream) | `#131E1B` (deep spruce night) | Lower luminance than UI cards (`#FAFBF9`), eliminating snow-blind glare. |
| **Landcover: Meadow / Alpine Pasture (`pajiște`)** | `landcover` (`grassland`, `meadow`, `farmland`) | `#DAE5D3` (soft sunlit sage-meadow) | `#182922` (muted pine moss) | Warm yellow-green undertone; distinguishes subalpine clearings cleanly from forest. |
| **Landcover: Scrub / Dwarf Pine (`jnepeniș`)** | `landcover` (`scrub`, `heath`) | `#D0DFC8` (olive-sage tint + subtle stipple @ z ≥ 13) | `#1A2C23` | Critical Carpathian zone (1,600–2,100 m) between tree line and bare ridges. |
| **Landcover: Forest (`pădure`)** | `landcover` (`forest`, `wood`) | `#C4D6C4` (cool-warm spruce sage) | `#1B2E26` (rich night spruce) | Desaturated enough that `#1E5B4F` routes keep **`5.17:1`** contrast (`#5BB2A1` dark = **`5.68:1`**). |
| **Landcover: Alpine Rock / Scree (`grohotiș`)** | `landcover` (`barren`, `rock`, `scree`) | `#E1DDD4` (warm limestone scree) | `#28302D` (slate basalt) | Reads immediately as exposed Carpathian crests (Piatra Craiului, Bucegi, Făgăraș). |
| **Landcover: Glacier / Permanent Snow** | `landcover` (`glacier`) | `#EEF5F5` (outline `#B7D3D4`) | `#273A3B` (outline `#4E7478`) | Gentle teal-tinted ice harmonizes with water. |
| **Water & Rivers** | `water`, `water_river`, `water_stream` | Fill `#B5D4D6` · Rivers/Streams `#8FBBC0` | Fill `#193238` · Rivers/Streams `#274D56` | Desaturated glacial teal—harmonizes with `#225D52` spruce (replaces harsh OSM sky-blue `#9ec1e8`). |
| **National Parks & Reserves** | `landuse` (`national_park`, `nature_reserve`) | Border `#3D7A6D` @ `55%` (inner glow `3 px` @ z ≥ 10), fill `#CFE0CE` @ `25%` | Border `#5BB2A1` @ `45%`, fill `#1F382E` @ `25%` | Clearly bounds Parcul Național Retezat, Piatra Craiului, Ceahlău without obscuring terrain. |
| **Urban / Residential / Buildings** | `landuse` (`urban_area`), `buildings` | Urban `#E8E7E1` · Buildings `#DDD8CE` (outline `#C4BEB2`, opacity `0.55`) | Urban `#1B2422` · Buildings `#25322E` (outline `#33453F`, opacity `0.75`) | Warm stone-grey recedes quietly behind trailheads. |
| **Hillshade (Mapterhorn DEM)** | `hillshade` (`hillshadeSource`, `minzoom: 7`) | Shadow **`#264038`** · Highlight **`#FAFBF6`** · Accent **`#476158`** · Exaggeration `0` @ z7 → `0.42` @ z10 → `0.58` @ z13 (`0.78` in 2.5D tilt) | Shadow **`#050B09`** · Highlight **`#2F4A42`** · Accent **`#182924`** · Exaggeration `0` @ z7 → `0.38` @ z10 → `0.52` @ z13 (`0.72` in 2.5D tilt) | Tinted spruce shadows (never pure black!) preserve readability of paths on steep north faces. |
| **Contour Lines (Minor 20 m / Index 100 m)** | `contours` (`ele % 100 != 0` / `== 0`, z ≥ 11) | Minor: `#8B8270` @ `32%` (`0.6 px`) · Index 100 m: `#726856` @ `58%` (`1.15 px`) + inline `ele` labels `#635948` with `#EEF2EC` halo | Minor: `#6F857D` @ `26%` (`0.6 px`) · Index 100 m: `#8DA69D` @ `48%` (`1.15 px`) + inline `ele` labels `#A7BDB5` with `#131E1B` halo | Warm earthy sepia-stone on light (classic topo feel without clashing with green trails); cool lichen-sage on dark. |
| **Roads: Motorway / Trunk (`autostradă` / DN)** | `roads` (`highway`) | Fill `#E6D3A7` (soft muted gold) · Casing `#C4A566` | Fill `#6B5C3B` · Casing `#2C2618` | Subtle warm gold echoes brand accent without stealing focus from hiking paths. |
| **Roads: Major / Secondary (DJ/DC)** | `roads` (`major_road`, `minor_road`) | Major `#FBF9F4` (casing `#CEC8BC`) · Minor `#F4F2EC` (casing `#D8D3C8`) | Major `#344741` (casing `#15201D`) · Minor `#283833` (casing `#131D1A`) | Quiet structural context for trailhead access. |
| **Forest Roads / Tracks (`drum forestier`)** | `roads` (`kind_detail: track`) | `#826B4D` (`line-dasharray: [5, 2.5]`, `1.2 px` @ z13 → `2.2 px` @ z16) + subtle `#FAFBF8` casing | `#A88D68` (`[5, 2.5]`) + `#131E1B` casing | Long-dash earth-brown reads immediately as wide 4×4/logging road vs. narrow footpath. |
| **Hiking Paths (`potecă` / `sac_scale`)** | `roads` (`path`, `footway`, `steps`) | Standard (`T1–T2`): **`#6D4C2F`** (`[2.5, 2]`, `1.3 px` @ z13 → `2.2 px` @ z16) · Alpine (`T3–T6`): **`#8F3A26`** tight dots (`[1.2, 1.8]`) | Standard: **`#C99A63`** (`[2.5, 2]`) · Alpine: **`#DE7B63`** (`[1.2, 1.8]`) | Instantly distinguishes valley paths from exposed alpine scrambles; crisp `#FAFBF8` / `#131E1B` halo at z ≥ 14. |
| **Labels (Places, Valleys, Rivers)** | `places_*`, `water_*_label`, `roads_labels_*` | Places `#152420` (halo `#F4F6F1` `1.4 px`) · Regions `#4D605A` · Water `#215F73` (italic) | Places `#E6EFEA` (halo `#101A17` `1.5 px`) · Regions `#8EA49C` · Water `#6EB4CA` | Zero cold navy (`#2e3248` eliminated); wide `1.4–1.5 px` halos keep text crisp over hillshade & contours. |
| **Peaks (`vârfuri`) & Huts (`cabane` / `refugii`)** | `pois` (`peak`, `alpine_hut`, `wilderness_hut`, `spring`) | Peak triangle: **`#7D5E24`** + `#FAFBF8` halo, label `Vf. Negoiu 2535 m` in `#152420` · Hut icon: **`#C9A96E`** badge with `#152420` glyph · Springs: `#216178` | Peak triangle: **`#D4B57B`** + `#101A17` halo, label `#EEF3F0` · Hut badge: `#D4B57B` with `#161108` glyph · Springs: `#6BB9D1` | Gold elevates the exact landmarks Carpathian hikers scan for first! |
| **Active Route & Alternatives (Runtime Overlay)** | `trail-route`, `route-segments` | Active: **`#1E5B4F`** (`4.5 px`) + `#FAFBF8` casing (`7.5 px`) + white arrows · Alt: **`#4F746A`** (`3.5 px`) + `#EEF3EE` casing (`6 px`) + `+N min` glass pills | Active: **`#5BB2A1`** (`4.5 px`) + `#0C1714` casing (`7.5 px`) + `#0A1714` arrows · Alt: **`#799C93`** (`3.5 px`) + `#13201C` casing (`6 px`) | Replaces `#3549bb` Matplotlib blue across `trail_layer.dart:13`, `route_segment_layer.dart:119`, and `map_with_elevation_maplibre.svelte:170`. |

#### Romanian Official Trail Markings (`HG 77/2003`) — Safety-Preserving Harmonization

Romanian mountain signage (`bandă`, `cruce`, `triunghi`, `punct` in **red**, **yellow**, **blue** on a **white field**, modeled in `app/lib/util/trail/trail_marking.dart:3-64` and painted in `app/lib/components/trail/page/trail_marking_badge.dart:16-115`) is **safety-critical legal navigation infrastructure**. We MUST NEVER recolor a red stripe to forest green or a blue cross to teal. Instead, we preserve the exact legal hue families while calibrating saturation and mandatory contrast casing so they sit harmoniously over our sage/spruce basemap without harsh neon clash:

| Official Romanian Marking | Current Hardcoded Hex (`trail_marking_badge.dart:18-20`) | Harmonized Map & Badge Hex (Light) | Harmonized Map Overlay Hex (Dark) | Contrast Proof & Mandatory Casing Rule |
|---|---|---|---|---|
| **Roșu** *(Bandă / Cruce / Triunghi / Punct Roșu)* | `#DC2626` | **`#C62E24`** | **`#E55A4E`** | On white `HG 77/2003` plate (`#FFFFFF`): **`5.50:1`** (AA Normal); on meadow `#DAE5D3`: **`4.23:1`** (UI pass). Dark map `#E55A4E` on dark forest `#1B2E26`: **`4.03:1`** (UI pass). Map line uses `1.5 px` `#FAFBF8` casing (Light) / `#101A17` casing (Dark). |
| **Galben** *(Bandă / Cruce / Triunghi / Punct Galben)* | `#EAB308` | **`#D9A414`** | **`#E6B830`** | Pure yellow on white/meadow is intrinsically low-contrast (**`2.27:1`** on `#FFFFFF`, **`1.74:1`** on meadow). **Mandatory rule:** On map polylines, ALWAYS wrap `#D9A414` in a **`1.5 px` warm dark-bronze casing `#3B2E08`** (**`5.87:1`** contrast between fill and casing—identical to Mapy.com's yellow trail legibility trick!); on `TrailMarkingBadge` white plates, draw a `0.75 px` `#7D5E24` outline around yellow shapes so yellow dots/triangles never wash out in sunlight! |
| **Albastru** *(Bandă / Cruce / Triunghi / Punct Albastru)* | `#2563EB` | **`#1E66B8`** | **`#5B9EE8`** | Slightly calmer cobalt-alpine blue (eliminates electric neon `#2563EB`). On `#FFFFFF` plate: **`5.76:1`** (AA Normal); on meadow: **`4.42:1`** (UI pass); Dark `#5B9EE8` on dark forest `#1B2E26`: **`5.12:1`** (AA Normal). |

*(Secondary OSM/Waymarked colors in `trail_marking_badge.dart:21-24` harmonize cleanly: `green` -> `#246C48`, `black` -> `#152420`, `orange` -> `#C25E14`, `white` plate border -> `#748881` instead of pale `#CBD5E1` at `trail_marking_badge.dart:62`.)*

---

### 4.4 Single Source of Truth Architecture (Web + Mobile)

To guarantee 100% visual parity between web (`web/`) and mobile (`app/`) while respecting offline PMTiles caching (`app/lib/util/region/proxy_style_rewriter.dart`) and web's 95 KB budget test (`web/src/lib/util/static_assets_budget.test.ts:43-49`):

```text
design/
├── tokens.json                         # Canonical Light, Dark & Sun semantic tokens (colors, motion, radii, glass)
├── map/
│   ├── brand-style.template.json       # ONE Protomaps v4 + Mapterhorn DEM + Contours MapLibre GL v8 template
│   └── palette-light-dark.json         # Map layer color tokens (Light + Dark)
└── scripts/
    └── build-visual-tokens.mjs         # Deterministic generator (runs in CI + prebuild)
        ├── → web/static/styles/brand-light.json       (minified ~42 KB < 95 KB budget!)
        ├── → web/static/styles/brand-dark.json        (minified ~42 KB < 95 KB budget!)
        ├── → app/assets/styles/brand-light.json       (minified, keeps __TILE_URL__ / __GLYPH_URL__ / __SPRITE_URL__)
        ├── → app/assets/styles/brand-dark.json        (minified, keeps __TILE_URL__ / __GLYPH_URL__ / __SPRITE_URL__)
        ├── → web/src/css/tokens.gen.css               (Tailwind 4 @theme + .light / .dark RGB triplets + linear() springs)
        ├── → web/src/lib/config/map_colors.gen.ts     (Typed MapLibre overlay hexes for TS layers & elevation charts)
        └── → app/lib/theme/design_tokens.gen.dart     (Typed Flutter OutdoorTokens + MapOverlayColors + SpringTokens)
```

**Closing the OpenMapTiles vs. Protomaps Split:**
1. **Unify Web onto Protomaps Basemaps** (the schema mobile already uses via `web/src/routes/api/v1/map/style-sources/+server.ts:47-53`):
   - Authenticated `/map` and trail pages resolve tile/glyph/sprite endpoints from `/api/v1/map/style-sources` (or a public Romania PMTiles CDN origin when `TILE_SERVER_URL` is configured—note `+server.ts:41` already allows unauthenticated `GET` whenever `TILE_SERVER_URL` is set!).
   - Because the Protomaps style has ~76 layers (vs. 209 in `ofm.json`), minified `brand-light.json` and `brand-dark.json` weigh **~42–50 KB** each—cutting `app/assets/map/` by ~80% (from 535 KB combined down to ~95 KB!) and staying comfortably under `web/src/lib/util/static_assets_budget.test.ts:45`'s `95,000 B` ceiling.
   - Keep `ofm.json` only as a named fallback entry in `layers.ts:52` if an operator deploys without `TILE_SERVER_URL`/`PROTOMAPS_API_KEY`.
2. **Adding Contours without Bloating Style JSON:**
   - **Web:** Use `maplibre-contour` (client-side vector contour generation directly from the *already configured* Mapterhorn `raster-dem` tiles—zero new tile host!).
   - **Mobile:** Pre-generate a lightweight Romania contour PMTiles layer (`contours` source, z11–z14, 20 m interval) inside the existing `db/services/tiles/generator.go` offline pipeline (`proxy_style_rewriter.dart:9`) so contours work 100% offline in the Carpathians.
3. **Runtime Overlays Reading Shared Tokens:**
   - **Flutter:** `TrailLayer` (`trail_layer.dart:13`), `ClusterLayer` (`cluster_layer.dart:47`), `RouteSegmentLayer` (`route_segment_layer.dart:119`), `LocationPuck` (`location_marker_layer.dart:12`), `SalvamontMapLayer` (`salvamont_map_layer.dart:79`), `NavLiveCommunityMarkerLayer` (`nav_map_marker_layers.dart:202`), and `ElevationProfile` (`elevation_profile.dart:564`) all read `MapOverlayColors.of(context)` from `design_tokens.gen.dart` instead of hardcoded hex constants.
   - **Web:** `trail-layer.ts`, `cluster-layer.ts`, `salvamont-layer.ts`, `report_markers.ts`, `elevationprofile.ts`, and `map_with_elevation_maplibre.svelte:170-177` import `getMapOverlayColors(theme)` from `map_colors.gen.ts` (replacing the 8-color Matplotlib array with harmonized forest, spruce, burnished gold, glacial info, terracotta, alpine plum, moss, and slate ink).

---

## 5. Typography Evaluation (Romanian Diacritics + Sunlight Legibility)

### 5.1 Current Font Bundling Audit (Empirical Binary Inspection)

Codebase & binary TTF inspection of our existing **IBM Plex Sans** setup:
- **Mobile (`app/pubspec.yaml:97-114`):** Declares 6 static TTF weights (`Thin 100`, `Light 300`, `Regular 400`, `Medium 500`, `SemiBold 600`, `Bold 700` — `~176–179 KB` each, `~1.06 MB` bundled). *Audit note:* `app/assets/fonts/IBMPlexSans/` actually holds **14 TTF files** (~2.54 MB on disk, including 8 undeclared Italic/ExtraLight weights), plus `app/assets/fonts/NotoSans/NotoSans-Regular.ttf` (`629 KB`) used solely because `cluster_layer.dart:80` requests `'text-font': ['Noto Sans Regular']`.
- **Web (`web/src/css/app.css:35,51-99`):** Self-hosts 5 WOFF2 weights (`Regular 400` 55.4 KB, `Italic 400` 59.5 KB, `Medium 500` 58.8 KB, `SemiBold 600` 59.2 KB, `Bold 700` 55.4 KB; total `~288 KB`, all guarded `< 95 KB` per file by `web/src/lib/util/static_assets_budget.test.ts:27-41`).
- **Binary OpenType Verification (`IBMPlexSans-Regular.ttf` & `IBMPlexSans-Bold.ttf`):**
  - **Metrics:** `UPEM = 1000`, `xHeight = 516` (`0.516` of em, `73.9%` of capHeight `698`) in Regular; `xHeight = 525` (`0.525`) in Bold.
  - **Romanian Diacritics:** **100% native comma-below coverage** with distinct glyph IDs separate from Turkish cedilla: `ă` (GID 183), `Ă` (373), `â` (185), `Â` (375), `î` (270), `Î` (432), **`ș` (GID 326)** vs. `ş` (324), **`Ș` (486)**, **`ț` (GID 332)** vs. `ţ` (333), **`Ț` (490)**, plus `locl` OpenType feature table.
  - **Tabular Numerals (`tnum`) Discovery:** Binary `hmtx` inspection confirms **all ten default digits `0–9` already share an identical `600`-unit advance width** (`{'0': 600, '1': 600, ..., '9': 600}`)! IBM Plex Sans numerals are **tabular by default** without even needing GSUB substitution—meaning live GPS pace, altitude, and ETA readouts (`app/lib/theme/outdoor_tokens.dart:191-192`) **never jitter horizontally** even on platforms where `FontFeature.tabularFigures()` isn't explicitly applied.

---

### 5.2 Head-to-Head Evaluation: IBM Plex Sans vs. 3 Alternatives (+ Display Pairing)

| Criterion | **IBM Plex Sans** *(Current)* | **Plus Jakarta Sans** | **Inter** | **Bricolage Grotesque** | **Fraunces** *(Display Pairing Candidate)* |
|---|---|---|---|---|---|
| **Google Fonts URL** | https://fonts.google.com/specimen/IBM+Plex+Sans | https://fonts.google.com/specimen/Plus+Jakarta+Sans | https://fonts.google.com/specimen/Inter | https://fonts.google.com/specimen/Bricolage+Grotesque | https://fonts.google.com/specimen/Fraunces |
| **Classification & Mood** | Neo-grotesque with humanist warmth & crisp geometric precision; technical-yet-approachable outdoor instrument feel | Warm, friendly geometric sans inspired by 1930s Neuzeit Grotesk; soft rounded personality | Pure neo-grotesque UI standard; ultra-neutral, slightly clinical/tech-SaaS | Expressive French-British grotesque with organic ink-trap quirks; warm editorial personality | Variable Old-Style soft-serif (`opsz`, `SOFT`, `wght`); artisanal alpine-guidebook warmth |
| **Romanian `ș` (U+0219) & `ț` (U+021B)** | **Native comma-below** (verified in repo TTFs: GID 326/332 + `locl`; zero cedilla fallback) | **Native comma-below** + Romanian `locl` feature | **Native comma-below** + Romanian `locl` feature | **Native comma-below** + full Latin Extended coverage | **Native comma-below** + Romanian `locl` feature |
| **Tabular Numerals (`tnum`)** | **Tabular by default (`600` units for `0–9`)!** Zero jitter out of the box | Proportional default; explicit `tnum` (600 units) supported | Proportional default; explicit `tnum` supported | Proportional default; explicit `tnum` supported across variable axes | Proportional default; old-style/tabular options (not suited for HUD telemetry) |
| **x-Height & Sunlight Aperture Legibility** | **Excellent:** `0.516` x-height, wide open apertures (`c, e, s, a`), distinct `I / l / 1`, unmistakable `0` (slashed zero `zero` feature available) | **Very good:** Tall x-height (~`0.53`), open counters, though tighter apertures on `a`/`e` and rounder `0`/`O` in harsh glare | **Excellent:** Very tall x-height (~`0.54`), engineered for small screens; `I/l/1` requires `cv11`/`ss01` disambiguation | **Good for display, noisy at 11–12 px:** Variable quirkiness reduces instant scan speed in dense navigation HUDs | **Display only (≥ 24 px):** Soft serifs shine at headline sizes (`opsz: 72–144`), poor for 11 px map HUDs |
| **Weight Range & Variable Support** | 100–700 + Italics (Static TTF/WOFF2; variable available upstream) | 200–800 + Italics (Variable TTF/WOFF2) | 100–900 + Italics (Variable TTF/WOFF2) | 200–800 (`opsz`, `wdth`, `wght` Variable) | 100–900 (`opsz`, `SOFT`, `WONK` Variable) |
| **Bundle Impact (Web WOFF2 / Mobile)** | **Already bundled!** 5 WOFF2 = `288 KB` (each `< 60 KB`, passes 95 KB test); Mobile: trim to 4 weights (`400, 500, 600, 700`) = `706 KB` | Variable Latin+LatExt WOFF2 `~48 KB`; Mobile Variable TTF `~130 KB` (or 4 static `~320 KB`) | Variable Latin+LatExt WOFF2 `~110 KB` (exceeds single-file 95 KB test unless subsetted) | Variable Latin+LatExt WOFF2 `~72 KB`; Mobile Variable TTF `~210 KB` | Subsetted Display-only (`400..700`, `opsz`, Latin+LatExt) WOFF2 **`~38–48 KB`** (passes 95 KB test!) |
| **Warmth vs. Outdoor Rigor** | High rigor + subtle humanist warmth (matches topo instrumentation & Cabinet HUB clarity) | Warmest UI sans, slightly consumer-fintech feel | Coldest / most generic ("every SaaS app") | Very warm & distinctive, best for headings rather than dense GPS numbers | Highest editorial warmth & Carpathian heritage feel when paired with IBM Plex Sans |

---

### 5.3 Romanian Diacritic & Telemetry Stress-Test Specimens

All typography implementations (web + Flutter + MapLibre glyphs) MUST be QA-verified against these exact Romanian strings covering **all 10 Romanian diacritics (`ă, â, î, ș, ț, Ă, Â, Î, Ș, Ț`)**, uppercase diacritic line-height clearance (preventing clipped `Ă`/`Â`/`Î` circumflexes/breves inside tight pills), and live tabular telemetry:

- **Marketing Hero / Trail Detail Headline (`Fraunces` 600, `-0.02em` tracking):**
  > *„Întoarce-te în Munții Carpați — șapte creste, fără griji, și offline.”*
  > *„Vârful Moldoveanu prin Viștea Mare — Ăsta-i traseul tău de vară”*
- **All-Caps / Pill Label Diacritic Clearance Test (`IBM Plex Sans` 600, `12–13 px`):**
  > `ÎNCEPE TRASEUL` · `ȘAUA CAPREI` · `ȚARCU` · `ÂNCORARE GPS` · `ĂSTA E DRUMUL` · `CAUTĂ ÎN ZONA ASTA`
- **Active Navigation Toast & Safety Copy (`IBM Plex Sans` 500/600, `14–15 px`):**
  > *„Ai ieșit de pe traseu cu 42 m — întoarce-te spre stânga pe marcajul Bandă Roșie.”*
  > *„Schimbi traseul? Variantă mai scurtă cu −6 min spre Cabana Bâlea.”*
  > *„Apelează Salvamont 0SALVAMONT · Poziție: 45°35'58"N, 24°44'10"E · Altitudine: 2.544 m”*
- **Tabular Telemetry Strip (`IBM Plex Sans` 600, `tnum` default `600`-unit width):**
  > `14,8 km` · `+1.140 m` · `−980 m` · `5h 20m` · `Panta +18,4%` · `Apus 20:47`

---

### 5.4 Final Typography Recommendation

**Decision: Keep `IBM Plex Sans` as the primary UI, Navigation, Telemetry & Map Sans + pair with `Fraunces` (Soft Serif, `SOFT=50`, `WONK=0`) for Editorial Display Headlines.**

1. **Why keep `IBM Plex Sans` for all functional UI (instead of switching to Inter or Plus Jakarta Sans):**
   - **Zero-jitter telemetry out of the box:** Verified `600`-unit monospaced default figures mean distances, altitudes, slopes, and countdowns never wobble during active mountain hikes.
   - **Superior glare disambiguation:** Open apertures, clear `I/l/1` distinction, and clean comma-below `ș`/`ț` remain legible at arm's length in bright alpine sunlight.
   - **Zero migration churn & instant budget compliance:** Already self-hosted, passing `web/src/lib/util/static_assets_budget.test.ts:27-41`, and verified across all 10 Romanian diacritics.
   - **Asset cleanup win:** Prune `Thin 100` and `Light 300` from `app/pubspec.yaml:101-104` (thin strokes vanish in outdoor glare anyway!) and delete the 8 unused Italic/ExtraLight TTF files sitting in `app/assets/fonts/IBMPlexSans/` to reclaim **~1.8 MB** from the mobile repo/bundle; standardize on **4 weights (`400, 500, 600, 700`)** on mobile + `400 Italic` on web.
2. **Why pair `Fraunces` ONLY for Display Headlines (Web Marketing + Trail Detail Hero + Carpathian Passport Headers):**
   - Gives the brand the unmistakable **warm, human, storybook-Carpathian soul** requested for the redesign—elevating our site and trail titles far above generic tech-utility hiking apps (and directly aligning with [04-mobbin-patterns.md](./04-mobbin-patterns.md) §2 & §8's recommendation for a serif display face on cream).
   - Tightly scoped to `H1`/`H2` (`≥ 26 px`), loaded as a single subsetted Latin + Latin-Extended variable WOFF2 (`~42 KB`, preloaded on marketing routes only, staying under the 95 KB budget), and bundled on mobile as 1 variable or 2 static weights (`SemiBold 600`, `Bold 700` ≈ `140 KB` total) used strictly for trail titles and Passport massif cards—**never** in navigation HUDs, lists, or buttons.
3. **Fallback Option (Zero-New-Font Mobile):** If keeping mobile APK/IPA footprint minimal is prioritized over editorial warmth inside the app, use **Fraunces** on the marketing website `(site)` routes and pure **IBM Plex Sans** (with tighter `-0.025em` display tracking at `SemiBold 600` / `Bold 700`) inside the Flutter app.

---

## 6. Verified References

### External Design, Platform & Cartography Standards
- **WCAG 2.1 Contrast (Minimum — SC 1.4.3):** https://www.w3.org/TR/WCAG21/#contrast-minimum
- **WCAG 2.1 Non-text Contrast (SC 1.4.11):** https://www.w3.org/TR/WCAG21/#non-text-contrast
- **WCAG 2.1 Relative Luminance Definition:** https://www.w3.org/TR/WCAG21/#dfn-relative-luminance
- **Apple HIG — Materials (Liquid Glass):** https://developer.apple.com/design/human-interface-guidelines/materials
- **Apple HIG — Motion:** https://developer.apple.com/design/human-interface-guidelines/motion
- **Apple Developer — Adopting Liquid Glass:** https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass
- **Apple SwiftUI — `View.glassEffect(_:in:)`:** https://developer.apple.com/documentation/swiftui/view/glasseffect(_:in:)
- **WWDC25 Session 219 — Build a SwiftUI app with the new design:** https://developer.apple.com/videos/play/wwdc2025/219/
- **WWDC25 Session 356 — Get to know the new design system:** https://developer.apple.com/videos/play/wwdc2025/356/
- **Material Design 3 — Motion Overview (Expressive Spatial & Effects Springs):** https://m3.material.io/styles/motion/overview
- **Material Design 3 — Building with M3 Expressive:** https://m3.material.io/blog/building-with-m3-expressive
- **Android Developers — `RenderEffect` API Reference (API 31+):** https://developer.android.com/reference/android/graphics/RenderEffect
- **Android Developers — RenderEffect Blur Guide:** https://developer.android.com/develop/ui/views/graphics/render-effect
- **Flutter API — `ClipRSuperellipse`:** https://api.flutter.dev/flutter/widgets/ClipRSuperellipse-class.html
- **Flutter API — `BackdropGroup`:** https://api.flutter.dev/flutter/widgets/BackdropGroup-class.html
- **Flutter API — `BackdropFilter`:** https://api.flutter.dev/flutter/widgets/BackdropFilter-class.html
- **Flutter API — `SpringDescription`:** https://api.flutter.dev/flutter/physics/SpringDescription-class.html
- **Flutter Docs — Impeller Rendering Engine:** https://docs.flutter.dev/perf/impeller
- **MapLibre Flutter — Android Views (`SurfaceView`, `TextureView`, `HCPP`):** https://flutter-maplibre.pages.dev/getting-started/android-views/
- **pub.dev — `liquid_glass_renderer`:** https://pub.dev/packages/liquid_glass_renderer
- **pub.dev — `oc_liquid_glass`:** https://pub.dev/packages/oc_liquid_glass
- **pub.dev — `cupertino_native`:** https://pub.dev/packages/cupertino_native
- **pub.dev — `glassmorphism`:** https://pub.dev/packages/glassmorphism
- **komoot Features & Surface-Aware Maps:** https://www.komoot.com/features
- **Mapy.com Outdoor Maps:** https://mapy.com/
- **Outdooractive Official & Vector Maps:** https://www.outdooractive.com/en/maps.html
- **swisstopo National Maps (Swiss-Style Cartography):** https://www.swisstopo.admin.ch/en/national-maps
- **OpenTopoMap Documentation:** https://www.opentopomap.org/about
- **MapTiler Outdoor Vector Style:** https://www.maptiler.com/maps/outdoor/
- **Google Fonts — IBM Plex Sans:** https://fonts.google.com/specimen/IBM+Plex+Sans
- **Google Fonts — Plus Jakarta Sans:** https://fonts.google.com/specimen/Plus+Jakarta+Sans
- **Google Fonts — Inter:** https://fonts.google.com/specimen/Inter
- **Google Fonts — Bricolage Grotesque:** https://fonts.google.com/specimen/Bricolage+Grotesque
- **Google Fonts — Fraunces:** https://fonts.google.com/specimen/Fraunces

### Verified Codebase Locations
- Web CSS tokens & fonts: `web/src/css/app.css:14-99`, `web/src/css/theme.css:1-63`
- Web static budget test: `web/src/lib/util/static_assets_budget.test.ts:27-50`
- Web map styles & layers: `web/static/styles/ofm.json`, `web/src/lib/vendor/maplibre-layer-manager/layers.ts:52-135,303-584,597`, `web/src/routes/api/v1/map/style-sources/+server.ts:39-61`
- Mobile theme & tokens: `app/lib/theme/theme.dart:8-155`, `app/lib/theme/colors.dart:3-28`, `app/lib/theme/outdoor_tokens.dart:10-209`
- Mobile font declarations: `app/pubspec.yaml:97-114`, `app/assets/fonts/IBMPlexSans/`
- Mobile map styles & offline proxy: `app/assets/map/wanderer_light.json`, `app/assets/map/wanderer_dark.json`, `app/lib/provider/map_style_json_provider.dart:91-158`, `app/lib/util/region/proxy_style_rewriter.dart:15-88`, `app/lib/util/map/terrain_3d.dart:11,52-90`
- Mobile MapLibre view mode & overlay colors: `app/lib/components/base/trail_map.dart:221-254`, `app/lib/components/base/trail_collection_map.dart:232-236`, `app/lib/routes/navigation_screen.dart:4900`, `app/lib/components/map/trail_layer.dart:13,115-143,261-277,330-337`, `app/lib/components/map/cluster_layer.dart:30-87`, `app/lib/components/map/trail_view_layer.dart:37-38`, `app/lib/components/map/route_segment_layer.dart:86-183`, `app/lib/components/map/location_marker_layer.dart:12,88,124,168`, `app/lib/components/map/salvamont_map_layer.dart:79-99`, `app/lib/components/navigation/nav_map_marker_layers.dart:202-204`, `app/lib/components/trail/page/trail_marking_badge.dart:16-65`, `app/lib/util/trail/trail_marking.dart:3-64`, `app/lib/components/trail/elevation_profile.dart:564,613,740,785`
