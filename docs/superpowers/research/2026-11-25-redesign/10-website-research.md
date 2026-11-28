# 10 — Premium Website Research & Architecture Blueprint

**Date:** 2026-11-25  
**Scope:** Marketing & discovery layer for `trasee.skillfy.ro` (SvelteKit 3, Svelte 5, Tailwind 4, MapLibre GL, PocketBase, Meilisearch)  
**Direct Inputs:** [`03-web-audit.md`](./03-web-audit.md), [`04-mobbin-patterns.md`](./04-mobbin-patterns.md) (Section 8), `web/` & `app/` source inspection  
**Brand Direction:** Warm earthy forest/sage/cream/gold palette (darker & warmer than Cabinet HUB), iOS 26 Liquid Glass navigation & overlays, dead-simple plain Romanian copy.

---

## Executive Summary

Right now, `trasee.skillfy.ro` has **no accessible marketing homepage at all**. Beyond the Wanderer branding leftovers documented in [`03-web-audit.md`](./03-web-audit.md), direct inspection shows that `web/src/routes/+page.server.ts:4-6` unconditionally executes `redirect(307, "/map")`, bypassing even the old Wanderer landing page (`web/src/routes/+page.svelte:1-297`) and sending every human visitor and search crawler straight into a client-rendered MapLibre shell. Meanwhile, the codebase already holds rich, high-value Romanian mountain data that competitors lack or bury: **32 Carpathian massifs** (`app/assets/data/ro_massifs_v1.json`, `app/lib/services/massif_offline_pack_service.dart:39-76`), **4,633 Romanian peaks** (`web/static/data/romania_peaks_v1.json`), **42 Salvamont services & 108 rescue bases/refuges across 81 massifs** (`web/src/lib/data/salvamont_ro.json`), **2,251 offline emergency cell-tower records** (`web/static/data/romania_emergency_112.json`), and structured **train-station access metadata** (`web/src/lib/models/trail.ts:59-63`, `app/lib/components/trail/page/trail_getting_there_card.dart:151-152,340-392`).

Transforming the site into a premium Romanian mountain platform requires five coordinated moves:
1. **Separate the marketing site from the map app** via SvelteKit route groups (`routes/(site)/` vs. `routes/(app)/`) and bypass PocketBase/Meilisearch token round-trips (`web/src/hooks.server.ts:449-476`) on static/marketing pages.
2. **Adopt editorial outdoor storytelling** (VanMoof/Patagonia photography + Apple-style calm horizontal/scroll-linked showcase + Headspace warmth + AllTrails/komoot search-and-QR conversion).
3. **Anchor trust in a research-backed „De ce?” section** pairing peer-reviewed nature/health science with official **Salvamont România 2025 statistics (7.247 intervenții, 8.025 persoane salvate)** and concrete offline/SOS/train app capabilities.
4. **Capture Romanian hiking search demand programmatically** via Massif hubs (`/masive/[slug]`), Train-accessible trails (`/trasee/cu-trenul`), Huts & Refuges (`/cabane/[slug]`), and a plain-Romanian Beginner Guide (`/ghid`).
5. **Hit mobile Core Web Vitals (LCP < 2.0 s, CLS < 0.05)** by removing the 5.45 MB diorama PNGs & eager Threlte/Three.js bundle (`web/src/routes/+page.svelte:55-64,226-237`), replacing global FontAwesome CSS (`web/src/css/app.css:1-3`) on marketing routes, and shipping full `schema.org` JSON-LD.

---

## 1. Benchmark of 10 Premium Websites

### Measurement & Methodology Transparency
- **PageSpeed Insights API check (2026-11-25):** Unauthenticated requests to `https://www.googleapis.com/pagespeedonline/v5/runPagespeed?url=...&strategy=mobile` returned HTTP 429 (`Quota exceeded for quota metric 'Queries' and limit 'Queries per day'`). **No Lighthouse scores are fabricated below.**
- **Live HTTP/HTML inspection (2026-11-25):** Each benchmark URL was checked with a standard GET request (no bot-bypass) to verify live HTTP status, uncompressed HTML payload, response time, H1 headline, and active `schema.org` JSON-LD types, supplemented by Mobbin screenshots ([`04-mobbin-patterns.md`](./04-mobbin-patterns.md) Section 8) and verified brand/case-study sources.

### 1.1 Comparative Benchmark Matrix

| # | Website | Hero Pattern | Page Structure | App / Product Showcase | Social Proof | Download / Conversion CTA | Observed Tech, SEO & Perf Notes (2026-11-25) |
|---|---|---|---|---|---|---|---|
| 1 | **AllTrails** (`https://www.alltrails.com/`) | Full-bleed scenic nature photo + centered H1 (*"Find your next adventure"*) + prominent trail search bar above the fold | Search hero → Curated local trail carousels → Category filters (dog/kid-friendly, easy) → AllTrails+ value blocks → App handoff → Directory footer | Trail cards with photo + star rating + difficulty pill; interactive map explorer on secondary routes; phone mockups for offline maps | **100M+ members globally** ([AllTrails Press](https://www.alltrails.com/press/alltrails-community-reaches-100-million-members)); millions of trail reviews & photos | Dual funnel: web search first, then App Store / Google Play badges + mobile handoff prompts on trail detail pages | HTTP 200, 331 KB HTML, 0.63 s transfer; JSON-LD: `Organization`; programmatic directory drives massive global SEO (`alltrails.com/romania` returns 403 to non-browser clients) |
| 2 | **komoot** (`https://www.komoot.com/`) | Adventure photo/video backdrop + H1 (*"Explore beyond the map"*) + sport selector & route discovery entry | Hero → Discovery / sport-specific routing (hike, MTB, gravel) → Community "Highlights" → Turn-by-turn voice & offline maps → Desktop-to-mobile QR | Sleek phone UI mockups overlaid on real outdoor scenes + interactive route-planner preview with surface/elevation breakdown | **45M+ outdoor enthusiasts** ([komoot.com](https://www.komoot.com/)); community-authored red "Highlight" waypoints | App Store / Google Play buttons + **desktop QR code** + incentive hook (*"first region free"*) | HTTP 200, 762 KB HTML (heavy SSR payload), 0.20 s edge transfer; no JSON-LD on homepage; strong organic backlink graph via shared route URLs |
| 3 | **Strava** (`https://www.strava.com/`) | High-contrast athletic people-in-motion imagery + H1 (*"Community-Powered Motivation"*) + bold orange primary CTA | Hero → Multi-sport tracking & device sync → Community Feed/Kudos/Clubs → Route discovery & Beacon safety → Subscription | Phone mockups showing activity feed, GPS heatmaps, training charts, and smartwatch integrations (Garmin, Apple Watch) | **195M+ athletes in 185+ countries** ([Strava Business](https://business.strava.com/why-strava/audience)); real-effort community framing | Prominent *"Join for Free"* + direct App Store / Google Play badges (web acts strictly as acquisition funnel) | HTTP 200, 684 KB HTML, 0.81 s transfer; JSON-LD: `Organization`; heavy client JS bundle once signed in |
| 4 | **Gaia GPS** (`https://www.gaiagps.com/`) | Rugged backcountry terrain hero + H1 (*"Maps for Every Adventure"*) emphasizing leaving cell service behind | Hero → Multi-layer topo/satellite catalog → Offline download pitch → 3D terrain & route planning → Membership tiers | Interactive 2D/3D topo map screenshots + side-by-side layer comparisons (satellite, weather, public lands, slope angle) | App store ratings (~4.8★ Google Play), Outside+ ecosystem credibility, search-and-rescue / overland endorsements | Free account signup + App Store / Google Play badges; heavy upsell to Premium/Outside+ for offline & layers | HTTP 200, **33.6 KB HTML** (leanest HTML shell among map apps), 0.71 s transfer; no homepage JSON-LD; heavy map tiles deferred to `/map/` |
| 5 | **PeakVisor** (`https://peakvisor.com/`) | Dramatic alpine mountain panorama + H1 (*"3D Maps & Peak Identification"*) highlighting AR camera & 3D topo | Hero → AR Peak Identification demo → 3D Offline Maps → Winter/Ski slope & hut tools → Peak/range database links → Download | High-precision 3D terrain renders, AR camera horizon overlays labeling peaks/elevations, and hut/cable-car integration previews | High mountaineer/skier ratings & global database of peaks, mountain ranges, and alpine huts | Direct iOS / Android store badges paired with offline 3D map pitch | HTTP 200, 249 KB HTML, 0.41 s transfer; **best-in-class JSON-LD**: `WebSite`, `WebPage`, `WebApplication`, `Offer`, `Organization` |
| 6 | **Patagonia** (`https://www.patagonia.com/`) | Full-bleed cinematic documentary photography of real climbers/landscapes with understated sans-serif typography ([BASIC/DEPT case study](https://www.basicagency.com/case-studies/patagonia-ecommerce-website)) | Editorial mission hero → Magazine-style modular grid blending gear & *Patagonia Stories* → *Worn Wear* repair/resale → Activism campaigns | Zero gimmicky frames; authentic documentary photo essays & transparent supply-chain modules (*Footprint Chronicles*) | Deep cultural authority, grassroots environmental grants, customer repair stories instead of vanity counters | Understated solid or text-link CTAs (*"Explore"*, *"Read the story"*) that preserve photographic calm | Live check on `patagonia.com/home/` returned a 3.3 KB bot-shield/maintenance stub (`"We're working on it."`); commerce + editorial unified under headless architecture ([case study](https://www.basicagency.com/case-studies/patagonia-ecommerce-website)) |
| 7 | **Arc'teryx** (`https://arcteryx.com/us/en`) | High-contrast moody alpine backdrop or dark studio precision lighting; clinical HUD-like typography | Seasonal/flagship hero → Technical layering systems (Shell/Midlayer) → Activity hubs (Alpine, Hike, Trail) → Craftsmanship/testing dispatches | Macro photography of materials/seams, technical spec matrices, weather-rating filters, alpine expedition dispatches | Coast Mountains in-situ testing heritage, athlete dispatches, ReBIRD repair durability proof | Razor-sharp high-contrast solid rectangular buttons prioritizing immediate navigation into technical categories | HTTP 200, 491 KB HTML, **2.02 s** transfer (slowest measured response — heavy enterprise e-commerce overhead); no homepage JSON-LD |
| 8 | **Apple Product Pages** (`https://www.apple.com/iphone/` & `https://www.apple.com/watch/`) | Monumental product render or looping video in calm high-contrast space; 1 short headline + 2 quiet pills (*Learn more* / *Buy*) | Sticky sub-nav → Horizontal large-rounded media highlight reel ([Mobbin Apple sections](./04-mobbin-patterns.md#L115)) → Feature chapters with generous whitespace → Specs compare → FAQ | Horizontal scroll-snap feature cards (1 focal visual + 1-sentence caption per card), crisp hardware mockups, scroll-scrubbed sequences simplified on mobile | Subtle authority — technical benchmarks (3,000 nits, multi-band GPS, 36–72 h battery) rather than noisy testimonials | Persistent sticky glass sub-bar with one high-contrast pill CTA | `apple-watch-ultra-2` / `ultra-3` redirect cleanly to `/watch/`; `/iphone/` returned HTTP 200 in **0.10 s** (`/watch/` 636 KB in **0.17 s**); CDN-cached static HTML + optimized image/video sequencing; JSON-LD: `Organization`, `Brand` |
| 9 | **Headspace** (`https://www.headspace.com/`) | Warm cream/pastel backdrop, human photography + gentle friendly illustrations; calm, zero-pressure headline | Empathetic value hero → Science/clinical backing ("backed by research") → 3–4 clear pillars (Meditation, Sleep, Stress, Focus) → Member stories → FAQ accordion → Download | Clean phone screens framed on warm cream cards with generous whitespace and plain-language micro-copy | Clinical studies cited inline + aggregate app store rating embedded in schema + real member quotes | Warm high-contrast pill CTA (*"Try for free"*) + store badges + FAQ objection handling right before footer | HTTP 200, 556 KB HTML, 0.49 s transfer; **gold-standard app SEO JSON-LD**: `SoftwareApplication`, `AggregateRating`, `Offer`, `FAQPage`, `Question` |
| 10 | **VanMoof** (`https://www.vanmoof.com/en-NL`) | Full-bleed lifestyle/moody outdoor photography, left-aligned minimalist headline, outline store/action buttons ([Mobbin VanMoof App](./04-mobbin-patterns.md#L108)) | Cinematic hero → Sticky feature dissection (bike/product anchored while callouts slide in) → App companion showcase → Service network trust → CTA | Full-bleed photography without heavy plastic device bezels; `position: sticky` feature chapters dissecting hardware + companion app | Design awards (*"Award-winning e-bikes"*), revived service partner map, McLaren Applied engineering credibility ([VanMoof S6](https://help.vanmoof.com/hc/en-us/articles/27917794330397-The-New-VanMoof-S6-S6-Open)) | Minimalist outline/solid buttons (*Explore*, *Test ride*, store badges) directly over atmospheric photography | HTTP 200, **111 KB HTML**, **0.25 s** transfer (very crisp & light); JSON-LD: `Organization`, `ContactPoint`, `ImageObject`, `PostalAddress` |

### 1.2 Concrete "Steal vs. Avoid" Playbook (All 10 Sites)

1. **AllTrails** — **Steal:** Putting an instant trail search input directly inside the hero so high-intent hikers get value in 2 seconds. **Avoid:** Aggressive login/paywall modals when opening basic trail details or maps on the web.
2. **komoot** — **Steal:** Desktop-to-mobile **QR code handoff** on download CTAs (desktop visitors plan on a big screen, then scan to take the trail offline on their phone). **Avoid:** 760+ KB bloated SSR HTML and noisy multi-tier upsell banners.
3. **Strava** — **Steal:** Positioning safety (**Beacon** → our **Grup Live + SOS**) right alongside community motivation rather than hiding it in footer links. **Avoid:** High-adrenaline competitive/athletic copy (*"crush your PR"*) — our tone is calm, welcoming, and inclusive of weekend hikers and families.
4. **Gaia GPS** — **Steal:** Keeping the marketing homepage HTML ultra-lean (~34 KB) and deferring heavy mapping bundles strictly to `/map`. **Avoid:** Overwhelming beginners with 200+ technical GIS layer names and dense subscription grids.
5. **PeakVisor** — **Steal:** Rich `WebApplication` / `SoftwareApplication` JSON-LD plus deep programmatic pages for every mountain range, peak, and hut. **Avoid:** Heavy 3D WebGL terrain loading on the landing page (which hurts mobile battery and LCP).
6. **Patagonia** — **Steal:** Real, unpolished Carpathian documentary photography where humans and landscapes carry the emotion—no fake stock smiles or neon UI gradients. **Avoid:** Burying core product utility underneath long-form brand essays above the fold.
7. **Arc'teryx** — **Steal:** Crisp technical clarity on safety/conditions cards (altitude, steepness, weather exposure) using tabular typography and restrained contrast. **Avoid:** Cold, clinical e-commerce tone and 2-second server response times.
8. **Apple Product Pages** — **Steal:** The **horizontal scroll-snap rounded media carousel** ([Mobbin Apple section](./04-mobbin-patterns.md#L115)) with 1 focal screen + 1 plain-language line per slide, plus a slim sticky glass header. **Avoid:** Heavy multi-megabyte scroll-scrubbed frame sequences on mobile connections.
9. **Headspace** — **Steal:** Warm, calm, plain-language copy paired with **explicit science citations** in the "Why?" section, `SoftwareApplication` + `FAQPage` JSON-LD on the homepage, and clean cream hero framing with topic pills + flanking phone previews ([Mobbin Pro Headspace Hero](https://mobbin.com/sites/sections/7778c75a-7f4e-4f1d-91ca-13c70d1b041f)). **Avoid:** Oversized playful cartoon illustrations that clash with authentic mountain photography.
10. **VanMoof** — **Steal:** Full-bleed atmospheric photography with left-aligned typography, lightweight ~110 KB HTML, and real-world mounted-phone telemetry/map app showcasing ([Mobbin Pro VanMoof App](https://mobbin.com/sites/sections/f54d5b21-b5a9-4631-a249-e70788205c8d)). **Avoid:** Opaque black-on-black dark pages that hide essential daylight outdoor legibility.
11. **Bonus Mobbin Pro Visual Matches ([`04-mobbin-patterns.md`](./04-mobbin-patterns.md) §9.4):** **Daylight** ([Mobbin](https://mobbin.com/sites/sections/a934cc95-697d-4051-8d07-16e8d1a75e34)) is the closest live visual match to our exact hero formula (sunlit outdoor portrait + warm editorial serif headline + floating frosted-glass nav pill with a single warm gold CTA button); **Lightship** ([Mobbin](https://mobbin.com/sites/sections/fc2935dd-5e56-433a-8db0-97629ad2a904)) shows a crisp centered UI showcase over 3 documentary photo cards; and **Airbnb** ([Mobbin](https://mobbin.com/sites/sections/b4b9a85a-73be-428a-8987-154e4f751fd5)) models a clean search + 5 topic pills header for our `/ghid` and `/trasee` hubs.

---

## 2. „De ce?” Section Content (Research-Backed, Ready-to-Use Romanian Copy)

### Presentation Recommendation
To bridge Owner's Goal 7 (all 8 research-backed benefits) with the clean scannability seen in [`04-mobbin-patterns.md`](./04-mobbin-patterns.md#L113) (Wise/Klarna/Bento patterns):
- **Section Eyebrow:** `DE CE PE MUNTE?`
- **Section H2:** `Muntele îți face bine. Pregătirea te ține în siguranță.`
- **Subhead:** `Ce spun studiile despre timpul petrecut în natură — și cum te ajută aplicația să te bucuri de el fără griji.`
- **Layout:** Two visual bands inside one cohesive `#de-ce` section:
  - **Row A — 6 compact research cards** (3×2 desktop bento grid, horizontal scroll-snap on mobile) on warm cream/sage surfaces with a subtle gold hairline accent, concise stat pill, and a small expandable/linked citation footnote (`Sursă ↗`).
  - **Row B — 2 wider spotlight cards** (`Cum te ajută aplicația`) bridging directly from Salvamont safety reality into concrete offline orientation/SOS and train/weather/group features, leading straight into the Feature Tour.

---

### The 8 Ready-to-Use Romanian Benefit Cards

#### Card 1 — Sănătate mintală, stres și gânduri care nu se mai opresc
- **Headline (RO):** `Liniștește mintea în 90 de minute`
- **Body (RO):** `O plimbare de o oră și jumătate în natură reduce gândurile repetitive și calmează zona creierului legată de stres și depresie — ceva ce mersul prin oraș nu reușește.`
- **Stat Pill:** `-activitate în zona stresului (sgPFC) · 120 min/săpt.`
- **Scientific Backing & Verified Primary URLs:**
  - **Bratman et al. (2015), *PNAS*:** Healthy adults taking a 90-minute walk in a natural setting showed significantly reduced self-reported rumination and decreased neural activity in the subgenual prefrontal cortex (sgPFC), whereas a 90-minute urban walk showed neither effect.  
    - Primary DOI: https://www.pnas.org/doi/10.1073/pnas.1510459112  
    - PubMed (PMID 26124129): https://pubmed.ncbi.nlm.nih.gov/26124129/
  - **White et al. (2019), *Scientific Reports*:** Across ~20,000 adults, spending at least **120 minutes per week in nature** (whether in one weekend hike or several shorter visits) was consistently associated with significantly better self-reported health and psychological well-being.  
    - PubMed (PMID 31197192): https://pubmed.ncbi.nlm.nih.gov/31197192/

#### Card 2 — Inimă puternică și viață mai lungă
- **Headline (RO):** `Fiecare pas adaugă ani sănătoși`
- **Body (RO):** `Nu trebuie să alergi maratoane: mersul constant pe jos scade semnificativ riscul de boli cardiovasculare, iar o singură drumeție de weekend adună ușor peste 10.000 de pași.`
- **Stat Pill:** `-15% risc de mortalitate la fiecare +1.000 pași/zi`
- **Scientific Backing & Verified Primary URLs:**
  - **Banach et al. (2023), *European Journal of Preventive Cardiology*:** Meta-analysis of 17 prospective cohorts (**226,889 participants**) found cardiovascular mortality begins declining at just **2,337 steps/day** and all-cause mortality at **3,867 steps/day**; every additional **+1,000 steps/day** correlated with a **15% lower risk of all-cause mortality**, and every **+500 steps/day** with a **7% lower risk of cardiovascular mortality**.  
    - Journal Article: https://academic.oup.com/eurjpc/article/30/18/1975/7226309  
    - PubMed (PMID 37555441): https://pubmed.ncbi.nlm.nih.gov/37555441/

#### Card 3 — Somn adânc și ritm biologic reglat
- **Headline (RO):** `Dormi mai bine după o zi în aer curat`
- **Body (RO):** `Lumina naturală și efortul moderat pe potecă îți resetează ceasul biologic încă dintr-un singur weekend, ajutându-te să adormi mai repede și mai profund.`
- **Stat Pill:** `~69% resetare a ceasului biologic într-un weekend`
- **Scientific Backing & Verified Primary URLs:**
  - **Wright et al. (2013 & 2017), *Current Biology*:** Exposure solely to natural light-dark cycles outdoors shifts internal melatonin onset ~2 hours earlier into alignment with solar sunset/sunrise; the 2017 follow-up demonstrated that even a **single weekend outdoors** achieves **~69%** of a full week's circadian clock reset.  
    - 2013 Study (PMID 23910656): https://pubmed.ncbi.nlm.nih.gov/23910656/  
    - 2017 Weekend Study (PMID 28162893): https://pubmed.ncbi.nlm.nih.gov/28162893/
  - **Kredlow et al. (2015), *Journal of Behavioral Medicine*:** Meta-analytic review confirming both acute and regular physical activity produce statistically significant improvements in total sleep time, sleep efficiency, and sleep quality.  
    - PubMed (PMID 25596964): https://pubmed.ncbi.nlm.nih.gov/25596964/

#### Card 4 — Oameni reali, prietenie și apartenență
- **Headline (RO):** `Pe potecă, conversațiile sunt altfel`
- **Body (RO):** `Drumețiile în grup reduc stresul și stările depresive mai mult decât mersul singur și construiesc legături reale într-o lume tot mai izolată.`
- **Stat Pill:** `1 din 6 oameni afectat de singurătate (OMS 2025)`
- **Scientific Backing & Verified Primary URLs:**
  - **Marselle, Irvine & Warber (2014), *Ecopsychology*:** Large-scale study of UK *Walking for Health* participants found **group walks in nature** were associated with significantly lower depression, perceived stress, and negative affect, alongside higher positive affect and mental well-being—even buffering major stressful life events.  
    - Primary DOI: https://doi.org/10.1089/eco.2014.0027
  - **WHO Commission on Social Connection (June 2025):** Global report estimates **1 in 6 people worldwide** experience loneliness, linked to ~871,000 deaths/year, urging active community-based social connection.  
    - WHO Press Release: https://www.who.int/news/item/30-06-2025-social-connection-linked-to-improved-heath-and-reduced-risk-of-early-death  
    - WHO Commission Portal: https://www.who.int/groups/commission-on-social-connection
  - **Holt-Lunstad et al. (2010), *PLoS Medicine*:** Meta-analysis across 148 studies showing stronger social relationships increase likelihood of survival by **50%**.  
    - PMC Full Text: https://pmc.ncbi.nlm.nih.gov/articles/PMC2910600/ (PMID 20668659: https://pubmed.ncbi.nlm.nih.gov/20668659/)

#### Card 5 — Copii mai sănătoși și mai atenți în natură
- **Headline (RO):** `Ochi sănătoși și atenție mai bună pentru copii`
- **Body (RO):** `Timpul petrecut afară, la lumină naturală, protejează vederea copiilor împotriva miopiei și le îmbunătățește capacitatea de concentrare mai bine decât joaca în interior.`
- **Stat Pill:** `-23% incidență relativă a miopiei (40 min/zi afară)`
- **Scientific Backing & Verified Primary URLs:**
  - **He et al. (2015), *JAMA* (Randomized Clinical Trial):** Across 1,903 first-grade schoolchildren over 3 years, adding **40 minutes/day of outdoor activity** lowered cumulative myopia incidence from **39.5% to 30.4%** (9.1 percentage-point absolute reduction; ~23% relative reduction, *P* < .001).  
    - PubMed (PMID 26372583): https://pubmed.ncbi.nlm.nih.gov/26372583/
  - **Kuo & Faber Taylor (2004), *American Journal of Public Health*:** National study showing routine activities in **green outdoor settings** significantly reduced attention-deficit/hyperactivity symptoms in children compared with built outdoor or indoor activities across all demographics.  
    - PubMed (PMID 15333318): https://pubmed.ncbi.nlm.nih.gov/15333318/

#### Card 6 — Siguranța pe munte: de ce contează pregătirea
- **Headline (RO):** `8.025 de oameni salvați într-un singur an`
- **Body (RO):** `În 2025, Salvamont România a intervenit în 7.247 de acțiuni — cele mai multe cauzate de echipament necorespunzător, rătăcire pe ceață sau întuneric și subestimarea traseului.`
- **Stat Pill:** `7.247 intervenții · 8.025 salvați · 162 elicopter (2025)`
- **Official Statistics & Verified Primary URLs:**
  - **Salvamont România — Raport oficial de activitate 2025:** **7.247 acțiuni** de salvare și prim-ajutor (+738 față de 2024), **8.025 persoane salvate** (+463 față de 2024), din care **5.048 intervenții iarna** (3.910 pe pârtii, 1.138 în restul zonei montane) și **2.199 vara**; **162 cazuri evacuate cu elicopterele SMURD-IGAV**; **94 de cazuri predate serviciului de medicină legală**; **14.942 apeluri** la Dispeceratul Național Salvamont-Vodafone (6.018 semnalând accidente montane direct sau prin 112).  
    - Official PDF (2025): https://www.salvamontromania.ro/upload/raport-activitate-2025.pdf  
    - Official PDF (2024 baseline — 6.509 acțiuni, 7.562 persoane salvate, 104 decese): https://www.salvamontromania.ro/upload/raport-activitate-2024.pdf  
    - Verified Press Reports (2025): https://www.digi24.ro/stiri/actualitate/social/bilant-salvamont-2025-peste-8-000-de-persoane-au-fost-salvate-de-pe-munte-anul-trecut-3591073 | https://www.g4media.ro/peste-8-000-de-persoane-salvate-de-pe-munte-anul-trecut-in-162-de-cazuri-a-fost-nevoie-de-ajutorul-elicopterelor-echipele-salvamont-nu-au-solicitat-niciodata-sprijin-extern.html  
    - 2024 Fatality Context: https://www.libertatea.ro/stiri/peste-100-de-oameni-au-murit-in-accidente-montane-in-anul-2024-in-romania-5175465
  - **Top Recurrent Causes (Salvamont România / Agerpres / DSU-MAI):** Echipament necorespunzător, părăsirea traseului marcat / rătăcire pe ceață sau noapte, epuizare fizică și lipsa informării prealabile.  
    - Agerpres / Salvamont Recommendations (2026): https://agerpres.ro/social/2026/04/30/salvamont-romania-recomandari-pentru-minivacanta-de-1-mai-600-de-salvamontisti-vor-asigura-permanent--1551604  
    - Agerpres / Salvamont Causes Report: https://agerpres.ro/social/2022/08/08/harghita-peste-150-de-interventii-ale-salvamontistilor-de-la-inceperea-sezonului-echipamentul-necore--961166  
    - DSU / MAI Official Activity Report 2024: https://be.dsu.mai.gov.ro/uploads/Raport_activitate_DSU_2024_eefb24d7e3.pdf

#### Card 7 — Ce adaugă aplicația: Orientare offline & SOS fără semnal
- **Headline (RO):** `Hărți offline și SOS chiar fără semnal`
- **Body (RO):** `Descarci masivul înainte să pleci, primești alertă dacă ieși de pe potecă, iar la nevoie ai coordonatele GPS pregătite pentru SMS și numărul direct al echipei Salvamont din zona ta.`
- **Proof Badge (Product Data):** `32 masive offline · 42 servicii & 108 baze/refugii Salvamont · 2.251 antene 112`
- **Codebase Verification:**
  - Offline massif pack downloads for 32 Carpathian massifs: `app/lib/services/massif_offline_pack_service.dart:39-76` & `app/assets/data/ro_massifs_v1.json`.
  - Offline Salvamont jurisdiction & base/refuge dataset (42 services, 108 bases/refuges across 81 massifs): `web/src/lib/data/salvamont_ro.json` & `web/src/lib/emergency/salvamont_resolver.ts:1-60`.
  - Offline emergency cell-tower & peak coverage dataset (2,251 towers, 4,708 peaks): `web/static/data/romania_emergency_112.json`.
  - Active navigation SOS modal & off-route alerts: `web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte` & `web/src/lib/components/navigation/sos_modal_and_banner.svelte`.

#### Card 8 — Ce adaugă aplicația: Logistică reală pentru munții României
- **Headline (RO):** `Cu trenul la potecă, în grup și la curent cu vremea`
- **Body (RO):** `Găsești trasee accesibile direct din gară, vezi unde sunt prietenii tăi pe munte în Grup Live și verifici din timp vremea, avertizările și rapoartele reale de pe traseu.`
- **Proof Badge (Product Data):** `Filtru „Cu trenul” + mersul CFR · Grup Live · Rapoarte live din teren`
- **Codebase Verification:**
  - Train-accessible flag, station name & walk distance + direct CFR Infofer timetable links: `web/src/lib/models/trail.ts:59-63`, `web/src/lib/stores/trail_store.ts:844,859-860`, `web/src/lib/components/trail/trail_search_bar.svelte:475,652-661`, `app/lib/components/trail/page/trail_getting_there_card.dart:151-152,340-392`, `app/lib/components/map/train_access_sheet.dart:67-84` (links to `https://mersultrenurilor.infofer.ro/ro-RO/Statie/...`).
  - Live group location sharing (`Grup Live`) & live trail condition reports/warnings: `web/src/routes/map/+page.svelte:10-22` & `web/src/routes/map/trail/[handle]/[id]/+page.svelte:12-28`.

---

## 3. Site Map & Information Architecture

### 3.1 Confirming & Refining `03-web-audit.md` Navigation

`03-web-audit.md` proposed top-level tabs `Acasă | Hartă | Aplicația | Comunitate | Trasee`. Refining this against premium outdoor benchmarks (AllTrails, komoot, Apple) and Mobbin's 4–5 item ceiling:

- **Primary Desktop Glass Top Bar (`site_header.svelte` — sticky Liquid Glass, max 5 nav links + utility right cluster):**
  1. **Logo** (`Trasee România` — links to `/` `Acasă`, freeing a tab slot)
  2. **`Hartă`** (`/map` — keep `/map` canonical; redirect `/harta` → 301 `/map` or vice-versa; recommend canonical `/harta` on marketing links only if `/map` remains live alias—see Section 5)
  3. **`Trasee`** (`/trasee` — public Romanian discovery directory by massif, difficulty, & train access; separates public discovery from personal `/trails` "Biblioteca mea")
  4. **`Aplicația`** (`/aplicatia` — full feature showcase, interactive screenshots, iOS/Android/PWA download, changelog; absorbs `/install` via 301)
  5. **`Comunitate`** (`/comunitate` — public Carpathian photo masonry, recent ascents & trail condition reports)
  6. **`Ghiduri`** (`/ghid` — lightweight dropdown or hub link to *Ghid pentru începători*, *Cabane & Refugii*, *Cu trenul la munte*, *Siguranță & Salvamont*)
  - **Right utility cluster:** Theme toggle (sun/moon), `Intră în cont` (subtle ghost text button), and **1 brightest primary gold/forest CTA pill:** `Descarcă aplicația` (`/aplicatia#descarca`).
- **Mobile Navigation:**
  - On `(site)` marketing pages: Slim sticky Liquid Glass top bar (Logo + `Descarcă` pill + clean menu drawer) — **never** the current bottom tab bar (`web/src/lib/components/nav_bar.svelte:77-83`), which belongs exclusively to the `(app)` shell.
  - On `(app)` interactive routes (`/map`, `/lists`, `/trails`, `/profile`): Retain floating Liquid Glass capsule bottom bar on mobile + left icon rail at `lg:` desktop (as recommended in [`03-web-audit.md`](./03-web-audit.md#L160) & [`04-mobbin-patterns.md`](./04-mobbin-patterns.md#L76)).
- **Structured Footer (`footer.svelte` rewrite — replaces `[CONTACT_EMAIL]` placeholder at `web/src/lib/components/footer.svelte:31`):**
  - 4 clean columns on deep forest dark surface: **Descoperă** (Masive populare, Cu trenul la munte, Cabane & Refugii, Trasee ușoare), **Aplicația** (Funcții, Hărți offline, Siguranță & SOS, Descarcă), **Ghid & Siguranță** (Ghid începători, Marcaje montane, Numere Salvamont, De ce pe munte?), **Despre & Legal** (Despre proiect, Contact real, Confidențialitate `/privacy`, Termeni `/terms`).

### 3.2 Complete Section Blueprint for `Acasă` (`/`)

| # | Section | Romanian Heading / Purpose | Layout & Interaction Pattern | Data & Reuse |
|---|---|---|---|---|
| 1 | **Hero** | `Carpații României, în buzunar.` / Subline: `Hărți offline, orientare pas cu pas, acces cu trenul și siguranță Salvamont — într-o aplicație simplă, în limba română.` | Full-bleed high-craft Carpathian dusk/morning photo (VanMoof/Patagonia style) with dark warm-forest scrim, left-aligned display serif H1, **instant trail/massif search pill** (AllTrails pattern), 2 CTAs (`Descarcă gratuit` gold pill + `Deschide harta` glass pill), and subtle phone preview overlapping the fold | Reuses `base/search.svelte` (lazy-bound to Meilisearch on focus — **never** blocks SSR!); hero photo via `@sveltejs/enhanced-img` with `fetchpriority="high"` |
| 2 | **De ce?** (`#de-ce`) | `Muntele îți face bine. Pregătirea te ține în siguranță.` | 6 research-backed benefit cards (3×2 grid, horizontal swipe on mobile) + 2 wide app-value spotlight cards (Section 2 copy verbatim) with gold hairline accents and verifiable source footnotes | Static i18n/TS module (`lib/content/why_cards.ts`), zero runtime fetch, prerendered |
| 3 | **Feature Tour** (`#functii`) | `Tot ce îți trebuie pe potecă, fără să te încurce.` | **Apple / Chronicle horizontal scroll-snap carousel** ([`04-mobbin-patterns.md`](./04-mobbin-patterns.md#L115,L124)): 5 large rounded warm-surface cards peeking right — (1) *Hartă clară & marcaje*, (2) *Navigare offline & alertă ieșire traseu*, (3) *SOS & Salvamont fără semnal*, (4) *Cu trenul & parcare*, (5) *Pașaportul Carpatic & jurnal*. Each slide: 1 clean phone frame + 1 crisp sentence | Optimized AVIF/WebP screenshots in `src/lib/assets/site/` via `@sveltejs/enhanced-img` |
| 4 | **Interactive Map Teaser** | `Explorează Carpații înainte să pleci.` | Framed `rounded-3xl` MapLibre preview of Romania with massif clusters & custom earthy style (`trasee.json`). **Explicit interaction guard:** static preview/overlay *"Apasă pentru a explora harta"* prevents scroll-hijacking; clicking hydrates MapLibre or jumps straight to `/map` | Lazy dynamic `import()` behind `IntersectionObserver` + click gate; zero MapLibre JS in initial landing bundle |
| 5 | **Popular Trails & Massifs** | `Trasee iubite în România` + quick massif chips (`Bucegi`, `Piatra Craiului`, `Făgăraș`, `Retezat`, `Ceahlău`, `Cu trenul`) | 6 curated trail cards (photo, difficulty dot, km, ascent, duration, train badge if applicable) + link to `/trasee` and `/masive/[slug]` | Prerendered/cached snapshot of curated public trails with graceful fallback (fixes broken empty state in `web/src/routes/+page.svelte:258-266`) |
| 6 | **Community Photo Wall** | `Surprins pe potecă de comunitate` | Plain-style uneven masonry of 6–8 real Carpathian hiker photos with small dark-glass trail chips (`Vf. Omu · 14 km`) linking to trail pages + CTA `Vezi comunitatea →` (`/comunitate`) | Public feed endpoint (`scope=public` addition noted in [`03-web-audit.md`](./03-web-audit.md#L148)) |
| 7 | **Safety & Salvamont Band** | `Pregătit pentru orice schimbare de vreme.` | Deep warm-forest contrast band highlighting: 42 servicii & 108 baze/refugii Salvamont offline, coordonate GPS pentru 112/SMS, Grup Live, și link către `/siguranta` + ghidul de siguranță | Backed by `web/src/lib/data/salvamont_ro.json` stats |
| 8 | **„Cu trenul la munte” Spotlight** | `Fără trafic pe DN1. Direct din gară pe potecă.` | Split editorial card showcasing Valea Prahovei / Brașov / Petroșani trailheads reachable by CFR/private rail + 3 instant example cards (e.g., *Bușteni → Cascada Urlătoarea*, *Sinaia → Stâna Regală*, *Predeal → Cabana Susai*) + CTA `/trasee/cu-trenul` | Powered by existing `train_accessible` + `rail_station_name` trail fields (`web/src/lib/models/trail.ts:59-63`) |
| 9 | **Download CTA Band** | `Ia muntele cu tine, chiar și fără semnal.` | Full-bleed meadow/ridge photo (Extra/VanMoof Mobbin pattern) + Liquid Glass card with App Store / Google Play / PWA buttons + **auto-generated QR code on desktop** (already have `qrcode` in `web/package.json:84`!) | Shared `download_cta.svelte` pulling release config from `lib/config/downloads.ts` |
| 10 | **FAQ Accordion + Footer** | `Întrebări frecvente` (6–8 real Romanian hiker Qs: *Funcționează fără semnal?*, *Cât costă?*, *Cum ajung la trasee cu trenul?*, *Cum funcționează SOS Salvamont?*) | Clean accessible `<details>`/`<summary>` accordion + `FAQPage` JSON-LD + full 4-column forest footer | Prerendered static content + JSON-LD |

### 3.3 High-Value Extra Hubs for Romanian Hikers (Prioritized)

| Priority | Hub & Route | Why It Matters in Romania | Existing Data Asset Advantage |
|---|---|---|---|
| **P0 (Ship First)** | **Massif Hub Pages** (`/masive` & `/masive/[slug]`, e.g., `/masive/bucegi`, `/masive/fagaras`, `/masive/piatra-craiului`, `/masive/retezat`) | Romanian hikers search by massif first (`trasee Bucegi`, `trasee Făgăraș`), not by administrative county. | **Ready now:** 32 Carpathian massifs with coordinates/anchors in `app/assets/data/ro_massifs_v1.json` & `app/lib/services/massif_offline_pack_service.dart:43-76`, 4,633 peaks in `web/static/data/romania_peaks_v1.json`, and Salvamont services mapped to 81 massifs in `web/src/lib/data/salvamont_ro.json`. |
| **P0 (Ship First)** | **„Cu trenul la munte”** (`/trasee/cu-trenul` + station anchors like `/trasee/cu-trenul/busteni`, `/sinaia`, `/predeal`, `/zarnesti`, `/petrosani`) | Massive pain point (DN1 weekend gridlock) and high search intent (*trasee cu trenul din București*); **no Romanian competitor has a structured, filterable rail-to-trail index**—only fragmented blog posts. | **Ready now:** `train_accessible`, `rail_station_name`, `rail_station_distance_m`, `rail_station_lat/lon` already live in `web/src/lib/models/trail.ts:59-63`, `web/src/lib/stores/trail_store.ts:859-860`, and CFR timetable builder in `app/lib/components/map/train_access_sheet.dart:67-76`. |
| **P1 (Next Wave)** | **„Cabane & Refugii”** (`/cabane` & `/cabane/[slug]`, e.g., `/cabane/cabana-malaiesti`, `/cabane/cabana-curmatura`, `/cabane/cabana-omu`) | Huge recurring Romanian search volume for cabin altitude, phone numbers, open status, trails passing through, and emergency refuges. `carpati.org` pages are dated/behind Cloudflare; `muntii-nostri.ro` mixes them inside map POIs. | **Partially ready:** 108 Salvamont bases & unmanned refuges already curated in `web/src/lib/data/salvamont_ro.json`; extend with OSM `tourism=alpine_hut` / `wilderness_hut` + curated Romanian hut status. |
| **P1 (Next Wave)** | **„Ghid pentru începători”** (`/ghid`, `/ghid/marcaje-montane`, `/ghid/echipament`, `/ghid/siguranta-salvamont`, `/ghid/reguli-urs`) | Captures top-of-funnel informational searches (`marcaje montane`, `echipament drumeție`, `cum chemi Salvamont`), builds E-E-A-T authority, and funnels beginners straight into the app's offline map & packing list. | Static editorial content written in plain Romanian; directly links to `/siguranta` and `/aplicatia`. |
| **P2 (Seasonal Expansion)** | **Family & Seasonal Guides** (`/trasee/usoare-copii`, `/trasee/de-o-zi`, `/ghid/iarna`, `/ghid/avalanse`) | High weekend & school-holiday demand (`trasee ușoare copii`, `trasee de o zi din București/Brașov/Cluj`). | Programmatically filtered from `difficulty = "easy"`, `duration`, `is_loop`, and `elevation_gain` fields already in `web/src/lib/models/trail.ts:29-36,65`. |

---

## 4. Romanian Hiking SEO Opportunity

### 4.1 Competitive Landscape Audit (Live Checks, 2026-11-25)

| Competitor | Observed Live State & Tech (2026-11-25) | SEO Strengths | Content & UX Gaps We Can Exploit |
|---|---|---|---|
| **Munții Noștri** (`https://muntii-nostri.ro/`) | HTTP 200, 133 KB HTML, H1 *"Trasee pentru toate pasiunile montane"*; JSON-LD: `Organization`, `WebSite`, `SearchAction` | Strongest Romanian domain authority for official homologated trails, markings (bandă/triunghi/cruce/punct), and paper-map heritage (Schubert & Franzke) | Rigid mobile UX & auth complaints on community forums; weak modern visual storytelling; no structured *"Cu trenul"* filter hub; no live group tracking or modern Liquid Glass web UX |
| **Carpati.org** (`https://www.carpati.org/`) | Returned HTTP 403 Cloudflare managed challenge to standard GET (2026-11-25) | Legacy 20-year authority (founded 2004), massive archive of trip journals, huts, refuges, and Salvamont contacts | Dated 2000s forum UI, poor mobile experience, aggressive Cloudflare friction, no native modern offline GPS navigation app |
| **AllTrails Romania** (`https://www.alltrails.com/romania`) | Root 331 KB HTML (`Organization` JSON-LD); `/romania` returns 403 to non-browser clients | Massive global programmatic SEO authority; strong recent user reviews & photos on popular routes | Machine-translated Romanian copy; frequent unhomologated/unofficial user tracks; weak Romanian trail-marking fidelity; offline maps locked behind paid AllTrails+ |
| **Mapy.com** (formerly Mapy.cz, `https://mapy.com/en/`) | HTTP 200, 14 KB empty SPA shell, zero H1, zero JSON-LD | Loved by Romanian hikers (`r/RoHiking`) for crisp OSM hiking map rendering & free offline country maps; huge organic backlink profile via shared route links | **Zero programmatic SEO content pages** (no massif guides, no Romanian editorial trail descriptions, no Salvamont or CFR train integration) |
| **TraseeRomânia.ro** (`https://traseeromania.ro/`) | HTTP 200, 113 KB HTML, H1 *"Salut!"*, zero JSON-LD | General domestic travel ideas (car, moto, sightseeing, some hiking) | Not a dedicated mountain navigation platform; generic travel-blog structure without GPX, elevation scrubbers, offline maps, or safety data |
| **MuntiiRomaniei.ro** (`https://muntiiromaniei.ro/`) | HTTP 200, 152 KB HTML, title *"Zbor peste Munții României — Fotografii și filmări aeriene"* (`WebPage`, `BreadcrumbList`) | Aerial photography brand matching the exact keyword phrase | **Not a trail directory or hiking app** — purely an aerial photography/video showcase |

**Key Strategic Takeaway:** Today, Romanian hikers split across **three separate tools**—*Munții Noștri* for official trail documentation, *Mapy.com* for clean offline navigation, and fragmented blogs/*Decathlon*/*InfoAlpin* articles for *trasee cu trenul*, *trasee copii*, and *cabane*. No Romanian platform combines **modern mobile-first UX + clean programmatic SEO + live/offline Romanian safety & train data**.

### 4.2 Top Romanian Hiking Search Query Clusters & Demand Tiers

> **Transparency Note:** Without paid Google Ads Keyword Planner / Ahrefs API access, exact monthly search volumes are intentionally **not invented**. Clusters below are grouped into **relative demand tiers** based on observed Romanian SERP saturation, competitor site architecture (`muntii-nostri.ro`, `carpati.org`, `decathlon.ro`, `infoalpin.ro`, `travelista.ro`), and seasonal weekend search behavior.

| Relative Demand Tier | Representative Romanian Queries | Primary Search Intent | Current SERP Winners | Our Target Landing URL |
|---|---|---|---|---|
| **Tier 1 — Head Massif & Core Queries (Highest)** | `trasee montane`, `trasee montane România`, `trasee Bucegi`, `trasee Piatra Craiului`, `trasee Făgăraș`, `trasee Retezat`, `hartă Munții Bucegi` | Discovery + Interactive Map + Filtering | `muntii-nostri.ro`, `carpati.org`, `alltrails.com`, travel blogs | `/`, `/trasee`, `/masive/bucegi`, `/masive/piatra-craiului`, `/masive/fagaras`, `/masive/retezat` |
| **Tier 1 — Iconic Peak & Landmark Trails (Highest)** | `traseu Vârful Omu`, `cel mai ușor traseu spre Vf. Omu`, `traseu Vârful Moldoveanu`, `traseu Cascada Urlătoarea`, `Prăpăstiile Zărneștilor`, `Jepii Mari`, `Babele Sfinx traseu` | Actionable Trail Planning (time, difficulty, elevation, GPX, weather) | `muntii-nostri.ro`, `carpati.org`, `alltrails.com`, blogs | `/trasee/bucegi/varful-omu-...`, `/trasee/fagaras/varful-moldoveanu-...`, `/trasee/bucegi/cascada-urlatoarea` |
| **Tier 2 — Cabane & Refugii (High, High Intent)** | `cabane munte România`, `Cabana Mălăiești traseu`, `Cabana Curmătura`, `Cabana Omu`, `Cabana Podragu`, `refugii Făgăraș`, `cazare cabane Piatra Craiului` | Hut info, altitude, phone/access, connected trails | `carpati.org`, individual cabin sites, `muntii-fagaras.ro`, `amfostacolo.ro` | `/cabane`, `/cabane/cabana-malaiesti`, `/cabane/cabana-curmatura`, etc. |
| **Tier 2 — Family, Beginner & Weekend Queries (High)** | `trasee ușoare copii`, `trasee montane începători`, `trasee de o zi din București`, `trasee de o zi lângă Brașov`, `trasee circuit` | Low-risk filtering (duration ≤ 3 h, low ascent, clear markings) | `decathlon.ro`, `family2go.ro`, `kindertrips.com`, `infoalpin.ro` | `/trasee/usoare`, `/trasee/cu-copiii`, `/trasee/circuit`, `/ghid` |
| **Tier 2 — Rail-Accessible Hiking (High Growth / Low Competition)** | `trasee montane cu trenul`, `trasee cu trenul din București`, `trasee din gara Bușteni`, `trasee din gara Sinaia`, `trasee fără mașină munte` | Logistics: station → trailhead walk distance + CFR timetable | Scattered blog listicles (`decathlon.ro`, `mountainsoul.ro`, `travelista.ro`) — **no structured app index!** | `/trasee/cu-trenul`, `/trasee/cu-trenul/busteni`, `/trasee/cu-trenul/sinaia` |
| **Tier 3 — Safety, Markings & Equipment (Evergreen Authority)** | `marcaje montane România`, `echipament drumeție munte`, `număr telefon Salvamont`, `aplicație hărți montane offline`, `ce faci dacă te rătăcești pe munte` | Informational / Safety / App comparison | `salvamontromania.ro`, `muntii-nostri.ro`, `r/RoHiking`, gear blogs | `/ghid/marcaje-montane`, `/ghid/echipament`, `/siguranta`, `/aplicatia` |

### 4.3 Programmatic SEO Architecture

1. **Clean, Human-Readable URL Taxonomy (ASCII Canonical Slugs):**
   - **Massif hubs:** `/masive` and `/masive/[slug]` (32 initial pages generated from `ro_massifs_v1.json`, e.g., `/masive/bucegi`, `/masive/fagaras`, `/masive/piatra-craiului`). Each renders: massif intro & elevation range, peak highlights (from `romania_peaks_v1.json`), local Salvamont jurisdiction & phone (from `salvamont_ro.json`), top trails by difficulty, train-accessible routes in that massif, and nearby huts.
   - **Trail detail SEO pages:** `/trasee/[masiv]/[slug]` (e.g., `/trasee/bucegi/busteni-cascada-urlatoarea`). **Important migration rule:** keep existing `/map/trail/@[handle]/[id]` and `/trail/view/@[handle]/[id]` working for app deep links and private user tracks, and set `<link rel="canonical">` on curated public catalog trails to `/trasee/[masiv]/[slug]` (or 301 `/trail/view/@romania/[id]` → `/trasee/[masiv]/[slug]`).
   - **Hut & Refuge pages:** `/cabane` and `/cabane/[slug]` (linking bidirectionally to every trail passing within 500 m of the hut/refuge and its parent massif).
   - **Faceted Filter Landing Pages (Curated, Indexable Only):** `/trasee/usoare`, `/trasee/cu-copiii`, `/trasee/cu-trenul`, `/trasee/circuit`, `/trasee/chei-si-cascade` (powered by `is_water_gorge` at `web/src/lib/models/trail.ts:64` and `is_loop` at L65!). Arbitrary query-string combinations on `/map?minLat=...&difficulty=...` must output `<meta name="robots" content="noindex,follow">` to prevent crawl-budget traps.
2. **Thin-Content & Index Hygiene Guardrails:**
   - Only `index,follow` public trails that pass a **quality threshold** (public visibility + valid GPX geometry + distance > 0 + description or massif assignment + non-duplicate).
   - Personal user uploads with bare auto-generated titles (*"Morning Walk 2026-05-01"*) default to `noindex,follow` until promoted/curated, avoiding AllTrails-style low-quality UGC dilution.
   - Generate dynamic `routes/sitemap.xml/+server.ts` (split into sitemap index if > 5,000 URLs: `sitemap-pages.xml`, `sitemap-massifs.xml`, `sitemap-trails.xml`, `sitemap-cabane.xml`) and `routes/robots.txt/+server.ts` blocking `/api/`, `/settings/`, `/auth/`, `/unde/`, `/trail/edit/`.
3. **Internal Linking Graph:**
   - `Acasă (/)` → top 6 Massifs + `/trasee/cu-trenul` + `/cabane` + `/ghid` + `/aplicatia`
   - `/masive/[slug]` ↔ every `/trasee/[masiv]/[slug]` in that massif ↔ `/cabane/[slug]` in that massif ↔ `/siguranta` (specific Salvamont service)
   - `/trasee/[masiv]/[slug]` → Breadcrumb (`Acasă > Masive > Bucegi > Traseu`) + *"Cum ajungi (Cu trenul)"* link to `/trasee/cu-trenul` + *"Descarcă offline în aplicație"* CTA to `/aplicatia` + 3–4 related trails in the same massif
4. **Romanian Diacritics, Canonical & `hreflang` Strategy:**
   - **URLs:** Strip Romanian diacritics cleanly (`ă/â→a`, `î→i`, `ș→s`, `ț→t`, reusing the diacritic stripping logic pattern in `app/lib/components/map/train_access_sheet.dart:12-63`) for canonical slugs (`/masive/fagaras`, `/trasee/usoare`).
   - **Visible Copy, `<title>`, `<h1>`, & Schema:** Always use proper Romanian diacritics (`ș`/`ț` with comma below, never cedilla `ş`/`ţ`)—Google treats diacritic and non-diacritic Romanian queries interchangeably while rewarding authentic Romanian UX.
   - **`hreflang`:** Ship Romanian as the primary canonical language at bare URLs (`<html lang="ro">` default for anonymous visitors without English `Accept-Language`, or explicit `ro` on `(site)` routes). Only emit `hreflang="en"` alternates once actual translated `/en/...` URLs exist—never point two `hreflang` tags at the same URL with cookie-switched language.

---

## 5. SvelteKit Technical Architecture Notes (Grounded in `web/`)

### 5.1 Current Codebase Bottlenecks (Verified `path:line`)

1. **Homepage 307 redirect kills SEO & marketing entry:** `web/src/routes/+page.server.ts:4-6` unconditionally runs `redirect(307, "/map")`. Removing this redirect and moving `/` into `routes/(site)/+page.svelte` is prerequisite #1.
2. **Global layout couples marketing & app chrome:** `web/src/routes/+layout.svelte:190-194,243-252` uses pathname checks (`isFullScreenMapRoute`, `isNavigateRoute`) to conditionally hide padding/navbar while ALWAYS mounting `<NavBar>` (`web/src/lib/components/nav_bar.svelte:77-83`), `<UploadDialog>`, PocketBase cross-tab auth refresh (`+layout.svelte:96-166`), and global `notifications_index` server loads (`web/src/routes/+layout.server.ts:9-16`).
3. **Every page request currently blocks on PocketBase `/search/token`:** `web/src/hooks.server.ts:449-476` fetches a Meilisearch token from PocketBase for EVERY request not matched by `classifyFastPathRequest` (`hooks.server.ts:57-80`), and if PocketBase is unreachable returns HTTP 503 (`hooks.server.ts:133-138,468-470`). On public marketing routes, this adds unnecessary TTFB and makes the marketing site go down whenever PocketBase restarts!
   - *Correction to [`03-web-audit.md`](./03-web-audit.md#L96):* `web/src/hooks.server.ts:610-613` **does** already implement `transformPageChunk` replacing `<html lang="en">` from `web/src/app.html:2` with `resolvedLocale` (`hooks.server.ts:598-601`). However, `resolvedLocale` is only applied on requests that pass through the full `auth` hook—any new marketing fast-path or prerendered page must explicitly set `lang="ro"` (or apply `transformPageChunk` before returning). Also note `removeLinkFromHeaders` (`hooks.server.ts:640-645`) deletes HTTP `Link` preload headers—review whether SvelteKit asset preload hints should be preserved on `(site)` routes for faster LCP!
4. **Heavy assets & bundles on legacy home:**
   - `web/static/models/wanderer_diorama_dark.png` (**3.43 MB**) + `wanderer_diorama_light.png` (**2.02 MB**) = **5.45 MB** source PNGs referenced at `web/src/routes/+page.svelte:226-237`.
   - Eager `@threlte/core` + `three` dynamic import at `web/src/routes/+page.svelte:55-64` and `ssr: { noExternal: ['three'] }` in `web/vite.config.ts:33`.
   - Client-side `fetch("/md/about.md")` + `marked` parse at `web/src/routes/+page.svelte:26,65-73` causing empty SSR content and CLS.
   - Global FontAwesome 7 CSS imports (`fontawesome.min.css`, `solid.min.css`, `regular.min.css`) at `web/src/css/app.css:1-3` loaded on every page.
   - `web/src/app.html:15` hardcodes static `<meta name="color-scheme" content="light">` and lacks `<meta name="theme-color">` for browser chrome harmony.
5. **Config note:** This repo uses **SvelteKit 3** (`@sveltejs/kit: ^3.1.0` in `web/package.json:22`) where kit configuration lives directly inside `web/vite.config.ts:15-31` (there is no `svelte.config.js`). `@sveltejs/enhanced-img` (`^1.0.0`, `web/package.json:21`) is **already registered** in `web/vite.config.ts:18`!
6. **`MetaTags` component gap:** `web/src/lib/components/base/meta_tags.svelte:1-559` already supports `title`, `titleTemplate`, `robots`, `description`, `canonical`, `languageAlternates`, and full `openGraph`, but is barely used (e.g. `web/src/routes/install/+page.svelte:60` passes only `title`), lacks first-class `twitter` card props (requires verbose `additionalMetaTags`), and has no companion JSON-LD emitter.

### 5.2 SvelteKit Route Groups: `(site)` vs. `(app)` Separation

```text
web/src/routes/
├── +layout.svelte                 # Minimal root shell: CSS tokens, theme sync, Toast, PageLoadingBar ONLY
├── +layout.server.ts              # Lightweight user/locale check (skip notifications on (site) routes!)
├── +error.svelte                  # Branded Romanian error page
├── sitemap.xml/+server.ts         # Dynamic XML sitemap (cached 1h, CDN Cache-Control)
├── robots.txt/+server.ts          # Clean crawler directives
│
├── (site)/                        # MARKETING & SEO GROUP
│   ├── +layout.svelte             # Sticky Liquid Glass SiteHeader + Footer + skip link (NO NavBar, NO UploadDialog)
│   ├── +page.svelte               # Acasă (SSR + HTTP cache / ISR-style Cache-Control; remove old +page.server.ts redirect!)
│   ├── aplicatia/+page.svelte     # Aplicația (absorbs /install; export const prerender = true or cached SSR for GitHub release)
│   ├── comunitate/+page.svelte    # Public photo masonry & trail reports (SSR)
│   ├── siguranta/+page.svelte     # SOS, Salvamont 42 services directory, offline safety (prerender = true)
│   ├── masive/
│   │   ├── +page.svelte           # All 32 Carpathian massifs index (prerender = true)
│   │   └── [slug]/+page.svelte    # Programmatic massif hub (SSR + edge cache)
│   ├── trasee/
│   │   ├── +page.svelte           # Public Romanian trails discovery directory (SSR)
│   │   ├── cu-trenul/+page.svelte # Train-accessible trails hub (SSR)
│   │   ├── usoare/+page.svelte    # Beginner & family trails (SSR)
│   │   └── [masiv]/[slug]/+page.svelte  # SEO Trail detail page (SSR + JSON-LD)
│   ├── cabane/
│   │   ├── +page.svelte           # Huts & refuges directory
│   │   └── [slug]/+page.svelte    # Individual hut/refuge page
│   ├── ghid/
│   │   ├── +page.svelte           # Ghid pentru începători hub (prerender = true)
│   │   └── [topic]/+page.svelte   # marcaje-montane, echipament, siguranta-salvamont (prerender = true)
│   ├── despre/+page.svelte        # About & mission (prerender = true)
│   ├── privacy/+page.svelte       # Moved under (site) chrome
│   └── terms/+page.svelte         # Moved under (site) chrome
│
└── (app)/                         # INTERACTIVE PRODUCT SHELL
    ├── +layout.svelte             # Floating Liquid Glass NavBar (mobile bottom / lg left rail) + UploadDialog + auth refresh
    ├── map/...                    # Full-screen MapLibre explorer, trail map view, /navigate, /print
    ├── trails/...                 # Personal library ("Biblioteca mea")
    ├── lists/...                  # Saved lists
    ├── trail/...                  # Editor & legacy /trail/view redirects
    ├── profile/...                # Profiles, stats, future Carpathian Passport
    ├── settings/...               # 12 settings pages
    ├── login/, register/, auth/, consent/, unde/
    └── install/+page.server.ts    # 301 permanent redirect → /aplicatia#descarca
```

**Critical `hooks.server.ts` Enhancement for `(site)` Performance & Resilience:**
- Extend `classifyFastPathRequest` (`web/src/hooks.server.ts:57-80`) or add a `public_site` branch for anonymous GET requests on `(site)` routes (`/` when no `pb_auth` cookie, `/aplicatia`, `/ghid/*`, `/siguranta`, `/despre`, `/masive/*`, `/cabane/*`) that **skips** `pb.send("/search/token")` (`hooks.server.ts:449-476`), sets `Cache-Control: public, max-age=300, stale-while-revalidate=3600`, and still runs the `transformPageChunk` `<html lang="...">` replacement (`hooks.server.ts:610-613`) defaulting anonymous Romanian traffic to `lang="ro"`.
- Fetch the Meilisearch search token lazily via a lightweight client endpoint only when a user focuses the hero search box!

### 5.3 Image, Font & Asset Performance Strategy (Target: Mobile 4G LCP < 2.0 s)

| Asset Class | Current Bottleneck (`path:line`) | Redesign Strategy | Performance Budget |
|---|---|---|---|
| **Hero & Marketing Photography** | 5.45 MB diorama PNGs (`web/static/models/wanderer_diorama_*.png` via `web/src/routes/+page.svelte:226-237`) | Delete diorama PNGs & remove `@threlte/core`/`three` from landing (and `web/vite.config.ts:33` if 3D is retired). Store editorial Carpathian photos & app screenshots in `src/lib/assets/site/` and render with `<enhanced:img>` (already enabled at `web/vite.config.ts:18`) generating AVIF + WebP + responsive `sizes` (`w=480;768;1280;1920`). Set `fetchpriority="high"` + `loading="eager"` + `decoding="sync"` on hero LCP image only; `loading="lazy"` + `decoding="async"` on all below-the-fold images. | Hero LCP image ≤ 120 KB AVIF (mobile) / ≤ 220 KB (desktop); all below-the-fold images ≤ 60–90 KB |
| **Icons** | Full FontAwesome 7 CSS + webfonts globally imported (`web/src/css/app.css:1-3`) | Split CSS entrypoints: `(site)` imports zero FontAwesome—uses lightweight tree-shaken inline SVG icons (Lucide Svelte or inline SVG sprite < 8 KB). Keep FontAwesome scoped strictly inside `(app)/+layout.svelte` until app routes finish migrating. | 0 KB icon webfonts on `(site)` routes (saves ~100+ KB + eliminates icon FOIT/CLS) |
| **Typography** | 5 IBM Plex Sans weights with legacy `.ttf` fallbacks (`web/src/css/app.css:51-99`) | Keep self-hosted WOFF2 only (drop `.ttf` fallback; all modern browsers support WOFF2) via existing `wawoff2` script (`web/scripts/optimize-static-assets.mjs:11-27`). Add 1 variable display serif WOFF2 subsetted to `latin` + `latin-ext` (Romanian diacritics: `ăâîșțĂÂÎȘȚ`, e.g., *Fraunces* or *Instrument Serif*, ≤ 35 KB). Preload ONLY hero display font + IBM Plex Regular/SemiBold WOFF2 in `(site)/+layout.svelte` `<svelte:head>`. | Total critical font transfer ≤ 120 KB; `font-display: swap` + matched `size-adjust` fallback metrics to keep CLS near 0 |
| **JavaScript Bundle** | 37 MB client build; >1 MB chunks + MapLibre + `marked` bundled on `/` ([`03-web-audit.md`](./03-web-audit.md#L95)) | Remove `marked` & client `fetch("/md/about.md")` (`web/src/routes/+page.svelte:26,65-73`). Never statically import `maplibre-gl` in `(site)`—dynamically `import()` the map teaser only after `IntersectionObserver` + user tap. | Initial `(site)` JS hydrated payload < 60 KB gzipped |
| **Theme & Status Bar** | Static `color-scheme` + no `theme-color` (`web/src/app.html:15`) | Add dynamic `<meta name="theme-color">` updated inside the anti-FOUC inline script (`web/src/app.html:16-26`) to match warm cream (`#F7FAF9`) in light mode and deep pine (`#131F1C`) in dark mode. | Zero theme flash; native browser chrome integration |

### 5.4 Animations Without Hurting Core Web Vitals (CLS < 0.05, INP < 200 ms)

1. **Compositor-Only Motion Rule:** Every scroll reveal, card hover, and carousel transition animates **exclusively** `transform` and `opacity` (never `height`, `top`, `margin`, `padding`, or `backdrop-filter` radius transitions). Use `translate3d(0, 20px, 0) → translate3d(0, 0, 0)` with `550ms cubic-bezier(0.22, 1, 0.36, 1)`.
2. **Zero-CLS Below-the-Fold Rendering:**
   - Apply explicit `width`/`height` or CSS `aspect-ratio` on every image, phone frame, map container, and trail card skeleton.
   - Use `content-visibility: auto; contain-intrinsic-size: auto 560px;` on below-the-fold marketing `<section>` blocks so mobile browsers skip layout/paint work until scroll approaches—accelerating initial LCP and TBT.
3. **Global `prefers-reduced-motion` Guard (currently missing across `web/`):**
   ```css
   @media (prefers-reduced-motion: reduce) {
     *, *::before, *::after {
       animation-duration: 0.01ms !important;
       animation-iteration-count: 1 !important;
       transition-duration: 0.01ms !important;
       scroll-behavior: auto !important;
     }
   }
   ```
   And inside the Svelte `use:reveal` action (`lib/actions/reveal.ts`), check `window.matchMedia('(prefers-reduced-motion: reduce)').matches` before applying initial `opacity: 0` so SSR HTML is immediately readable if JS fails or reduced motion is enabled.
4. **Liquid Glass Cost Control:** Restrict `backdrop-filter: blur(14px)` strictly to small floating chrome elements (top header pill, floating map controls, bottom capsule)—never on full-bleed scrolling cards or masonry items, where GPU compositing layers cause frame drops on mid-range Android devices.
5. **Non-Scroll-Hijacking Map Teaser:** Render a static enhanced map image + glass *"Explorează harta interactiv"* pill by default; load `maplibre-gl` only when the section intersects the viewport *and* the user clicks/taps to interact (preserving 60 fps page scrolling and zero forced reflows).

### 5.5 Structured Data (JSON-LD) Specifications

Create a small reusable Svelte 5 helper `web/src/lib/components/base/json_ld.svelte` (paired with `web/src/lib/components/base/meta_tags.svelte`) that serializes typed `schema.org` objects and safely escapes `<` as `\u003c` to prevent XSS/script-tag breakout:

```svelte
<script lang="ts">
  let { data }: { data: Record<string, unknown> } = $props();
  const serialized = $derived(JSON.stringify(data).replace(/</g, "\\u003c"));
</script>
<svelte:head>
  {@html `<script type="application/ld+json">${serialized}</script>`}
</svelte:head>
```

#### 1. `SoftwareApplication` + `Organization` + `WebSite` (on `/` and `/aplicatia`)
```json
{
  "@context": "https://schema.org",
  "@graph": [
    {
      "@type": "Organization",
      "@id": "https://trasee.skillfy.ro/#org",
      "name": "Trasee România",
      "url": "https://trasee.skillfy.ro/",
      "logo": "https://trasee.skillfy.ro/favicon-192x192.png"
    },
    {
      "@type": "WebSite",
      "@id": "https://trasee.skillfy.ro/#website",
      "url": "https://trasee.skillfy.ro/",
      "name": "Trasee România",
      "inLanguage": "ro-RO",
      "publisher": { "@id": "https://trasee.skillfy.ro/#org" },
      "potentialAction": {
        "@type": "SearchAction",
        "target": "https://trasee.skillfy.ro/trasee?q={search_term_string}",
        "query-input": "required name=search_term_string"
      }
    },
    {
      "@type": "SoftwareApplication",
      "name": "Trasee România",
      "operatingSystem": "iOS, Android, Web",
      "applicationCategory": "TravelApplication",
      "applicationSubCategory": "Hiking & Outdoor Navigation",
      "inLanguage": "ro",
      "offers": {
        "@type": "Offer",
        "price": "0",
        "priceCurrency": "RON"
      },
      "featureList": [
        "Hărți montane offline pentru 32 masive din Carpați",
        "Alertă de ieșire de pe traseu și navigație GPS",
        "SOS fără semnal și numere directe Salvamont",
        "Filtru trasee accesibile cu trenul și orar CFR",
        "Grup Live și rapoarte din teren"
      ],
      "publisher": { "@id": "https://trasee.skillfy.ro/#org" }
    }
  ]
}
```
*(Add `"aggregateRating"` ONLY once verified App Store / Google Play review counts exist—never hardcode placeholder ratings!)*

#### 2. `TouristTrip` + `SportsActivityLocation` (on `/trasee/[masiv]/[slug]`)
```json
{
  "@context": "https://schema.org",
  "@type": "TouristTrip",
  "name": "Bușteni – Cascada Urlătoarea",
  "description": "Traseu ușor de pădure în Munții Bucegi, accesibil direct din gara Bușteni, ideal pentru începători și familii cu copii.",
  "touristType": ["Drumeție montană", "Familii cu copii"],
  "inLanguage": "ro-RO",
  "url": "https://trasee.skillfy.ro/trasee/bucegi/busteni-cascada-urlatoarea",
  "image": ["https://trasee.skillfy.ro/api/v1/files/trails/.../cover.webp"],
  "itinerary": {
    "@type": "ItemList",
    "itemListElement": [
      { "@type": "ListItem", "position": 1, "name": "Gara Bușteni (885 m)" },
      { "@type": "ListItem", "position": 2, "name": "Cascada Urlătoarea (1.055 m)" }
    ]
  },
  "subjectOf": {
    "@type": "SportsActivityLocation",
    "name": "Traseu Bușteni – Cascada Urlătoarea",
    "geo": {
      "@type": "GeoCoordinates",
      "latitude": 45.4119,
      "longitude": 25.5364
    },
    "containedInPlace": {
      "@type": "Mountain",
      "name": "Munții Bucegi",
      "url": "https://trasee.skillfy.ro/masive/bucegi"
    },
    "additionalProperty": [
      { "@type": "PropertyValue", "name": "Distanță", "value": "4.8", "unitCode": "KMT" },
      { "@type": "PropertyValue", "name": "Diferență de nivel", "value": "210", "unitCode": "MTR" },
      { "@type": "PropertyValue", "name": "Dificultate", "value": "Ușor" },
      { "@type": "PropertyValue", "name": "Acces cu trenul", "value": "Gara Bușteni" }
    ]
  }
}
```

#### 3. `Mountain` / `Place` (on `/masive/[slug]`) & `LodgingBusiness` / `Place` (on `/cabane/[slug]`)
```json
{
  "@context": "https://schema.org",
  "@type": "Mountain",
  "name": "Munții Bucegi",
  "description": "Ghid complet de trasee montane, hărți offline, cabane, acces cu trenul și contacte Salvamont pentru Munții Bucegi.",
  "url": "https://trasee.skillfy.ro/masive/bucegi",
  "geo": {
    "@type": "GeoCoordinates",
    "latitude": 45.4309,
    "longitude": 25.4721,
    "elevation": "2507 m"
  },
  "containedInPlace": {
    "@type": "Country",
    "name": "România"
  }
}
```
*(For `/cabane/[slug]`, use `"@type": ["LodgingBusiness", "Place"]` for staffed mountain huts like Cabana Mălăiești with `telephone`, `geo.elevation`, and `containedInPlace`, and `"@type": "Place"` with `additionalType: "https://schema.org/EmergencyService"` / `"Refugiu montan"` for unmanned Salvamont/alpine refuges.)*

#### 4. `FAQPage` (on `/`, `/aplicatia`, and `/ghid/*`)
```json
{
  "@context": "https://schema.org",
  "@type": "FAQPage",
  "mainEntity": [
    {
      "@type": "Question",
      "name": "Funcționează aplicația pe munte fără semnal la telefon?",
      "acceptedAnswer": {
        "@type": "Answer",
        "text": "Da. Poți descărca pachetul offline pentru oricare dintre cele 32 de masive din Carpați înainte să pleci, iar navigația GPS, alertarea la ieșirea de pe traseu, coordonatele pentru 112/SMS și numerele Salvamont funcționează fără internet."
      }
    },
    {
      "@type": "Question",
      "name": "Pot găsi trasee montane accesibile cu trenul?",
      "acceptedAnswer": {
        "@type": "Answer",
        "text": "Da. Filtrul «Cu trenul» îți arată traseele care pornesc aproape de gară, distanța de mers pe jos până la intrarea în potecă și legătura directă către mersul trenurilor CFR Infofer."
      }
    }
  ]
}
```

#### 5. `BreadcrumbList` (on every nested `(site)` page)
```json
{
  "@context": "https://schema.org",
  "@type": "BreadcrumbList",
  "itemListElement": [
    { "@type": "ListItem", "position": 1, "name": "Acasă", "item": "https://trasee.skillfy.ro/" },
    { "@type": "ListItem", "position": 2, "name": "Masive", "item": "https://trasee.skillfy.ro/masive" },
    { "@type": "ListItem", "position": 3, "name": "Munții Bucegi", "item": "https://trasee.skillfy.ro/masive/bucegi" }
  ]
}
```

#### 6. `ImageObject` / `ImageGallery` (on `/comunitate`)
```json
{
  "@context": "https://schema.org",
  "@type": "ImageGallery",
  "name": "Fotografii din Carpați — Comunitatea Trasee România",
  "url": "https://trasee.skillfy.ro/comunitate",
  "associatedMedia": [
    {
      "@type": "ImageObject",
      "contentUrl": "https://trasee.skillfy.ro/api/v1/files/...",
      "caption": "Răsărit pe Creasta Pietrei Craiului",
      "contentLocation": { "@type": "Mountain", "name": "Munții Piatra Craiului" },
      "creator": { "@type": "Person", "name": "@utilizator" },
      "datePublished": "2026-10-12"
    }
  ]
}
```

---

## 6. Verification & Source Index

All external claims in this report were verified on 2026-11-25 against direct canonical URLs (NCBI PubMed/eUtils metadata API, official Salvamont România PDFs, WHO, Agerpres, DSU/MAI, and live HTTP inspection):

- **Health & Nature Science:**
  - Bratman et al. (2015), *PNAS* — https://www.pnas.org/doi/10.1073/pnas.1510459112 | https://pubmed.ncbi.nlm.nih.gov/26124129/
  - White et al. (2019), *Scientific Reports* — https://pubmed.ncbi.nlm.nih.gov/31197192/
  - Banach et al. (2023), *European Journal of Preventive Cardiology* — https://academic.oup.com/eurjpc/article/30/18/1975/7226309 | https://pubmed.ncbi.nlm.nih.gov/37555441/
  - Wright et al. (2013 & 2017), *Current Biology* — https://pubmed.ncbi.nlm.nih.gov/23910656/ | https://pubmed.ncbi.nlm.nih.gov/28162893/
  - Kredlow et al. (2015), *Journal of Behavioral Medicine* — https://pubmed.ncbi.nlm.nih.gov/25596964/
  - Marselle, Irvine & Warber (2014), *Ecopsychology* — https://doi.org/10.1089/eco.2014.0027
  - WHO Commission on Social Connection (June 2025) — https://www.who.int/news/item/30-06-2025-social-connection-linked-to-improved-heath-and-reduced-risk-of-early-death | https://www.who.int/groups/commission-on-social-connection
  - Holt-Lunstad et al. (2010), *PLoS Medicine* — https://pmc.ncbi.nlm.nih.gov/articles/PMC2910600/ | https://pubmed.ncbi.nlm.nih.gov/20668659/
  - He et al. (2015), *JAMA* — https://pubmed.ncbi.nlm.nih.gov/26372583/
  - Kuo & Faber Taylor (2004), *American Journal of Public Health* — https://pubmed.ncbi.nlm.nih.gov/15333318/
- **Salvamont România & IGSU/DSU Official Statistics:**
  - Salvamont România Activity Report 2025 (PDF): https://www.salvamontromania.ro/upload/raport-activitate-2025.pdf
  - Salvamont România Activity Report 2024 (PDF): https://www.salvamontromania.ro/upload/raport-activitate-2024.pdf
  - Digi24 & G4Media 2025 Salvamont Bilanț Coverage: https://www.digi24.ro/stiri/actualitate/social/bilant-salvamont-2025-peste-8-000-de-persoane-au-fost-salvate-de-pe-munte-anul-trecut-3591073 | https://www.g4media.ro/peste-8-000-de-persoane-salvate-de-pe-munte-anul-trecut-in-162-de-cazuri-a-fost-nevoie-de-ajutorul-elicopterelor-echipele-salvamont-nu-au-solicitat-niciodata-sprijin-extern.html
  - Libertatea 2024 Fatalities Report: https://www.libertatea.ro/stiri/peste-100-de-oameni-au-murit-in-accidente-montane-in-anul-2024-in-romania-5175465
  - Agerpres Salvamont Safety & Causes: https://agerpres.ro/social/2026/04/30/salvamont-romania-recomandari-pentru-minivacanta-de-1-mai-600-de-salvamontisti-vor-asigura-permanent--1551604 | https://agerpres.ro/social/2022/08/08/harghita-peste-150-de-interventii-ale-salvamontistilor-de-la-inceperea-sezonului-echipamentul-necore--961166
  - DSU / MAI 2024 Activity Report (PDF): https://be.dsu.mai.gov.ro/uploads/Raport_activitate_DSU_2024_eefb24d7e3.pdf
- **Benchmark & Competitor References:**
  - AllTrails 100M press release: https://www.alltrails.com/press/alltrails-community-reaches-100-million-members
  - komoot homepage: https://www.komoot.com/
  - Strava audience scale: https://business.strava.com/why-strava/audience
  - Patagonia e-commerce UX case study (BASIC/DEPT): https://www.basicagency.com/case-studies/patagonia-ecommerce-website
  - VanMoof S6 product overview: https://help.vanmoof.com/hc/en-us/articles/27917794330397-The-New-VanMoof-S6-S6-Open
  - Gaia GPS (`https://www.gaiagps.com/`), PeakVisor (`https://peakvisor.com/`), Arc'teryx (`https://arcteryx.com/us/en`), Apple (`https://www.apple.com/iphone/`, `https://www.apple.com/watch/`), Headspace (`https://www.headspace.com/`), Munții Noștri (`https://muntii-nostri.ro/`), Carpati.org (`https://www.carpati.org/`), TraseeRomânia (`https://traseeromania.ro/`), MuntiiRomaniei (`https://muntiiromaniei.ro/`), Mapy.com (`https://mapy.com/en/`).
