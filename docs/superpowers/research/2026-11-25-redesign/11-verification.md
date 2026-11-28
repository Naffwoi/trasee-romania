# 11 — Verification of the Antigravity redesign research (R1–R8)

Date: 2026-11-26. Verified by Claude with three independent agents. Details: `11a-verify-code.md` (02, 07, 08), `11b-verify-brand-visual.md` (05, 06, 09 + hiiko gap-fill), `11c-verify-web-synthesis.md` (10, 00, Salvamont figures + "De ce?" SOS gap-fill).

## Verdict per report

| Report | Accuracy | Coverage | Usable as input? |
|---|---|---|---|
| 02 app audit | 88% of 50 code claims | Full | Yes, with corrected counts |
| 07 navigation | 99% of 36 claims | Full | Code reading yes; design too heavy, thresholds too tight |
| 08 community | 91% of 33 claims | Partial (no comments model) | Yes, minus the EXIF-leak claim |
| 05 name/domains | — | **Missed the decision** (Urmea instead of hiiko) | Replaced by 11b §3 |
| 06 logo | — | **Wrong name** (Urmea/Culmi/Urcăm) | Only general icon rules reusable |
| 09 visual system | 78/78 contrast ratios correct | Full | Yes, but **gold removed** by owner (2026-11-26) |
| 10 website | ~25 web code claims correct | "De ce?" **health-focused, wrong** | Replaced by 11c SOS cards |
| 00 synthesis | — | Full | Decisions 1, 2, 9 (De ce), 10 and Wave R6 obsolete |

## Owner decisions that override the research

1. Name: **hiiko**, lowercase. (05, 06, 00 recommended Urmea.)
2. "De ce?" = the app's SOS and safety functions, not health benefits.
3. Visual style: **AllTrails-like** category standard; craft bar AllTrails, Strava, Apple Maps. **No gold.** Logo: minimalist, continuous-line, cute.
4. Same design on iPhone and Android.

## Corrections to carry into the implementation plan

- **Counts (02):** IconButtons without tooltip 114/150 (not 90/126); AnimationControllers 11 (not 23); `Card(` 19 (not 169). The `onSecondary` 1.24:1 bug is real but unused → Medium. Only 3 of the "7 overlaps" (navigation screen) are unconditional.
- **Privacy (08):** the app's normal publish flow already strips EXIF and bakes rotation (`tour_publish_provider.dart:73-105, 311-321`). The leak is only via trail editor, web or API uploads. Photos are capped at 1280 px.
- **Glass on Android:** blur cannot sample the MapLibre native view on Android (02 is right, 07 is wrong). Over the map on Android use tinted translucent fills without blur; real blur only over Flutter-drawn content (feed, sheets).
- **Navigation (07):** keep the bug finds (fitness pace never passed: `initialPaceFactor` unset; dropped turn steps `navigation_screen.dart:5066-5073`; detector thresholds `alternate_route_detector.dart:42-45`). Replace the `.rograph` pipeline and 7-state machine with: junctions from the catalog GPX already in massif packs + the existing manual trail-switch code, 3 states. Off-route thresholds must stay ≥ the current 35 m to avoid false prompts in forest.
- **Community (08):** start by reusing `summit_logs` + `trails` for the feed; a dedicated `community_posts` collection is a later step.
- **Map style (09):** landcover kinds must match the repo's Protomaps style (`grassland`, `barren`, `scrub`, `farmland`, `glacier`, `urban_area`); `sac_scale` availability unconfirmed; web Protomaps needs an API key or self-hosted tiles.
- **Salvamont 2025:** 7,247 interventions and 8,025 people saved are correct (official PDFs). "+11.3%" applies to interventions only; people +6.1%. No official national split by cause exists: don't publish cause percentages.
- **Not shipped, don't claim on the website:** satellite messaging, automatic "overdue" alert to a contact, live darkness alert during navigation, avalanche forecast (it's slope colouring). Bluetooth SOS reaches Salvamont only if a nearby phone has signal.
- **Dead/unverified sources:** `flutter-maplibre.pages.dev` (404, cited in 00); Strava user count is 200M per Strava; several sources blocked (403) and unverified.

## hiiko name check (from 11b §3)

- Domains free on 2026-11-25 ~22:10 UTC: **hiiko.ro, hiiko.app, hiiko.eu, hiiko.dev**. hiiko.com held (registrar eName, renewed to 2027-07-15, not resolving, no sale listing found).
- Stores: no app named exactly "hiiko". **Phonetic risk:** "Hiko - Collect summits" (a hiking app, 2026) and "Hiko-3D" (hiking tracks navigation) exist. Owner should weigh this before registering a trademark.
- EUIPO / TMview / OSIM and social handles must be checked manually (automated checks blocked or meaningless).
- Pronunciation to decide: "hii-ko" vs "hai-ko".
