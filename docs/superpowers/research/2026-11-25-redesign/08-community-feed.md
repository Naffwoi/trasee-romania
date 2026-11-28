# 08 — Community Vertical Feed (Reels Style) Research & Technical Design

**Date:** 2026-11-25  
**Task:** R5 — Community vertical feed (Reels style)  
**Scope:** Mobile (`app/` — Flutter), Backend (`db/` — PocketBase + Go), Web (`web/` — SvelteKit 5 + Tailwind 4)  
**Aligned With:** [04-mobbin-patterns.md](04-mobbin-patterns.md) (§4 Vertical full-screen swipe feed) and [03-web-audit.md](03-web-audit.md) (§4.4 Comunitate & §5 Map style)

---

## Executive Summary

Today's `Comunitate` screen in Flutter is a traditional Strava-like vertical card feed (`ListView.separated` of `SoftCard`s with 230 px photo boxes), split awkwardly across two unrelated backends: `Prieteni` queries PocketBase's private per-actor `feed` collection (`GET /api/v1/feed`), while `Lângă mine` and `Toată țara` query Meilisearch's `trails` index (`POST /api/v1/search/trails`), dropping summit logs, multi-photo posts, and trail-view photos entirely. On the web, there is no public `/comunitate` page at all — only a logged-in feed column on `/` that explicitly filters out summit logs.

Worse, three structural gaps block the owner's vision (**one full-screen photo per swipe page, heart button, "Vezi traseul" showing the walked track, optional bottom caption**):
1. **Walked tracks are not exposed on feed items:** `summit_logs` stores a raw uploaded `gpx` file, but has no precomputed `polyline` and no privacy-trimmed geometry; `CommunityPost.fromFeedRow` silently falls back to the *canonical* trail's polyline (`app/lib/models/community_post.dart:274`).
2. **EXIF metadata is not stripped on trails or summit logs:** Server-side `util.StripImageMetadata` is only wired to `trail_view_photos` and `trail_reports` — regular `trails.photos` and `summit_logs.photos` are stored raw with GPS coordinates, timestamps, and camera serials intact. Moreover, the existing JPEG segment stripper drops `APP1` without baking EXIF orientation into pixels first.
3. **Media delivery and moderation are undersized for a public full-screen photo feed:** Registered PocketBase thumbnails max out at `600x0` (soft/blurry on 1080–1290 px phones), there is no BlurHash/aspect-ratio metadata for instant paint or smart landscape framing, and there is no report/block table for general feed posts.

This report delivers a complete audit with exact `path:line` evidence, competitive analysis with verified references, and an implementation-ready UX + Flutter + PocketBase + SvelteKit specification grounded in the warm Cabinet HUB palette (`#27685D` forest / `#4A9183` primary green / `#F7FAF9` cream / `#C9A96E` warm gold / `#131F1C` warm dark ink) and iOS 26 Liquid Glass controls.

---

## 1. Current Codebase Audit

### 1.1 Flutter Mobile App (`app/`)

| Area | File & Exact Lines | Current Behavior |
|---|---|---|
| **Shell & Bottom Nav** | `app/lib/provider/router_provider.dart:372-424`, `app/lib/components/base/wanderer_layout.dart:299-476` | `/community` mounts `CommunityScreen` inside `WandererLayout` (`ShellRoute`). `WandererLayout` sets `Scaffold(extendBody: true)` (`:320`) with an opaque 64 px bar + 38 px raised center `+` bump = **102 px + `bottomInset`** (`:299-304,322`). Any full-screen vertical feed must account for this bottom clearance and migrate cleanly when `WandererLayout` moves to the floating Liquid Glass capsule bar. |
| **Community Screen** | `app/lib/routes/community_screen.dart:22-151,200-390` | Standard `Scaffold` with 28 px `Comunitate` header + `NotificationBell` (`:77-93`), underlined text tabs `Prieteni · Lângă mine · Toată țara` (`:96-127`), and a `ListView.separated` (`:343-384`) of `PostCard`s. Defaults to `friends` if `followingCount > 0`, else `nearby` (`:65-68`). Pagination is offset-based via `ScrollNotification` at `maxScrollExtent - 300` (`:331-340`). Offline state shows a hard `WandererOfflineState` wall (`:131-139`) with no local feed cache. |
| **Post Card** | `app/lib/components/community/post_card.dart:28-355` | Strava-style `SoftCard` with 42 px avatar + headline/subline (`:152-195`), 230 px rounded photo block with horizontal `PageView.builder` carousel and `1 / N` counter (`:198-252`), 86×86 px `TrackInset` corner overlay (`:243-248`), 3-column stats row (`:256-282`), 4-line truncated description (`:285-296`), and action chips (`:299-330`). **`BravoPill` is only rendered when `post.kind == CommunityPostKind.trail`** (`:306-310`) — summit logs cannot be liked! |
| **Bravo (Like) Pill** | `app/lib/components/community/bravo_pill.dart:16-190` | Optimistic pill calling `PUT /trail-like` and `POST /trail-like/delete` (`:118-127`) with `{'actor': actorId, 'trail': trailId}`. Guests hit `accountGateProvider(..., AccountReason.like)` (`:88-93`) then refetch `/trail/$trailId?expand=trail_like_via_trail` (`:54-76`). Hard-coupled to `trails`, cannot like individual photos or summit logs. |
| **Track Inset Painter** | `app/lib/components/community/track_inset_painter.dart:9-144` | `decodeTrackPolylineSafely` (`:9-20`) decodes Google-encoded polylines into `List<Geographic>` and draws a lightweight vector mini-track (`CustomPainter`, `:68-144`). Reusable as a tiny badge, but does **not** render a real interactive map. |
| **Feed Data Model** | `app/lib/models/community_post.dart:6,47-382` | `CommunityPostKind { trail, summitLog, list }` (`:6`). `fromFeedRow` (`:142-325`) parses `/api/v1/feed`: for `summitLog`, sets `polyline: _nonEmptyString(expandedTrail?['polyline'])` (`:274`) — **never the walked GPX** — and hardcodes `likeCount: 0, likedByMe: false` (`:286-287`). `fromSearchHit` (`:328-381`) parses Meilisearch hits with `photos: const []` (`:366`) and only a single `thumbnail` (`:341-346,367`). |
| **Feed Providers & Ranking** | `app/lib/provider/community/community_feed_providers.dart:18-383` | `friends` calls `GET /feed?sort=-created&perPage=10&page=N&filter=author!='...'&expand=author` (`:267-276`). `nearby` calls `POST /search/trails` with `public = true AND _geoRadius(lat, lon, 50000)` sorted strictly `created:desc` (`:300-342`). `country` calls `POST /search/trails` with `public = true` sorted `created:desc` (`:312-319`). Massif resolution runs client-side by decoding polylines against 32 Romanian massifs in `app/lib/util/journal/massifs.dart:14-381` (15 km anchor radius, `:9`). |
| **Image Rendering & Cache** | `app/lib/components/base/wanderer_photo.dart:14-63`, `app/lib/util/image_cache.dart:16-98` | `WandererPhoto.network` handles SVG route placeholders vs raster images via `wandererImageProvider` (`CachedNetworkImageProvider` + `WandererImageCacheManager` injecting `pb_auth` cookies and `wds_` Bearer tokens, `image_cache.dart:65-93`). **No `memCacheWidth`/`ResizeImage`**, **no `precacheImage`**, **no BlurHash**, **no custom cache size cap** (inherits `DefaultCacheManager.key` defaults). |
| **Photo Gallery & Credits** | `app/lib/routes/photo_gallery_screen.dart:68-215` | Horizontal `PageView.builder` over black background with `InteractiveViewer(minScale: 0.5, maxScale: 4.0)` (`:139-145`) and `PhotoCreditChip` (`:7-66`). |
| **Summit Logs & Highlights** | `app/lib/models/summit_log.dart:10-40`, `app/lib/models/trail_highlight.dart:443-616`, `app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:40-199` | `SummitLog` carries `gpx`, `photos`, `distance`, `elevationGain`, `duration`, `ascentSeconds`, `ascentVerified`, `gpsVerified`, `coverageRatio` — **no `polyline`**. `TrailViewPhoto` models a single geolocated photo per trail with `?thumb=600x0` / `?thumb=300x300` (`:443-498`). `PostTourHighlightWizardSheet` + `PostTourHighlightScanner` (`app/lib/util/tour/post_tour_highlight_scanner.dart:75-176`) already cluster post-hike photos within 50 m of a recorded track! |
| **Client-Side EXIF & Track Crop** | `app/lib/util/live/exif_photo_verifier.dart:67-141`, `app/lib/util/tour/photo_window.dart:247-261`, `app/lib/util/gpx/gps_track_cropper.dart:64-446`, `app/lib/util/trail/form_data.dart:51-60`, `app/lib/services/outbox/live_outbox.dart:649-655,1057-1066` | `verifyAndStripReportPhotoBytes` (`exif_photo_verifier.dart:107-133`) runs in an isolate: decodes, calls `img.bakeOrientation`, resizes to 1280 px max, calls `resized.exif.clear()`, encodes JPEG q82. Used for live reports and `PostTourHighlightWizardSheet` (`photo_window.dart:254-261`), **but bypassed completely** by trail photo uploads (`form_data.dart:51-60`) and summit log outbox uploads (`live_outbox.dart:649-655,1057-1066`). `GpsTrackCropper` (`gps_track_cropper.dart:130-446`) implements manual cropping and vehicle-tail detection (`> 5.5 m/s` for `>= 90 s`), **not** automatic home/endpoint privacy trimming. |

### 1.2 Backend (`db/` — PocketBase + Go)

| Collection / Subsystem | Exact `path:line` | Current Schema, Auth & Gaps |
|---|---|---|
| **`feed` collection** | `db/migrations/1752231390_created_feed.go`, `1752232212_updated_feed.go`, `1752233467_updated_feed.go`, `1752324970_updated_feed.go`, `1791713196_add_feed_actor_type_item_unique_index.go` | Fields: `id`, `actor` (owner of inbox), `item` (15-char record ID), `type` (`trail \| list \| summit_log`), `created`, `updated`. Unique index `(actor, type, item)`. **`listRule` is strictly `actor.user = @request.auth.id`** (`1752233467_updated_feed.go`) — cannot serve a public feed. Note a subtle drift: `1752324970_updated_feed.go` removed the `author` field, yet `db/util/feed.go:57` still calls `record.Set("author", authorId)` and Flutter still filters `author!='...'` (`community_feed_providers.dart:273`). |
| **Feed expansion hook** | `db/hooks/feed.go:11-127`, `db/main.go:313` | `ListFeedHandler` batch-loads `trails` (expanding `author, category`), `lists` (`author`), and `summit_logs` (`author, trail`), enforcing `CanAccessRecord` per record. Does not include `trail_view_photos` or compute walked polylines. |
| **`trails` collection** | `db/migrations/1747064968_collections_snapshot.go:615-720`, `1749894936_updated_trails.go:37-39`, `1793500000_trail_loop_photo_credits.go:23-28`, `1793600000_disallow_svg_uploads.go`, `db/hooks/trails.go:23-101`, `db/util/polyline.go:79-192` | Stores `photos` (up to 99 files, `thumbs: ["600x0"]` ONLY in `1749894936_updated_trails.go:37-39`), `gpx`, `polyline` (simplified at 10 m tolerance via `util.ApplyGeometryFields`), `min_lat/max_lat/min_lon/max_lon`, `distance`, `elevation_gain`, `duration`, `moving_duration`, `completed`, `like_count`, `ascent_count`, `rating_avg`, `photo_credits`. **No `massif` column** (recomputed client-side!). **No EXIF strip hook** on `trails` (`db/main.go:232-246`). |
| **`summit_logs` collection** | `db/migrations/1747064968_collections_snapshot.go:194-295`, `1790240000_register_thumb_sizes.go:18`, `1793120000_reviews_ascents.go:47-60`, `1793700000_verified_ascents_and_reviews.go:41-64`, `db/hooks/summit_logs.go:15-66`, `db/hooks/summit_log_ascent.go:396-440` | Stores `date`, `text`, `gpx` (actual walked GPX!), `photos` (max 99, 20 MB, `thumbs: ["300x300", "600x0"]`), `distance`, `elevation_gain`, `elevation_loss`, `duration`, `author`, `trail`, `ascent_seconds`, `ascent_verified`, `gps_verified`, `coverage_ratio`. `UpdateSummitLogAscentHandler` (`summit_log_ascent.go:396-440`) verifies walked GPX against trail GPX (35 m corridor, >= 75% coverage). **Gaps:** No `polyline` computed from `summit_logs.gpx`, no start/end privacy trimming, no EXIF stripping, no likes, no moderation status. |
| **`trail_highlights` & `trail_view_photos`** | `db/migrations/1793800000_trail_highlights_and_trailview.go:56-237`, `db/routes/trail_highlights.go:28-35,272-280,886-1267` | `trail_view_photos` is the closest existing single-photo model: 1 `photo` file (5 MB max, JPEG/PNG/WebP, `thumbs: ["300x300", "600x0"]`), `caption` (160 chars), `lat`/`lon`/`ele`/`along_track_m`, `captured_month`, `gps_verified`, `upvotes`, `report_count`, `hidden` (auto-hides at `highlightAutoHideReports = 3`, `trail_highlights.go:31,1216`). Votes live in `trail_highlight_votes` (`up \| report`). **Gaps:** Strictly scoped to a single `trail_id` (`GET /api/v1/live/trail/{id}/trail-view`), no global/regional feed query, no walked track attached, and hardcoded `?thumb=600x0` (`trail_highlights.go:277`). |
| **`trail_like` collection** | `db/migrations/1749717023_created_trail_like.go`..`1783970316_updated_trail_like.go`, `db/hooks/trail_like.go:13-124` | Unique `(trail, actor)` likes on `trails` only. Recounts `trails.like_count` and syncs Meilisearch. Cannot like individual photos, summit logs, or feed posts. |
| **EXIF Stripping Utility** | `db/util/image_exif_strip.go:23-217`, call sites: `db/routes/trail_highlights.go:1246`, `db/routes/trail_live.go:684` | Losslessly strips JPEG `APP1..APP15`/`COM`, PNG metadata chunks, and WebP `EXIF`/`XMP`/`ICCP`. **Two major gaps:** (1) **Never invoked** for `trails.photos`, `summit_logs.photos`, `waypoints.photos`, or `users.avatar`. (2) `stripJPEGSegments` (`image_exif_strip.go:165-171`) strips `0xE1` (`APP1`/EXIF) *without* baking the EXIF `Orientation` tag into pixels — a raw portrait phone photo uploaded directly from web or iOS/Android camera roll without client-side baking will rotate 90° sideways! |
| **Zero-Copy File Serving & Thumbs** | `db/routes/public_files_and_regions.go:104-117,151-295` | Serves local files via `http.ServeContent` (`sendfile(2)`), strong ETag, and `Cache-Control: public, max-age=31536000, immutable` (`:160,207`). Generates thumbs on demand via `fSys.CreateThumb` (`:273`) **only** when `thumb` is listed in `FileField.Thumbs` (`:104-117`); unknown sizes silently fall back to the raw original (`:236-238`). Currently **no `1080x0` or `480x0` thumb sizes are registered** on any collection. |
| **Moderation, Reporting & Blocking** | Grep across `db/migrations/` | No `community_reports` or `user_blocks` collection exists. Only `trail_highlight_votes` (`1793800000`) and `trail_report_votes` (`1792000000`) support reporting on live/highlight objects. |

### 1.3 Web Frontend & API Proxy (`web/`)

| Area | File & Exact Lines | Current Behavior & Gaps |
|---|---|---|
| **Feed API Proxy** | `web/src/routes/api/v1/feed/+server.ts:46-54` | Proxies `GET` directly to PocketBase `Collection.feed`. Blocked for logged-out visitors by `feed.listRule`. No cursor pagination, no public discovery mode, no massif/geo parameters. |
| **Feed Store** | `web/src/lib/stores/feed_store.ts:8-26` | Calls `/api/v1/feed` and **explicitly strips all summit logs** at line 18: `fetchedFeed.items.filter((item) => item.type !== "summit_log")`. |
| **Web Feed UI** | `web/src/routes/+page.ts:8-38`, `web/src/routes/+page.svelte:145-210`, `web/src/lib/components/profile/feed_card.svelte:65-243` | Feed only renders on logged-in home `/` (`+page.svelte:197-207`) using scroll-height polling (`:145-165`). `FeedCard` shows legacy wanderer cards with DiceBear third-party avatar fallback (`feed_card.svelte:80-81`), `600x0` thumbnails (`:196`), no Bravo/like button, and no walked-track map preview. No `/comunitate` route exists (`03-web-audit.md` §4.4). |
| **Upload Routes** | `web/src/routes/api/v1/trail/form/+server.ts:32-40`, `web/src/routes/api/v1/summit-log/form/+server.ts:32-40` | Direct multipart passthrough to PocketBase `uploadCreate`; no server-side EXIF stripping, dimension extraction, or BlurHash generation. |
| **Trail Like Route Bug** | `web/src/routes/api/v1/trail-like/+server.ts:46-53` | `GET /api/v1/trail-like` accidentally lists `Collection.trail_share` instead of `Collection.trail_like` (`:48`) and omits `return` on `handleError(e)` (`:51`). |
| **Reusable Lightbox** | `web/src/lib/components/photo_gallery.svelte:1-121` | PhotoSwipe lightbox with SvelteKit shallow-routing history integration (`:28-41,64-72`). Good foundation for web `/comunitate` lightbox. |

### 1.4 Summary of Exact Gaps vs. Owner's Vision

| Owner Requirement | Today's Reality | Concrete Gap to Close |
|---|---|---|
| **Full-screen vertical swipe feed (1 photo/page)** | `ListView.separated` of `SoftCard`s (`community_screen.dart:343`) + Meilisearch hits with `photos: []` (`community_post.dart:366`). | New full-screen `PageView.builder` UI + unified `community_posts` collection (1 photo per record). |
| **Heart button ("Bravo") on every photo** | `BravoPill` only works on `trail` posts (`post_card.dart:306`), tied to `trail_like`. | Per-post `community_likes` table + optimistic heart toggle + double-tap gold heart burst. |
| **"Vezi traseul" showing the actual walked track** | `summit_logs.gpx` has no polyline; `CommunityPost` falls back to canonical trail polyline (`community_post.dart:274`). | Precompute simplified, **privacy-trimmed** `walked_polyline` on upload + distinct `track_source` (`walked` vs `canonical`) + interactive MapLibre bottom sheet. |
| **Optional bottom caption (hidden if empty)** | `PostCard` shows description up to 4 lines below photo (`post_card.dart:285-296`). | Optional `caption` rendered over bottom-left warm-ink scrim, 2-line clamp with smooth tap-to-expand, **completely omitted** when empty. |
| **Public, SEO-friendly Web `/comunitate`** | No `/comunitate` route; `/api/v1/feed` requires auth and drops summit logs. | Public cursor-paginated `GET /api/v1/community/feed` + SSR SvelteKit masonry page with `ImageObject` JSON-LD. |
| **Privacy & Safety** | Raw EXIF stored on `trails`/`summit_logs`; untrimmed GPX endpoints; no feed report/block tables. | Universal server-side orientation-baking EXIF stripper, 200 m start/end privacy trimming (with trailhead exemption), `community_reports` + `user_blocks` + 3-report auto-hide. |

---

## 2. Competitive & UX Pattern Research

### 2.1 Cross-Product Pattern Matrix

| Product | Gesture Model | Preloading & Media Delivery | Right Rail Density | Caption & Scrim | Still Photos / Aspect Ratios | Anti-Doomscroll & Outdoor Utility |
|---|---|---|---|---|---|---|
| **Instagram Reels** ([Adobe Reel Size Guide](https://www.adobe.com/in/products/firefly/discover/instagram-reel-size-guide.html), [Mobbin §4](04-mobbin-patterns.md)) | Vertical snap scroll; double-tap anywhere to like; tap caption to expand; long-press pause/clean view. | Aggressive next 1–2 item prefetch; 9:16 1080×1920 target canvas. | 4–5 items: Like (with count), Comment, Share, Save/More, Audio square. | Bottom-left author + Follow pill + 1-line truncated caption (`…`) over bottom dark gradient scrim. | Naive upload auto-crops landscape to 9:16; creators wrap landscape shots on a blurred 9:16 canvas to avoid slicing edges. | High doomscroll risk (autoplay audio, infinite algorithmic variable reward). **Lesson:** steal the fluid snap + clean overlay, reject infinite slot-machine loops. |
| **TikTok (For You & Photo Mode)** ([TikTok Newsroom — Photo Mode](https://newsroom.tiktok.com/en-us/editing-tools), [ContentDrifter Photo Mode Guide](https://www.contentdrifter.com/guides/tiktok-photo-mode)) | Vertical snap between posts; **Photo Mode** lets viewers swipe still images manually at their own pace (up to 35 slides) and pinch-to-zoom. | Prefetches next 1–2 slides/items; 1080×1920 reference frame. | 5–6 items (heavy): Avatar+Follow, Heart+count, Comment, Bookmark, Share, Sound disc. | Bottom-left handle + multi-line caption + hashtags over dark gradient scrim. | Centers non-9:16 still photos over ambient dark/blurred fill or full-bleed 9:16; leaves safe margins away from right rail & bottom caption. | Autoplay music & dense rail add visual noise. **Lesson:** adopt self-paced still viewing & pinch-to-zoom, cut rail from 6 icons down to 3+overflow. |
| **YouTube Shorts** ([YouTube Help — Shorts](https://support.google.com/youtube/answer/10059070?hl=en), [Mobbin §4](04-mobbin-patterns.md)) | Vertical snap; double-tap like; tap pause. | Adaptive bitrate + next-item warm buffer. | 5–6 items with text labels under icons (Like, Dislike, Comment, Share, Remix, Sound). | Inline Subscribe pill beside username; 2-line title over bottom gradient scrim. | Strictly video-first 9:16. | Heavy chrome/text labels crowd scenic photography. **Lesson:** avoid text labels under every rail icon; keep icon-only circles (count only under Heart). |
| **BeReal** ([BeReal](https://bereal.com/), [UX Collective — BeReal Design](https://uxdesign.cc/bereal-the-social-network-that-wants-to-change-the-world-7da9a18aabb4)) | Vertical scroll through friends' daily posts; tap to swap dual-camera frame; long-press to hide chrome. | Lightweight still JPEG stream; fast initial paint. | Zero public vanity rail; intimate reactions only. | Minimal location/timestamp + optional caption below image. | Consistent 3:4 portrait frame with rounded corners on dark backdrop. | **Gold standard for anti-doomscroll:** finitude ("end of feed" stopping cue), zero public follower counts, zero algorithmic outrage. **Lesson:** build explicit regional catch-up milestones (*"Ai văzut tot ce e nou în Bucegi"*). |
| **Strava** ([Strava — Add Photos](https://support.strava.com/en-us/articles/15401859-how-do-i-add-videos-and-photos-to-my-activity), [Strava — Map Visibility](https://support.strava.com/en-us/articles/15402012-how-do-i-edit-my-map-visibility-on-strava), [Strava — Reporting](https://support.strava.com/en-us/articles/15402009-reporting-content-on-strava-for-violations-of-our-community-standards)) | Classic vertical card scroll; tap photo to open full-screen viewer; `...` menu for Report Photo. | Up to 6 thumbnails/card on mobile (12 on web); highlight photo selectable. | Card footer (Kudos, Comment, Share) rather than floating rail. | Activity title + stats + map card + photo strip; separate metadata from photo. | Mixed orientations shown in horizontal card strip, full aspect in lightbox. | **Industry benchmark for GPS privacy:** Map Visibility hides start/end within a chosen radius (200 m–1 km) or around specific addresses ([Strava Insider Journal](https://communityhub.strava.com/insider-journal-9/hiding-your-activity-map-from-others-1516)). **Pitfall to avoid:** Strava's raw GPX export can still expose unmasked endpoints — our backend must serve only trimmed polylines publicly. |
| **komoot** ([komoot — Highlights](https://www.komoot.com/help/highlights), [komoot — Highlights Support](https://support.komoot.com/hc/en-us/articles/10194639751450-Highlights), [komoot — Community Guidelines](https://support.komoot.com/hc/en-us/articles/11130530759962-Being-part-of-the-komoot-community)) | Map-anchored Highlights (red dots / orange segments) + post-tour photo wizard; tap Highlight -> photo gallery + tips. | Tour-scoped photo thumbnails + full view. | Upvote / helpful tip / report in detail sheet. | Short practical tip + season context rather than social fluff. | Encourages landscape mountain photography so ridge/valley context stays intact. | Friction-free post-tour capture turns real hikes into public trail knowledge; strict privacy rule against posting private faces/plates/private land. **Lesson:** bridge our existing `PostTourHighlightWizardSheet` into 1-tap Community feed sharing. |
| **AllTrails** ([AllTrails — Photo Galleries](https://support.alltrails.com/hc/en-us/articles/26225644800020-Photo-galleries), [AllTrails — Add Photos](https://support.alltrails.com/hc/en-us/articles/360019244491-How-do-I-add-photos-to-a-trail), [AllTrails — Reviews](https://support.alltrails.com/hc/en-us/articles/360018930652-How-to-write-a-review-for-a-trail)) | Photo Tour lets hikers scrub elevation to step through trail photos chronologically; categorized into *Sights*, *Seasons*, *Latest*. | Trail-scoped gallery + activity feed on profile. | Minimal utility icons (Save, Download, Navigate) in trail sheets. | Condition tags (mud, snow, ice) + photo date/month for real-time trail planning. | Handles mixed user orientations cleanly inside full-screen photo viewer. | Utility-first community: photos answer *"How does the trail look right now?"* and convert discovery straight into navigation. **Lesson:** always show photo month/date + direct **"Vezi traseul"** -> **"Mergi și tu"** handoff. |

### 2.2 Solving the #1 Design Challenge: Landscape Mountain Photos on a 9:19.5 Portrait Screen

Hiking photography is fundamentally different from TikTok selfies: roughly **40–60% of Romanian Carpathian photos** are shot in **4:3, 3:2, or 16:9 landscape** (or wide panoramas of *Creasta Făgărașului* / *Piatra Craiului*).

Three candidate framing strategies were evaluated:
1. **Forced `BoxFit.cover` full-bleed on all photos (Rejected):** Cropping a `16:9` (1.78) ridge panorama into a `9:19.5` (0.46) phone screen throws away **74% of the horizontal image** — cutting off peaks, ridges, and hiking companions.
2. **Letterboxing with pure `#000000` black bars (Rejected):** Creates dead void above and below the photo, clashes with the warm dark-emerald/cream Cabinet HUB aesthetic, and feels like a broken video player.
3. **Adaptive Smart Framing with Ambient Blurred Backdrop (Recommended):**
   - **Portrait & near-square-tall photos (`aspect_ratio = width / height <= 0.85`, e.g., 9:16, 4:5, 3:4):** Render **true full-bleed `BoxFit.cover`** edge-to-edge. Maximum vertical crop is negligible (< 22%), delivering the exact immersive Reels feel.
   - **Square, landscape & panoramic photos (`aspect_ratio > 0.85`, e.g., 1:1, 4:3, 3:2, 16:9, 21:9):**
     - **Background layer:** Fill the full 9:19.5 viewport with the same photo (or its instant decoded **BlurHash** during fetch) scaled `BoxFit.cover`, blurred (`ImageFilter.blur(sigmaX: 28, sigmaY: 28)` or pre-decoded 32×32 BlurHash texture — zero GPU blur cost!), tinted with warm dark emerald `#131F1C` at 42% opacity.
     - **Foreground layer:** Center the **complete, uncropped landscape photo** (`BoxFit.contain`) optically slightly above vertical center (`Alignment(0, -0.08)`) so it sits cleanly between the top filter pill and bottom caption scrim, framed with subtle 16 px rounded corners and a soft 1 px cream-glass hairline (`rgba(247, 250, 249, 0.14)`).
     - **Direct manipulation:** Pinch-to-zoom (`InteractiveViewer` when two fingers engage, releasing cleanly so single-finger vertical swipe never fights `PageView`) and **single-tap anywhere on empty canvas** to toggle "clean view" (fading chrome to 0% opacity for 100% unobstructed mountain photography).

### 2.3 Anti-Doomscroll & Healthy Inspiration Design

Research from Nielsen Norman Group shows infinite scroll lowers friction for casual browsing but eliminates natural stopping cues and encourages aimless consumption ([NN/g — Infinite Scrolling Tips](https://www.nngroup.com/articles/infinite-scrolling-tips/), [NN/g — Alternatives to Infinite Scrolling](https://www.nngroup.com/videos/alternatives-to-infinite-scrolling/)). Combined with BeReal's finitude principle ([UX Collective](https://uxdesign.cc/bereal-the-social-network-that-wants-to-change-the-world-7da9a18aabb4)), our hiking feed deliberately avoids dark patterns:
- **Zero autoplay audio / zero video noise:** Still photography only in v1 — calm, contemplative, battery-friendly, usable quietly on a train or in a mountain hut.
- **No vanity metrics on cards:** Show only the photo's Bravo count under the heart — never display author follower counts, view counts, or engagement streaks.
- **Explicit Catch-Up Stopping Cue ("Ai văzut tot ce e nou"):** When the user finishes all unseen posts from the last 7 days in their selected scope/massif (or after 20 items in a session), insert a calm, full-screen cream-on-emerald pause card:
  > *"Ai văzut tot ce e nou în Bucegi"*  
  > *"Gata cu ecranul — poate ieși pe potecă weekendul ăsta?"*  
  > Primary button: **`Deschide harta în Bucegi`** · Secondary link: **`Continuă cu poze mai vechi`**
- **Action-oriented conversion:** Every swipe is 1 tap away from real-world hiking via **`Vezi traseul`** -> **`Mergi și tu`**, turning inspiration into planned hikes rather than maximizing screen time.

---

## 3. Complete UX & Technical Design

### 3.1 Page Layout & Visual Specification

Aligning with the Cabinet HUB palette (`03-web-audit.md` §4.5) and Apple's Liquid Glass material hierarchy — where translucent glass floats strictly on chrome/controls while photographic content stays crisp and opaque ([Apple Developer — Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/liquid-glass), [Apple HIG — Materials](https://developer.apple.com/design/human-interface-guidelines/materials), [Mobbin §5](04-mobbin-patterns.md)):

```
┌──────────────────────────────────────────────────────────┐  <- Top SafeArea (status bar light icons)
│  [ Aproape | Recente | Urmăriți ]   (⛰ Masiv)    (🔔)   │  <- Floating Liquid Glass top bar
│  ░░░░░░░░ Top Warm-Ink Scrim (0%–16% height) ░░░░░░░░░░  │     #131F1C @ 44% -> 0%
│                                                          │
│                                                          │
│                  FULL-BLEED PHOTO CANVAS                 │
│        • Portrait (<=0.85): BoxFit.cover edge-to-edge    │
│        • Landscape (>0.85): Crisp uncropped photo        │
│          centered over BlurHash/blurred warm backdrop    │
│                                                          │
│        • Double-tap anywhere -> Gold #C9A96E heart burst │
│        • Single-tap canvas   -> Toggle chrome (clean)    │
│                                                    ┌──┐  │
│                                                    │♡ │  │  <- 48dp Liquid Glass circle (Bravo)
│                                                    │42│  │     compact count (tabular nums)
│                                                    └──┘  │
│                                                    ┌──┐  │
│                                                    │🗺│  │  <- 48dp Tinted Emerald/Gold circle
│                                                    │  │  │     "Vezi traseul" (primary action)
│                                                    └──┘  │
│                                                    ┌──┐  │
│                                                    │↗ │  │  <- 48dp Liquid Glass circle (Share)
│  ░░░░░░░ Bottom Warm-Ink Scrim (60%–100% height) ░░░░░░  │     #131F1C @ 0% -> 76%
│                                                    ┌──┐  │
│  (O) Ana Popescu · ieri · Bucegi  ✓                │⋯ │  │  <- 40dp subtle glass (Report/Hide)
│  ┌────────────────────────────────────┐            └──┘  │
│  │ 🥾 Babele – Vârful Omu · 11,4 km   │                  │  <- Glass trail pill -> opens sheet
│  └────────────────────────────────────┘                  │
│  Dimineață senină pe platou, puțin vânt la Omu,          │  <- Optional caption (omitted if empty)
│  marcaj curat până la cabană… mai mult                   │     max 2 lines; tap expands smoothly
│                                                          │
│  ╭────────────────────────────────────────────────────╮  │  <- Floating Liquid Glass Tab Bar
│  │  🗺 Hartă   [📸 Comunitate]   [+]   🔖 Salvate  👤 │  │     (inset 12px, height 60px + inset)
│  ╰────────────────────────────────────────────────────╯  │
└──────────────────────────────────────────────────────────┘
```

#### Design Tokens & Accessibility Rules
- **Warm-Ink Scrims (NOT pure `#000000`):** Use warm deep forest ink `#131F1C` (`rgb(19, 31, 28)`).
  - Top scrim: `LinearGradient` from `0.0` (`#131F1C` at 46% alpha) to `0.18` (`0%` alpha).
  - Bottom scrim: `LinearGradient` with multi-stop easing (`0.58 -> 0%`, `0.74 -> 32%`, `0.88 -> 66%`, `1.0 -> 82%`) so bright snow photos (*Bucegi iarna*) still meet **WCAG 2.2 AA >= 4.5:1 contrast** for `#F7FAF9` cream text ([W3C WCAG 2.2 — Contrast Minimum](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html), [Material Design 3](https://m3.material.io/)).
  - When a user taps to expand a long caption, smoothly animate bottom scrim height up to `0.45` at 84% alpha so every line stays readable.
- **Right Rail (Floating Liquid Glass Circles):**
  - Positioned `right: 12`, `bottom: bottomTabBarClearance + 16` (with today's `WandererLayout`, `bottomInset + 114`; with the redesigned floating capsule tab bar, `bottomInset + 84`).
  - **4 controls maximum** (strictly leaner than TikTok's 6 or YouTube Shorts' 6):
    1. **Heart ("Bravo"):** 48×48 dp Liquid Glass circle (`BackdropFilter` sigma 14, fill `rgba(19, 31, 28, 0.36)`, 1 px border `rgba(247, 250, 249, 0.22)`). Active state fills heart in warm gold `#C9A96E` (with brief spring scale `1.0 -> 1.25 -> 1.0` + `HapticFeedback.lightImpact()`). Count shown below in 12 px semi-bold cream (`#F7FAF9`) with soft drop shadow. Accessible semantics label: `Bravo, 42 aprecieri` / `Elimină Bravo`.
    2. **"Vezi traseul" (Hero Action):** 52×52 dp tinted Liquid Glass circle (`rgba(39, 104, 93, 0.82)` forest `#27685D`, 1.5 px warm gold border `#C9A96E`) containing a clean route-pin icon (`Icons.route_rounded` / custom crisp SVG). On the user's first 2 sessions only, render a tiny floating tooltip/label `"Vezi traseul"` beneath it (`11 px`, fades after first tap) so icon-only minimalism stays 100% discoverable.
    3. **Share:** 48×48 dp Liquid Glass circle (`Icons.ios_share_rounded` / `Icons.share_rounded`) opening native OS share (`share_plus`, already in `app/pubspec.yaml:60`) with link `https://<domain>/comunitate/p/<id>`.
    4. **Overflow (`...`):** 40×40 dp quiet glass circle (`rgba(19, 31, 28, 0.28)`) opening the Report / Hide / Block glass sheet.
- **Bottom-Left Content Block:**
  - `left: 16`, `right: 80` (guarantees zero overlap with right rail), `bottom: bottomTabBarClearance + 16`.
  - **Author line:** 36×36 dp circular avatar (cached via `WandererImageCacheManager`) + author name (15 px bold `#F7FAF9`) + `· <relativeDate> · <Masiv>` (13 px `#E7F0ED` at 85%). If `gps_verified == true`, show a small 14 px gold-tinted verified checkmark icon (tooltip: *"Confirmare GPS pe traseu"*). Tapping avatar/name opens `/profile/<handle>`.
  - **Trail Chip:** Frosted glass capsule (`rgba(247, 250, 249, 0.16)` over blur, 1 px `#F7FAF9` @ 22% border, `radius: 999`), showing hiking icon + `<Trail Name> · 11,4 km · +620 m`. Tapping opens the exact same **"Vezi traseul"** sheet.
  - **Optional Caption:** If `caption == null || caption.trim().isEmpty`, **render `SizedBox.shrink()` with zero extra vertical gap** (matches owner requirement: *"caption at the bottom if the author wrote one"*). When present: 14 px `#F7FAF9`, line-height 1.38, clamped to 2 lines with inline bold `#C9A96E` `mai mult`. Tapping toggles smooth `AnimatedSize` expansion inside a `ConstrainedBox(maxHeight: screenHeight * 0.34)` scrollable box.
- **Top Overlay:**
  - Floating Liquid Glass segmented pill (`Aproape` · `Recente` · `Urmăriți`), active segment highlighted in translucent forest/cream lozenge.
  - Right of segmented pill: compact circular Massif filter button (shows mountain icon; when filtered to e.g. `Bucegi`, morphs into a removable pill `Bucegi ×` in forest tint `#27685D`) + subtle `NotificationBell`.
  - Respects `MediaQuery.disableAnimationsOf(context)` (`prefers-reduced-motion`): disables heart burst particles and switches transitions to fast 120 ms crossfades.
- **Strictly 1 Photo Per Page:**
  - Each swipe advances exactly one `community_posts` photo. There is **no** nested horizontal photo carousel inside a page (eliminates gesture collisions with iOS edge-back swipe and keeps every swipe rhythm predictable). If a hiker uploads 3 photos from one hike, each is an individual `community_posts` entry spaced apart by author-diversity ranking (see §3.3).

### 3.2 "Vezi traseul" Interactive Sheet

Tapping the right-rail **"Vezi traseul"** button or the bottom-left trail chip opens a `DraggableScrollableSheet` (`initialChildSize: 0.58`, `minChildSize: 0.42`, `maxChildSize: 0.92`, snap points `[0.58, 0.92]`) with a frosted cream/dark-emerald Liquid Glass header grabber:

1. **MapLibre Interactive Track Canvas (top 52% of sheet at half snap):**
   - Uses the new unified Cabinet HUB vector style (`trasee.json` / `trasee-dark.json` per `03-web-audit.md` §5) with camera automatically fitted (`fitBounds`, 36 px padding) to the track's bounding box.
   - **Clear visual distinction between walked track and canonical trail:**
     - **`track_source == "walked"` (Primary Case):** Renders the hiker's **actual privacy-trimmed walked polyline** in solid forest green `#27685D` (light map) or warm gold `#C9A96E` (dark map) with cream `#F7FAF9` casing, start/end soft dots (annotated if trimmed), and—if the post also links a catalog `trail`—renders the canonical trail softly underneath as a thin dashed line (`#4A9183` @ 45%) so viewers see where the hiker deviated or took a variant. Top-left glass badge on map: **`Traseu parcurs de Ana`** (with small GPS icon if `gps_verified`).
     - **`track_source == "canonical"` (Fallback Case):** When a hiker attached a photo to a catalog trail without recording a custom GPX, renders the linked catalog trail polyline and labels the badge clearly: **`Traseu din catalog`**.
   - **Map gesture isolation:** Map interaction enabled inside the sheet; vertical drag on the glass header/stats area snaps the sheet between half (58%) and full (92%) or dismisses it cleanly.
2. **Stats Strip (AllTrails hairline-divider style per `04-mobbin-patterns.md` §2):**
   - 4 columns separated by subtle 1 px vertical hairlines (no noisy boxes):
     - **Distanță** (`11,4 km`)
     - **Urcare** (`+620 m`)
     - **Durată** (`4 h 15 min`)
     - **Dificultate** (gold dot + `Mediu` / `Ușor` / `Greu`, with massif sublabel `Bucegi`)
   - Note: For privacy-trimmed walked tracks, stats show the **full recorded hike totals** (matching Strava's model — [Strava Map Visibility](https://support.strava.com/en-us/articles/15402012-how-do-i-edit-my-map-visibility-on-strava)), while the rendered polyline omits the trimmed home/endpoint tails.
3. **Full-Snap Expansion (92%):**
   - Reveals a compact emerald-filled elevation profile (when elevation data is available), trailhead access tag (e.g., *Accesibil cu trenul* if `train_accessible`), and a subtle link *"Vezi toate detaliile traseului →"* (`/trail/<trailId>`).
4. **Sticky Glass Action Footer:**
   - **Single brightest primary CTA:** Gold-on-ink / Forest-on-cream pill **`Mergi și tu`** — opens the trail directly in navigation-ready preview (`/trail/<trailId>?action=navigate`, or for a walked-only track without a catalog parent, launches `/map` focused on the walked polyline with one-tap "Pornește navigarea").
   - **Icon-only circular secondary buttons (48×48 dp):**
     - **Save (`Icons.bookmark_add_outlined`):** Opens existing `showSaveTrailSheet` (`app/lib/components/saved/save_trail_sheet.dart`).
     - **Download Offline (`Icons.download_for_offline_outlined`):** Downloads trail GPX + surrounding region offline package.

### 3.3 Feed Ordering & Transparent Zero-ML Ranking

#### Modes & Filters
- **`Aproape`** *(default when `followingCount == 0` or guest)*: Discovery weighted by proximity to the user's last known GPS position (without prompting for permission, reusing `lastKnownPositionProvider` at `community_feed_providers.dart:33-49`, falling back to `mapCameraProvider?.center` and finally Romania centroid `(45.9432, 24.9668)`).
- **`Recente`**: Fresh hiking photography across all of Romania with mild quality/diversity guards so spam doesn't bury great mountain shots.
- **`Urmăriți`**: Strictly **reverse-chronological** (`ORDER BY created DESC, id DESC`) from accounts the user follows — zero opaque reordering!
- **Optional `Masiv` Filter Pill:** Applies to `Aproape` and `Recente` using the 32 canonical Romanian massif slugs already defined in `app/lib/util/journal/massifs.dart:14-381` (`bucegi`, `fagaras`, `piatra_craiului`, `retezat`, `ceahlau`, `ciucas`, `parang`, `rodna`, `bihor`, etc.).

#### Deterministic Zero-ML Scoring Formula

For `Recente` and `Aproape`, each published post $p$ receives an explainable, purely deterministic score $S(p)$ computable directly inside SQLite/Go (zero ML pipeline, zero hidden engagement-maximizing black box):

$$S(p) = \Big( w_t \cdot R(p) + w_d \cdot D(p) + Q(p) \Big) \times V_{\text{author}}(p) \times V_{\text{seen}}(p)$$

Where:
- **Recency Decay $R(p)$** (exponential half-life $H$, age $a$ in hours since `created`):
  $$R(p) = \exp\!\left(-\frac{\ln 2}{H} \cdot a\right)$$
  - In `Recente`: $H = 168\text{ h}$ (7 days), $w_t = 0.65$, $w_d = 0.0$.
  - In `Aproape`: $H = 336\text{ h}$ (14 days), $w_t = 0.35$, $w_d = 0.45$.
- **Distance Decay $D(p)$** (only in `Aproape`, equirectangular distance $d_{\text{km}}$ from query `(lat, lon)` to `(approx_lat, approx_lon)`):
  $$D(p) = \frac{1}{1 + (d_{\text{km}} / 45)^2}$$
  At 0 km -> `1.00`; at 45 km -> `0.50` (e.g., Brașov <-> Bucegi / Piatra Craiului); at 100 km -> `0.17`; smoothly falls off without a hard cliff!
- **Bounded Quality & Trust Boost $Q(p)$** (strictly capped at `0.55` so viral posts never lock out fresh hikers):
  $$Q(p) = \min\!\Big(0.25,\; 0.08 \cdot \ln(1 + \text{like\_count})\Big) + 0.14 \cdot \mathbb{1}[\text{gps\_verified}] + 0.10 \cdot \mathbb{1}[\text{track\_source} = \text{'walked'}] + 0.06 \cdot \mathbb{1}[\text{width} \ge 900]$$
- **Author Diversity Penalty $V_{\text{author}}(p)$** (prevents a single hiker uploading 10 photos from one Bucegi trip from dominating consecutive swipes):
  Using SQL window rank $r \ge 1$ per author inside the candidate window (`ROW_NUMBER() OVER (PARTITION BY author ORDER BY base_score DESC, created DESC)`):
  $$V_{\text{author}}(p) = 0.45^{\,r - 1}$$
  1st photo from an author = `1.00`; 2nd = `0.45`; 3rd = `0.20`; plus a hard page-assembly guard allowing **at most 2 non-adjacent photos per author per 10-item page** (unless fewer than 5 unique authors exist in a filtered massif).
- **Seen Demotion $V_{\text{seen}}(p)$:**
  - The Flutter client maintains a lightweight local LRU ring buffer (last 300 seen `post_id`s in ObjectBox/SharedPreferences) and sends a compact `seen_after` timestamp or demotes locally already-seen items below the *"Ai văzut tot ce e nou"* divider — avoiding heavy server-side per-user `seen` write amplification on SQLite!

#### Concrete SQLite Query (Go Handler on PocketBase DB)

```sql
WITH candidates AS (
  SELECT
    p.id,
    p.author,
    p.trail,
    p.summit_log,
    p.photo,
    p.width,
    p.height,
    p.aspect_ratio,
    p.blurhash,
    p.caption,
    p.massif,
    p.approx_lat,
    p.approx_lon,
    p.walked_polyline,
    p.track_source,
    p.privacy_trimmed,
    p.distance_m,
    p.elevation_gain_m,
    p.duration_s,
    p.difficulty,
    p.gps_verified,
    p.like_count,
    p.captured_month,
    p.created,
    -- Age in hours
    MAX(0.0, (julianday('now') - julianday(p.created)) * 24.0) AS age_h,
    -- Equirectangular distance squared (km^2) for fast SQLite geo decay
    (
      ((p.approx_lat - {:lat}) * 111.32) * ((p.approx_lat - {:lat}) * 111.32) +
      ((p.approx_lon - {:lon}) * 111.32 * {:cosLat}) * ((p.approx_lon - {:lon}) * 111.32 * {:cosLat})
    ) AS dist_km2
  FROM community_posts p
  WHERE p.status = 'published'
    AND ({:massif} = '' OR p.massif = {:massif})
    AND p.created >= datetime('now', {:windowDays})
    AND NOT EXISTS (
      SELECT 1 FROM user_blocks b
      WHERE b.blocker_actor = {:viewerActor} AND b.blocked_actor = p.author
    )
),
scored AS (
  SELECT
    c.*,
    (
      {:wTime} * (1.0 / (1.0 + c.age_h / {:halfLifeH})) +
      {:wDist} * (1.0 / (1.0 + c.dist_km2 / 2025.0)) +
      MIN(0.25, 0.08 * ln(1.0 + c.like_count)) +
      (CASE WHEN c.gps_verified = 1 THEN 0.14 ELSE 0.0 END) +
      (CASE WHEN c.track_source = 'walked' THEN 0.10 ELSE 0.0 END) +
      (CASE WHEN c.width >= 900 THEN 0.06 ELSE 0.0 END)
    ) AS base_score
  FROM candidates c
),
diversified AS (
  SELECT
    s.*,
    ROUND(
      s.base_score * POWER(0.45, ROW_NUMBER() OVER (
        PARTITION BY s.author ORDER BY s.base_score DESC, s.created DESC, s.id DESC
      ) - 1),
      6
    ) AS final_score
  FROM scored s
)
SELECT *
FROM diversified
WHERE (
  {:hasCursor} = 0
  OR final_score < {:cursorScore}
  OR (final_score = {:cursorScore} AND created < {:cursorCreated})
  OR (final_score = {:cursorScore} AND created = {:cursorCreated} AND id < {:cursorId})
)
ORDER BY final_score DESC, created DESC, id DESC
LIMIT {:limitPlusOne};
```

*(Note: SQLite compiled into PocketBase `modernc.org/sqlite` supports `POWER`/`LN` math functions; alternatively, the Go handler can compute the exact `math.Exp` + `math.Log` score in ~0.8 ms in Go memory over the bounded 90-day / massif candidate window of `<= 1,500` lightweight metadata rows, guaranteeing identical deterministic float precision across SQLite builds and allowing cursor validation in Go.)*

### 3.4 Performance Architecture (Flutter + PocketBase/CDN)

#### 1. Vertical Pager & Prefetch Engine (`app/`)
- Use `PageView.builder` (`scrollDirection: Axis.vertical`, `allowImplicitScrolling: false`, custom `PageScrollPhysics` with crisp spring stiffness so a deliberate thumb flick snaps cleanly without overshooting two pages — [Flutter `PageView.builder` API](https://api.flutter.dev/flutter/widgets/PageView/PageView.builder.html)).
- **Why `allowImplicitScrolling: false` + manual prefetch:** Enabling implicit scrolling mounts entire neighboring widget trees prematurely (including heavy `BackdropFilter` layers). Instead, keep only the active page mounted while calling Flutter's `precacheImage` ([Flutter `precacheImage` API](https://api.flutter.dev/flutter/widgets/precacheImage.html)) for `index + 1` and `index + 2` inside `onPageChanged` (and once after initial load for `index = 0, 1, 2`):
  ```dart
  void _prefetchAround(int index, List<CommunityFeedItem> items) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final targetW = (MediaQuery.sizeOf(context).width * dpr).round().clamp(720, 1200);
    for (final nextIdx in [index + 1, index + 2]) {
      if (nextIdx >= 0 && nextIdx < items.length) {
        final provider = ResizeImage.resizeIfNeeded(
          targetW,
          null,
          wandererImageProvider(items[nextIdx].photoUrl1080),
        );
        unawaited(precacheImage(provider, context));
      }
    }
    // Proactively evict pages far behind the user to keep GPU/RAM flat
    final evictIdx = index - 4;
    if (evictIdx >= 0 && evictIdx < items.length) {
      ResizeImage.resizeIfNeeded(
        targetW,
        null,
        wandererImageProvider(items[evictIdx].photoUrl1080),
      ).evict();
    }
  }
  ```
- **Trigger next cursor fetch** when `index >= items.length - 4` (keeps swipe queue continuously warm without waiting for the bottom edge).

#### 2. Media Variants & Instant Paint (PocketBase + BlurHash)
- **Thumb sizes registered on `community_posts.photo`** (and synced to `trails.photos`, `summit_logs.photos`, `trail_view_photos.photo` so `isAllowedThumbForCollection` at `db/routes/public_files_and_regions.go:104-117` serves them zero-copy with `Cache-Control: public, max-age=31536000, immutable`):
  - **`1080x0`**: Primary mobile Reels full-screen image (1080 px wide, aspect ratio preserved; ~120–240 KB JPEG/WebP instead of 4–8 MB camera originals; crisp on Retina/AMOLED displays).
  - **`480x0`**: Responsive web `/comunitate` masonry tile & low-data mobile fallback (~35–70 KB).
  - **`240x240`**: Square crop for author grids / profile previews / notifications (~12–20 KB).
- **BlurHash placeholder (Wolt algorithm):** Encode a `4×3` component BlurHash (~28-byte ASCII string) **once server-side in Go at upload time** ([Wolt — BlurHash](https://careers.wolt.com/en/blog/tech/how-we-came-to-create-a-new-image-placeholder-algorithm-blurhash), [`flutter_blurhash` on pub.dev](https://pub.dev/packages/flutter_blurhash)). Ship `blurhash` inline in the feed JSON. On mobile, decode into a tiny 32×24 bitmap (cached in memory) for **0 ms warm visual paint** before the `1080x0` image fades in (150 ms crossfade) — and double-duty as the **zero-GPU-cost blurred ambient backdrop** behind landscape photos!

#### 3. Memory Budget & Offline Caching
- **Flutter `ImageCache` budget** ([Flutter `ImageCache` API](https://api.flutter.dev/flutter/painting/ImageCache-class.html), [Flutter `ResizeImage` API](https://api.flutter.dev/flutter/painting/ResizeImage-class.html)):
  - Configure in app bootstrap (`main.dart`): `PaintingBinding.instance.imageCache.maximumSize = 80;` and `maximumSizeBytes = 80 * 1024 * 1024;` (80 MiB — safe on 3–4 GB mid-range Android devices while comfortably caching ~10–14 decoded 1080p bitmaps at ~5–8 MiB uncompressed RGBA each).
  - Always pass `memCacheWidth: (screenWidth * dpr).round().clamp(720, 1200)` via `CachedNetworkImage` / `ResizeImage` ([`cached_network_image` on pub.dev](https://pub.dev/packages/cached_network_image)) — never decode a raw 4000×3000 bitmap (48 MiB!) on mobile.
- **MapLibre sheet lifecycle:** **Never** instantiate MapLibre inside `PageView` items. Instantiate a single `MapLibreMap` lazily only when the user opens the **"Vezi traseul"** modal sheet, and fully dispose its controller on sheet dismissal.
- **Offline Disk Cache (Train / Cabana Browsing):**
  - Create a bounded `CommunityImageCacheManager` extending `CacheManager` (reusing `CookieFileService` from `app/lib/util/image_cache.dart:54-98`) with `stalePeriod: const Duration(days: 7)` and `maxNrOfCacheObjects: 120` (~25–30 MB max disk footprint).
  - Persist the last 20 fetched feed JSON items (including `walked_polyline` and `blurhash`) locally in ObjectBox/SharedPreferences. When `onlineStatusProvider == false`, instead of blocking the screen with `WandererOfflineState` (`community_screen.dart:131-139`), display the cached photos + a subtle top glass pill **`Mod offline · Poze salvate`**, allowing hikers to swipe cached shots and still open **"Vezi traseul"** offline!

### 3.5 Safety, Moderation & Privacy

#### 1. 1-Tap Report & User Block Flow
Accessible via the subtle `...` glass circle on the right rail (never cluttering the main canvas, matching Strava's ellipses reporting pattern — [Strava — Reporting Content](https://support.strava.com/en-us/articles/15402009-reporting-content-on-strava-for-violations-of-our-community-standards)):
- **`Raportează poza`** -> 1-tap reason sheet in plain Romanian:
  1. `Conținut nepotrivit sau ofensator` (`inappropriate`)
  2. `Informații periculoase despre traseu` (`dangerous_info`)
  3. `Încalcă viața privată (fețe, case, numere auto)` (`privacy`)
  4. `Spam sau reclamă` (`spam`)
  Submitting immediately hides the post locally for the reporter with a calm toast: *"Mulțumim! Am ascuns poza pentru tine și o verificăm."*
- **`Ascunde postarea`** -> Instant local dismiss (zero modal confirmation).
- **`Blochează pe @nume`** -> 1-tap confirmation sheet (*"Nu vei mai vedea pozele și traseele de la @nume"*), writes to `user_blocks` and purges that author's items from the active feed immediately.

#### 2. Pragmatic Moderation Strategy (Small / Growing Romanian Team)
- **Why NOT pure pre-moderation:** Holding every hiker's sunset photo from Vârful Omu for 6–24 hours kills post-hike dopamine and bottlenecks a 1–2 person team on Sunday evenings when 80% of Romanian weekend hikes finish.
- **Why NOT unguarded post-moderation:** A single spammer or troll posting NSFW content on a public `/comunitate` web page creates severe brand and App Store / Google Play review risk (both Apple App Review Guideline 1.2 and Google Play UGC policy mandate reporting, blocking, and timely takedown).
- **Recommended: Trust-Tiered Post-Moderation + Fast Auto-Hide:**
  - **Tier 0 (New/Unverified account: account age < 24 h AND 0 GPS-verified hikes):** Post publishes immediately to `Recente` with a soft discovery cap (excluded from top hero / web landing wall for first 24 h), caption sanitized and URL-stripped (blocks spam links), rate-limited to max 3 posts/day, and **auto-hidden at 2 unique user reports**.
  - **Tier 1 (Established or GPS-verified hiker: >= 1 GPS-verified hike OR account age >= 7 days with clean history):** Full discovery weight, max 10 posts/day, **auto-hidden at 3 unique user reports** (matching `highlightAutoHideReports = 3` already implemented in `db/routes/trail_highlights.go:31,1216`).
  - **Moderation Queue:** Add a lightweight superuser admin view (`/moderation/`, mirroring `db/main.go:454,471` `FederationDashboard` / `RegionsDashboard`) listing `status = 'pending_review'` or `report_count > 0` posts sorted by report count, with 1-click **Aprobă (reset reports)**, **Ascunde definitiv**, or **Restricționează contul**, plus an optional daily/immediate webhook or email alert to the operator when any post hits auto-hide.

#### 3. Universal EXIF Stripping + Orientation Baking (Closing Critical Privacy Hole)
As proven in §1.2, `trails.photos` and `summit_logs.photos` currently store **unstripped raw photos** on disk, leaking exact home/camp GPS coordinates, exact capture timestamps, and device serial numbers.
- **Fix 1 (Orientation-safe Go stripper):** Upgrade `db/util/image_exif_strip.go` so that before dropping JPEG `APP1` (`0xE1`), it reads the EXIF `Orientation` tag (1–8). If `Orientation != 1`, decode pixels, apply the exact orthogonal rotation/flip, re-encode at JPEG quality 86 (or WebP) with zero metadata segments, and return the final `(width, height, blurhash)`. When `Orientation == 1`, keep the fast lossless segment strip and only decode a downscaled pass to compute `(width, height, blurhash)`.
- **Fix 2 (Global PocketBase Upload Hook):** Attach an `OnRecordCreate` / `OnRecordUpdate` hook in `db/main.go` covering `community_posts`, `trails`, `summit_logs`, `waypoints`, and `users` so **every uploaded image** — whether from Flutter, Web, or API — is stripped server-side before saving to storage.
- **Fix 3 (No precise photo GPS in public feed):** `community_posts` only stores `approx_lat` / `approx_lon` coarsened to a ~1 km grid (2 decimal places, ~1.1 km N–S, ~0.78 km E–W in Romania) + `massif` slug. Exact capture timestamps are discarded; only `captured_month` (1–12) and post `created` timestamp are kept.

#### 4. Walked GPS Track Privacy Trimming (Strava-Style, Mountain-Smart)
Following Strava's Map Visibility design ([Strava — Map Visibility](https://support.strava.com/en-us/articles/15402012-how-do-i-edit-my-map-visibility-on-strava)) while fixing its GPX-leak limitation:
- **Default Server-Side Trim (`200 m`):** Whenever a `community_post` attaches a user-recorded GPX (`summit_logs.gpx` or recorded `trails.gpx`), the Go backend trims the first `R` meters and last `R` meters of cumulative track distance (default `R = 200 m`, configurable in user Privacy Settings to `200 m`, `500 m`, or `1000 m`, plus optional saved home-circle exclusion) **before** simplifying and saving `walked_polyline`.
- **Smart Public Trailhead Exemption:** Hikers often start at *Gara Bușteni*, *Telecabina Sinaia*, *Cabana Plaiul Foii*, or *Parcare Bâlea Cascadă* — trimming 200 m from a public train station or trailhead makes the track look weirdly disconnected. Therefore, if a start or end point lies within **150 m** of (a) a catalog public trail's start/end point, or (b) a known public POI (`railway=station`, `tourism=alpine_hut`, `amenity=parking` from OSM/app data), **skip trimming that endpoint** unless the user opted into "Ascunde mereu începutul și sfârșitul".
- **Zero Raw GPX Leakage:** Public `/api/v1/community/feed` responses ONLY return the trimmed `walked_polyline` and never expose the raw `summit_logs.gpx` download URL to other users.
- **Short-track safeguard:** If a recorded track is shorter than `2.5 * R`, omit `walked_polyline` and fall back cleanly to `track_source = "canonical"` (if linked to a catalog trail).

### 3.6 Empty States & Cold-Start Strategy

| Scenario | UX Behavior & Plain Romanian Copy |
|---|---|
| **Massif with 0 photos** (e.g., user filters `Țarcu` or `Mehedinți`) | Full-screen warm dark-emerald/cream card (never a blank grey screen): mountain line illustration + **"Încă nu sunt poze din Masivul Țarcu"** + *"Fii primul care pune o poză de pe traseu și inspiră alți drumeți."* Primary gold CTA: **`Adaugă prima poză`**. Secondary glass pill: **`Vezi poze din masive apropiate`** (automatically expands to neighboring massifs / whole country). |
| **`Aproape` has < 5 photos within 50 km** | Never show an empty screen! Backend seamlessly cascades (`50 km -> 150 km -> toată România`) and sets `meta.expanded_radius_km`. After the nearby items end, render a calm inline swipe divider: **"Atât în zona ta · Continuăm cu poze din Carpați"**. |
| **`Urmăriți` with 0 followed users or Guest** | Default tab is `Aproape` (no login wall on opening Comunitate!). If user taps `Urmăriți`: guest sees a warm single card (*"Urmărește drumeți ca să le vezi turele aici"*, CTA **`Intră în cont`** + ghost **`Înapoi la Aproape`**); logged-in user with 0 follows sees *"Încă nu urmărești pe nimeni"* + 3–5 active verified Romanian hikers to follow + **`Descoperă în Aproape`**. |
| **Day-0 Cold Start Seeding** | 1. **One-time migration backfill:** Seed initial `community_posts` from existing public, non-SVG `trails.photos` (filtering out auto-generated route placeholder SVGs) and public `trail_view_photos` + public `summit_logs.photos` with valid linked trails, precomputing `blurhash`, `width`/`height`, `massif`, and trimmed `walked_polyline`.<br>2. **Post-Hike 1-Tap Sharing Bridge:** At the end of a recorded hike (right alongside `PostTourHighlightWizardSheet`), offer a single low-friction toggle: *"Împărtășește 1 poză în Comunitate"* (pre-selecting the best EXIF-matched photo along the walked track, caption optional!). |

---

## 4. Backend & Web `/comunitate` Architecture

### 4.1 PocketBase Collections & Schema Design

Creating a dedicated `community_posts` collection (rather than unioning `feed`, Meilisearch `trails`, `summit_logs`, and `trail_view_photos` on every request) unlocks single-query cursor pagination, uniform per-photo likes/reporting, BlurHash/aspect-ratio storage, and guaranteed EXIF + GPS privacy invariants.

#### Collection 1: `community_posts` (base collection; direct API rules `nil`, served via Go `/api/v1/community/*`)

| Field | PocketBase Type | Constraints / Notes |
|---|---|---|
| `author` | `relation` (`activitypub_actors`) | Required, cascadeDelete: true |
| `trail` | `relation` (`trails`) | Optional (null allowed for free-recorded hikes not linked to a catalog trail) |
| `summit_log` | `relation` (`summit_logs`) | Optional provenance link when created from a logged ascent |
| `photo` | `file` | Required, `MaxSelect: 1`, `MaxSize: 8388608` (8 MB), `MimeTypes: ["image/jpeg", "image/png", "image/webp"]`, **`Thumbs: ["240x240", "480x0", "1080x0"]`**, `Protected: false` |
| `width` | `number` (`OnlyInt: true`) | Computed server-side after orientation baking (e.g., `1080`) |
| `height` | `number` (`OnlyInt: true`) | Computed server-side after orientation baking (e.g., `1440`) |
| `aspect_ratio` | `number` | `width / height` (drives portrait vs landscape smart framing without layout shift) |
| `blurhash` | `text` (`Max: 64`) | `4×3` BlurHash computed server-side at upload |
| `caption` | `text` (`Max: 500`) | Optional plain text (sanitized, HTML stripped) |
| `massif` | `text` (`Max: 64`) | Canonical slug from 32 Romanian massifs (`bucegi`, `fagaras`, …) computed server-side from track/trail coords |
| `approx_lat` | `number` | Coarsened to 2 decimals (~1 km grid) for `Aproape` proximity decay |
| `approx_lon` | `number` | Coarsened to 2 decimals (~0.8 km grid) |
| `walked_polyline` | `text` (`Max: 500000`) | Google-encoded simplified (10 m tolerance), **privacy-trimmed** walked GPS polyline (empty if canonical-only) |
| `track_source` | `select` (`MaxSelect: 1`) | `"walked" \| "canonical" \| "none"` |
| `privacy_trimmed` | `bool` | `true` when start and/or end was trimmed |
| `distance_m` | `number` | Full hike/trail distance in meters |
| `elevation_gain_m` | `number` | Full positive ascent in meters |
| `duration_s` | `number` | Recorded moving/elapsed duration or estimated trail duration in seconds |
| `difficulty` | `select` (`MaxSelect: 1`) | `"easy" \| "moderate" \| "hard" \| ""` |
| `gps_verified` | `bool` | Strictly server-computed (verified summit log or photo within 50 m of track) |
| `like_count` | `number` (`OnlyInt: true`, `Min: 0`) | Denormalized counter updated transactionally from `community_likes` |
| `report_count` | `number` (`OnlyInt: true`, `Min: 0`) | Denormalized counter updated transactionally from `community_reports` |
| `status` | `select` (`MaxSelect: 1`) | `"published" \| "pending_review" \| "hidden" \| "removed"` |
| `captured_month` | `number` (`OnlyInt: true`, `1..12`) | Month photo/hike took place (season context without exact timestamp) |
| `created` / `updated` | `autodate` | Standard PocketBase timestamps |

**SQLite Indexes on `community_posts`:**
- `idx_community_posts_status_created`: `(status, created DESC, id DESC)` — powers `Recente` and `Urmăriți` cursor scans.
- `idx_community_posts_status_massif_created`: `(status, massif, created DESC, id DESC)` — powers massif-filtered feed & web SEO queries.
- `idx_community_posts_author_status_created`: `(author, status, created DESC, id DESC)` — powers `Urmăriți` join and profile photo grids.
- `idx_community_posts_status_geo`: `(status, approx_lat, approx_lon, created DESC)` — bounding-box prefilter for `Aproape`.

#### Supporting Collections
- **`community_likes`:** `post` (relation -> `community_posts`, cascadeDelete), `actor` (relation -> `activitypub_actors`, cascadeDelete), `created`. Unique index `idx_community_likes_post_actor (post, actor)`.
- **`community_reports`:** `post` (relation -> `community_posts`, cascadeDelete), `reporter_actor` (relation -> `activitypub_actors`), `reason` (`inappropriate | dangerous_info | privacy | spam`), `note` (text max 240), `resolved` (bool), `created`. Unique index `idx_community_reports_unique (post, reporter_actor)`; index `idx_community_reports_open (resolved, created DESC)`.
- **`user_blocks`:** `blocker_actor` (relation -> `activitypub_actors`), `blocked_actor` (relation -> `activitypub_actors`), `created`. Unique index `idx_user_blocks_pair (blocker_actor, blocked_actor)`.
- **`users` additions:** `privacy_trim_meters` (`number`, default `200`, values `0 | 200 | 500 | 1000`), `privacy_skip_trailheads` (`bool`, default `true`), `privacy_zones` (`json`, optional array of `{lat, lon, radius_m}` — hidden from all public serializers).

### 4.2 Cursor-Based Feed API Specification

Mounted directly on PocketBase's Go router (`db/routes/community_feed.go` — following [PocketBase Go Routing](https://pocketbase.io/docs/go-routing/) and the direct public edge pattern in `db/routes/public_files_and_regions.go` / `trail_live_public.go`), and proxied transparently by SvelteKit if needed.

#### `GET /api/v1/community/feed`
- **Auth:** Publicly readable for `mode=recent` and `mode=nearby` (gated only when `PUBLIC_PRIVATE_INSTANCE=true`). Optional `Authorization: Bearer` / `pb_auth` cookie resolves `liked_by_me` and excludes `user_blocks`. `mode=following` requires auth (`401` if guest).
- **Query Parameters:**
  - `mode`: `nearby` | `recent` (default) | `following`
  - `massif`: optional slug (e.g., `bucegi`, `fagaras`, `piatra_craiului`)
  - `lat`, `lon`: optional floats (used in `mode=nearby`)
  - `cursor`: optional opaque base64url token (`{"s":0.842105,"t":"2026-11-25T14:12:00Z","id":"abc123def456789","m":"nearby"}`)
  - `limit`: integer `1..24` (default `10` for mobile Reels, `24` for web masonry)

#### Response JSON Schema (`200 OK`, `Cache-Control: public, max-age=30, stale-while-revalidate=60` when anonymous, `private, no-store` when authenticated)

```json
{
  "items": [
    {
      "id": "k9p4x2m7q1w8z3r",
      "photo": {
        "url": "/api/v1/files/community_posts/k9p4x2m7q1w8z3r/omu_sunrise.jpg?thumb=1080x0",
        "thumb_url": "/api/v1/files/community_posts/k9p4x2m7q1w8z3r/omu_sunrise.jpg?thumb=480x0",
        "width": 1080,
        "height": 1440,
        "aspect_ratio": 0.75,
        "blurhash": "LGF5]+Yk^6#M@-5c,1J5@[or[Q6."
      },
      "caption": "Dimineață senină pe platou, puțin vânt la Omu, marcaj curat până la cabană.",
      "created_at": "2026-11-24T08:15:22Z",
      "captured_month": 11,
      "massif": {
        "id": "bucegi",
        "name": "Bucegi"
      },
      "author": {
        "id": "act0123456789ab",
        "name": "Ana Popescu",
        "handle": "ana_p",
        "avatar_url": "/api/v1/files/users/usr0123456789ab/avatar.jpg?thumb=300x300"
      },
      "track": {
        "source": "walked",
        "privacy_trimmed": true,
        "gps_verified": true,
        "trail_id": "trl9876543210xy",
        "trail_name": "Cabana Babele – Vârful Omu",
        "trail_handle": "@traseero/trl9876543210xy",
        "polyline": "g~itG_p~yC...",
        "canonical_polyline": "g~itG_q~yC...",
        "distance_m": 11420,
        "elevation_gain_m": 620,
        "duration_s": 15300,
        "difficulty": "moderate"
      },
      "bravo_count": 42,
      "liked_by_me": false,
      "share_url": "/comunitate/p/k9p4x2m7q1w8z3r"
    }
  ],
  "next_cursor": "eyJzIjowLjcyMTA0NSwidCI6IjIwMjYtMTEtMjNUMTc6MDA6MDBaIiwiaWQiOiJhYmMxMjM0NTY3ODkwMTIiLCJtIjoibmVhcmJ5In0",
  "has_more": true,
  "meta": {
    "mode": "nearby",
    "massif": null,
    "expanded_radius_km": 50,
    "caught_up_after_id": "k9p4x2m7q1w8z3r"
  }
}
```

#### Write & Moderation Endpoints
- `POST /api/v1/community/posts` (auth required, multipart/form-data: `photo`, optional `caption`, optional `trail_id`, optional `summit_log_id`, optional `gpx` file) — runs orientation-baking EXIF stripper, BlurHash encoder, massif classifier, GPS verification, and 200 m privacy trimmer in one atomic transaction.
- `POST /api/v1/community/posts/{id}/bravo` & `DELETE /api/v1/community/posts/{id}/bravo` (auth required, idempotent toggle returning `{ "liked_by_me": true, "bravo_count": 43 }`).
- `POST /api/v1/community/posts/{id}/report` (auth required, JSON `{ "reason": "...", "note": "..." }`, triggers trust-tier auto-hide at 2 or 3 unique reports).
- `POST /api/v1/community/users/{actorId}/block` & `DELETE /api/v1/community/users/{actorId}/block` (auth required).
- `GET /api/v1/community/posts/{id}` (public permalink endpoint powering share deep links & SSR web `/comunitate/p/[id]`).

### 4.3 Public, SEO-Friendly Web `/comunitate` Design

Aligning directly with `03-web-audit.md` §4.2 & §4.4 (moving public pages into `web/src/routes/(site)/` with Cabinet HUB glass top navigation and footer):

- **Routes:**
  - `web/src/routes/(site)/comunitate/+page.svelte` + `+page.server.ts` — Public SSR feed (first 24 items rendered server-side via internal call to `GET /api/v1/community/feed?mode=recent&limit=24`; supports `?massif=bucegi` clean URLs for organic search traffic like *"poze trasee Bucegi"*).
  - `web/src/routes/(site)/comunitate/p/[id]/+page.svelte` + `+page.server.ts` — Public single-post permalink page for WhatsApp/Instagram/Facebook shares, rendering full `og:image` (`?thumb=1080x0`), `og:title` (`Ana Popescu pe Cabana Babele – Vârful Omu · Bucegi`), the photo, caption, and embedded MapLibre walked track + "Deschide în aplicație" banner.
- **Responsive Masonry Layout (Mobbin `Plain` pattern per `04-mobbin-patterns.md` §8):**
  - CSS multi-column / responsive grid: `1 col (<640px) · 2 cols (sm) · 3 cols (lg) · 4 cols (xl)`, `16px` gap on cream `#F7FAF9` (or warm dark `#131F1C`).
  - Each card declares explicit `style="aspect-ratio: {post.photo.width}/{post.photo.height}"` and paints a tiny inline BlurHash background -> **0.00 CLS**! Uses `<img src="{thumb_url}" srcset="{thumb_url} 480w, {url} 1080w" sizes="(max-width: 640px) 95vw, (max-width: 1024px) 46vw, 24vw" loading="lazy" decoding="async">` (first 4 above-the-fold cards use `fetchpriority="high"` + eager loading).
  - Subtle bottom glass overlay on hover/mobile: author name, massif chip, Bravo count, and **`Vezi traseul`** icon pill.
- **Lightbox + "Vezi traseul" Drawer:**
  - Clicking a photo opens a clean Svelte 5 modal lightbox (with keyboard `←/→/Esc` navigation, warm dark backdrop, author info, full caption, Bravo toggle, and a right-hand / bottom-sheet lazy-loaded **MapLibre** canvas showing the walked track + stats + **`Vezi pagina traseului`** deep link to `/map/trail/@handle/id`).
- **Login-Only Posting & App CTA:**
  - Top-right header CTA: if signed in, **`Adaugă o poză`** (opens clean upload modal); if logged out, **`Împărtășește tura ta`** -> prompts login or shows a gentle QR/store card (*"Înregistrează traseul în aplicație și pune poze cu harta parcursă"*).
- **SEO & Structured Data (Google Search Central compliant):**
  - Emit `CollectionPage` + `ImageObject` JSON-LD ([Schema.org `ImageObject`](https://schema.org/ImageObject), [Google Search Central — Image Metadata](https://developers.google.com/search/docs/appearance/structured-data/image-license-metadata)) matching the visible photos on `/comunitate`:
    ```json
    {
      "@context": "https://schema.org",
      "@type": "CollectionPage",
      "name": "Comunitate — Poze de pe traseele din România",
      "mainEntity": {
        "@type": "ItemList",
        "itemListElement": [
          {
            "@type": "ImageObject",
            "contentUrl": "https://trasee.ro/api/v1/files/community_posts/k9p4x2m7q1w8z3r/omu_sunrise.jpg?thumb=1080x0",
            "caption": "Dimineață senină pe platou, puțin vânt la Omu",
            "creator": { "@type": "Person", "name": "Ana Popescu" },
            "contentLocation": { "@type": "Place", "name": "Masivul Bucegi, România" },
            "datePublished": "2026-11-24T08:15:22Z",
            "width": 1080,
            "height": 1440
          }
        ]
      }
    }
    ```
  - Include `/comunitate` and active `/comunitate?massif=<slug>` / `/comunitate/p/<id>` pages in the planned `sitemap.xml` (`03-web-audit.md` §4.5).

---

## 5. Exact Files to Change / Create

### 5.1 Backend (`db/`)

| Action | File Path (`path:line` for existing) | Purpose |
|---|---|---|
| **Create** | `db/migrations/1793900000_community_feed_and_moderation.go` | Create `community_posts`, `community_likes`, `community_reports`, `user_blocks` with composite indexes; add `privacy_trim_meters` / `privacy_skip_trailheads` / `privacy_zones` to `users`; register `480x0` & `1080x0` thumbs on `trails.photos`, `summit_logs.photos`, and `trail_view_photos.photo`. |
| **Create** | `db/util/image_process.go` | Orientation-baking JPEG/PNG/WebP EXIF stripper + `(width, height)` extraction + `4×3` BlurHash encoder (Go). |
| **Modify** | `db/util/image_exif_strip.go:33-174` | Delegate JPEG orientation check/bake before stripping `APP1` (`:165-171`) so raw portrait uploads never rotate sideways. |
| **Create** | `db/util/track_privacy.go` | Server-side 200 m (configurable) start/end GPX distance trimmer + 150 m public trailhead/station/hut exemption + 10 m polyline simplification. |
| **Create** | `db/util/massifs_ro.go` | Server-side mirror of the 32 Romanian massifs (`app/lib/util/journal/massifs.dart:14-381`) for authoritative `massif` slug tagging at write time. |
| **Create** | `db/hooks/media_exif.go` | Global `OnRecordCreate`/`OnRecordUpdate` EXIF-strip hook for `trails`, `summit_logs`, `waypoints`, and `users` (closing the privacy leak identified in §1.2). |
| **Create** | `db/routes/community_feed.go` | Public cursor-paginated `GET /api/v1/community/feed`, `GET /api/v1/community/posts/{id}`, `POST /api/v1/community/posts`, `POST/DELETE .../bravo`, `POST .../report`, `POST/DELETE .../block`, plus deterministic zero-ML ranking & author diversity guard. |
| **Create** | `db/routes/moderation_dashboard.go` | Lightweight superuser `/moderation/` review queue for flagged/auto-hidden `community_posts`. |
| **Modify** | `db/main.go:232-265,332-335,513-519` | Wire global EXIF hook on `trails`/`summit_logs`/`waypoints`/`users`, register `routes.RegisterCommunityFeedRoutes(se)` and moderation admin UI extension. |
| **Modify** | `db/routes/public_files_and_regions.go:104-117` | Verify `isAllowedThumbForCollection` permits `480x0` and `1080x0` via `FileField.Thumbs` (already dynamic — add unit tests covering `community_posts`). |

### 5.2 Flutter Mobile App (`app/`)

| Action | File Path (`path:line` for existing) | Purpose |
|---|---|---|
| **Modify** | `app/pubspec.yaml:69-72` | Add `flutter_blurhash` (or lightweight pure-Dart BlurHash decoder) for instant 0 ms placeholders and zero-GPU landscape ambient fill. |
| **Modify** | `app/lib/main.dart` | Tune `PaintingBinding.instance.imageCache` (`maximumSize = 80`, `maximumSizeBytes = 80 << 20`). |
| **Modify** | `app/lib/util/image_cache.dart:16-50` | Add bounded `CommunityImageCacheManager` (`stalePeriod: 7 days`, `maxNrOfCacheObjects: 120`) sharing `CookieFileService` (`:54-98`). |
| **Create** | `app/lib/models/community_feed_item.dart` | Immutable model for `GET /api/v1/community/feed` payload (photo URLs + `width`/`height`/`aspectRatio`/`blurhash`, `track` with `source`, `privacyTrimmed`, `walkedPolyline`, `canonicalPolyline`, stats, `bravoCount`, `likedByMe`). |
| **Create** | `app/lib/store/community_feed_cache.dart` | Lightweight local cache for the latest 20 feed items + 300-ID seen ring buffer (powers offline viewing & catch-up divider). |
| **Modify** | `app/lib/provider/community/community_feed_providers.dart:18-383` | Replace split `/feed` + Meilisearch `/search/trails` logic (`:256-342`) with unified cursor-paginated `GET /api/v1/community/feed` supporting `mode` (`nearby`, `recent`, `following`), `massif` filter, optimistic Bravo toggle, local hide/block filtering, and offline cache fallback. |
| **Modify** | `app/lib/routes/community_screen.dart:21-461` | Replace `ListView.separated` (`:343-384`) with full-screen vertical `PageView.builder`, floating Liquid Glass top bar (`Aproape · Recente · Urmăriți` + massif chip), prefetching (`index + 1, + 2`), offline pill, empty states, and anti-doomscroll catch-up card. |
| **Create** | `app/lib/components/community/reels_photo_page.dart` | Single full-screen swipe page: adaptive portrait/landscape smart framing (BlurHash ambient fill + `InteractiveViewer` pinch zoom), warm-ink `#131F1C` top/bottom scrims, double-tap gold heart burst, single-tap clean view, right Liquid Glass rail (Bravo, "Vezi traseul", Share, `...`), bottom-left author + trail chip + optional expandable 2-line caption. |
| **Create** | `app/lib/components/community/vezi_traseul_sheet.dart` | Draggable half/full modal sheet with lazy-mounted MapLibre track view (distinct walked vs canonical polyline styling), 4-column hairline stats strip, elevation profile, **`Mergi și tu`** primary CTA, and icon-only Save + Download actions. |
| **Create** | `app/lib/components/community/community_overflow_sheet.dart` | Glass bottom sheet for 1-tap Report (4 plain Romanian reasons), Hide Post, and Block User. |
| **Create** | `app/lib/components/community/massif_picker_sheet.dart` | Fast searchable Romanian massif picker sheet backed by `kDefaultRomaniaMassifs` (`app/lib/util/journal/massifs.dart:14-381`). |
| **Modify** | `app/lib/components/tour/post_tour_highlight_wizard_sheet.dart:119-199` | Add optional 1-tap *"Publică și în Comunitate"* checkbox so hikers finishing a recorded tour seamlessly seed fresh walked-track photos. |
| **Modify** | `app/lib/components/base/wanderer_layout.dart:299-476` | Coordinate bottom clearance with the floating Liquid Glass capsule bar redesign so full-bleed Reels photos extend cleanly underneath it. |
| **Deprecate / Remove** | `app/lib/components/community/post_card.dart`, `app/lib/components/community/bravo_pill.dart` | Retire legacy card feed once Reels feed ships (keep `track_inset_painter.dart` if reused in Journal/Me cards). |

### 5.3 Web (`web/`)

| Action | File Path (`path:line` for existing) | Purpose |
|---|---|---|
| **Create** | `web/src/routes/(site)/comunitate/+page.server.ts` & `+page.svelte` | Public SSR masonry feed (`1/2/3/4` cols) consuming `GET /api/v1/community/feed`, massif filter pills, cursor "Încarcă mai multe" + optional infinite load, BlurHash placeholders, `ImageObject` JSON-LD, login-only post CTA + app download prompt. |
| **Create** | `web/src/routes/(site)/comunitate/p/[id]/+page.server.ts` & `+page.svelte` | Shareable single-photo permalink with OpenGraph tags (`og:image`, `og:title`), walked track map, and deep link to trail/app. |
| **Create** | `web/src/lib/components/community/community_masonry_card.svelte` | Zero-CLS aspect-ratio photo tile (`480w`/`1080w` `srcset`), hover glass overlay, Bravo count, "Vezi traseul" trigger. |
| **Create** | `web/src/lib/components/community/community_lightbox.svelte` | Modal photo viewer + lazy MapLibre walked-track preview + stats + deep link to `/map/trail/@handle/id` + Report button. |
| **Create** | `web/src/lib/stores/community_feed_store.ts` | Typed Svelte 5 cursor-pagination client for `GET /api/v1/community/feed` and `POST/DELETE .../bravo`. |
| **Modify** | `web/src/routes/api/v1/feed/+server.ts:46-54`, `web/src/lib/stores/feed_store.ts:18` | Keep legacy `/api/v1/feed` strictly for private profile/ActivityPub timeline (remove the accidental `summit_log` drop at `feed_store.ts:18` if profile timeline remains active). |
| **Modify** | `web/src/routes/api/v1/trail-like/+server.ts:46-53` | Fix audit bug: change `Collection.trail_share` (`:48`) to `Collection.trail_like` and add `return` before `handleError(e)` (`:51`). |

---

## 6. Verified External References

1. Strava Support — *Map Visibility (Hide Start/End & Privacy Zones)*: https://support.strava.com/en-us/articles/15402012-how-do-i-edit-my-map-visibility-on-strava
2. Strava Community Hub — *Hiding Your Activity Map From Others*: https://communityhub.strava.com/insider-journal-9/hiding-your-activity-map-from-others-1516
3. Strava Support — *Add Videos and Photos to Your Activity*: https://support.strava.com/en-us/articles/15401859-how-do-i-add-videos-and-photos-to-my-activity
4. Strava Support — *Reporting Content for Community Standards Violations*: https://support.strava.com/en-us/articles/15402009-reporting-content-on-strava-for-violations-of-our-community-standards
5. komoot — *Highlights Overview*: https://www.komoot.com/help/highlights
6. komoot Support — *Highlights & Photos*: https://support.komoot.com/hc/en-us/articles/10194639751450-Highlights
7. komoot Support — *Being Part of the komoot Community (Guidelines)*: https://support.komoot.com/hc/en-us/articles/11130530759962-Being-part-of-the-komoot-community
8. AllTrails Support — *Photo Galleries & Photo Tour*: https://support.alltrails.com/hc/en-us/articles/26225644800020-Photo-galleries
9. AllTrails Support — *How to Add Photos to a Trail*: https://support.alltrails.com/hc/en-us/articles/360019244491-How-do-I-add-photos-to-a-trail
10. AllTrails Support — *How to Write a Review for a Trail*: https://support.alltrails.com/hc/en-us/articles/360018930652-How-to-write-a-review-for-a-trail
11. TikTok Newsroom — *Photo Mode & Editing Tools*: https://newsroom.tiktok.com/en-us/editing-tools
12. ContentDrifter — *TikTok Photo Mode Aspect Ratios & UX Guide*: https://www.contentdrifter.com/guides/tiktok-photo-mode
13. Adobe — *Instagram Reel Size Guide (9:16 1080×1920 & Safe Margins)*: https://www.adobe.com/in/products/firefly/discover/instagram-reel-size-guide.html
14. YouTube Help — *Get Started Creating YouTube Shorts*: https://support.google.com/youtube/answer/10059070?hl=en
15. BeReal — *Official Platform*: https://bereal.com/
16. UX Collective — *BeReal: Healthy Social Design & Anti-Doomscroll Finitude*: https://uxdesign.cc/bereal-the-social-network-that-wants-to-change-the-world-7da9a18aabb4
17. Nielsen Norman Group — *Infinite Scrolling: When to Use It, When to Avoid It*: https://www.nngroup.com/articles/infinite-scrolling-tips/
18. Nielsen Norman Group — *Alternatives to Infinite Scrolling*: https://www.nngroup.com/videos/alternatives-to-infinite-scrolling/
19. Apple Developer — *Liquid Glass Technology Overview*: https://developer.apple.com/documentation/technologyoverviews/liquid-glass
20. Apple Human Interface Guidelines — *Materials*: https://developer.apple.com/design/human-interface-guidelines/materials
21. Material Design 3 — *Color Roles, Scrims & Surfaces*: https://m3.material.io/
22. W3C WCAG 2.2 — *Understanding SC 1.4.3 Contrast (Minimum)*: https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html
23. Flutter API Docs — *`PageView.builder`*: https://api.flutter.dev/flutter/widgets/PageView/PageView.builder.html
24. Flutter API Docs — *`precacheImage`*: https://api.flutter.dev/flutter/widgets/precacheImage.html
25. Flutter API Docs — *`ImageCache`*: https://api.flutter.dev/flutter/painting/ImageCache-class.html
26. Flutter API Docs — *`ResizeImage`*: https://api.flutter.dev/flutter/painting/ResizeImage-class.html
27. pub.dev — *`cached_network_image`*: https://pub.dev/packages/cached_network_image
28. Wolt Engineering — *How We Came to Create BlurHash*: https://careers.wolt.com/en/blog/tech/how-we-came-to-create-a-new-image-placeholder-algorithm-blurhash
29. pub.dev — *`flutter_blurhash`*: https://pub.dev/packages/flutter_blurhash
30. PocketBase Docs — *Go Custom Routing*: https://pocketbase.io/docs/go-routing/
31. PocketBase Docs — *Go Filesystem*: https://pocketbase.io/docs/go-filesystem/
32. Schema.org — *`ImageObject`*: https://schema.org/ImageObject
33. Google Search Central — *Image Metadata Structured Data (`ImageObject`)*: https://developers.google.com/search/docs/appearance/structured-data/image-license-metadata
