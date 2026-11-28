# 02 — Mobile App Design & UX Audit (Report-Only)

**Date:** 2026-11-25  
**Scope:** Flutter mobile app in `app/` (`app/lib`: 600 non-generated Dart files outside `theme/` and `i18n/app_localizations*.dart`, 55 screen files in `app/lib/routes/`, `maplibre: 0.3.7`, `go_router: ^17.2.1`, `flutter_riverpod: ^3.3.1`, `tracelet: ^3.8.8`), plus backend feed/routing/style contracts in `db/` and `web/src/routes/api/v1/`.  
**Audit Method:** Static code reading + deterministic Python scans + exact WCAG 2.1 contrast math. Every claim below cites a repo-relative `path:line`.

---

## 1. Screen Inventory

### 1.1 Shell & Root Tabs (`ShellRoute`)

Shell mounted in `app/lib/provider/router_provider.dart:372-424` via `WandererLayout` (`app/lib/components/base/wanderer_layout.dart:34-486`), using a 5-column bottom bar (`64 px` + `38 px` center bump overhang for a `68 px` `+` FAB, `wanderer_layout.dart:299-304`) with instant `NoTransitionPage` swaps (`router_provider.dart:91-101`).

| Slot | Tab / Route | File (`path:line`) | Romanian Label (`app_ro.arb`) | Primary Action | Visible Controls (Root View) |
|---|---|---|---|---|---|
| 0 | `/map` | `app/lib/routes/map_screen.dart:84` | `Explorează` (`app_ro.arb:150`) | Browse/open a trail | 14+ (search bar, filter + badge, active group pill, zoom +/-, layers, 3D, locate, SOS, compass, scalebar, attribution, sheet + 6 quick chips) |
| 1 | `/community` | `app/lib/routes/community_screen.dart:22` | `Comunitate` (`app_ro.arb:1205`) | Browse posts & tap Bravo/Trail | 5+ header/tab controls (bell + 3 tabs) + 4–5 interactive targets per `PostCard` |
| Center `+` | Modal sheet (`showPlusMenuSheet`) | `app/lib/components/base/plus_menu_sheet.dart:11` | `Tură nouă` (`plus_title`) | Start a new hike / route | 4 action rows (`Înregistrează`, `Desenează`, `Grup`, `Importă fișier`) |
| 2 | `/saved` | `app/lib/routes/saved_screen.dart:46` | `Salvate` (`tab_saved`) | Open an offline/saved trail | 4-way `SegmentedButton` (`Descărcate`, `Favorite`, `Colecții`, `Ale mele`) + Wi-Fi sync toggle or `+ Colecție nouă` + list items |
| 3 | `/profile` | `app/lib/routes/me_screen.dart:52` | `Eu` (`tab_me`) | Review year stats / open tools | 9+ (profile/settings header, year card, massif grid, month strip, 3 action rows, Heatmap + Passport cards) |
| (Hidden shell route) | `/trail/create` | `app/lib/routes/trail_source_select_screen.dart:11` | `Tură nouă` (`plus_title`) | Pick creation source | Duplicates `PlusMenuList` (4 rows) as a full screen for share intents / launcher shortcuts (`main.dart:637, 648`) |

### 1.2 All 55 Screen Files in `app/lib/routes/`

| # | Screen (`path:line`) | Route / Entry | What It Shows | Controls / Actions | Primary Action |
|---|---|---|---|---|---|
| 1 | `app/lib/routes/home_screen.dart:48` | `/` (cold start, `router_provider.dart:325`) | Animated Wanderer disc+trail reveal splash (900ms, 3.5s failsafe) | 0 | Auto-redirects to `/map` or `/welcome` |
| 2 | `app/lib/routes/welcome_screen.dart:15` | `/welcome` (first launch guest, `router_provider.dart:340`) | Animated contour bg, Wanderer logo, tagline, 3 auth CTAs | 3 (Continue guest, Sign in, Create account) | Continue as guest (`welcome_screen.dart:80`) |
| 3 | `app/lib/routes/login_screen.dart:20` | `/login` (Welcome, guest cards, `account_gate.dart`) | Email/password form + OAuth provider buttons | 4+ (back, 2 inputs, submit, OAuth buttons) | Sign in (`login_screen.dart:145`) |
| 4 | `app/lib/routes/register_screen.dart:157` | `/register` (Welcome, Login, guest cards) | Registration form + Terms/Privacy consent checkboxes + OAuth | 7+ (back, 4 inputs, 2 legal links/checkboxes, submit) | Create account |
| 5 | `app/lib/routes/consent_screen.dart:17` | `/account/consent` (router redirect on pending consents, `router_provider.dart:287`) | Updated legal docs list + accept button + sign out | 4 (doc rows, Accept, Sign out) | Accept consents |
| 6 | `app/lib/routes/update_required_screen.dart:11` | `/update-required` (server header gate, `router_provider.dart:257`) | Hard-update blocker with store CTA + retry | 2 (Update app, Retry) | Open app update |
| 7 | `app/lib/routes/legal_document_screen.dart:10` | `/legal/:doc` (Register, Settings Account/About) | Markdown viewer for Privacy / Terms | 2 (back, retry on error) | Read legal text |
| 8 | `app/lib/routes/map_screen.dart:84` | `/map` (Tab 0, `router_provider.dart:378`) | Full-screen MapLibre map + clusters + draggable trail list sheet + quick chips + floating map/SOS chrome | 14+ floating/sheet controls | Tap a trail to open detail |
| 9 | `app/lib/routes/global_search_screen.dart:14` | `/search` (Map top search pill, `map_screen.dart:1246`) | Search bar, 5 category chips (`Toate/Trasee/Liste/Locații/Utilizatori`), history or results | 7+ (back, input, clear, 5 chips, clear history, rows) | Open selected search result |
| 10 | `app/lib/routes/location_search_screen.dart:18` | `/location-search` (Route Planner `route_planner_screen.dart:1567`, Profile Map `profile_trail_map_screen.dart:492`) | Location-only search returning `LocationSearchResult` | 3+ (back, input, clear, rows) | Pick place to fly camera |
| 11 | `app/lib/routes/trail_filter_screen.dart:28` | `/trail/filter` (Map top-right sliders button `map_screen.dart:1295`) | Full filter form: sort row, category, difficulty, author, train, loop, sliders, date range | 15+ (back, reset, sort link, 5 checkboxes, chips, sliders, Apply) | Apply filters (`Arată N trasee`) |
| 12 | `app/lib/routes/trail_sort_screen.dart:8` | `/trail/sort` (Filter screen `trail_filter_screen.dart:180`) | Radio list of trail sort options | 6+ (back, radio options) | Pick sort order |
| 13 | `app/lib/routes/trail_detail_screen.dart:27` | `/trail/:id` or `/trail/local/:localId` (Map cards, Community, Saved, Search) | Hero photo + title + stats + map preview + weather + elevation + surface + highlights + Salvamont + ascents + reviews + sticky CTA bar | 14+ (back, share, save, overflow menu, map expand, sticky download/start/group/SOS, section CTAs) | Start navigation (`Pornește navigarea`, `trail_detail_screen.dart:297`) |
| 14 | `app/lib/routes/trail_detail_map_screen.dart:40` | `/trail/:id/map` or `/trail/local/:localId/map` (Trail Detail map tap) | Full-screen trail map with elevation scrubber, 3D, flyover, Trail View photos, layers, locate, start | 10 (back, 3D, flyover, layers, locate, Trail View toggle, scrubber, start) | Inspect route & start navigation |
| 15 | `app/lib/routes/trail_ascents_screen.dart:7` | Imperative `Navigator.push` (`trail_ascents_section.dart:246`) | Full list of summit logs / ascents for a trail | 2+ (back, log items/photos) | Browse ascent history |
| 16 | `app/lib/routes/trail_reviews_screen.dart:9` | Imperative `Navigator.push` (`trail_reviews_section.dart:167`) | Full list of trail reviews + write review CTA | 2+ (back, Write review button) | Write or read reviews |
| 17 | `app/lib/routes/photo_gallery_screen.dart:68` | Imperative `Navigator.push` (`trail_hero.dart:202`, `trail_photo_strip.dart:25`, `photo_collage.dart:176`, `summit_log_card.dart:76`) | Full-screen zoomable `PageView` gallery + photo credit chip | 3 (back, swipe/zoom, credit link) | Inspect photos |
| 18 | `app/lib/routes/navigation_screen.dart:263` | `/trail/:id/navigate` or `/record` (hosted in `ActiveNavigationHost`, `router_provider.dart:587, 708`) | Live turn-by-turn / recording map, top maneuver/alert banners, right controls (minimise, voice, compass, locate, SOS), bottom stats/elevation sheet, bottom action row (exit, report, group) | 18+ concurrent controls across top/right/sheet/bottom | Follow trail safely / Finish hike |
| 19 | `app/lib/routes/incoming_sos_screen.dart:107` | `/incoming-sos` (Root push via `IncomingSosPresenter`, `main.dart:520`) | Full-screen urgent alert when another hiker sends SOS (BLE/online): coordinates, distance, signal card, "Vin să ajut" / "Sună 112" / Dismiss | 4 (Respond/Route, Call 112, Copy coords, Dismiss) | Respond or call 112 |
| 20 | `app/lib/routes/tour_done_screen.dart:224` | `/tour/done` (Finish hike in `navigation_screen.dart:4669`) | Post-hike summary, stats, GPX crop, photo selector, rating/conditions/tip, public vs private publish, recap card share, watch GPX export, highlight wizard | 12+ (crop, photos, stars, condition chips, tip input, public toggle, recap, GPX export, Publish/Save) | Publish / Save completed hike |
| 21 | `app/lib/routes/route_planner_screen.dart:56` | `/route-planner` (`+` menu Draw, Map drop-pin, Trail Create edit) | Interactive Valhalla point-to-point route builder on MapLibre + POI overlays + alerts + elevation + multi-day split | 14+ (back, search, travel profile, undo/redo/clear, reverse, loop, Trail View, POI chips, anchor list tab, multi-day, Save) | Save planned trail |
| 22 | `app/lib/routes/multi_day_planner_screen.dart:166` | `/planner/multi-day` (Route Planner `route_anchor_list_tab.dart:332`) | Splits long route into N daily stages, snaps to huts/refuges, climb/sunset warnings, GPX bundle export | 9+ (back, days/hours chips, snap-to-huts switch, day tabs, export GPX) | Export multi-day stages |
| 23 | `app/lib/routes/trip_assistant_screen.dart:35` | `/trip-assistant` (Map quick chip `Găsește-mi traseul`, `explore_quick_chips.dart:366`) | Questionnaire (time budget, fitness, companions, daylight safety) -> ranked trail suggestions | 10+ (back, 5 choice chips, 3 switches, Run CTA, result cards) | Run & open recommended trail |
| 24 | `app/lib/routes/trail_source_select_screen.dart:11` | `/trail/create` (Share intent `main.dart:637`, app shortcuts, `profile_screen.dart:690`) | Full-page duplicate of `PlusMenuList` (Record, Draw, Group, Import) | 5 (back, 4 action cards) | Choose hike/trail creation mode |
| 25 | `app/lib/routes/trail_create_screen.dart:81` | `/trail/create/edit` (Import, Planner handoff, Edit trail) | Trail metadata editor (name, category, difficulty, rich text description, photos, waypoints, route edit, public/completed switches) | 14+ (back, edit route, add/edit waypoints, photos, category, difficulty, 2 switches, Save) | Save trail |
| 26 | `app/lib/routes/waypoint_create_screen.dart:16` | `/waypoint/create` (`trail_create_screen.dart:188, 214`) | Waypoint form (name, icon picker sheet, description, photos) | 6 (back, delete, icon picker, inputs, Save) | Save waypoint |
| 27 | `app/lib/routes/community_screen.dart:22` | `/community` (Tab 1, `router_provider.dart:399`) | Card-based feed with 3 underlined tabs (`Prieteni`, `Lângă mine`, `Toată țara`) + notification bell | 5 header/tabs + 4 actions/card | Browse feed & give Bravo / save trail |
| 28 | `app/lib/routes/notifications_screen.dart:21` | `/notifications` (Bell in Community `notification_bell.dart:27`) | Chronological notifications list + mark all read | 3+ (back, Mark all read, notification tiles) | Open notification target |
| 29 | `app/lib/routes/saved_screen.dart:46` | `/saved` (Tab 2, `router_provider.dart:405`) | 4-segment library (`Descărcate`, `Favorite`, `Colecții`, `Ale mele`) + Wi-Fi auto-download switch | 6+ (4 segments, Wi-Fi switch or New collection, trail/list rows) | Open saved/offline trail |
| 30 | `app/lib/routes/list_detail_screen.dart:38` | `/list/:id` (Saved Collections, Community, Search, Profile) | Collection map preview, metadata, trail list, rename/delete/share/edit actions | 10+ (back, share, overflow menu, expand map, trail rows) | Open trail in collection |
| 31 | `app/lib/routes/list_detail_map_screen.dart:27` | `/list/:id/map` (`list_detail_screen.dart` map expand) | Full-screen map showing all trails in a collection | 4 (back, locate, compass, trail markers) | Inspect collection on map |
| 32 | `app/lib/routes/me_screen.dart:52` | `/profile` (Tab 3, `router_provider.dart:412`) | Own hub: `MeHeader` (public profile + settings gear), `YearCard`, `MassifGrid`, `MonthStrip`, rows (Journal, Packing, Emergency), Heatmap & Carpathian Passport cards | 10+ interactive cards/rows | View personal stats / open hub tools |
| 33 | `app/lib/routes/journal_screen.dart:21` | `/journal` (`me_screen.dart:119`, `massif_grid.dart:47`) | Personal hike logbook: map summary, yearly km breakdown, climbed peaks, chronological hikes | 4+ (back, hike cards, peak rows) | Review logged hikes |
| 34 | `app/lib/routes/activity_heatmap_screen.dart:21` | `/me/heatmap` (`me_screen.dart:158`) | Full-screen MapLibre overlay of all user's walked tracks + year/metric filter chips + floating summary card | 5 (back, year/filter chips, summary card) | Inspect lifetime footprint |
| 35 | `app/lib/routes/packing_list_screen.dart:9` | `/packing` (`me_screen.dart:130`) | Interactive gear checklist filtered by season, duration, altitude (9 chips + checkboxes) | 10+ (back, 9 choice chips, checklist items) | Check off hike gear |
| 36 | `app/lib/routes/profile_screen.dart:32` | `/profile/:handle` (Community avatars, Me header, Search) | Public user profile: avatar, bio, Follow/Share/Create buttons, trail/list/follower counts, activity feed | 11+ (back, settings/share, follow, counts, New trail, feed items) | Follow hiker or browse their trails |
| 37 | `app/lib/routes/profile_share_screen.dart:14` | `/profile/share` (`profile_screen.dart:364`, `profile_follow_screen.dart:207`) | QR code + share link + copy button for profile | 3 (back, Share, Copy) | Share profile |
| 38 | `app/lib/routes/profile_trail_screen.dart:19` | `/profile/:handle/trails` (`profile_screen.dart`, category settings) | Paginated list of a user's trails + map button + filter bar | 6+ (back, Map view, filter chips, trail items) | Open user's trail |
| 39 | `app/lib/routes/profile_trail_map_screen.dart:68` | `/profile/:handle/trails/map` (`profile_trail_screen.dart:95`) | Full-screen map of a user's trails with search, filter, draggable sheet | 8+ (back, search, locate, sheet, selected card) | Explore user's trails on map |
| 40 | `app/lib/routes/profile_list_screen.dart:17` | `/profile/:handle/lists` (`profile_screen.dart`) | List of a user's collections | 2+ (back, list cards) | Open collection |
| 41 | `app/lib/routes/profile_follow_screen.dart:16` | `/profile/:handle/followers` or `/following` (`profile_screen.dart`) | Follower / following user rows + share profile CTA on empty | 2+ (back, actor rows) | Open followed hiker's profile |
| 42 | `app/lib/routes/settings_screen.dart:12` | `/settings` (`me_header.dart:142`) | 8 settings navigation rows + Sign out button | 10 (back, 8 rows, Sign out) | Navigate to a settings sub-screen |
| 43 | `app/lib/routes/settings_account_screen.dart:125` | `/settings/account` (`settings_screen.dart:58`) | Profile link, Emergency contact link, Email/Password sheets, Connected devices, Legal links, Delete account | 9 (back, 7 rows, Delete account) | Manage account security |
| 44 | `app/lib/routes/account_profile_screen.dart:29` | `/account/profile` (`settings_account_screen.dart:337`) | Edit display name, username, avatar, bio, units | 7 (back, avatar, 3 fields, Save) | Save profile edits |
| 45 | `app/lib/routes/emergency_contact_screen.dart:20` | `/account/emergency` (`me_screen.dart:148`, `settings_account_screen.dart:345`) | Form for ICE contact name, phone, SMS auto-consent | 5 (back, name, phone, checkbox, Save) | Save emergency contact |
| 46 | `app/lib/routes/connected_devices_screen.dart:27` | `/settings/account/devices` (`settings_account_screen.dart:405`) | Active login sessions (revoke others) + Health/Calorie sync preferences | 9 (back, revoke buttons, health toggles, weight input) | Manage sessions & health sync |
| 47 | `app/lib/routes/settings_privacy_screen.dart:12` | `/settings/privacy` (`settings_screen.dart:64`) | 6 radio rows (Account, Trails, Lists public/private defaults) | 7 (back, 6 radios) | Set default visibility |
| 48 | `app/lib/routes/settings_offline_regions_screen.dart:52` | `/settings/regions` (`settings_screen.dart:77`, `missing_coverage_sheet.dart`, `wanderer_offline_state.dart`) | Offline regions catalog + 32 Massif Packs + download profile switches (DEM, photos, highlights) + delta update | 30+ (back, 3 switches, update-all, per-region download/map/delete, massif pack buttons) | Download/update offline map pack |
| 49 | `app/lib/routes/settings_offline_regions_map_screen.dart:24` | `/settings/region/map?path=...` (`settings_offline_regions_screen.dart:903`) | MapLibre polygon preview of an offline region boundary | 3 (back, zoom/fit) | Verify offline region coverage |
| 50 | `app/lib/routes/settings_categories_screen.dart:33` | `/settings/categories` (`settings_screen.dart:83`) | Reorderable / toggleable trail categories (admin/wanderer leftover) | 7+ (back, drag handles, switches, subcategory links) | Show/hide/reorder categories |
| 51 | `app/lib/routes/settings_subcategories_screen.dart:44` | `/settings/categories/subcategories` (`settings_categories_screen.dart:400`) | Reorderable / toggleable subcategories under a category | 5+ (back, switches, drag handles) | Show/hide subcategories |
| 52 | `app/lib/routes/settings_language_screen.dart:34` | `/settings/language` (`settings_screen.dart:89`) | Radio list (System / Română / English + other locales) | 4+ (back, radios) | Change app language |
| 53 | `app/lib/routes/settings_notifications_screen.dart:18` | `/settings/notifications` (`settings_screen.dart:95`) | Push/email preference radios + per-event switches | 9 (back, 3 radios, switches, test) | Configure notification prefs |
| 54 | `app/lib/routes/settings_appearance_screen.dart:11` | `/settings/appearance` (`settings_screen.dart:101`) | Theme mode radios (System/Light/Dark) + Sun Mode high-glare toggle | 5 (back, 3 radios, Sun Mode switch) | Pick theme / Sun Mode |
| 55 | `app/lib/routes/settings_about_screen.dart:20` | `/settings/about` (`settings_screen.dart:112`) | Wanderer logo, version, GitHub/Discord/Report Bug/License/OSS Licenses/Privacy links | 8 (back, 7 list tiles) | View app info / report bug |

### 1.3 All Bottom Sheets, Dialogs & Full-Screen Modals (74 Call Sites + 1 Full-Screen Dialog Push)

Programmatic scan found **74** modal/dialog call sites (`41 showModalBottomSheet`, `29 showDialog`, `2 showDatePicker`, `2 showTimePicker`) plus **1** fullscreen `Navigator.push` SOS dialog (`sos_banner_and_dialog.dart:89`).

| Group | Sheet / Dialog (`path:line`) | Type | Trigger | What It Shows & Primary Action |
|---|---|---|---|---|
| **Shell & Auth** | `plus_menu_sheet.dart:21` | Sheet (`r=26`) | Center `+` FAB | 4 rows: Record, Draw, Group, Import. Primary: pick creation mode |
| | `account_gate.dart:123` | Sheet (M3) | Guest taps Like/Group/Save/Emergency | Reason copy + Sign in / Register buttons. Primary: Sign in |
| | `guest_upload_service.dart:410` | Dialog | Post-login when local guest trails exist | Asks to upload local hikes to account. Primary: Upload |
| | `confirm_signout.dart:58` | Dialog | Settings Sign out with unsynced trails | Warns about unsynced captures. Primary: Confirm/Cancel |
| | `edit_conflict_sheet.dart:15` | Sheet (M3) | Outbox conflict detected in `WandererLayout` | Keep mine vs Take server version. Primary: Resolve conflict |
| **Session & Permissions** | `main.dart:806` | Dialog | Cold-start stale nav session | `Resume navigation` prompt. Primary: Resume |
| | `main.dart:1001` | Dialog | Cold-start stale recording session | `Resume recording` prompt. Primary: Resume |
| | `main.dart:1036` | Dialog | After 2 crashes in 30s (`CrashLoopGuard`) | `Continui tura?` safe-start check. Primary: Yes/No |
| | `request_start_permissions.dart:74` | Dialog | Shell init (Android full-screen SOS intent) | Explains full-screen incoming SOS permission. Primary: Allow |
| | `request_background_location.dart:58` | Dialog | Starting nav/recording | Explains "Always" location rationale. Primary: Continue |
| | `launch_navigation.dart:123` | Dialog | Starting nav with approximate GPS | Prompts to enable precise GPS. Primary: Enable |
| | `launch_navigation.dart:397` | Dialog | Trail detail "Switch trail" while already navigating | `Schimbi traseul?` confirmation. Primary: Switch |
| | `step_permission_prompt.dart:24` | Dialog | Enabling motion/pedometer sensor | Explains step/activity permission. Primary: Allow |
| **Map & Layers** | `map_layers_sheet.dart:15` | Sheet (`r=20`) | Map / Nav / Trail Detail Map layers btn | 4 base chips + 7 overlay switches + satellite date + legend. Primary: Toggle layers |
| | `drop_pin_nearby_trails_sheet.dart:162` | Sheet (`r=24`) | Map tap on empty spot -> nearby trails | Trails within 5km of dropped pin + Plan route CTA. Primary: Open trail / Plan |
| | `salvamont_point_sheet.dart:19` | Sheet (`r=22`) | Tap Salvamont pin on map | Base/refuge info, phone call, route-to-point. Primary: Call / Route |
| | `train_access_sheet.dart:99` | Sheet (`r=24`) | Tap CFR train badge on trail | Nearest rail station info + walk approach. Primary: External directions |
| **Navigation & SOS** | `sos_banner_and_dialog.dart:89` | Fullscreen Dialog | Red SOS button on Map, Trail Detail, Nav | Multi-section SOS form (reason, message, Salvamont, 112, GPS coords, signal card, hold-to-send). Primary: Trigger SOS |
| | `off_trail_sheet.dart:60` | Sheet (`r=26`) | Auto-opens on confirmed off-trail (unless switch offer shown) or tap off-trail banner | Red alert banner + 3 return options (Backtrack, Shortest, Min-climb) + Snooze. Primary: `Arată drumul` |
| | `off_trail_sheet.dart:92` | Dialog (`r=22`) | Escalated off-trail check-in | `Ești bine?` (`Da, sunt bine` vs red `Am nevoie de ajutor`). Primary: Check-in |
| | `group_sheet.dart:196` (+ pickers `L1802, L1809`) | Sheet (`r=24`) | `+` menu, Map active group pill, Trail Detail, Nav | Create/Join live group, QR share, scheduled date/time pickers, BLE fallback, member list. Primary: Create/Join group |
| | `waze_report_sheet.dart:30` | Sheet (`r=24`) | Nav bottom bar Report button | Report trail hazard (bear, mud, fallen tree, water, snow) + photo + note. Primary: Send report |
| | `nav_exit_sheet.dart:28` | Sheet (`r=24`) | Nav Exit / Back press | Pause / Finish & Save / Discard hike. Primary: Finish hike |
| | `gps_diagnostics_sheet.dart:41` | Sheet (M3) | Tap GPS badge in Nav status strip | Raw telemetry (`oldLocation`, accuracy, barometer, watchdog). Primary: Restart GPS |
| | `navigation_screen.dart:4113` | Sheet (transparent) | Nav tools -> Peak Finder (`PeakFinderSheet`) | AR/compass peak overlay + horizon calibration (`Reset 0°`). Primary: Identify peaks |
| | `navigation_screen.dart:5877` | Sheet (`r=24`) | Nav pin highlight | Pin highlight on trail during hike. Primary: Save highlight |
| | `post_tour_highlight_wizard_sheet.dart:62` | Sheet (`r=24`) | Tour Done -> add highlights from hike photos | Multi-select photo highlights + categories + publish. Primary: Publish highlights |
| **Trail & Planner** | `save_trail_sheet.dart:27` | Sheet (M3) | Community `Vreau și eu` / Trail Detail save | Save to favorites/collections + download offline toggle. Primary: Save |
| | `missing_coverage_sheet.dart:45` | Sheet (`r=20`) | Starting nav / downloading trail without region tiles | Lists missing offline regions to download. Primary: Download regions |
| | `map_app_sheet.dart:12` | Sheet (`r=20`) | External directions to trailhead | Chooses installed navigation app (Google Maps, Waze, OsmAnd, etc.). Primary: Launch app |
| | `trail_stats_row.dart:276` | Sheet (`r=24`) | Tap estimated time / pace breakdown | Shows Naismith/Munter pace assumptions. Primary: Dismiss |
| | `trail_reviews_section.dart:28` | Sheet (M3) | Trail detail "Write review" | `ReviewComposerSheet` (stars, conditions, comment). Primary: Publish review |
| | `trail_view_viewer_sheet.dart:21` (+ report dialog `L155`) | Sheet (`r=24`) + Dialog | Tap Trail View photo dot on map | Photo viewer + season filter + Report photo dialog. Primary: Inspect / Report |
| | `hike_recap_card.dart:617` | Sheet (M3) | Tour Done `Exportă card recap` | Shareable stylized recap graphic. Primary: Share image |
| | `track_crop_sheet.dart:37` | Sheet (M3) | Tour Done trim start/end | Trim recorded GPS polyline endpoints. Primary: Apply crop |
| | `trail_hero.dart:123` | Dialog | Share a private trail | Confirms making trail public before sharing. Primary: Confirm |
| | `trail_dropdown.dart:371, 486` | 2 Dialogs | Trail overflow menu | Remove download (`L371`) / Delete trail (`L486`). Primary: Confirm |
| | `sync_status_section.dart:312` | Dialog | Local draft trail discard | Confirms discarding local draft. Primary: Discard |
| | `confirm_discard_trail.dart:18` | Dialog | Cancel unsaved trail create/edit | Confirms discarding form edits. Primary: Discard |
| | `travel_profile_sheet.dart:16` | Sheet (`r=24`) | Opening Route Planner | Picks travel bucket (Hiking, Trail Running, MTB, Gravel, Road). Primary: Pick profile |
| | `off_grid_segment_sheet.dart:16` | Sheet (`r=24`) | Route Planner when Valhalla has no path | Straight-line vs terrain fallback resolution. Primary: Resolve segment |
| | `route_planner_screen.dart:1445, 1487` | 2 Sheets (`r=24`) | Route Planner POI tap / Trail View | Inspect POI or Trail View photo along planned route |
| | `trail_detail_map_screen.dart:281` | Sheet (`r=24`) | Tap Trail View photo on Trail Detail Map | Inspect Trail View photo |
| | `route_weather_strip.dart:253` | TimePicker | Trail Detail weather strip `Alege ora` | Picks planned departure hour for forecast |
| **Filters, Saved, Profile, Settings** | `trail_quick_filter_bar.dart:88, 194, 257, 338, 454, 537, 632` | 7 Sheets (`r=20`) | Quick filter chips (Profile/Library trail lists) | Sort, Difficulty, Category, Distance, Elevation, Date, Visibility sheets |
| | `list_quick_filter_bar.dart:20` | Sheet (`r=20`) | List quick sort chip | Sort collections |
| | `library_trail_list.dart:349, 388` | Sheet (M3) + Dialog | Long-press/more on downloaded trail | Actions menu (`L349`) + Remove download confirm (`L388`) |
| | `create_collection_dialog.dart:17` | Dialog | Saved Collections `+ Colecție nouă` | Name + public toggle. Primary: Create |
| | `list_detail_screen.dart:108, 129` | 2 Dialogs | List detail menu | Rename collection (`L108`), Delete collection (`L129`) |
| | `carpathian_passport_sheet.dart:24` | Sheet (M3, 84%H) | Me tab `Pașaport Carpați` card | 32 Romanian massifs stamp grid + hikes per massif |
| | `search_history_list.dart:26` | Dialog | Search history trash icon | Clear search history confirm |
| | `wanderer_icon_picker.dart:34` | Sheet (M3) | Waypoint Create icon field | FontAwesome icon grid |
| | `wanderer_date_picker.dart:45` | DatePicker | Trail Create/Filter date field | Material date picker |
| | `wanderer_rich_text_editor.dart:299` | Dialog | Trail description link button | Insert/edit hyperlink |
| | `settings_account_screen.dart:85, 224, 374, 389` | 2 Dialogs + 2 Sheets | Account Settings | Reauth confirm (`L85`), Delete account password (`L224`), `EmailChangeSheet` (`L374`), `PasswordChangeSheet` (`L389`) |
| | `connected_devices_screen.dart:87` | Dialog | Connected Devices | Confirm revoke other sessions |
| | `settings_categories_screen.dart:522` | Dialog | Disable category toggle | Confirm hiding category used by N trails |
| | `settings_subcategories_screen.dart:498` | Dialog | Disable subcategory toggle | Confirm hiding subcategory |
| | `settings_offline_regions_screen.dart:1270` | Dialog | Region delete icon | Confirm removing downloaded region tiles + DEM |

---

## 2. Theme Tokens

Theme definitions live in 4 files under `app/lib/theme/` (plus `app/lib/theme/icons.dart`, a 2,022-line FontAwesome name-to-icon lookup map): `colors.dart`, `outdoor_tokens.dart`, `sync_state_colors.dart`, and `theme.dart`.

### 2.1 Color Tokens (Light, Dark, and Sun Mode)

| Token Source (`path:line`) | Token | Light Mode | Dark Mode | Sun Mode (`OutdoorTokens.sun`) |
|---|---|---|---|---|
| `app/lib/theme/colors.dart:5,12` | `AppColors.primary` -> `colorScheme.primary` (`theme.dart:64`) | `#242734` | `#3E435B` | `#0F4C28` (`theme.dart:29`) |
| `app/lib/theme/colors.dart:6,13` | `AppColors.secondary` -> `colorScheme.secondary` (`theme.dart:65`) | `#E5E7EB` | `#2D3241` | inherits `#E5E7EB` |
| `app/lib/theme/theme.dart:66` | `colorScheme.onPrimary` | `#FFFFFF` | `#FFFFFF` | `#FFFFFF` (`theme.dart:30`) |
| `app/lib/theme/theme.dart:67` | `colorScheme.onSecondary` (**INVERTED BUG**) | `#FFFFFF` (on `#E5E7EB`!) | `#000000` (on `#2D3241`!) | `#FFFFFF` (on `#E5E7EB`!) |
| `app/lib/theme/colors.dart:7,14` | `AppColors.background` -> `colorScheme.surface` (`theme.dart:68`) | `#FFFFFF` | `#12141C` | `#FFFFFF` (`theme.dart:31`) |
| `app/lib/theme/colors.dart:8,15` | `AppColors.content` -> `colorScheme.onSurface` (`theme.dart:69`) | `#000000` | `#FFFFFF` | `#000000` (`theme.dart:32`) |
| `app/lib/theme/colors.dart:9,16` | `AppColors.inputBorder` -> `colorScheme.outline` (`theme.dart:78`) | `#D1D5DB` | `#323640` | `#0F172A` (`theme.dart:37`) |
| `app/lib/theme/colors.dart:19,24` | `AppColors.error` -> `colorScheme.error` | `#B91C1C` | `#F87171` | `#991B1B` (`theme.dart:33`) |
| `app/lib/theme/colors.dart:20,25` | `AppColors.onError` -> `colorScheme.onError` | `#FFFFFF` | `#450A0A` | `#FFFFFF` (`theme.dart:34`) |
| `app/lib/theme/colors.dart:21,26` | `AppColors.errorContainer` | `#FEF2F2` | `#7F1D1D` | `#FEF2F2` (`theme.dart:35`) |
| `app/lib/theme/colors.dart:22,27` | `AppColors.onErrorContainer` | `#7F1D1D` | `#FEE2E2` | `#7F1D1D` (`theme.dart:36`) |
| `app/lib/theme/outdoor_tokens.dart:28,43,58` | `OutdoorTokens.canvas` | `#FFFFFF` | `#12141C` | `#FFFFFF` |
| `app/lib/theme/outdoor_tokens.dart:29,44,59` | `OutdoorTokens.surfaceCard` | `#F8FAFC` | `#1A1D28` | `#FFFFFF` |
| `app/lib/theme/outdoor_tokens.dart:30,45,60` | `OutdoorTokens.surfaceElevated` | `#FFFFFF` | `#232838` | `#FFFFFF` |
| `app/lib/theme/outdoor_tokens.dart:31,46,61` | `OutdoorTokens.inkPrimary` | `#0F172A` | `#F8FAFC` | `#000000` |
| `app/lib/theme/outdoor_tokens.dart:32,47,62` | `OutdoorTokens.inkSecondary` | `#475569` | `#CBD5E1` | `#000000` |
| `app/lib/theme/outdoor_tokens.dart:33,48,63` | `OutdoorTokens.actionPrimary` | `#155E34` | `#4ADE80` | `#0F4C28` |
| `app/lib/theme/outdoor_tokens.dart:34,49,64` | `OutdoorTokens.onActionPrimary` | `#FFFFFF` | `#052E16` | `#FFFFFF` |
| `app/lib/theme/outdoor_tokens.dart:35,50,65` | `OutdoorTokens.statusSafe` | `#15803D` | `#4ADE80` | `#14532D` |
| `app/lib/theme/outdoor_tokens.dart:36,51,66` | `OutdoorTokens.statusWarning` | `#B45309` | `#FBBF24` | `#92400E` |
| `app/lib/theme/outdoor_tokens.dart:37,52,67` | `OutdoorTokens.statusDanger` | `#B91C1C` | `#F87171` | `#991B1B` |
| `app/lib/theme/outdoor_tokens.dart:38,53,68` | `OutdoorTokens.statusInfo` | `#0369A1` | `#38BDF8` | `#075985` |
| `app/lib/theme/outdoor_tokens.dart:39,54,69` | `OutdoorTokens.hairlineBorder` | `#CBD5E1` | `#334155` | `#0F172A` |
| `app/lib/theme/outdoor_tokens.dart:97` | `OutdoorTokens.borderWidth` | `1.0 px` | `1.0 px` | `1.5 px` |
| `app/lib/theme/sync_state_colors.dart:41-50` | `SyncStateColors(draft)` | bg `#FFECB3` / fg `#7A4F01` | bg `#FFB300` @ 18% / fg `#FFE082` | same as light |
| `app/lib/theme/sync_state_colors.dart:52-63` | `SyncStateColors(failed)` | bg `#FFDAD6` / fg `#93000A` | bg `#E53935` @ 18% / fg `#FFB4AB` | same as light |
| `app/lib/theme/sync_state_colors.dart:33-37,64-68` | `SyncStateColors(pending/uploading/synced)` | `surfaceContainerHighest` / `onSurface` / `onSurface@60%` | same (scheme) | same |
| `app/lib/theme/theme.dart:88-90` | `inputDecorationTheme.fillColor` | `#F9FAFB` (`rgb(249,250,251)`) | `#262831` (`rgb(38,40,49)`) | inherits `#F9FAFB` |
| `app/lib/theme/theme.dart:130-132` | `dividerTheme.color` | `#D1D5DB` (`rgb(209,213,219)`) | `#374151` (`rgb(55,65,81)`) | `#0F172A` (`theme.dart:40`) |

### 2.2 Typography, Radii, Spacing, Elevation & Motion Tokens

| Category | Current Definition (`path:line`) | Missing / Gap |
|---|---|---|
| **Typography** | `fontFamily: 'IBMPlexSans'` (`app/lib/theme/theme.dart:59`), 14 weights bundled (`app/pubspec.yaml:98-112`) + `NotoSans-Regular.ttf` fallback (`pubspec.yaml:113-114`). `tabularMetricStyle()` adds `FontFeature.tabularFigures()` (`outdoor_tokens.dart:191-192`). | **No custom `TextTheme` scale** — inherits default Material 3 sizes/heights, causing 161 raw `TextStyle(fontSize: ...)` overrides. No display serif or editorial face for Cabinet HUB warmth. |
| **Radii** | Only 2 hardcoded values in `ThemeData`: `InputDecorationTheme` `borderRadius: 8` (`theme.dart:92`), `ElevatedButton`/`OutlinedButton` `borderRadius: 4` (`theme.dart:107, 118`). `WandererButton` overrides to `8` (`wanderer_button.dart:42, 73`), `SoftCard` hardcodes `18` (`soft_card.dart:18`), sheets use `20`, `22`, `24`, `26`, or M3 default (`28`). | **Zero radius tokens.** Button radii (`4` vs `8` vs `12` vs `14` vs `999`) clash across every screen. |
| **Spacing** | None in `app/lib/theme/`. | **Zero spacing tokens** (681 raw `EdgeInsets.*` numeric literals across 179 files). |
| **Elevation & Shadows** | None in `app/lib/theme/` (`dividerTheme.thickness: 1`, `theme.dart:133`). | **Zero elevation/shadow/glass tokens.** Ad-hoc `BoxShadow(color: Colors.black.withValues(alpha: 0.15..0.26))` and `elevation: 2 / 3` scattered everywhere. |
| **Motion** | None in `app/lib/theme/`. | **Zero duration/curve tokens.** |
| **Split Identity** | `AppTheme` defines cold navy `#242734` (`colors.dart:5`), while `OutdoorTokens` defines forest green `#155E34` (`outdoor_tokens.dart:33`). | Two competing color systems coexist in the same app (`colorScheme.primary` = navy vs `OutdoorTokens.actionPrimary` = green). |

---

## 3. Theme Bypasses & i18n Bypasses

**Programmatic scan scope (`python3` AST/regex over `app/lib`):**
- **Scanned:** `600` Dart source files.
- **Excluded (explicit):** `app/lib/theme/**`, generated localization files `app/lib/i18n/app_localizations*.dart`, and generated code `*.g.dart` / `*.freezed.dart`. Comments (`//`, `/* */`) were stripped before counting.

### 3.1 Theme Bypasses

| Metric | Exact Total | Files Affected | Notes |
|---|---:|---:|---|
| Hardcoded `Color(0x...)` | **322** | 81 | Brand navy `#242734`, Tailwind reds/greens/blues, slate greys |
| Raw `Colors.*` | **427** | 108 | `Colors.white`, `Colors.black`, `Colors.grey`, `Colors.amberAccent`, `Colors.red` |
| Raw `TextStyle(fontSize: ...)` | **161** | 68 | Bypasses `Theme.of(context).textTheme` |
| Raw `EdgeInsets.*` numeric literals | **681** | 179 | All non-zero `EdgeInsets.{all,symmetric,only,fromLTRB,fromSTEB}` literals |
| **Combined Theme Bypasses** | **1,591** | — | A palette swap in `AppTheme` will leave ~749 color literals untouched |

**Top 15 Theme-Bypass Offender Files:**

| # | File | Total | `Color(0x..)` | `Colors.*` | `TextStyle(fontSize)` | `EdgeInsets.*` | Representative Examples (`path:line`) |
|---|---|---:|---:|---:|---:|---:|---|
| 1 | `app/lib/components/navigation/sos_banner_and_dialog.dart` | **96** | 18 | 41 | 13 | 24 | `L125` `Color(0xFFC8261B)`, `L141` `Colors.white`, `L156` `fontSize: 13`, `L319` `EdgeInsets.symmetric(vertical: 6)` |
| 2 | `app/lib/components/navigation/group_sheet.dart` | **52** | 4 | 21 | 1 | 26 | `L83` `Color(0x...)`, `L1080` `Colors.white`, `L1989` `fontSize`, `L784` `EdgeInsets.only(...)` |
| 3 | `app/lib/routes/settings_offline_regions_screen.dart` | **39** | 0 | 13 | 0 | 26 | `L492` `Colors.grey`, `L289` `EdgeInsets.fromLTRB(16, 16, 16, 10)` |
| 4 | `app/lib/routes/navigation_screen.dart` | **37** | 6 | 12 | 5 | 14 | `L1466` `Color(0x...)`, `L1474` `Colors.amberAccent`, `L1481` `fontSize`, `L1458` `EdgeInsets.only(top: 6)` |
| 5 | `app/lib/routes/map_screen.dart` | **36** | 3 | 8 | 6 | 19 | `L1320` `Color(0xFF242734)`, `L1839` `Color(0xFF242734)`, `L1153` `fontSize: 18`, `L458` `EdgeInsets.fromLTRB(...)` |
| 6 | `app/lib/components/trail/elevation_profile.dart` | **28** | 15 | 9 | 2 | 2 | `L564` `Color(0xFF94A3B8)`, `L652` `Colors.transparent`, `L739` `fontSize` |
| 7 | `app/lib/components/trail/hike_recap_card.dart` | **27** | 18 | 1 | 5 | 3 | `L214` `Color(0xDF0B0F17)`, `L522` `Colors.white`, `L291` `fontSize` |
| 8 | `app/lib/components/trail/trail_panel.dart` | **27** | 9 | 4 | 3 | 11 | `L123` `Color(0xFFE5F4EC)`, `L426` `Colors.*`, `L370` `fontSize`, `L345` `EdgeInsets.fromLTRB(20, 16, 20, 0)` |
| 9 | `app/lib/components/map/selected_trail_map_card.dart` | **23** | 11 | 7 | 2 | 3 | `L53` `Color(0xFFE5F4EC)`, `L147` `Colors.black26`, `L201` `fontSize` |
| 10 | `app/lib/components/navigation/off_trail_sheet.dart` | **23** | 11 | 5 | 1 | 6 | `L114` `Color(0xFFC8261B)`, `L247` `Color(0xFFDC2626)`, `L337` `Color(0xFF242734)`, `L349` `fontSize: 15` |
| 11 | `app/lib/routes/incoming_sos_screen.dart` | **23** | 2 | 15 | 2 | 4 | `L130` `Color(0x...)`, `L314` `Colors.white`, `L475` `fontSize`, `L302` `EdgeInsets` |
| 12 | `app/lib/routes/profile_screen.dart` | **23** | 0 | 0 | 7 | 16 | `L398` `fontSize`, `L137` `EdgeInsets.fromLTRB(24, 16, 24, ...)` |
| 13 | `app/lib/components/navigation/peak_finder_sheet.dart` | **22** | 7 | 3 | 7 | 5 | `L435` `Color(0xFF0F172A)`, `L297` `fontSize`, `L298` `Colors.*`, `L249` `EdgeInsets` |
| 14 | `app/lib/components/navigation/my_sos_overlay.dart` | **21** | 3 | 12 | 0 | 6 | `L55` `Color(0x...)`, `L69` `Colors.white`, `L58` `EdgeInsets` |
| 15 | `app/lib/components/trail/trail_salvamont_card.dart` | **21** | 8 | 3 | 4 | 6 | `L254` `Color(0xFF242734)`, `L259` `Colors.*`, `L287` `fontSize`, `L236` `EdgeInsets` |

### 3.2 i18n Bypasses

- **ARB status:** `app/lib/i18n/app_en.arb` = **1,126** keys, `app/lib/i18n/app_ro.arb` = **1,126** keys (`0` missing keys in Romanian, `0` Romanian entries in `untranslated_messages.json`).
- **Yet newer features bypass `.arb` completely in Dart:**
  - **Locale-branched hardcoded user-facing strings** (`isRo ? '...' : '...'`, `localeName.startsWith('ro') ? ...`, `if (isRo)` returning literals, excluding pure `'ro' : 'en'` locale tags): **141** across **22** files (plus **32** direct locale-check sites across **25** files and **361** total `isRo` plumbing/branch references across **72** files).
  - **Direct hardcoded UI strings** (non-ternary literals in `Text(...)`, `tooltip:`, `hintText:`, `semanticsLabel:`, etc., excluding units/symbols/routes): **54** across **34** files.
  - **Combined i18n bypasses:** **195** user-facing strings across **52** files.

**Top 15 i18n-Bypass Offender Files:**

| # | File | Total | `isRo ?` / `if(isRo)` | Direct UI Strings | Representative Example (`path:line`) |
|---|---|---:|---:|---:|---|
| 1 | `app/lib/models/live/trail_live_models.dart` | **20** | 20 | 0 | `L172`: `isRo ? 'Urs pe traseu' : 'Bear spotted'` |
| 2 | `app/lib/routes/trip_assistant_screen.dart` | **16** | 16 | 0 | `L77`: `isRo ? 'Bună' : 'Safe'` |
| 3 | `app/lib/util/route/trip_assistant_scorer.dart` | **16** | 16 | 0 | `L253`: `isRo ? '+$overMin min peste limită' : '+$overMin min over budget'` |
| 4 | `app/lib/util/navigation/trail_maneuver_synthesizer.dart` | **13** | 13 | 0 | `L214`: `isRo ? 'Pornește pe traseu spre $startCardinal' : ...` |
| 5 | `app/lib/util/navigation/off_trail_router.dart` | **11** | 11 | 0 | `L1474`: `isRo ? 'Îndreaptă-te spre $cardinal ($distText până la potecă)' : ...` |
| 6 | `app/lib/util/navigation/voice_cue_planner.dart` | **11** | 11 | 0 | `L131`: `isRo ? 'Atenție, ai ieșit de pe traseu.' : ...` |
| 7 | `app/lib/components/navigation/gps_diagnostics_sheet.dart` | **10** | 10 | 0 | `L111`: `isRo ? 'Înghețat (oldLocation)' : 'Stalled (oldLocation)'` |
| 8 | `app/lib/routes/settings_offline_regions_screen.dart` | **8** | 2 | 6 | `L1441`: `isRo ? 'Pachete pe Masive (32)' : ...`, `L745`: `'Region group placeholder'` |
| 9 | `app/lib/components/trail/surface_breakdown_bar.dart` | **7** | 7 | 0 | `L493`: `isRo ? 'Șosea' : 'Road'` |
| 10 | `app/lib/components/map/map_layers_sheet.dart` | **6** | 6 | 0 | `L319`: `isRo ? 'Bandă (creastă)' : 'Stripe (ridge)'` |
| 11 | `app/lib/components/trail/hike_recap_card.dart` | **6** | 0 | 6 | `L371`: `'Wanderer · Carpați'` |
| 12 | `app/lib/components/trail/highlight_category_ui.dart` | **5** | 5 | 0 | `L27`: `isRo ? 'Vârf' : 'Summit'` |
| 13 | `app/lib/routes/connected_devices_screen.dart` | **5** | 5 | 0 | `L371`: `isRo ? 'Conectat' : 'Connected'` |
| 14 | `app/lib/components/trail/missing_coverage_sheet.dart` | **4** | 0 | 4 | `L174`: `'Missing offline map coverage'` (English-only in Romanian app!) |
| 15 | `app/lib/components/trail/route_weather_strip.dart` | **4** | 4 | 0 | `L338`: `isRo ? 'Acum' : 'Now'` |

---

## 4. Problems Ranked by Severity (All 8 Categories)

### Critical

| # | Category | Finding & Evidence (`path:line`) | One-Line Fix Idea |
|---|---|---|---|
| C1 | **Accessibility — Contrast** | **`ColorScheme.onSecondary` is inverted** (`app/lib/theme/theme.dart:67`): Light mode puts `#FFFFFF` on `#E5E7EB` (**1.24:1**, invisible); Dark mode puts `#000000` on `#2D3241` (**1.64:1**, illegible). Also `AppColors.primaryDark` (`#3E435B`) on `backgroundDark` (`#12141C`) is **1.89:1** (`colors.dart:12,14`), making dark-mode active tab indicators (`community_screen.dart:189`), liked hearts (`bravo_pill.dart:174`), and active voice icons (`navigation_screen.dart:5367`) fail WCAG. | Replace `AppColors` + `OutdoorTokens` with one unified WCAG-verified token table using Cabinet HUB forest `#27685D` (light) / sage-mint (dark) and verified `onSecondary`. |
| C2 | **Accessibility — New Palette Contrast Traps** | Exact WCAG 2.1 math on the target Cabinet HUB palette reveals **3 failure traps** if used naively: (1) `#FFFFFF` on brand green `#4A9183` = **3.70:1** (fails AA normal text 4.5:1; `ink #1C302C` on `#4A9183` = **3.76:1**, also fails); (2) `#FFFFFF` on gold `#C9A96E` = **2.24:1** (fails all); (3) `#C9A96E` on cream `#F7FAF9` = **2.13:1** and `#A6874F` on `#FDF9F2` = **3.23:1** (fails normal text). See full matrix in §4.1. | Use **forest `#27685D` + white** (**6.51:1**, AA) or **gold `#C9A96E` + ink `#1C302C`** (**6.22:1**, AA) for CTAs; keep `#4A9183` for icons/borders/map/dark-mode only, and darken gold text token to `#7A5E2E` (>=4.5:1 on cream). |
| C3 | **Overlapping Floating Widgets (Map)** | In `app/lib/routes/map_screen.dart`, fixed pixel math causes **4 confirmed overlaps**: (a) Right column (`L1489-1553`) starts at `topInset + 126` and spans `218 px` (4 buttons: 44+10+44+10+44+10+56) + `Map3dHint` (`+40 px`, ending at `topInset + 384`), while `WandererMapCompass` (`L979`) is hardcoded at `topInset + 126 + 228 = topInset + 354` — **compass collides directly with `Map3dHint`**! (b) On a `667 pt` screen (`topInset=44`), `sheetMediumsize = 0.5` (`L195`) places the sheet top at `333 pt`, while SOS ends at `44 + 344 = 388 pt` — **SOS overlaps the trail sheet in medium snap AND floats on top of trail list rows in full snap** (painted after the sheet at `L1489`). (c) `MySosOverlay` (`topInset + 126`, `L1416`) extends ~130 px down, **covering `SatelliteZoomHint` (`topInset + 170`, `L1009`)**. (d) `WandererMapScalebar` (`L996`) uses static `top: 124` without `topInset`, colliding with the top search/group pill on devices with `topInset >= 48` (Dynamic Island / tall notch). | Replace hardcoded pixel `top:` stacks with a single `SafeArea` HUD layout column/row with dynamic sheet-fraction hiding (fade right rail out when sheet > 0.42) and put Compass inside the right rail column. |
| C4 | **Overlapping Floating Widgets (Navigation)** | In `app/lib/routes/navigation_screen.dart`, **3 confirmed overlaps**: (a) `VerticalExtentObserver` (`L5000-5127`) measures ONLY `NavBanner` + `NavHikersOnTrailPill`; the 5 additional top banners stacked right below it (`NavLiveSosOverlays`, `NavRidgeSunsetWarningPill`, `_buildGpsHealthBanners`, `_buildReturnToStartBanner`, `AirplaneBatteryTipBanner`, `L5128-5157`) are **unmeasured**, so `NavRightControls` (`top: clampedTop`, `L5340-5342`) **renders directly over those banners**. (b) `WandererMapScalebar` (`L4973`) is hardcoded to `top: 128`, getting buried whenever top banners exceed ~120 px. (c) `NavTerrainOverlays` (`bottomOffset: screenHeight * sheetMinSize + 14`, `L5164`) and `NavNearbyWazePromptOverlay` (`bottom: screenHeight * sheetMinSize + 10`, `L5182`) occupy the **exact same bottom slot**. | Wrap the entire top banner column (`L4996-5159`) in one `VerticalExtentObserver`, cap simultaneous top alerts to 1 priority slot, and give terrain legends a left slot distinct from Waze prompts. |
| C5 | **Clutter (>5 Floating Controls & >1 Primary Action)** | `map_screen.dart` puts **14+ controls** over the map (`search`, `filter`, `activeGroup`, `zoom +/-`, `layers`, `3D`, `locate`, `SOS`, `compass`, `scalebar`, `attribution`, `Map` pill, plus bottom sheet with 6 `ExploreQuickChips` + 5-tab bar with raised `+` FAB). `navigation_screen.dart` puts **18+ concurrent controls** on screen (top banner + 5 conditional pills/banners + 5 right buttons + 3 bottom bar buttons + expandable stats sheet with pause/elevation/layers/peak-finder/pin-highlight/screen-timeout). `sos_banner_and_dialog.dart` (`1,744` lines) is a full-screen multi-card form instead of a calm minimal SOS sheet. | Cut map HUD to <=4 floating controls (top search pill, single right vertical pill: layers/locate, collapsed bottom sheet); move SOS to a calm 2-row sheet (`Trimite locația` / `Sună 112 & Salvamont`). |

### High

| # | Category | Finding & Evidence (`path:line`) | One-Line Fix Idea |
|---|---|---|---|
| H1 | **Duplicated Actions Across Multiple Entry Points** | Core flows have 3–5 conflicting entry paths: **Group Live** is reachable from `+` menu (`plus_menu_sheet.dart:87`), `/trail/create` (`trail_source_select_screen.dart:89`), Map pill (`map_screen.dart:1347`), Trail Detail sticky bar (`trail_detail_screen.dart:357`), AND Nav bottom bar (`navigation_screen.dart:5304`); **Route Planner** from `+` menu (`plus_menu_sheet.dart:85`), `/trail/create` (`trail_source_select_screen.dart:81`), Map drop-pin (`map_screen.dart:1714`), AND Trail Create (`trail_create_screen.dart:354`); **SOS** from Map (`map_screen.dart:1740`), Trail Detail (`trail_detail_screen.dart:392`), AND Nav (`navigation_screen.dart:5406`); **Download Trail** from `TrailStickyCtaBar` (`trail_detail_screen.dart:315`), `TrailDropdown` (`trail_dropdown.dart:263`), AND `SaveTrailSheet` (`save_trail_sheet.dart:173`); **`TrailSourceSelectScreen`** (`trail_source_select_screen.dart:11`) duplicates `PlusMenuSheet` (`plus_menu_sheet.dart:11`) verbatim. | Assign one canonical home per capability (e.g., SOS only inside Active Nav + compact header shield on Map; Group only inside Active Nav & Trail Detail overflow; delete `TrailSourceSelectScreen` duplicate UI). |
| H2 | **Inconsistent Components** | **5 button systems** coexist: `WandererButton` (`35` refs, `r=8`), `FilledButton` (`116` refs, M3 pill/r=12/14), `ElevatedButton` (`8` refs, `r=4` from `theme.dart:107`), `OutlinedButton` (`65` refs, `r=4` in theme vs `r=12` inline), `TextButton` (`101` refs). **5 modal sheet corner radii** (`r=20` x16, `r=22` x1, `r=24` x9, `r=26` x2, M3 default x13) with `showDragHandle: true` on `12` sheets vs manual handles/none on `29`. **2 card wrappers:** `SoftCard` (`37` refs, `r=18`, `elevation: 0`) vs `Card` (`169` refs, M3 `r=12`, elevated). **Iconography split:** FontAwesome `FaIcon` mixed with Material `Icons.*` on the same screens (`trail_detail_screen.dart:310` vs `wanderer_layout.dart:387`). | Standardize on 1 button kit (round icon-only primaries + 1 pill primary CTA), 1 `AppSheet` wrapper (`r=24`, single drag handle), 1 `AppCard` (`r=18`), and 1 icon set. |
| H3 | **Jargon, Awkward Romanian & Brand Leaks** | Product still calls itself **`wanderer`** in user-visible Romanian UI: `app_ro.arb:59` (`"wanderer colectează..."`), `app_ro.arb:197` (`"wanderer"` tracking notification), `app_ro.arb:437`, `app_ro.arb:622` (`"administratorului instanței Wanderer"`), `app_ro.arb:1387` (`"Exclude Wanderer... să nu pierzi track-ul"`), `hike_recap_card.dart:371` (`'Wanderer · Carpați'`), `Info.plist:29` (`wanderer`), `home_screen.dart:115`. Engineering jargon exposed to hikers: `app_ro.arb:947` (`"DEM ~30 m (Mapterhorn/Copernicus)"`), `app_ro.arb:1202` (`"Rută DEM A* activă"`), `app_ro.arb:1540` (`"Relief DEM & pante"`), `app_ro.arb:1510` (`"Poze din teren (Trail View)"`), `app_ro.arb:1445` (`"Exportă card recap"`), `gps_diagnostics_sheet.dart:111` (`"Înghețat (oldLocation)"`), `missing_coverage_sheet.dart:174` (`"Missing offline map coverage"` — untranslated English!). See §4.2 table for full copy rewrites. | Replace every `wanderer` string with the Romanian brand name, eliminate `DEM A*`/`track-ul`/`Trail View`/`card recap`/`oldLocation`, and migrate all 195 hardcoded Dart strings to `app_ro.arb`. |
| H4 | **Accessibility — Missing Tooltips & Small Tap Targets** | **90 of 126 `IconButton`s (71%) have no `tooltip:`** (top offenders: `settings_offline_regions_screen.dart` 8, `trail_quick_filter_bar.dart` 7, `trail_detail_map_screen.dart` 5, `profile_screen.dart` 4, `trail_view_viewer_sheet.dart` 3). **139 small tap target sites** (`VisualDensity.compact`, `MaterialTapTargetSize.shrinkWrap`, or `<44 pt` boxes): e.g. `saved_screen.dart:127-130` (`SegmentedButton` with `compact` + `shrinkWrap` + `vertical: 8`, height ~34 px), `nav_stats_sheet.dart:453` (`height: 38` pin button), `trail_hero.dart:394` (`42x42` buttons), `community_screen.dart:177` (tab items ~38 px height), `post_card.dart:412` (`_ActionChipButton` `vertical: 7` -> ~32 px height), `bravo_pill.dart:167` (~32 px height), `sos_banner_and_dialog.dart:144` (`shrinkWrap` on SOS controls!). | Enforce `>= 48x48 dp` (`>= 44 pt` iOS) hit targets globally via theme `MaterialTapTargetSize.padded` and add a CI lint/test requiring `tooltip` or `Semantics(label:)` on every icon button. |
| H5 | **Missing States (Offline, Error, No-GPS, Permission)** | Audit of all 55 routes shows systematic gaps: `global_search_screen.dart:219-260` & `location_search_screen.dart:121-163` have **no offline state and no error state** (network failures silently show "no results" via `WandererNoResults`); `me_screen.dart:60-85` has **no loading or error state** (silently falls back to `_emptyJournalStats` showing `0` hikes while loading or failing!); `journal_screen.dart`, `profile_follow_screen.dart`, `profile_list_screen.dart`, `profile_trail_screen.dart`, `trail_create_screen.dart`, `multi_day_planner_screen.dart`, `trip_assistant_screen.dart`, and `route_planner_screen.dart` have **no error UI**; `map_screen.dart` has **no permission-denied guidance banner** when location permission is refused (`CenterOnLocationButton` handles taps only, leaving the map stuck on Romania default without explanation). | Add shared `AppAsyncView` enforcing explicit Loading (skeleton), Empty, Error+Retry, Offline, and No-GPS/No-Permission banners on every async/location screen. |
| H6 | **Motion & Reduced-Motion Neglect** | **0 `Hero` transitions** anywhere in `app/lib`. Tab switches use abrupt `NoTransitionPage` (`router_provider.dart:92`). Popping any map screen flashes a flat color fill (`platform_view_pop_guard.dart:19-22`). Of **23 `AnimationController`s** across `app/lib`, only **2** check `MediaQuery.disableAnimationsOf(context)` (`home_screen.dart:79`, `topography_background.dart:93`) and **1** checks `MediaQuery.accessibleNavigationOf(context)` (`hold_to_finish_button.dart:170`). | Introduce shared `AppMotion` helper that collapses durations to `Duration.zero` when `disableAnimationsOf(context)` is true, add subtle cross-fade tab transitions, and add `Hero` transitions on trail cards & photos. |

### Medium

| # | Category | Finding & Evidence (`path:line`) | One-Line Fix Idea |
|---|---|---|---|
| M1 | **Accessibility — Contrast (Secondary Surfaces & Borders)** | `WandererLayout` unselected tab labels (`wanderer_layout.dart:267`, `onSurface@50%` = `#808080` on `#FFFFFF` at `11.5 px`) measure **3.95:1** — fails WCAG AA 4.5:1. `AppColors.inputBorderLight` (`#D1D5DB`/white = **1.47:1**), `inputBorderDark` (`#323640`/`#12141C` = **1.52:1**), and `OutdoorTokens.light.hairlineBorder` (`#CBD5E1`/white = **1.48:1**) fail WCAG 2.1 SC 1.4.11 (3:1 non-text contrast for form inputs). `OffTrailSheet` safest badge (`off_trail_sheet.dart:472,479`, `#15803D` on `#16A34A@14%`) = **4.29:1** (fails AA normal text). | Raise unselected tab opacity to `>= 0.65` (or `#5F6F6B` on `#F7FAF9` = **5.03:1**), darken form input borders to `>= 3.0:1`, and fix badge tints. |
| M2 | **Accessibility — Text Scaling Breakage** | `nav_status_strip.dart:130-132` hard-clamps `textScaler` to `1.15x` (`clamp(maxScaleFactor: 1.15)`), violating accessibility scaling for low-vision hikers. `wanderer_layout.dart:299, 528` puts `11.5 px` text with `maxLines: 1` inside a fixed `64 px` bar; `map_screen.dart:1248` fixes search bar `height: 48`; `saved_screen.dart:132, 140` fixes 4 segments at `12.5 px` + `maxLines: 1` (clips Romanian `"Descărcate"` / `"Colecții"` at `1.3x+` font scale). | Remove the `1.15x` clamp, replace fixed `height:` on text containers with `ConstrainedBox(minHeight:)`, and use scrollable pills instead of a 4-column `SegmentedButton`. |
| M3 | **Settings & Wanderer Admin Bloat** | `settings_screen.dart:58-112` exposes 8 sub-screens including `Categories` (`605` lines) and `Subcategories` (`583` lines) — self-hosted Wanderer admin toggles irrelevant to a Romanian hiker. `settings_offline_regions_screen.dart` is `1,642` lines with `30+` interactive controls mixing regions, 32 massif packs, download profiles, and delta updates on one screen. | Hide category/subcategory visibility settings from normal hikers; simplify Offline Maps to a single clean "Masive / Regiuni" list with one download button per massif. |
| M4 | **Navigation Screen Monolith** | `app/lib/routes/navigation_screen.dart` is **6,103 lines** (`route_planner_screen.dart` `1,926` lines, `trail_create_screen.dart` `1,940` lines, `map_screen.dart` `1,869` lines), making layout/HUD changes brittle and encouraging duplicate inline styling. | Decompose `NavigationScreen` into dedicated HUD overlay layer, active-route controller, and sheet coordinator during redesign. |
| M5 | **Imperative vs Declarative Routing Mix** | 4 screens bypass `GoRouter` via raw `Navigator.of(context).push(MaterialPageRoute(...))`: `PhotoGalleryScreen` (4 call sites), `TrailAscentsScreen` (`trail_ascents_section.dart:246`), `TrailReviewsScreen` (`trail_reviews_section.dart:167`), and `SosTriggerDialog` (`sos_banner_and_dialog.dart:89`), causing inconsistent transitions and broken deep-linking. | Route all screens through `GoRouter` (or a unified modal sheet presenter for SOS). |

### Low

| # | Category | Finding & Evidence (`path:line`) | One-Line Fix Idea |
|---|---|---|---|
| L1 | **Branding & Platform Metadata** | `app/ios/Runner/Info.plist:29,54,121,123,125,138` mixes English `"Wanderer"` permission strings with Romanian (`L134, L136`). `app/lib/components/list/list_card.dart:105`, `photo_collage.dart:234`, `wanderer_no_results.dart:20`, `settings_about_screen.dart:134` hardcode `'wanderer logo'` semantics labels. | Unify all Info.plist usage descriptions in plain Romanian with the final Romanian app name. |
| L2 | **Dead/Confusing Copy Details** | `app_ro.arb:700` / `global_search_screen.dart:236` uses raw `Colors.grey.shade300/500`; `settings_offline_regions_screen.dart:745` ships `'Region group placeholder'` string in prod code. | Remove placeholder strings and use theme tokens. |

---

### 4.1 WCAG 2.1 Contrast Verification Tables (Exact Python Computation)

**A. Current Theme Failures:**

| Foreground / Background Pair (`path:line`) | Ratio | WCAG 2.1 Result |
|---|---:|---|
| `onSecondary` `#FFFFFF` / `secondaryLight` `#E5E7EB` (`theme.dart:65,67`) | **1.24:1** | **FAIL ALL** (inverted bug) |
| `onSecondary` `#000000` / `secondaryDark` `#2D3241` (`theme.dart:65,67`) | **1.64:1** | **FAIL ALL** (inverted bug) |
| `inputBorderLight` `#D1D5DB` / `#FFFFFF` (`colors.dart:9`) | **1.47:1** | **FAIL** non-text 3:1 |
| `hairlineBorder` `#CBD5E1` / `#FFFFFF` (`outdoor_tokens.dart:39`) | **1.48:1** | **FAIL** non-text 3:1 |
| `inputBorderDark` `#323640` / `#12141C` (`colors.dart:16`) | **1.52:1** | **FAIL** non-text 3:1 |
| `primaryDark` `#3E435B` / `backgroundDark` `#12141C` (`colors.dart:12,14`) | **1.89:1** | **FAIL ALL** |
| Unselected tab `#000000@50%` (`#808080`) / `#FFFFFF` (`wanderer_layout.dart:267`) | **3.95:1** | **FAIL** normal text 4.5:1 |
| `OffTrailSheet` safest badge `#15803D` / `#16A34A@14%` (`off_trail_sheet.dart:472,479`) | **4.29:1** | **FAIL** normal text 4.5:1 |
| `OutdoorTokens.light` `inkPrimary` `#0F172A` / `#FFFFFF` (`outdoor_tokens.dart:31`) | **17.85:1** | AAA (pass) |
| `OutdoorTokens.light` `actionPrimary` `#155E34` / `#FFFFFF` (`outdoor_tokens.dart:33`) | **7.83:1** | AAA (pass) |

**B. Target Cabinet HUB Palette Audit (Owner Goal 5):**

| Foreground / Background Pair | Ratio | WCAG 2.1 Result | Design Rule |
|---|---:|---|---|
| Ink `#1C302C` / Cream `#F7FAF9` | **13.26:1** | **AAA** | Primary body & headlines on light canvas |
| Ink `#1C302C` / Sage `#E7F0ED` | **11.99:1** | **AAA** | Card/chip/pill text on sage |
| Ink `#1C302C` / Gold Light `#FDF9F2` | **13.26:1** | **AAA** | Highlighted/warning callout text |
| Muted `#5F6F6B` / Cream `#F7FAF9` | **5.03:1** | **AA** | Secondary labels/subtitles on cream |
| Muted `#5F6F6B` / Sage `#E7F0ED` | **4.55:1** | **AA** (tight) | OK for normal text; avoid below 13 pt |
| White `#FFFFFF` / Forest `#27685D` | **6.51:1** | **AA** | **Primary green CTA buttons** |
| Cream `#F7FAF9` / Forest `#27685D` | **6.20:1** | **AA** | Forest text on cream OR cream on forest |
| Forest `#27685D` / Sage `#E7F0ED` | **5.61:1** | **AA** | Active tab / link text on sage |
| Ink `#1C302C` / Gold `#C9A96E` | **6.22:1** | **AA** | **If using a gold CTA, text MUST be `#1C302C`** |
| White `#FFFFFF` / Brand Green `#4A9183` | **3.70:1** | **AA-Large ONLY** | **NEVER small white text on `#4A9183`** (icons/large bold >=18pt only) |
| Ink `#1C302C` / Brand Green `#4A9183` | **3.76:1** | **AA-Large ONLY** | **NEVER small ink text on `#4A9183`** |
| Brand Green `#4A9183` / Cream `#F7FAF9` | **3.53:1** | **AA-Large ONLY** | OK for UI icons/borders/map lines (>=3:1), NOT body text |
| Gold Dark `#A6874F` / Cream `#F7FAF9` or `#FDF9F2` | **3.23:1** | **AA-Large ONLY** | OK for icons/badges/borders, NOT body text |
| White `#FFFFFF` / Gold Dark `#A6874F` | **3.39:1** | **AA-Large ONLY** | **Avoid** for button labels |
| Gold `#C9A96E` / Forest `#27685D` | **2.91:1** | **FAIL ALL** | **Avoid** gold text/icons directly on forest |
| White `#FFFFFF` / Gold `#C9A96E` | **2.24:1** | **FAIL ALL** | **Forbidden** |
| Gold `#C9A96E` / Cream `#F7FAF9` | **2.13:1** | **FAIL ALL** | Decorative border/dot only, never text |
| Dark mode ref: `#ECF3F1` / `#101B19` | **15.64:1** | **AAA** | Proposed deep-pine dark canvas |
| Dark mode ref: Gold `#C9A96E` / `#101B19` | **7.87:1** | **AAA** | Gold shines as dark-mode accent |
| Dark mode ref: Brand Green `#4A9183` / `#101B19` | **4.75:1** | **AA** | `#4A9183` passes AA on dark pine canvas (4.29:1 on `#162522` -> lighten to `#5DB3A2` for cards) |

### 4.2 Romanian Copy Audit (Current vs Plain Mountain Romanian)

| Location (`path:line`) | Current Text | Problem | Plain Romanian Replacement |
|---|---|---|---|
| `app/lib/i18n/app_ro.arb:197` | `"wanderer"` | Upstream English brand in OS notification | `"Trasee"` (or final Romanian brand name) |
| `app/lib/i18n/app_ro.arb:59` | `"wanderer colectează date despre locație în fundal astfel încât traseul tău să continue să fie înregistrat..."` | Robotic legal-ese + wrong brand | `"Ca să-ți înregistrăm drumul și când închizi ecranul, avem nevoie de locație mereu."` |
| `app/lib/i18n/app_ro.arb:622` | `"Solicită administratorului instanței Wanderer să configureze regiuni descărcabile."` | Self-hosted sysadmin jargon | `"Nu avem încă hărți de descărcat aici. Încearcă din nou mai târziu."` |
| `app/lib/i18n/app_ro.arb:1387` | `"Exclude Wanderer din optimizarea bateriei ca să nu pierzi track-ul în buzunar."` | Brand leak + anglicism `track-ul` | `"Lasă aplicația să meargă în fundal, ca să nu pierzi traseul când telefonul e în buzunar."` |
| `app/lib/i18n/app_ro.arb:1202` | `"Rută DEM A* activă pe hartă ({count} salvatori)"` | Algorithm/GIS jargon (`DEM A*`) during an emergency! | `"Drum pe poteci calculat pe hartă ({count} persoane vin)"` |
| `app/lib/i18n/app_ro.arb:947` | `"DEM ~30 m (Mapterhorn/Copernicus). Micro-relieful abrupt (<30 m)..."` | GIS jargon | `"Pantele sunt orientative. În teren pot fi porțiuni mai abrupte."` |
| `app/lib/i18n/app_ro.arb:1540` | `"Relief DEM & pante (~18 MB/regiune)"` | Jargon `DEM` | `"Relief și înclinație pante (~18 MB/zonă)"` |
| `app/lib/i18n/app_ro.arb:1510` | `"Poze din teren (Trail View)"` | Unnecessary English parenthetical | `"Poze de pe traseu"` |
| `app/lib/i18n/app_ro.arb:1445` | `"Exportă card recap"` | Anglicism `card recap` | `"Trimite rezumatul turei"` |
| `app/lib/i18n/app_ro.arb:1338-1341` | `"Altă potecă spre {destination}"` / `"Schimbă ruta"` | Stiff `"rută"` vs natural `"traseu"` | `"Schimbi traseul?"` / `"Da, merg pe aici"` / `"Rămân pe al meu"` |
| `app/lib/i18n/app_ro.arb:322` | `"Cineva a adăugat o însemnare de vârf la traseul tău"` | Clunky calque of "summit log" | `"{user} a făcut traseul tău"` |
| `app/lib/components/navigation/gps_diagnostics_sheet.dart:111` | `'Înghețat (oldLocation)'` | Internal code identifier in UI | `"GPS blocat — încercăm să-l repornim"` |
| `app/lib/components/trail/missing_coverage_sheet.dart:174` | `'Missing offline map coverage'` | Untranslated English in Romanian app | `"Lipsește harta fără net pentru zona asta"` |
| `app/lib/components/trail/hike_recap_card.dart:371` | `'Wanderer · Carpați'` | Wrong brand | Final Romanian app name + massif |

---

## 5. Deep-Dive per Owner Goal (Goals 2–4)

### 5.1 Goal 2 — Navigation Alternatives (`+N min`) & Confirm Reroute (`"Schimbi traseul?"`)

**What exists today (verified in code):**
- **Routing engine:** Self-hosted **Valhalla** proxied via `POST /api/v1/valhalla/route` (`web/src/routes/api/v1/valhalla/route/+server.ts:35-54`) and `OffTrailRouter.computeValhallaRouteToPoint` / `computeValhallaAccessRoute` (`app/lib/util/navigation/off_trail_router.dart:69-84`, called in `nav_track_progress_controller.dart:1391, 1832`), plus offline **DEM A*** in a worker isolate (`nav_terrain_worker_isolate.dart`) that already queries nearby rendered OSM paths (`pathLayerIds = ['roads_other', 'roads_tunnels_other', 'roads_bridges_other', 'roads_minor']`) via `nav_map_sources_controller.dart:681-814` (`collectPathsAround`).
- **Off-trail & route-switch detection:** `AlternateRouteDetector` (`app/lib/util/navigation/alternate_route_detector.dart:38-230`) already monitors steady movement toward the trail's end when `offTrailConfirmed == true` and `crossTrackM >= 120 m` (`L42`), taking `3` samples every `250 m` or `60 s` (`L43-45`). When triggered, `NavTrackProgressController._fetchAlternate` (`nav_track_progress_controller.dart:1368-1443`) queries Valhalla to the destination and calls `evaluateCandidate` (`alternate_route_detector.dart:125-156`), which enforces DF-3 (`candidate <= remaining + max(25%, 1000m)`) and computes **`RouteSwitchOffer.extraMin`** using `EtaCalculator` (`L143-155`).
- **UI & persistence:** `RouteSwitchBanner` (`app/lib/components/navigation/route_switch_banner.dart:10-50`) shows `"Altă potecă spre {destination}"`, `"+N min"`, `"Schimbă ruta"` / `"Rămân pe traseu"`, and `RouteSwitchOfflineBanner` (`L53-85`) handles offline. Accepting calls `replaceActiveRoute(..., reason: RouteReplaceReason.alternatePath)` (`nav_track_progress_controller.dart:717-767, 1446-1456`), persisting the switched track to `active_route_override.json` (`ActiveRouteOverrideStore`, `nav_session_persistence.dart:671-734`). Separate manual trail switching lives in `trail_switch_route.dart:269-339` (`planTrailSwitch`, which already has `"Schimbi traseul?"` at `app_ro.arb:1372`).

**Exact gaps vs Owner Goal 2:**
1. **No proactive `+N min` pills on adjacent / fork paths during on-trail navigation.** Today `AlternateRouteDetector` is strictly *reactive* — it never runs until the hiker is already `>= 120 m` off-trail for ~3 samples (~3 min / 750 m, `alternate_route_detector.dart:42-45`). There are zero alternate routes fetched or drawn ahead of trail junctions.
2. **Candidate route is NEVER drawn on the map before acceptance.** Searching all `routeSwitchOffer` references confirms `offer.route` is only passed to `RouteSwitchBanner` (`navigation_screen.dart:5012-5028`) and `OffTrailSheet` (`L1865`). `NavMapSourcesController` (`nav_map_sources_controller.dart`) has layers for `active-route-override`, `breadcrumb-route`, and `off-trail-return`, but **no alternate-route preview layer and no `+N min` map-anchored pills**.
3. **Alarming modal interrupts before route switch.** When the hiker steps onto a parallel path, `navigation_screen.dart:1801-1802` immediately pops the alarming red `OffTrailSheet` modal (`off_trail_sheet.dart:240-287`) before `AlternateRouteDetector` can even gather 3 samples.
4. **Accepting an alternate route drops turn-by-turn guidance.** `navigation_screen.dart:211, 5063-5073` deliberately hides maneuver steps after `RouteReplaceReason.alternatePath` instead of synthesizing steps with `TrailManeuverSynthesizer.fromNavPoints` (which `trail_switch_route.dart:379` already does!).
5. **Offline reroute cannot propose a path.** Offline mode only asks `"Oprim alertele?"` (`route_switch_banner.dart:74`), even though `nav_map_sources_controller.dart:696-726` already caches local OSM footpaths around the user.

**Implementation approach & exact files to change:**
1. **Proactive fork alternatives (`+N min` pills on map):** When online (or on start + every 1 km / near upcoming junctions), query `/api/v1/valhalla/route` with `"alternates": 2` (Valhalla natively supports `alternates`!) from current position to destination (or next major waypoint). Filter candidates via `AlternateRouteDetector.isWithinDf3`, compute `extraMin` via `EtaCalculator`, render alternative polylines in muted sage/slate casing below the active forest-green route, and place interactive MapLibre `WidgetLayer` / symbol pills (`"+6 min"` / `"-4 min"`) at the point of maximum separation from the active line. Tapping a pill shows a calm glass top prompt `"Schimbi traseul?"` (`+6 min`, `"Da"` / `"Nu"`).
2. **Faster, calm off-path switch detection:** Lower `AlternateRouteDetector.minCrossTrackM` (`alternate_route_detector.dart:42`) to `40–50 m` when the hiker's position snaps within `20 m` of a known path from `collectPathsAround` (`nav_map_sources_controller.dart:696`) or a pre-fetched alternate line, reducing detection from ~3 min to ~20–30 s (`2` fixes). Replace auto-opening red `OffTrailSheet` with a non-blocking glass top card `"Schimbi traseul?"` (gold warning accent, never red alarm) when on another path, keeping the off-trail warning sheet only when genuinely off *all* paths.
3. **Preserve turn-by-turn steps on switch:** Run `TrailManeuverSynthesizer.fromNavPoints` on accepted `alternatePath` routes just like `trail_switch_route.dart:378-383`.
4. **Files to change:**
   - `app/lib/util/navigation/alternate_route_detector.dart` (faster path-snapped detection + multi-alternate support)
   - `app/lib/util/navigation/off_trail_router.dart` (request Valhalla `alternates: 2` + parse `trip` + `alternates[]`)
   - `app/lib/services/navigation/nav_track_progress_controller.dart` (hold `ValueNotifier<List<RouteSwitchOffer>>`, refresh near forks, synthesize maneuvers on `acceptRouteSwitch`)
   - `app/lib/services/navigation/nav_map_sources_controller.dart` (add `alt-routes-source` / `alt-routes-line` layers + label anchor coordinates)
   - `app/lib/components/navigation/route_switch_banner.dart` & `off_trail_sheet.dart` (glass `"Schimbi traseul?"` card + remove blocking modal auto-pop when on a mapped path)
   - `app/lib/routes/navigation_screen.dart` (render `+N min` tappable pills over MapLibre + wire tap -> confirm prompt)
   - `app/lib/i18n/app_ro.arb` (align copy to `"Schimbi traseul?"`, `"+{min} min"`, `"Da, schimbă"`, `"Rămân pe al meu"`).

---

### 5.2 Goal 3 — Community as Vertical Full-Screen Swipe Feed (Reels/TikTok)

**What exists today (verified in code):**
- **UI:** `CommunityScreen` (`app/lib/routes/community_screen.dart:22-461`) is a scrolling card list (`ListView.separated`, `L343`) with 3 top tabs (`Prieteni`, `Lângă mine`, `Toată țara`) and a notification bell. Each `PostCard` (`app/lib/components/community/post_card.dart:28-431`) renders an author header, a fixed `230 px` horizontal photo `PageView` (`L203-220`) with a miniature `TrackInset` corner overlay (`L247`), 3 stats (`Distanță / Urcare / Timp`), up to 4 lines of caption (`L288-295`), and 3 chips (`BravoPill`, `Comentarii`, `Vreau și eu`).
- **Data fetching (`community_feed_providers.dart:249-382`):**
  - `Prieteni` calls `GET /api/v1/feed` (`web/src/routes/api/v1/feed/+server.ts:46-53`, backed by PocketBase hook `db/hooks/feed.go:11-127`), which returns follower-scoped `feed` rows (`type` = `trail` | `summit_log` | `list`) expanded via `expand.item`.
  - `Lângă mine` & `Toată țara` bypass `/api/v1/feed` and call `POST /search/trails` (Meilisearch, `community_feed_providers.dart:300-342`).
- **Walked GPS track storage (CRITICAL CHECK):**
  - **Free recorded hikes shared publicly** (`app/lib/provider/trail/tour_publish_provider.dart:378-388`): saved into PocketBase `trails` collection with the walked `gpx` file, EXIF-stripped `photos`, `description`, `completed: true`, and server-precomputed `polyline` (`db/hooks/trails.go:21-51`), then inserted into `feed` (`db/hooks/trails.go:94`).
  - **Navigated existing trails shared publicly** (`tour_publish_provider.dart:299-348`): saved into PocketBase `summit_logs` collection with the hiker's **actual walked `gpx` file** (`L341`), EXIF-stripped `photos` (`L344`), and optional review tip in `comments` (`L355-364`), then inserted into `feed` (`db/hooks/summit_logs.go:59`).

**Exact gaps vs Owner Goal 3:**
1. **`summit_logs` stores the walked `gpx` file (`db/migrations/1742167087_collections_snapshot.go`), NOT a precomputed `polyline`, and `CommunityPost` ignores it!** `db/hooks/summit_logs.go:15-66` never computes a `polyline` from `summit_logs.gpx`; `CommunityPost.fromFeedRow` (`community_post.dart:274`) substitutes `expandedTrail?['polyline']` (the catalog trail, NOT the hiker's walked track!).
2. **`summit_logs` cannot be liked (no Heart/Bravo).** `CommunityPost.fromFeedRow` hardcodes `likeCount: 0, likedByMe: false` (`community_post.dart:286-287`), `PostCard` hides `BravoPill` for `summitLog` (`post_card.dart:306`), and `/api/v1/trail-like` only accepts a `trail` ID (`bravo_pill.dart:119-126`).
3. **Meilisearch feed (`Lângă mine` / `Toată țara`) loses photos & summit logs.** `CommunityPost.fromSearchHit` (`community_post.dart:366`) has `photos: const []` (only single `thumbnail`), omits `summit_logs` completely, and returns photo-less trails (useless in a full-screen photo Reels feed).
4. **No one-photo-per-page vertical feed or inline `"Vezi traseul"` track viewer.** Today a multi-photo hike is a horizontal carousel inside a `230 px` card; tapping opens the full `TrailDetailScreen` instead of a clean `"Vezi traseul"` track preview sheet/map showing the walked GPS track.
5. **Caption split on `TourDoneScreen`:** When sharing a navigated hike, the hiker's note (`r.tip`) is posted to `comments`, leaving `summit_logs.text` empty (`tour_publish_provider.dart:332-364`).

**Implementation approach & exact files to change:**
1. **Backend (`db/` + `web/src/routes/api/v1/`):**
   - Add a `polyline` text field to `summit_logs` (new PocketBase migration) and populate it from `summit_logs.gpx` in `db/hooks/summit_logs.go` using the same polyline helper `db/hooks/trails.go:21-51` uses; backfill existing `summit_logs`.
   - Write the hiker's optional caption to `summit_logs.text` in `tour_publish_provider.dart:332` (in addition to or instead of `comments`).
   - Add a photo-feed endpoint (e.g., `GET /api/v1/community/reels?scope=friends|nearby|all&page=...`) returning **one item per photo-bearing hike** (merging public completed `trails` with `photos != []` and public `summit_logs` with `photos != []`, excluding `list` items and photo-less trails), returning: `postId`, `kind`, `trailId`, `photos[]`, `walkedPolyline` (preferring `summit_log.polyline`, falling back to `trail.polyline`), `caption`, `author`, `distanceM`, `gainM`, `durationS`, `likeCount`, `likedByMe`. Support likes on `summit_logs` (or route likes through `trail_id` when `summit_log` links to a trail + add `summit_log_likes` for standalone attribution).
2. **Mobile (`app/lib/`):**
   - Replace `ListView.separated` in `app/lib/routes/community_screen.dart` with a full-bleed `PageView.builder(scrollDirection: Axis.vertical)` (each swipe = 1 photo, or 1 hike with horizontal swipe if multi-photo, with `precacheImage` for `index + 1` and `index + 2`).
   - Overlay ONLY 3 elements over a warm dark bottom scrim (`#101B19`): (a) **Heart icon + count** (right thumb rail, double-tap heart burst), (b) **`"Vezi traseul"`** round/glass pill opening a lightweight bottom sheet/map rendering `walkedPolyline` + 1 primary `"Deschide traseul"` / `"Pornește"` action, (c) **Author + optional caption** at bottom-left (hidden cleanly if no caption written).
   - Keep a minimal translucent floating top switcher (`Prieteni` · `Lângă mine` · `Toată țara`) + notification bell.
   - Files: `db/migrations/*_summit_log_polyline.go`, `db/hooks/summit_logs.go`, `web/src/routes/api/v1/feed/+server.ts` (or new `community/reels`), `app/lib/provider/trail/tour_publish_provider.dart`, `app/lib/models/community_post.dart`, `app/lib/provider/community/community_feed_providers.dart`, `app/lib/routes/community_screen.dart`, `app/lib/components/community/post_card.dart` (replace with `reel_page.dart` + `reel_track_sheet.dart`), `app/lib/components/community/bravo_pill.dart`.

---

### 5.3 Goal 4 — Animations & Liquid Glass (iOS 26 Style + Android Equivalent)

**What exists today (verified in code):**
- **`BackdropFilter` / `ImageFilter.blur`:** **0 occurrences** across the entire `app/lib/` codebase.
- **`Hero`:** **0 occurrences** across `app/lib/`.
- **Motion primitives:** `23` `AnimationController`s, `5` `AnimatedScale`, `3` `AnimatedSwitcher`, `2` `ScaleTransition`, `1` `AnimatedContainer`, `1` `NoTransitionPage` (tabs, `router_provider.dart:92`). Only **2** files honor `MediaQuery.disableAnimationsOf(context)` (`home_screen.dart:79`, `topography_background.dart:93`).
- **Rendering engine configuration:**
  - **iOS (`app/ios/Runner/Info.plist:82-85`):** `FLTEnableImpeller = true`, `FLTEnableFlutterGPU = true`, `CADisableMinimumFrameDurationOnPhone = true` (120 Hz ProMotion enabled).
  - **Android (`app/android/app/build.gradle.kts:25,42`, `AndroidManifest.xml:51`):** `minSdk = 26`, `compileSdk = 37`, `hardwareAccelerated = true`.
  - **CRITICAL MAPLIBRE PLATFORM-VIEW FINDING:** Every full-screen `MapLibreMap` runs in **Hybrid Composition with a native `SurfaceView`** (`androidMode: ml.AndroidPlatformViewMode.hc`, `androidTextureMode: false`): `app/lib/components/base/trail_collection_map.dart:234-236`, `app/lib/components/base/trail_map.dart:251-253`, `app/lib/routes/navigation_screen.dart:4899-4900`, `app/lib/routes/route_planner_screen.dart:804`, `app/lib/routes/activity_heatmap_screen.dart:299`. As documented in `app/lib/components/base/platform_view_pop_guard.dart:5-12`, switching to texture mode (`tlhc_hc`) previously triggered a **GPU→CPU→GPU copy costing 76% of a CPU core**, and `SurfaceView` under `hc` is composited *outside* Flutter's scene graph (it cannot even be captured by `RepaintBoundary`, `L19-21`).

**Performance & Platform Analysis (Glass over MapLibre):**
1. **Why naive `BackdropFilter` breaks over MapLibre on Android:** Because `androidMode: hc` punches a transparent hole through Flutter's surface to reveal the native Android `SurfaceView`, a Flutter `BackdropFilter` stacked over `MapLibreMap` **only samples Flutter's own transparent buffer — it CANNOT blur the live map tiles underneath** (it renders as a muddy solid/alpha tint while still paying an offscreen `SaveLayer` pass!). Switching MapLibre back to `androidTextureMode: true` (`tlhc`) to make `BackdropFilter` sample map pixels would re-introduce the **76%-core copy regression** (`platform_view_pop_guard.dart:8`) PLUS per-frame multi-pass Gaussian blur rasterization on Mali-G52 / Adreno 610 GPUs, pushing raster times well above `16.6 ms` (30–40 fps stutter + heavy battery drain on mountain hikes).
2. **iOS (Impeller + Metal):** Impeller executes `BackdropFilter` natively on Metal with low overhead for small clipped pills (`ClipRRect` + `BackdropFilter(sigmaX: 18, sigmaY: 18)`), and when building against iOS 26 SDK can optionally adopt `UIGlassEffect` / `LiquidGlass` for the floating tab capsule. Still, real-time blur over a moving 60/120fps map must be strictly limited to **at most 3 small bounded glass pills** (floating tab bar, top search pill, right control pill) — never full-width sheets or every list card.
3. **Recommended Tiered Glass Architecture (`AppGlassSurface` widget):**
   - **Tier 1 (iOS over MapLibre & Flutter):** Real `BackdropFilter(sigmaX: 16..20)` + warm cream tint (`#F7FAF9` @ 72% light / `#101B19` @ 72% dark) + `0.75 px` specular top-edge border (`Colors.white@55%` light / `Colors.white@14%` dark) + soft ambient shadow.
   - **Tier 2 (Android over pure Flutter — Reels feed overlays, sheets, dialogs, non-map tabs):** Real `BackdropFilter(sigmaX: 12)` on API 31+ (`Android 12+`) gated by GPU tier, because Flutter blurs its own texture cheaply without PlatformView readback.
   - **Tier 3 (Android over MapLibre `SurfaceView`, AND fallback for `SunMode` / `disableAnimations` / `highContrast` / Battery Saver / API 26–30):** Keep `androidMode: hc` untouched! Render **frosted-look translucent Material-Glass**: high-opacity tinted cream (`#F7FAF9` @ 90% light / `#162522` @ 90% dark) with subtle vertical sheen gradient (top `+6%` light rim), `1 px` warm border (`#D4E2DD`), and soft multi-layer elevation shadow. Visually cohesive with iOS Liquid Glass at **0 extra GPU blur cost** and **0 PlatformView regressions**.
4. **Motion architecture:** Create `app/lib/theme/motion_tokens.dart` (`fast: 150ms`, `standard: 260ms`, `emphasized: 380ms`, spring curves, global `disableAnimationsOf(context)` short-circuit). Add: (a) smooth spring-damped sheet snaps, (b) `Hero` on trail photo cards -> `TrailDetailScreen` hero, (c) gentle 180ms fade-through between tabs (keeping MapLibre alive via `StatefulShellRoute.indexedStack` so switching tabs doesn't destroy/recreate the `SurfaceView`!), (d) double-tap gold heart scale spring on Reels.

**Concrete Motorola-Class Performance Measurement Plan (before shipping Glass):**
- **Target hardware:** Mid/low-tier Android (Motorola Moto G-series, Snapdragon 680 / Helio G85 / Mali-G52, 4 GB RAM, Android 12–14) + baseline iPhone (iPhone 12/13).
- **Build mode:** `flutter run --profile --trace-skia` (or Impeller trace) connected to Flutter DevTools Performance timeline + Android `adb shell dumpsys gfxinfo <pkg> framestats`.
- **4 test scenarios (60 s each):** (1) Continuous map pan + pinch zoom on `/map` with floating tab bar + search pill + right control pill; (2) Active navigation at 1 Hz GPS + 30 Hz compass rotation + bottom sheet drag; (3) Community Reels rapid vertical swipe (20 photos); (4) 10-minute outdoor power/thermal soak (`dumpsys battery` + `top` CPU%).
- **Pass/fail gates:** Frame build time **p95 <= 8 ms**, raster time **p95 <= 14 ms** (budget `16.6 ms` for 60 fps), janky frames (`>16.6 ms`) **< 2%**, zero `PlatformView` texture-copy CPU spike (`CPU < 25%` idle pan), memory delta **< +25 MB** vs baseline. If Tier 2 fails p95 on Motorola, drop Android to Tier 3 globally.

---

## 6. Map Style Today & Path to Shared Cabinet HUB Identity

### 6.1 Current Architecture

- **Style loading (`app/lib/provider/map_style_json_provider.dart:90-158`):** Loads two bundled **267 KB** MapLibre v8 JSON assets: `app/assets/map/wanderer_light.json` (`266,389 B`) and `app/assets/map/wanderer_dark.json` (`268,727 B`). Substitutes `__TILE_URL__`, `__GLYPH_URL__`, and `__SPRITE_URL__` (`/light` or `/dark`) from `/api/v1/map/style-sources` (`web/src/routes/api/v1/map/style-sources/+server.ts:43-64`, cached locally for offline via `map_style_sources_provider.dart` and rewritten to `127.0.0.1` by `TileProxyServer`, `app/lib/util/region/proxy_style_rewriter.dart`).
- **Sources & Layers (both assets):** **2 sources** (`protomaps` vector tiles v4 + `hillshadeSource` raster-DEM from `https://tiles.mapterhorn.com/tilejson.json`) and **72 layers** (`1` background, `15` fill, `41` line, `1` hillshade, `14` symbol).
- **Base & overlay switching (`app/lib/util/map/raster_layer_composer.dart:58-255` + `overlay_style_diff.dart:113-299`):**
  - **4 base maps** (`map_layers_sheet.dart:47-52`): Vector (`default`), Esri World Imagery (`esri_satellite`), Sentinel-2 Cloudless (`sentinel2_cloudless`), OpenTopoMap (`opentopomap`), plus optional `ancpi_ortho`.
  - **5 raster overlays** (capped at `3` simultaneous, `raster_layer_composer.dart:6`): NASA GIBS Snow Cover, NASA GIBS Daily Satellite, RainViewer Radar, GFW Forest Disturbance, Waymarked Trails Hiking. Plus 2 DEM terrain overlays in Navigation (Avalanche Slope + Solar Shadows) and optional 3D terrain (`terrain_3d.dart`).
- **Current Map Palette (mismatch with Cabinet HUB):**
  - `wanderer_light.json`: cold grey background `#F1F3F0`, earth `#F4F6F2`, cold blue water `#9EC1E8`, yellow highways `#F8D882`, navy labels `#242734`.
  - `wanderer_dark.json`: cold slate-black `#14161B` / `#1A1D22`, slate roads `#4C5167`–`#6D7391`, lavender-grey labels `#B6BDE0` (cold navy theme, not warm pine).
- **Web vs Mobile Divergence (CRITICAL):** Mobile uses **Protomaps v4** (`app/assets/map/wanderer_{light,dark}.json`), whereas Web uses **OpenFreeMap** (`/styles/ofm.json`, `web/src/lib/vendor/maplibre-layer-manager/layers.ts:52-53`) + raster OpenTopoMap/OpenHikingMap/CyclOSM! They do not even share a vector tile schema today.

### 6.2 Hardcoded Overlay Colors Drawn in Dart / MapLibre

| File (`path:line`) | Drawn Element | Hardcoded Colors Today | Target Cabinet HUB Mapping |
|---|---|---|---|
| `app/lib/components/map/trail_layer.dart:13,124,332,336` | Active/selected trail line, casing, start/end | `#3549BB` (cobalt blue), `#FFFFFF`, `Colors.greenAccent`, `Colors.redAccent` | Forest `#27685D` (active), Cream `#F7FAF9` casing, Brand Green `#4A9183` start, Gold `#C9A96E` end |
| `app/lib/components/map/route_segment_layer.dart:100,119,158,178,198` | Planner route segments (routed, off-grid, caution) | `#3549BB`, `#FFFFFF`, `#EF5350`, `#D97706`, `#000000` | `#27685D` routed, `#C9A96E` / `#A6874F` dashed off-grid |
| `app/lib/components/map/cluster_layer.dart:47,56,85` | Trail cluster circles & count text | `#242734` (navy), `#FFF` | Forest `#27685D` fill, `#F7FAF9` text + subtle `#C9A96E` ring on high count |
| `app/lib/components/map/route_anchor_layer.dart:230-231` | Planner anchor dots | `#3E435B`, `#242734` | `#27685D` / `#1C302C` |
| `app/lib/components/map/location_marker_layer.dart:12` | User blue dot & heading cone | `#4285F4` | Keep recognizable blue or deep teal `#1E7F74` with crisp white halo |
| `app/lib/components/map/trail_endpoint_markers.dart:11-12` | Start / Finish pins | `#16A34A`, `#242734` | `#27685D` start, `#1C302C` / `#C9A96E` finish |
| `app/lib/components/map/rail_station_layer.dart:10,25,116,226` | CFR train station markers | `#2A56F1`, `#1F2330`, `#E6242734` | Semantic transit teal/slate token |
| `app/lib/components/map/salvamont_map_layer.dart:79,82,98` | Salvamont bases & refuges | `#334155`, `#C8261B` | Keep `#C8261B` semantic emergency red (safety-critical) |
| `app/lib/components/map/trail_view_layer.dart:37-38,277` | Trail View photo dots | `#16A34A`, `#0EA5E9`, `#FFFFFF` | Brand Green `#4A9183` / Gold `#C9A96E` |
| `app/lib/services/navigation/nav_map_sources_controller.dart:192,202,212,440,477,514,561,602` | Nav active route, breadcrumb, off-trail return (3 modes), rescue route | `#3549BB` route, `#DC2626` breadcrumb/rescue, `#16A34A` / `#EA580C` / `#2563EB` return candidates, `#B45309` off-trail | `#27685D` active route, `#C9A96E` walked breadcrumb, `#4A9183` muted alternates, `#A6874F` off-trail return, keep `#DC2626` SOS rescue only |
| `app/lib/components/navigation/nav_map_marker_layers.dart:202-203` | Live SOS & hazard markers | `#DC2626`, `#F59E0B` | Semantic danger/warning tokens |

### 6.3 What Must Change for Unified Map Identity

1. **Single source of truth for map style JSON:** Create a shared style generator/package (e.g., `shared/map-style/trasee_light.json` & `trasee_dark.json` targeting **Protomaps v4** for BOTH `app/` and `web/` — replacing web's `/styles/ofm.json` — since `/api/v1/map/style-sources` already serves Protomaps tiles + glyphs + sprites!).
2. **Cabinet HUB Cartographic Palette:**
   - **Light:** Earth/canvas `#F4F7F5` (warm cream-sage), forests/parks `#DCE9E2` / `#CDE0D6`, alpine barren `#ECE7DC`, water `#A8C9CE` (muted teal-slate, not electric blue), contour/hillshade warm olive-sepia `#5F6F6B` @ 18%, footpaths high-contrast `#7A5E2E` dashed + marked trails crisp, roads subtle warm stone `#E5E3DC`, place/peak labels `#1C302C` with `#F7FAF9` halo.
   - **Dark:** Deep pine earth `#101B19`, forests `#152823`, water `#193238`, footpaths `#C9A96E` (warm gold!), roads `#243834`, labels `#E7F0ED` with `#101B19` halo.
3. **Centralize Dart overlay colors** in a `MapOverlayTokens` `ThemeExtension` so zero hex strings live in `*_layer.dart` or `nav_map_sources_controller.dart`.

---

## 7. Proposed Information Architecture (2 Alternatives)

Current navigation has **4 tabs + raised center `+` button + 55 screens + 74 sheets/dialogs** (plus hidden duplicate `/trail/create`), forcing hikers to guess whether Offline Maps live under `Salvate` or `Eu -> Setări -> Hărți offline`, whether Recording lives under `+` or `Hartă`, and burying `Găsește-mi traseul` inside a tiny chip.

### Option A: 3-Tab Ultra-Minimal (`Hartă` · `Comunitate` · `Eu`) — No Center `+` Bump

| Tab | Icon + Label | What Lives Inside | Single Primary Action per Screen |
|---|---|---|---|
| **1. Hartă** | Map icon · `Hartă` | Full-bleed MapLibre explorer; top floating glass search pill (with filter icon inside); 1 horizontal chip row (`Ușoare · Medii · Grele · Aproape · Cu trenul`); right vertical glass pill (**2 icons only**: Layers + Locate); collapsible 3-snap trail sheet (`208 trasee` -> cards); compact round **Record (`●`)** action tucked inside top/sheet or long-press? -> **Better:** ONE round floating **Start/Record (`●` / play)** icon button bottom-right above sheet peek, opening a tiny 2-option popover (`Înregistrează tura` / `Desenează traseu`, plus `Importă` as subtle text link). **SOS** = minimal shield icon only inside Active Navigation (and subtle top-right shield on Map only when GPS active). | **Map:** Pick a trail (or tap round Record). **Trail Detail:** `Pornește` (1 button; Save/Download/More are icon-only). **Active Nav:** Follow route / `Termină`. |
| **2. Comunitate** | Flame/Photo icon · `Comunitate` | Full-screen vertical Reels swipe feed (Goal 3): 1 hike photo per screen, subtle top scope toggle (`Toți` / `Prieteni`), right rail **icon-only** (Heart + count, `"Vezi traseul"` map icon, Save icon), bottom-left author + optional caption. Notification bell top-right. | **Feed:** Swipe & tap Heart / `Vezi traseul`. **Track Sheet:** `Deschide traseul`. |
| **3. Eu** | Person icon · `Eu` | Top segment switcher (`Salvate` · `Turele mele` · `Statistici`) + Settings gear top-right. `Salvate` holds **Descărcate (offline)** + **Favorite / Liste** + **Hărți fără net (Masive)** right at the top — zero digging into Settings! `Turele mele` holds recorded hikes & journal. `Statistici` holds Year card, Carpathian Passport, Heatmap. Packing list & Emergency contact live cleanly as 2 compact rows under `Eu`. | **Eu (`Salvate`):** Open an offline trail (or download massif). **Eu (`Turele mele`):** Open recorded hike. |

### Option B: 4-Tab Balanced (`Hartă` · `Comunitate` · `Salvate` · `Eu`) — Floating Glass Capsule, No Center `+` Bump

| Tab | Icon + Label | What Lives Inside | Single Primary Action per Screen |
|---|---|---|---|
| **1. Hartă** | Map icon · `Hartă` | Full-bleed map, top glass search pill + filter icon, 1 row of 4–5 plain Romanian chips, right glass pill (Layers + Locate), 3-snap trail sheet. One clean round icon button (`+` or `●`) on Map (or inside `Salvate` -> `Ale mele`) for **Înregistrează / Desenează / Importă** — eliminating the 84px bottom-bar hump that eats map height on every tab. | **Map:** Open a trail. **Trail Detail:** `Pornește`. |
| **2. Comunitate** | Photo/Spark icon · `Comunitate` | Full-screen vertical Reels swipe feed (Goal 3): 1 photo/page, Heart, `"Vezi traseul"` pill, optional bottom caption. Minimal floating top switcher (`Lângă mine` · `Prieteni`) + bell. | **Feed:** Swipe & `Vezi traseul`. |
| **3. Salvate** | Bookmark/Download icon · `Salvate` | Dedicated **offline-first backpack** for the mountain: 2 simple tabs only — **`Pe telefon`** (downloaded trails + **Hărți pe masive fără net**, right here instead of buried in Settings!) and **`Favorite & Liste`** (bookmarked trails + collections). Works 100% offline with zero guest wall for downloaded trails. | **Salvate:** Open an offline trail to start hiking (even with zero signal). |
| **4. Eu** | Person icon · `Eu` | Personal profile & journal: Year card, Carpathian Passport (32 massifs), Heatmap, `Turele mele` (recorded hikes), `Ce iau cu mine` (packing), `Contact urgență`, and **Settings** (trimmed from 8 sub-screens to 4: Cont, Aspect/Lumină, Limbă, Despre — hiding Wanderer Categories/Subcategories). | **Eu:** View your mountain journal / year stats. |

### Recommendation: **Option A (3 Tabs: `Hartă` · `Comunitate` · `Eu`) vs Option B (4 Tabs)**

**Winner for a non-technical Romanian hiker: Option A (3 Tabs: `Hartă` · `Comunitate` · `Eu`)**, with one deliberate nuance: make **`Salvate / Offline`** the **default first section** inside `Eu` (or rename Tab 3 to **`Ale mele`** with a top pill `Offline` / `Jurnal`), OR pick **Option B (4 Tabs)** ONLY if field testing shows hikers panic looking for downloaded trails without signal.

**Why Option A is simpler ("you never get lost in it"):**
1. **3 mental buckets match how a hiker actually thinks:** *"Unde merg?"* (**Hartă**), *"Ce poze au pus alții?"* (**Comunitate**), *"Ale mele"* (**Eu** — my saved trails, my offline maps, my hikes, my stats). Today's split between `Salvate -> Ale mele` vs `Eu -> Jurnalul meu` vs `Eu -> Setări -> Hărți offline` splits "my stuff" across **3 separate places**!
2. **Eliminates the 84 px center `+` hump (`wanderer_layout.dart:301`)** that obstructs the bottom of the map AND Reels feed while showing 4 intimidating choices (`Înregistrează`, `Desenează`, `Grup`, `Importă`) even when the user just wants to browse. Moving **Record (`Înregistrează`)** to a single unmistakable round button on `Hartă` (and moving `Desenează` / `Importă` under `Ale mele -> +`) keeps every screen focused on **one primary action**.
3. **Fits Liquid Glass capsule effortlessly:** A 3-tab floating pill leaves generous breathing room, fits 1.5x–2.0x text scaling without clipping Romanian words (`Hartă`, `Comunitate`, `Eu`), and guarantees `>= 56 pt` wide tap targets even with winter gloves.

---

## 8. Executive Summary (15 Lines)

1. The Flutter app (`app/lib`, 55 screens, 74 sheets/dialogs) is feature-rich for Carpathian hiking (Valhalla, offline DEM A*, BLE SOS, 32-massif packs), but visually cluttered and still branded `"wanderer"` in UI, notifications, and iOS prompts (`app_ro.arb:59,197,1387`, `Info.plist:29`).
2. Theme architecture is split between cold navy `AppColors` (`#242734`) and forest `OutdoorTokens` (`#155E34`), with **zero** spacing, radius, elevation, or motion tokens and **1,591** hardcoded style bypasses across `app/lib`.
3. A **Critical** contrast bug in `theme.dart:67` inverts `onSecondary` (light **1.24:1**, dark **1.64:1**), while dark `primaryDark` (`#3E435B`) hits **1.89:1** on `#12141C`; `90/126` `IconButton`s lack tooltips and `139` tap targets fall below `44 pt`.
4. **Cabinet HUB palette guardrail:** `#FFFFFF` on brand green `#4A9183` (**3.70:1**) and on gold `#C9A96E` (**2.24:1**) both fail WCAG AA normal text — filled CTAs MUST use **forest `#27685D` + white (6.51:1)** or **gold `#C9A96E` + ink `#1C302C` (6.22:1)**.
5. **195** hardcoded user-facing strings (`141` `isRo ?` branches + `54` raw literals) bypass `app_ro.arb`, while `app_ro.arb` leaks engineering jargon (`DEM A*`, `track-ul`, `Trail View`, `oldLocation`, `card recap`) that should become plain Romanian.
6. Hardcoded pixel offsets cause **7 concrete floating-widget overlaps** across `map_screen.dart` (Compass vs 3D hint, SOS over trail sheet, MySosOverlay vs ZoomHint) and `navigation_screen.dart` (unmeasured alert banners under right controls, buried scalebar, colliding bottom overlays).
7. Map (`14+` controls) and Navigation (`18+` controls) overload the screen; core flows (Group, Planner, SOS, Download) are duplicated across 3–5 entry points, and 5 button APIs / 5 sheet radii break visual consistency.
8. **Missing states** affect core flows: `GlobalSearchScreen` & `LocationSearchScreen` show no offline/error UI, `MeScreen` silently renders `0` hikes while loading/failing, and `MapScreen` lacks a no-permission prompt.
9. **Goal 2 (Navigation `+N min` & reroute):** `AlternateRouteDetector`, `RouteSwitchOffer.extraMin`, Valhalla, and `ActiveRouteOverrideStore` already exist, but only fire reactively after `120 m` / ~3 min off-trail, never draw the candidate path on the map, drop turn steps, and interrupt with a red modal first.
10. Upgrade Goal 2 by requesting Valhalla `alternates: 2` proactively, rendering alternative polylines + tappable `+N min` pills on the map, snapping faster (`40–50 m`) using existing `collectPathsAround`, and showing a calm glass `"Schimbi traseul?"` banner.
11. **Goal 3 (Community Reels):** `CommunityScreen` is a card list (`PostCard`); `summit_logs` stores the walked `gpx` file but never precomputes `polyline` (falling back to catalog `trail.polyline`) and lacks likes, while `Lângă mine`/`Toată țara` Meilisearch hits drop multi-photos.
12. Upgrade Goal 3 by computing `summit_logs.polyline` in `db/hooks/summit_logs.go`, adding a photo-only Reels endpoint, replacing `ListView` with vertical full-screen `PageView` + Heart + `"Vezi traseul"` track sheet + optional bottom caption.
13. **Goal 4 (Liquid Glass & motion):** `BackdropFilter` (`0` uses) **cannot blur** Android MapLibre's `SurfaceView` (`androidMode: hc`), and switching to texture mode costs 76% of a CPU core (`platform_view_pop_guard.dart:8`); ship real `BackdropFilter` on iOS + Flutter surfaces and frosted Material-Glass scrims over Android maps, verified at `p95 <= 14 ms` raster on a Motorola-class device.
14. **Map style:** Mobile (`app/assets/map/wanderer_{light,dark}.json`, Protomaps v4, 72 layers) and Web (`OpenFreeMap /styles/ofm.json`) diverge completely, and 12 Dart layer files hardcode cobalt `#3549BB` / navy `#242734`; unify on one Protomaps v4 Cabinet HUB style + `MapOverlayTokens`.
15. **IA:** Replace the 4-tab + center `+` hump bar with **3 floating glass tabs (`Hartă` · `Comunitate` · `Eu`)**, consolidating Saved, Offline Massifs, and Journal under `Eu` so a non-technical hiker never gets lost and every screen has one primary action.
