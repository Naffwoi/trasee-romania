# 04 - Mobbin UI pattern research

Date: 2026-11-25. Source: Mobbin MCP (search_screens / search_flows / search_sections, read-only, nothing saved or commented).
Legend: **[Mobbin]** = screen was returned and visually inspected. **[Own knowledge]** = not returned by Mobbin (search returned nothing or the app was not surfaced); from general knowledge, unverified.
URLs are Mobbin canonical links (utm params stripped; prefix with https://mobbin.com).

Context: Romanian hiking/orientation app (Flutter, iOS+Android) + premium website. Warm earthy green / cream / gold, iOS 26 Liquid Glass, smooth motion, plain Romanian labels, icon-only actions, minimal SOS.

---
## 1. Map home: search + filter chips + bottom sheet of trails

Best screens
1. **AllTrails - Explore** [Mobbin] /screens/9bdfdc8b-df34-4b03-b5f1-c9b8b3ccacf7 - Map fills the screen; a rounded sheet holds "Map area" search, a horizontally scrolling chip row (All / Difficulty / Length / Elevation) and the tab bar. Everything sits in ONE card, so the map stays visible. Contour-style basemap, trail labels as white pills.
2. **komoot - Routes** [Mobbin] /screens/382f98bb-a064-4260-a17d-e4410ff22ac2 - Closest to our palette: cream sheet, dark-green text, floating white search pill with "Plan new", activity selector + "within 10 mi" + Filters as pills, drag handle, "208 hikes" count and a big photo card with difficulty tag (Moderate) peeking from below.
3. **Strava - Maps (routes)** [Mobbin] /screens/b43e121a-9eb8-47f7-b0f9-acd5b25df0d1 - Search pill with activity icon + clear (x); chip row (Routes, Length, Elevation, Surface, Difficulty); floating glass-ish round map buttons (layers, 3D, locate); ONE selected-route card (photo thumb, Easy tag, 3.97 km, 19 m, bookmark) over a collapsed "1 Route" sheet.
4. **Slopes - Resorts** [Mobbin] /screens/80cbcd89-0938-450a-9494-91c3c6b8916e - Dark translucent sheet with search + Popular/Recent list rows; 2D/3D and layers as a single vertical pill. Good for a "recent / popular massifs" list state.
5. **Meetup - Search this area** [Mobbin] /screens/51be1ff0-2146-486d-9c1a-6d89ff7747d3 - "Search this area" floating pill + "Back to list" pill + horizontal peek card carousel. Good for the pan-the-map-to-refresh interaction.

What makes them good: one sheet with three snap points (peek / half / full); chips are a single scrollable row; map controls stay on the right edge, away from the thumb zone of the sheet; result count is shown in the sheet header.

Recommendation: Full-bleed map, top floating glass search pill (leading icon, trailing filter icon only, no text button). Beneath it ONE row of 4-5 chips (Dificultate, Lungime, Durata, Masiv, Aproape de mine). Bottom sheet with 3 snaps: peek (count "208 trasee" + handle), half (cards with photo, difficulty dot, km / ascent / time), full (list). Selecting a pin swaps the sheet content to a single Strava-style card. "Cauta in zona asta" pill appears only after panning. Fall back to the app logo image on cards without a photo (already shipped).

---
## 2. Trail / route detail page

Best screens
1. **AllTrails - detail, photo carousel** [Mobbin] /screens/1d6f0f17-ff09-4787-8b8f-5d9c93c22810 - Full-bleed hero with page dots, translucent circular back/share/heart/more buttons, small map thumbnail inset bottom-right of the photo, rating + difficulty dot + location line, 4-column stat strip (length / elev. gain / est. time / route type), description clamped with "Show more", sticky bottom bar (green Download pill + heart + Map).
2. **AllTrails - detail, overflow menu** [Mobbin] /screens/0966b383-dedc-42fc-a223-8ff0cce22f32 - Secondary actions (Mark as completed, Send to device, Export, Invite friends) in a frosted glass popover instead of cluttering the page.
3. **AllTrails - route sheet with elevation profile** [Mobbin] /screens/adafd69f-6f1d-4bd2-b5eb-b14812fda55f - Compact title, 4 inline stats, black-line elevation chart with min/max labels, settings-style rows (Activity, On-trail directions, Trail conditions, Live share), sticky Download + Start.
4. **AllTrails - older detail** [Mobbin] /screens/917faa12-6104-487c-a813-211b5d76dc4b - 3-column stat strip with hairline dividers; shows the clean divider-only stat style.
5. **AllTrails - custom route** [Mobbin] /screens/dfd74bd5-7c9d-4a02-95f1-6cea04f7bb8c - Shows the pattern for user-made routes ("Created by you") with the same stat strip.

What makes them good: hero is 45-50% of the screen; stats are dividers not boxes; one primary CTA that is visibly the brightest element; everything else is icons.

Recommendation: Hero photo (parallax, page dots) with glass back / share / save circles. Title in a serif display face on cream. Stat strip: Lungime, Urcare, Durata, Dificultate with hairline dividers, gold only on difficulty dot. Elevation profile in green fill with a scrubber that moves a dot on the mini-map. Sticky glass bottom bar: gold "Porneste" primary, icon-only download + save. Weather / conditions / Salvamont as settings-style rows below. Overflow actions in a glass menu.

---
## 3. Active navigation: alternatives (+N min), reroute prompts, compact status strip

Mobbin returned no result for the "reroute prompt" query (empty set), so the prompt pattern below is partly [Own knowledge].

Best screens
1. **Apple Maps - Directions** [Mobbin] /screens/579c8b7d-ef57-4855-a9d0-9ff4c7f86289 - Alternatives drawn on map with time pills: selected "19 min Fastest" in solid blue, others "20 min", "21 min" in white pills. Frosted glass directions sheet (Liquid Glass). The reference for the "+N min" feel.
2. **Google Maps - route overview** [Mobbin] /screens/9fae97f1-4455-4041-bb5a-d8af97e4e4b0 - Selected route pill dark blue, alternates grey; sheet says "Fastest route, despite heavier traffic"; Start / Steps / Save as three pills.
3. **Transit - route with alternatives** [Mobbin] /screens/c88b39a9-350c-4467-86ab-1baf574bc4f5 - Green palette very close to ours: duration pills on each route, bottom card "1 h 04 min / Arrive at 6:56 AM", segmented safe-route bar ("94% on safe routes"), elevation chips, and a separate floating next-instruction card.
4. **Grab Driver - active nav** [Mobbin] /screens/ce69027e-f93d-4df7-a459-1af7bf8d6a94 - Compact: floating maneuver chip top-left ("1.5 km"), route pill on map, thin bottom bar with ETA and a single Navigate button; a small "Safety Centre" pill top-right.
5. **Rivian / Marriott route screens** [Mobbin] /screens/475b81eb-7800-42d9-9624-da47c3d947fd , /screens/b9d93933-0dd9-4a52-8365-7a120253d319 - Route summary sheet with a one-line status banner at the bottom ("6 charging stops").

Recommendation: Active mode = three layers only: (a) top-left maneuver chip (arrow + distance), (b) bottom thin status strip (remaining km - time - ascent, tap to expand to elevation panel), (c) map. Alternatives: pills on the line, selected one filled green with duration, others cream/grey showing "+6 min" or "-4 min" relative to current; tap to switch, auto-dismiss after ~10 s. Reroute: non-modal glass toast at the top ("Ai iesit de pe traseu - Recalculeaza" with a primary icon button and an x); never a blocking dialog; count-down ring on the x for auto-keep. Haptic on appearance. Off-trail alert uses gold (warning), not red.

---
## 4. Vertical full-screen swipe feed

Best screens
1. **TikTok - For You** [Mobbin] /screens/3ffa09cf-0ba3-46fd-bf1d-22e3fdc31541 - Canonical: right rail (avatar+follow, like with count, comment, bookmark, share), bottom-left username + caption + hashtags + sound, thin bottom tab bar, top text tabs.
2. **Instagram - Reels** [Mobbin] /screens/04ad8bc0-e993-4a42-a869-145a1a462713 - Same rail but lighter; bottom-left author row with Follow pill and 1-line truncated caption ("..." for more); "Not interested / Interested" prompt as an overlay.
3. **YouTube - Shorts** [Mobbin] /screens/5af0915b-bced-4ce0-8a2c-3638cc7712bb - Adds Dislike; Subscribe pill inline with username; rail labels under icons.
4. **Snapchat - Spotlight** [Mobbin] /screens/b7e38b58-2607-401c-8a97-dda56fba108c - Bottom "View Profile" pill; centred meme caption overlay.
5. **Meta AI feed** [Mobbin] /screens/3438f0cf-1816-4c79-aed2-4b3dc713676a - Minimal rail (like, remix/save, comment, share, more), "Create your own" pill. Shows how a secondary CTA can float bottom-left.

Common: counts only under like; caption max 2 lines + expand; scrim gradient at bottom for legibility; status bar and tabs stay on top of the media.

Recommendation: Full-screen photo/short video of a trail. Right rail, icon-only, 3 items: heart (with count), "Salveaza traseu" (our secondary action: opens the trail), share. Bottom-left: author avatar + name, 2-line caption, then a glass chip "Calea Regala - 12 km - Moderat" that deep-links to the trail page. Dark-to-transparent scrim in warm black (not pure). Page snap with spring; double-tap likes with a gold heart burst. Keep tab bar visible. Preload next 2 items.

---
## 5. Glass / translucent floating controls over maps; tab bars

Best screens
1. **Mesh** [Mobbin] /screens/bf15ca65-79aa-4927-bd99-6c18b9574881 - Floating pill tab bar (not edge-attached) with 5 icons and an active ring, over a full-bleed map; "Map v" pill top-left and a round button top-right. Closest to Liquid Glass tab bar.
2. **corner** [Mobbin] /screens/89a2e0f2-2368-4174-9505-7a307cdb54a5 - Floating capsule tab bar + category chip carousel with round thumbnails + filter pills; very clean on a pale basemap.
3. **Sunlitt** [Mobbin] /screens/52f7e0dc-2f8d-48bb-b482-add5cbb644e4 - Frosted rounded control tray at bottom: location title + row of 4 icon-only pills (search, 2D, layers, zoom) and a compass.
4. **Moonlitt** [Mobbin] /screens/205455f0-fd35-4a75-8a5b-daf8b7142565 - Layers popover as glass sheet with three thumbnail previews; blurred bottom location pill.
5. **Weather (time scrubber)** [Mobbin] /screens/8d958f8f-9376-4540-93aa-5ae88bb28879 - Frosted legend and bottom timeline card with play/pause and 1h/12h segmented; shows glass used for functional panels.
(Also Tide Guide /screens/76b7be2f-8cc4-4114-841d-785e5fb749cc for a dark glass popover menu.)

Recommendation: Use native-like Liquid Glass: tab bar as floating capsule inset 12-16 px from edges, active tab with a tinted glass lozenge (green), 4-5 tabs max with icons + short Romanian labels. Map controls as a single vertical glass pill (layers, 3D, locate) on the right. Maintain >= 4.5:1 contrast: use a slightly warm-tinted blur (cream at 60-70 percent) over light maps, dark-green tint over satellite. Reduce transparency fallback to solid cream. Morph (not fade) the search pill into the sheet.

---
## 6. Onboarding & permissions (location, notifications)

Best screens
1. **komoot - location pre-permission** [Mobbin] /screens/d7b77c66-781f-488b-87c3-75bda1046600 - Dark olive green full-bleed illustration of an orange route + avatar, big headline "Allow komoot to access your location", one honest sentence of WHY, one white "Continue" button. Right palette and tone for us.
2. **World App - Allow location** [Mobbin] /screens/1b03f389-e105-4cf0-bef2-5fad252db9fb - Primary "Allow location" plus a quiet text link "Only use approximate" - offers a gentler choice.
3. **Neo Financial - Explore near you** [Mobbin] /screens/da9e8f86-9321-464f-998f-7a1925273d71 - In-context ask inside the feature, with "Maybe later" text link; no onboarding wall.
4. **foodpanda** [Mobbin] /screens/947f205f-8cf2-4867-8f18-f21066d7947b - Two benefit bullets with icons, single Continue; "on the next screen" primes the OS dialog.
5. **Sweatcoin onboarding flow** [Mobbin] flow /flows/915b80b2-933e-4270-bd91-7d57482434f3 - Notification ask as a conversational line with "Yes, please" (primary) / "No, thanks" (ghost) before the OS prompt.
(Also Strava onboarding flow /flows/e3d57f26-77ec-46c5-a836-da7c8288f669, Fitbit /flows/83080a39-a578-4767-b12e-f799ef73ce72 - for what NOT to front-load: long profile forms.)

Recommendation: 3 steps max, skippable. (1) value splash with photo; (2) location pre-permission in komoot style, copy: "Ca sa te arate pe harta si sa-ti spuna cand ai iesit de pe traseu" - buttons "Continua" + "Doar locatie aproximativa"; (3) notifications asked LATER, in context (first time user saves a trail or starts navigation) with "Da, anunta-ma" / "Nu acum". For background location on a hike, explain "Poti inchide ecranul in timpul traseului" before the "Always" upgrade. No account wall before the first map view.

---
## 7. SOS / safety screens

Best screens
1. **Waymo - Get help** [Mobbin] /screens/c7c8fad4-d718-41cb-ba54-cecbdb553c05 - White bottom sheet over dimmed map, two rows only: support (neutral) and emergency (red icon + red label), single chevron each. Calm, minimal. Best fit for "minimal SOS".
2. **inDrive - SOS** [Mobbin] /screens/3f075a2f-0493-4d53-a905-00549b8b2fa8 - Shows what to tell dispatcher (location map, vehicle, address) and one huge red "Call 911". Hiking analogue: coordinates + trail name + altitude on screen.
3. **Lyft - Get emergency help** [Mobbin] /screens/9957b9d1-86d7-45c3-92fe-814a41e54553 - Radio options (call / text / silent alert) then "Slide to get help" to prevent accidental trigger; "Not an emergency?" escape.
4. **Gojek - Safe Trip Kit** [Mobbin] /screens/fc943583-fce5-4e92-9b36-d2d8150b1864 - List: Share trip, Call emergency hotline, feedback; friendly illustration lowers anxiety.
5. **State Farm - Accident assistance** [Mobbin] /screens/167563d7-f436-4c82-9a30-a641a85aa7f5 - "What to expect" copy under a toggle; explains automatic detection and callback.

Recommendation: SOS reachable from a small shield icon on every nav screen (top-right glass). Tapping opens a bottom sheet (Waymo style): top row "Trimite locatia" (share live location to contacts, primary), second row "Apeleaza 112 / Salvamont" (red). Slide-to-confirm or 3-second hold for the actual alert. Show current coordinates, altitude and nearest hut in a read-only card so the user can read them aloud. Offline-safe: works without data (SMS fallback). One screen only, no tutorial wall.

---
## 8. Premium landing pages (hero, why, feature tour, download, community)

Best sections
Hero + download
1. **VanMoof App** [Mobbin] /sites/sections/b003bc5f-09ea-4283-995e-cda59e517009 - Full-bleed lifestyle photo, left-aligned title, two outline store buttons; outdoors, human, no device frame. Best tone match.
2. **Extra - Download for free** [Mobbin] /sites/sections/44a9e503-7aab-4803-aeec-4c3b28e0676b - Meadow photo with a floating phone + desktop screenshot, glass "Get the app" pill; footer sits on the photo. Very Liquid Glass.
3. **Bevel - Ready when you are** [Mobbin] /sites/sections/f051fa2e-d46c-4db9-8046-bdd726b28a7d - Knolling of gear (bottle, sunglasses, keys, cap) around a centred phone, one black download pill. Great idea for "gear in your pack" hero.
4. **Partiful** [Mobbin] /sites/sections/5472e9d8-de81-40dc-ba9e-a2d6f4e71fe1 - Hero + store badges + "as featured in" press row.
Why / benefits
5. **Klarna - three cards** [Mobbin] /sites/sections/29e45c95-6779-419b-924a-4ed76f78e9f5 and **Wise - four columns** /sites/sections/30aeab8b-e5a9-4677-ac01-d547a6de6dcd - Photo + one-word title (Instant / Convenient / Transparent / Free) + 2 lines. **Leonardo AI** /sites/sections/d645e391-bc70-4ee6-8763-5f8182e71e0d - glass captions over photos ("Save time / Stay consistent / Go further"). **TravelPerk** /sites/sections/0e3573b7-0cf1-4b65-a96f-6a788cc39a26 - mixed-size bento cards.
Feature tour
6. **Chronicle carousel** [Mobbin] /sites/sections/2ab53761-56b7-4fe7-9f3f-1965dc587056 - centred card with neighbours peeking, numbered caption, arrows. **Apple "Whatever shape your day takes"** /sites/sections/b53be87c-ff28-4814-8d2d-7d2427af674f - horizontal scroll of large rounded media with a short caption each. **Apple "Take a closer look"** /sites/sections/80cb9fed-b65f-489a-9dba-553e002b3623 - scroll-driven 3D object. **Zendesk** /sites/sections/7cc71c84-8646-455a-98b2-3cedfb8df355 - classic alternating phone + bullets (avoid: dated).
Community gallery
7. **Plain - "favourite moments"** [Mobbin] /sites/sections/6849b42b-fd97-486b-b6a9-df81b07e7480 - Masonry of uneven photos with small dark caption chips. **Sprig** /sites/sections/033e89ef-e9bc-4826-9292-13de9f1d3340 - 2-row mixed-width rounded photo mosaic. **Bento** /sites/sections/ff063c57-bc38-4014-8711-fed21b88a9fd - avatar row "Join thousands of..." as social proof. **Loom community** /sites/sections/25762117-e0e4-4980-994d-dbcdd8c45f5c - featured member cards.

Brands NOT returned by Mobbin (e.g. AllTrails web, Komoot web, Patagonia, Airbnb, Arc, Headspace, Things) - [Own knowledge]: Airbnb = photo-first category rows and huge rounded imagery; Headspace = soft illustration and warm palette; Arc/Things = restrained type, generous whitespace, one accent colour; Patagonia/Norrona = full-bleed documentary photography with minimal copy; Komoot web = large route cards with map thumbnails and a "Get the app" QR.

Recommendation (page order):
1. Hero: full-bleed Carpathian photo (VanMoof/Extra), serif headline, glass nav, App Store + Google Play badges, small phone mock overlapping the fold.
2. "De ce" - 3 cards with photo + one-word title (Wise/Klarna) e.g. Offline / Sigur / Ghidat. Gold hairline accents.
3. Feature tour - horizontal rounded carousel (Apple/Chronicle): Harta, Navigare, Siguranta (SOS), Comunitate. One phone frame per slide, caption 1 line, scroll-linked parallax.
4. Community gallery - uneven masonry of real hiker photos with caption chips (Plain) and an avatar row counter.
5. Download band - meadow photo with glass pill + QR code for desktop visitors.
6. Footer on photo or deep green.
Animation: scroll-reveal fade+translate 24 px, 600 ms ease-out; respect prefers-reduced-motion.

---
## Cross-cutting takeaways
- One brightest CTA per screen (gold on cream, or cream on green); everything else icon-only or ghost.
- Sheets with snap points are the backbone; avoid full-screen modals during navigation.
- Pills on map lines for durations/deltas (Apple Maps, Transit), not text lists.
- Liquid Glass on controls and tab bar only; content (cards, photos) stays opaque for legibility.
- Ask for permissions in context, with one sentence of why and a gentler alternative (approximate / maybe later).
- Mobbin gaps (initial free-tier pass — **largely closed in the Pro Addendum below**): Patagonia web hero, AllTrails web, Komoot web, and Arc/Things web sections are still not indexed in Mobbin; **AllTrails `"Switch route"`, Waze alternative bubbles, Apple Maps iOS 26 active navigation (Light & Dark), Google Maps active navigation, komoot elevation/surfaces, Luma 3-tab Liquid Glass capsule, Polarsteps, corner, AllTrails `Saved` & satellite glass controls, BeReal, Citymapper, Headspace, Daylight, VanMoof, and Airbnb** have now been directly visually verified below.

---
## 9. Mobbin Pro Account Deep-Dive Addendum (2026-11-25, Visually Verified)

All screens, flows, and sections below were retrieved via **Mobbin Pro** and visually inspected directly (mobile references are **iOS**, per Mobbin's catalog; apply Android Material 3 Expressive equivalents per `09-visual-system.md`).

### 9.1 Active Navigation, Alternatives (`+N min`) & Route-Switch Prompts (Closes §3 Gap)
1. **AllTrails — `"Switch route"` confirmation sheet (iOS)** [Mobbin] [screens/da24bdf9-8fe5-428f-82c2-20b1450790fd](https://mobbin.com/screens/da24bdf9-8fe5-428f-82c2-20b1450790fd) — Direct outdoor reference for our `"Schimbi traseul?"` preview/switch flow: full-bleed map showing the active & candidate trails with direction arrows, bottom-left floating compass, top-right badged layers circle, and a clean bottom sheet displaying route name (`Taman Barito >`), 3 hairline inline stats (`0.8 km · ↗ 12 m · ↘ 14 m`), a **steepness-shaded elevation profile**, and twin side-by-side rounded pills: muted **`Cancel`** + primary **`Switch route`**.
2. **Waze — Route alternatives with directional time bubbles (iOS)** [Mobbin] [screens/f47095e5-62dc-49ca-a0bf-79a4443d88b8](https://mobbin.com/screens/f47095e5-62dc-49ca-a0bf-79a4443d88b8) — Selected route renders in saturated solid fill with a solid **`18 min`** pill; alternative branches render lighter with white directional callout bubbles (`14 min / Best`, `15 min`) pointing straight onto their respective forks, alongside inline map hazard pins.
3. **Apple Maps — iOS 26 Liquid Glass active navigation & route-start flow (iOS)** [Mobbin] [flows/e46bc17e-9672-47e5-8e5d-5afa4da152d4](https://mobbin.com/flows/e46bc17e-9672-47e5-8e5d-5afa4da152d4), expanded glass tray [screens/f0561a97-688a-43c8-8c19-d6a2b3756fdd](https://mobbin.com/screens/f0561a97-688a-43c8-8c19-d6a2b3756fdd), cycling elevation alternatives [screens/dca0f526-6656-4fc9-88cc-6010e1af7d80](https://mobbin.com/screens/dca0f526-6656-4fc9-88cc-6010e1af7d80), dark-mode active nav [screens/fa3e962f-5b20-4705-b9ee-853017b9c8b4](https://mobbin.com/screens/fa3e962f-5b20-4705-b9ee-853017b9c8b4) & [screens/0b6a3bc4-309d-4dbc-bddf-8177a7d27261](https://mobbin.com/screens/0b6a3bc4-309d-4dbc-bddf-8177a7d27261):
   - **Key takeaway 1:** Apple keeps the **top maneuver banner opaque dark (`#1C1C1E`)** with swipeable step dots (`• • • • • •`) even in Light Mode so turn instructions never wash out in sunlight, reserving translucent **Liquid Glass** for the inset floating bottom tray (`To Foothills Park · 16 min`).
   - **Key takeaway 2:** Cycling alternatives pair ETA (`46 min` vs `52 min`) with **climb + inline elevation sparkline + amber caution line** (`May include unpaved roads`) — directly transferable to our hiking `"Schimbi traseul?"` subtitle (`+12 min · +85 m urcare · Potecă nemarcată`).
   - **Key takeaway 3 (Dark Mode contrast lesson):** Apple's light-frosted bottom tray on `fa3e962f` looks overly bright over dark map tiles, whereas Look Around (`86b1ffd6-f6f7-43eb-8e4e-46cbe8fb0571`) switches cleanly to dark charcoal glass over photos — confirming our `09-visual-system.md` rule to use **dark nocturnal spruce glass (`#162420 @ 76%`)** in dark mode and over photography.
4. **Google Maps — Active navigation flow (iOS)** [Mobbin] [flows/d86212fa-6491-479f-bd6a-b641182430e8](https://mobbin.com/flows/d86212fa-6491-479f-bd6a-b641182430e8) — Deep forest-green top maneuver bar (`Head north`) + tucked secondary **`Then ↩`** chip, single right-edge vertical column of 4 circular buttons (Search, Audio, Compass, Report `+`), and compact bottom bar featuring a dedicated **split-fork alternatives toggle icon** next to red `Exit`.
5. **komoot — Surfaces scrubber & gradient elevation profile (iOS)** [Mobbin] [screens/f95ad840-1c57-421f-8bdb-47a76692c209](https://mobbin.com/screens/f95ad840-1c57-421f-8bdb-47a76692c209) & [screens/f0699c62-54c6-4426-968e-e1d513d1a6e9](https://mobbin.com/screens/f0699c62-54c6-4426-968e-e1d513d1a6e9) — Closest existing outdoor palette to ours (warm parchment + olive-forest): 4-icon right-edge floating pill, twin pills above sheet (`Navigate` + `Save offline`), and synchronized surface/elevation scrubbers.
6. **Strava — Active navigation map (iOS)** [Mobbin] [screens/c931d41f-7c0b-4e54-8324-51d9357ba042](https://mobbin.com/screens/c931d41f-7c0b-4e54-8324-51d9357ba042) — Right-edge vertical floating pill (`Layers` with active count badge `2`, `3D`, `Compass`) and single dominant bottom CTA (`Pause`).
7. **Citymapper — Transit map hub & GO Trips (iOS)** [Mobbin] [screens/fff86cdf-644f-4398-a6d9-65bd621b122f](https://mobbin.com/screens/fff86cdf-644f-4398-a6d9-65bd621b122f) & [screens/f2173bf5-6ca2-4084-9d9c-80437b22cbdd](https://mobbin.com/screens/f2173bf5-6ca2-4084-9d9c-80437b22cbdd) — Demonstrates bold green `GO` pill + transit-mode tiles (useful reference for our *"Cu trenul la munte"* CFR rail access entry).

### 9.2 iOS 26 Liquid Glass Floating Tab Bars & Satellite Map Controls (Strengthens §5)
1. **Luma — 3-Tab Floating Liquid Glass Capsule over Map (iOS)** [Mobbin] [screens/fb378b19-93e3-4cac-b862-fd3208c4c59e](https://mobbin.com/screens/fb378b19-93e3-4cac-b862-fd3208c4c59e) — **Exact structural blueprint for our Option A 3-tab IA (`Hartă · Comunitate · Eu`)**: centered 3-tab frosted glass capsule with a circular active lozenge floating over a full-bleed map, leaving generous side breathing room and one crisp circular Locate button bottom-right.
2. **Polarsteps — Floating Liquid Glass Capsule + Detached Action Circle (iOS)** [Mobbin] [screens/462bfe97-115b-467e-bf74-c2808062d426](https://mobbin.com/screens/462bfe97-115b-467e-bf74-c2808062d426) — Native iOS 26 capsule (`Me · Activity · Explore · Notifications`) + detached circular Search button sitting over a peeked profile sheet and full-bleed satellite map.
3. **corner — Floating Glass Capsule + Detached `+` Circle (iOS)** [Mobbin] [screens/00c73901-08fa-4929-9426-40a8425f3765](https://mobbin.com/screens/00c73901-08fa-4929-9426-40a8425f3765) — Proves how detaching a circular `+` / Record button to the right of a floating glass capsule eliminates the bulky center `+` hump (`wanderer_layout.dart:301`) while keeping 1-tap creation/recording accessible!
4. **AllTrails — iOS 26 Liquid Glass Route Builder over Satellite & `Saved` Hub (iOS)** [Mobbin] [screens/ddc08833-f506-4604-9ace-c77b5a011b69](https://mobbin.com/screens/ddc08833-f506-4604-9ace-c77b5a011b69) & [screens/927b7c81-187d-471c-a8e7-48250a5b9069](https://mobbin.com/screens/927b7c81-187d-471c-a8e7-48250a5b9069) — Shows high-legibility frosted glass pills (`Layers/Search`, `Undo/Redo`, `Tap | Draw`) directly over rocky canyon satellite imagery, and a crisp `Saved` screen pairing a floating glass tab bar, top-right grouped glass utility pill (`+ · Search · Profile`), horizontal tabs (`Lists · Downloads · Custom routes`), and 2-column photo grid cards.

### 9.3 Community Still-Photo Feeds & Profile/Journal Patterns (Strengthens §4 & `Eu`)
1. **BeReal — Dark Liquid Glass Capsule & Calm Photo Feed Chrome (iOS)** [Mobbin] [screens/f9913dcb-cb4b-4439-8356-cb2860759d60](https://mobbin.com/screens/f9913dcb-cb4b-4439-8356-cb2860759d60) & [screens/f4e207e0-76cc-4667-a8d0-cc94b3200d98](https://mobbin.com/screens/f4e207e0-76cc-4667-a8d0-cc94b3200d98) — Demonstrates dark-mode Liquid Glass floating tab bar + minimal top 2-tab scope switcher (`My Friends` / `Friends of Friends` → our `Aproape` / `Recente` / `Urmăriți`) + top-right grouped glass pill (`Share / Bell`) over pure photo canvas.
2. **Strava — Activity Photo Post & Effort Profile (iOS)** [Mobbin] [screens/fb8d7bd3-b198-4110-aef3-cfa60b798994](https://mobbin.com/screens/fb8d7bd3-b198-4110-aef3-cfa60b798994) & [screens/fd5e4a0c-1c91-43e6-97cb-63fe2623fea6](https://mobbin.com/screens/fd5e4a0c-1c91-43e6-97cb-63fe2623fea6) — Clean photo post detail & circular progress rings for weekly distance/hike goals (useful inside `Eu -> Statistici`).
3. **AllTrails — Profile & Logbook (iOS)** [Mobbin] [screens/a067b17b-ad41-43c9-9b04-c907c4333286](https://mobbin.com/screens/a067b17b-ad41-43c9-9b04-c907c4333286) — Compact circular top-right glass `Settings` + `...` buttons, clean follower divider strip, compact `Logbook` photo-tile strip, and 4 clean underlined tabs (`Photos · Reviews · Feed · Completed`) — good structural input for our `Eu` screen (minus AllTrails' Peak/Plus upsell banners!).

### 9.4 Premium Marketing Web Sections (Closes §8 Headspace / Airbnb / Outdoor Gaps)
1. **Daylight — Outdoor Sunlight Hero (Web)** [Mobbin] [sites/sections/a934cc95-697d-4051-8d07-16e8d1a75e34](https://mobbin.com/sites/sections/a934cc95-697d-4051-8d07-16e8d1a75e34) — **Closest visual match to our entire web direction:** full-bleed sunlit outdoor portrait, warm editorial serif headline (`it's a computer you can use outside`), and a floating **frosted glass top-right nav pill** (`Home · Product · FAQ`) containing a single **warm gold primary CTA button**.
2. **Headspace — Warm Calm Hero (Web)** [Mobbin] [sites/sections/7778c75a-7f4e-4f1d-91ca-13c70d1b041f](https://mobbin.com/sites/sections/7778c75a-7f4e-4f1d-91ca-13c70d1b041f) — Warm parchment card canvas, centered calm headline, 5 topic pills (`Meditate · Sleep · Move · Focus · Wake Up`), interactive inline preview strip, and two clean phone screens framing the card.
3. **VanMoof — App Companion Handlebar Showcase (Web)** [Mobbin] [sites/sections/f54d5b21-b5a9-4631-a249-e70788205c8d](https://mobbin.com/sites/sections/f54d5b21-b5a9-4631-a249-e70788205c8d) — Minimalist centered title + real-world mounted phone displaying split live telemetry & dark map (great visual reference for our `/aplicatia` hero).
4. **Lightship — App Systems Grid (Web)** [Mobbin] [sites/sections/fc2935dd-5e56-433a-8db0-97629ad2a904](https://mobbin.com/sites/sections/fc2935dd-5e56-433a-8db0-97629ad2a904) — Large centered screen hero above a 3-column real-photography feature strip (`Real-time Tracking · Camera · Setup`), great layout for our „De ce?” / Feature Tour rhythm.
5. **Airbnb — Resource Search & Release Hero (Web)** [Mobbin] [sites/sections/b4b9a85a-73be-428a-8987-154e4f751fd5](https://mobbin.com/sites/sections/b4b9a85a-73be-428a-8987-154e4f751fd5) & [sites/sections/e9391c6a-48eb-4fe5-a3af-0726ba2730fb](https://mobbin.com/sites/sections/e9391c6a-48eb-4fe5-a3af-0726ba2730fb) — Centered rounded search pill + 5 topic pills below (clean reference for our `/ghid` Beginner Guide & `/trasee` discovery search hero).
