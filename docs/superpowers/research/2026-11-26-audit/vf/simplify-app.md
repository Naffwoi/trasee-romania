# Simplification audit, Flutter app (report only)

Date: 2026-11-26. Scope: `app/lib`, uncommitted redesign on top of 0ee76f54 (197 modified + 48 untracked paths, +52k/-7k lines). No code was edited. Line numbers are against the working tree and are approximate for the mega files.

Method: grep/AST-free counting (identifier sets, import graph, class inventory). Counts are call sites outside `theme/`, `i18n/`, generated files.

## Ranked list (impact x ease)

| # | Item | Impact | Ease | Est. h |
|---|------|--------|------|--------|
| 1 | Delete unreferenced new components and old assets | M | very easy | 2 |
| 2 | One Romanian formatter module (distance/duration/clock) | H | easy | 6 |
| 3 | Replace private palettes and `isDark ? HiikoTokens.dark.. : ..` ternaries with a theme extension | H | medium | 8 |
| 4 | One `HiikoCard` (replace SoftCard + ~40 private card shells) | H | medium | 10 |
| 5 | One `HiikoChip`/pill (replace ~45 private chips) | H | medium | 8 |
| 6 | Move hard-coded `Color(0x..)` to tokens (147 sites) | M | medium | 6 |
| 7 | Split `navigation_screen.dart` (7543 lines, one 7100-line State) | H | hard | 24 |
| 8 | Split `map_screen.dart` (2255 lines, build about 1100 lines) and cut watchers | H | medium | 12 |
| 9 | Icon set: freeze on Material Rounded, retire FontAwesome in UI | M | medium (long) | 14 |
| 10 | Split `tour_done_screen.dart` (2470) and `settings_offline_regions_screen.dart` (2033) | M | medium | 12 |
| 11 | Section header / stat tile / empty state / metric item consolidation | M | medium | 6 |
| 12 | Split `group_sheet.dart` (2341), `profile_screen.dart` (1802) | M | medium | 8 |
| 13 | Move logic out of widgets into services (see Altitude) | M | hard | 16 |
| 14 | Remove 12 unused ARB keys (x16 locales) | L | very easy | 0.5 |
| 15 | Glass surface: one primitive, remove 2 other BackdropFilter copies | L | easy | 2 |

Total: about 135 h if everything is done; items 1-6 and 14-15 (the cheap, high-yield set) about 33 h.

---

## 1. Dead code and leftovers (delete outright)

Import graph (including `test/`) shows these have no production importer:

- `app/lib/components/tour/tour_stats_row.dart` (86 lines): zero importers anywhere. Replaced by `_TourDoneStatsGrid` in `routes/tour_done_screen.dart:2147`. Delete.
- `app/lib/routes/planned_trips_screen.dart` (1186 lines): only a test imports it; no route, no caller. It also carries its own `_SectionHeader` (:369), `_EmptyTripsCard` (:392), `_InfoPill` (:727). Delete with its test, or wire it; as it stands it is a 1186-line orphan. Risk: low (check `go_router` string paths first; grep found none).
- New and unwired, only tests import them: `components/map/compass_sheet.dart` (753), `components/map/sun_scrubber_sheet.dart` (706), `components/map/cabin_sheet.dart` (472), `components/trail/segment_sheet.dart` (788; do not confuse with `off_grid_segment_sheet.dart`), `routes/low_battery_screen.dart` (273). About 3000 lines. If the redesign plan still wants them, wire them in this wave; otherwise drop. Do not leave them as tested-but-unreachable code. Risk: low, but confirm with the owner because they are untracked WIP.
- Assets with no reference in `lib/` or `pubspec.yaml`: `assets/imgs/wanderer_diorama_light.webp`, `assets/imgs/icon_android.png`, `assets/imgs/icon_ios.png`, `assets/svgs/logo_text_dark.svg`, `assets/svgs/error_dark.svg` (and check `error_light.svg`, `empty_state_*_dark`: pairs are loaded by name suffix, so keep). `assets/images/` is an empty dir. `assets/brand/hiiko_wordmark.svg` is declared in pubspec but has no code reference (the new brand asset is unused; either use it on welcome/about instead of `logo_text_twoline_*`, or drop it).
- Old brand: `assets/map/wanderer_dark.json` / `wanderer_light.json` are still the map styles (used by `provider/map_style_json_provider.dart`, `base/trail_collection_map.dart`). Renaming is a rebrand task, not a deletion; flag only. 3584 `package:wanderer` imports are the package name; leave.
- Font: `NotoSans-Regular.ttf` registered in pubspec as family "Noto Sans Regular" with zero code references (`grep NotoSans lib` empty). Unless it is a glyph fallback set in theme (`fontFamilyFallback`), remove (about 0.5 MB).
- IBM Plex removed from disk (14 TTFs deleted in git status); no references remain in `lib` or `pubspec.yaml`. Good, commit the deletion.
- ARB: 12 of 1579 keys unused in code: `trail_source_planner`, `plus_open_a11y`, `explore_sheet_title`, `layers_section_safety`, `layers_section_live`, `trail_train_chip`, `trail_stat_type`, `trail_type_linear`, `off_trail_snooze_cta`, `moderation_unblock`, `moderation_unblocked_toast`, `map_search_hint`. Remove from all 16 `app_*.arb` and regenerate (`flutter gen-l10n`). Check `moderation_unblock*` first, it may be pending UI. Also `i18n/app_localizations_*.dart` are generated at 5800 lines x 16; confirm they are gitignored or intentionally committed (they dominate the repo line count: about 100k lines).
- `theme/icons.dart` (2022 lines, FontAwesome name map) is used only by `waypoint_entity`, `category_icon`, `wanderer_icon_picker`, `fa_icon_data_converter`, `util/gpx/conversion.dart`. It is data-model baggage (stored icon names), so retiring FontAwesome in UI (item 9) must not remove it.

## 2. Formatters (the Romanian "20,3 km, 24-hour" goal)

Central `util/format.dart` has `formatDistance` (locale-aware only when `locale` is passed; otherwise uses `toStringAsFixed`, which prints `20.3 km`), `formatElapsed`, `formatClock` (new, 24 h, used 4 times), `formatBytes`. It has no duration formatter. Elsewhere there are at least 21 private duplicates, with inconsistent output:

- Distance, dot-decimal bug (non-localised, prints "20.3 km"): `group_sheet.dart:77 _fmtMeters`, `trail_conditions_section.dart:18`, `hike_recap_card.dart:317`, 14 inline `toStringAsFixed(1) km` sites in total.
- Distance, localised but each reimplemented: `selected_trail_map_card.dart:92`, `train_access_sheet.dart:79`, `journal_season_comparison_card.dart:58`, `incoming_sos_bus.dart:309 formatSosDistance` (thin wrapper, fine).
- Duration, five different styles: `trail_ascents_section.dart:16` ("2 h 05"), `hike_recap_card.dart:322` ("2h 05m"), `multi_day_planner_screen.dart:380` ("2h", "2h 05m"), `segment_sheet.dart:231` ("2 min", "2h 05m"), `trail_stats_row.dart:48`, `nearby_trail_row.dart:41` and `trail_connections_card.dart:18` (both `_formatCompactDuration`), `now_on_trail_section.dart:49`, `route_switch_banner.dart:71`, `nav_elevation_panel.dart:48`, `selected_trail_map_card.dart:107`.
- Clock: 72 hand-rolled `padLeft(2,'0')` sites; `formatClock` exists but is used 4 times. Hand-rolled copies: `navigation_screen.dart:2278,2946`, `nav_stats_sheet.dart:762`, `nav_elevation_panel.dart:181`, `trail_environment_section.dart:115,212`, `multi_day_stage_splitter.dart:655`, `now_on_trail_section.dart:526`.

Do: add to `util/format.dart` (or a new `util/format_ro.dart`) `formatDistanceKm(meters, locale)` ("20,3 km", 0 decimals above 100 km, metres under 1 km), `formatDuration(Duration/seconds)` ("2 h 05 min"), reuse `formatClock` everywhere, delete the 21 private copies. Keep miles behind the existing `unit` argument. Add one golden-string test (ro/en). Risk: low, but string changes ripple into widget tests that assert text; update them. Do not touch the SOS formatter semantics (`incoming_sos_bus.dart`), only the shared function it calls.

## 3. Colours

- Hard-coded `Color(0x..)` outside `theme/`: 147 sites. `Colors.*` named: 114 (non white/black/transparent) plus 411 white/black/transparent. Top files for raw hex:
  1 `components/trail/hike_recap_card.dart` 22
  2 `components/map/map_layers_sheet.dart` 16
  3 `components/trail/elevation_profile.dart` 15
  4 `components/trail/page/trail_marking_badge.dart` 7
  5 `components/trail/trail_salvamont_card.dart` 6
  6 `components/trail/trail_environment_section.dart` 6
  7 `components/map/terrain_overlay_controls.dart` 6
  8 `components/navigation/sos_banner_and_dialog.dart` 5 (flag only; SOS red `0xFFC8261B` is duplicated 8 times and `HiikoTokens.sos` is `0xFFB62F24`: two different SOS reds, confirm which is intended)
  9 `trail_ascents_section.dart` 4, 10 `avalanche_exposure_summary_banner.dart` 4, 11 `rail_station_layer.dart` 4, then 3 each in `trail_panel`, `trail_conditions_strip`, `nearby_trail_row`, `nav_right_controls`, `train_access_sheet`, `salvamont_map_layer`.
  (`theme/sync_state_colors.dart` has 8 and is theme, fine.)
- Repeats that should be tokens: `0xFFDC2626` x10, `0xFFC8261B` x8, `0xFFD98B5F` (terracotta) x6 as five separate private constants (`track_timeline_editor_sheet:17`, `journal_season_comparison_card:14`, `trail_how_it_rides_card:9`, `track_replay_player_sheet:17`, `terrain_overlay_controls:14`), `0xFFFEF2F2` x5, `0xFF92400E` x5, `0xFFB91C1C`, `0xFF94A3B8`, `0xFF2563EB` x4. Add `HiikoTokens.terracotta`, `.dangerStrong`, and map the Tailwind-slate greys to `textMuted/border`.
- Dark mode ternaries: 353 `isDark ? HiikoTokens.darkX : HiikoTokens.x` expressions in 58 files, plus 174 `Brightness.dark` checks. `OutdoorTokens` (ThemeExtension, 89 files use it) already resolves light/dark/sun but the redesign added three parallel private palettes: `_ProfilePalette` (`profile_screen.dart:204`), `_NotificationsPalette` (`notifications_screen.dart:98`), `_OnboardingPalette` (`onboarding_flow_screen.dart:80`). Add `canvas/surface/elevated/border/primary/ink/textSecondary/textMuted` to `OutdoorTokens` (it already has most), delete the three palettes and the ternaries. Note `HiikoTokens` (107 files) and `OutdoorTokens` (89 files) overlap; the rule should be: widgets read `OutdoorTokens.of(context)` only, `HiikoTokens` constants are used inside `theme/` and for map overlays that ignore theme. This also fixes sun mode (high-glare) being skipped by any widget that uses the dark ternary.
- `theme/colors.dart` `AppColors` is a 30-line alias of HiikoTokens used in 6 files. Inline and delete.

Risk: low for token swaps (visual diff only), medium for the ternary removal (sun mode behaviour changes, intentionally).

## 4. Duplicated design primitives (what to keep)

- Card: `SoftCard` (`components/base/soft_card.dart:4`, 23 uses, radius 18, hard-coded `colorScheme.surface`, no border), 18 raw `Card(`, 457 `BoxDecoration(` in 176 files, 691 `BorderRadius.circular`, and at least 40 domain `*Card` classes that each rebuild the same shell (surface + border + radius + padding): e.g. `TrailTimeCard`, `CrowdConditionsCard`, `TrailCabinsCard`, `NavReadyCard`, `NavSunsetAlertCard`, `NavRidgeWindCard`, `NavSummitCard`, `_CountCard` (`profile_screen.dart:1643`), `_ProfileTabEmptyCard`, `_EmptyTripsCard`. Keep one: promote `SoftCard` to `HiikoCard` reading `OutdoorTokens` (surfaceCard, hairlineBorder, radius token 16/18, variants `flat`, `outlined`, `tonal`, optional `onTap`, `padding`). Rebuild the domain cards on it (they keep their content, lose the shell). Also fixes "card in card": `profile_screen` (`_ProfileHeroCard` containing `_CountCard`s) and `journal_screen` (`JournalTodayStatsCard` with `_TodayStatPill`) nest bordered shells; make the inner level flat/tonal.
- Chip/pill: `StatChip` (`components/trail/stat_chip.dart`, uses `Colors.grey`/`Colors.blueGrey`, FaIcon; 25 uses), `WandererFilterChip`, `WandererSortChipGroup`, Material `ChoiceChip` x37, `ActionChip` x15, `FilterChip` x5, and about 45 private chip/pill/badge classes: three different private `_Chip` (`trail_card.dart:306`, `trail_list_item.dart:312`, `sync_status_chip.dart:105`), two `_BadgeWrapper` (`trail_card.dart:289`, `list_card.dart:243`), `_MetricItem` x3 (`multi_day_planner_screen:1056`, `trail_day_periods_card:295`, `track_replay_player_sheet:696`), `_StatPill` (`ski_touring_stats_strip:169`), `_TodayStatPill` (`journal_screen:199`), `_StatBadge` (`journal_season_comparison_card:443`), `_ModeChip`, `_CompanionChip`, `_YearLegendChip`, `_SegmentMetricPill`, `_CropMetricChip`, `_MetaPill`, `_WarningPill`, `_InfoPill`, `_StatusPill`, `_StatusChip`, `_ConditionChip`, `_HazardChip`, `_SlopeBandChip`, `_PermanentPointChip`, `_BucketChip`, `_SemanticConditionChip`, `NavFreezingTrailChip`, `NavHikersOnTrailPill`, `NavRidgeSunsetWarningPill`, `SlopeLegendPill`, `BravoPill`, `VerifiedBadgePill`, `PhotoCreditChip`, `_QuickStadiumChip`, `_ReadyStatusChip`, `_JunctionPillButton`. Keep: one `HiikoChip` (static label pill: icon?, label, tone = neutral/safe/warning/danger/info, size s/m, optional selected + onTap), and keep `WandererFilterChip`/Material `ChoiceChip` themed via `chipTheme` in `theme/theme.dart` for the selectable ones. Delete the private ones except `BravoPill` (animated) and the painter badge.
- Pill/primary button: `WandererButton` (`components/base/wanderer_button.dart:4`, 32 uses, still takes `FaIconData` and Material `ElevatedButton.styleFrom`), plus `FilledButton` x78, `OutlinedButton` x36, `TextButton` x100, `IconButton` x166, `SosFloatingButton`, `HoldToFinishButton`, `NavButtonRow`, `_ActionChipButton` (`post_card.dart:463`). Keep the Material buttons themed in `theme.dart` (already has `filledButtonTheme`, `textButtonTheme`) and convert `WandererButton` to a thin wrapper over them with `IconData` (not `FaIconData`); retire its inline colour logic. SOS buttons: flag only, do not touch.
- Glass button: `GlassMapSurface`/`GlassMapButton` (`components/map/glass_map_button.dart:11,93`, 5 uses) is the right one, with the correct Android rule (no BackdropFilter over MapLibre). Two other places mount `BackdropFilter` themselves: `nav_pause_overlay.dart:178` and `wanderer_layout.dart:409`. Route them through one `glass` helper that encapsulates the platform check. Many map controls (`map_zoom_buttons.dart`, `center_on_location_button.dart`, `nav_right_controls.dart`) were not migrated; count which use raw `Material(color: white...)`.
- Section header: `_SectionHeader` in `journal_screen.dart:482` and `planned_trips_screen.dart:369` (dead), `_FeedHeading` (`profile_screen.dart:1458`), `_SectionHeaderDelegate` (`notifications_screen.dart:418`), `_ChipGroupLabel` (`packing_list_screen.dart:223`). Keep one `HiikoSectionHeader(title, trailing?)`.
- Stat row/tile: `_TourDoneStatTile` (`tour_done_screen.dart:2237`), `_StatsRow` (`profile_screen.dart:1546`), `_CountCard`, `_MetricItem` x3, `TrailStatsRow`, `tug_of_war_stat_bar.dart`, `nav_sheet_metrics.dart`. Keep one `HiikoStat(value, unit, label, icon?)` using `HiikoTokens.numbers`.
- Empty states: `WandererEmptyState` (keep) vs private `_EmptyState` x4 (`elevation_profile:947`, `profile_follow_screen:175`, `profile_list_screen:141`, `elevation_tab:46`), `LibraryEmptyState`, `_FeedEmptyState`, `_ProfileTabEmptyCard`, `_EmptyNearbyState`, `WandererNoResults`. Fold into `WandererEmptyState` (rename to `HiikoEmptyState`).
- Bottom sheets: 59 `showModalBottomSheet` call sites; the grabber handle is hand-drawn (48 sites match handle patterns). Add `showHiikoSheet` + `SheetGrabber`.

Risk: medium (golden/widget tests for many components). Do it in vertical slices, one primitive per PR, migrating the redesign's new files first because they are untracked and have no stable tests yet.

## 5. FontAwesome vs the new icon set

Counts (call sites outside `theme/icons.dart`): FontAwesome 531 sites in 113 files; Material `Icons.*` 759 sites in 158 files; 37 files mix both (e.g. `map_screen.dart` has 14 FA and 12 Material). No separate "new icon set" package exists in `pubspec.yaml` (the redesign's icon look is `Icons.*_rounded`, `useMaterial3: true`). Recommendation: keep Material (already in the SDK, tree-shakable, themed by `iconTheme`) and retire `font_awesome_flutter` from UI widgets; keep it only as the data catalogue for user-chosen icons (`theme/icons.dart`, `waypoint_entity`, `category_icon`, `wanderer_icon_picker`, `util/gpx/conversion.dart`, `fa_icon_data_converter`). Steps: (a) change shared primitives first (`WandererButton`, `StatChip`, `WandererEmptyState`, etc. take `IconData`, not `FaIconData`); (b) migrate the 37 mixed files so no screen shows two icon families; (c) the rest opportunistically. Biggest win: consistent stroke weight and about 1-2 MB less icon font if the FA tree-shake lets go of it. Risk: some FA glyphs (mountain, person-hiking, snowflake, tent) have weak Material equivalents; keep a small `HiikoIcons` map for those few. If the owner prefers FA as the single set, the same plan inverted costs more (759 sites).

## 6. Mega files and split plan

Over 2000 lines (non-generated): `navigation_screen.dart` 7543, `off_trail_router.dart` 2353, `group_sheet.dart` 2341, `local_trail_store.dart` 2288, `map_screen.dart` 2255, `nav_track_progress_controller.dart` 2047, `settings_offline_regions_screen.dart` 2033, `massif_offline_pack_service.dart` 2009, `route_planner_screen.dart` 1956, `trail_create_screen.dart` 1940, `sos_crypto_and_outbox.dart` 1890 (flag only), `route_anchor_provider.dart` 1879, `profile_screen.dart` 1802, `sos_banner_and_dialog.dart` 1785 (flag only). `tour_done_screen.dart` is 2470 (it grew ~1500 lines this wave).

- `routes/navigation_screen.dart` (7543): one class `_NavigationScreenState` spans :387 to :7440 (about 7050 lines), 15 `setState`, `build` about 950 lines, 169 import lines, only 5 `Widget _` helpers (so the bulk is imperative logic, not widgets). Split plan: (1) extract controllers into `services/navigation/` (it already has `nav_track_progress_controller`, `nav_live_sync_controller`, `nav_lock_screen_presenter`; continue the pattern with `nav_camera_controller`, `nav_alert_coordinator` (sunset, wind, hazard, junction, off-route), `nav_recording_controller`); (2) move layers/overlays to `components/navigation/nav_overlays_stack.dart` taking a small view-model; (3) convert state read from `setState` flags into one `NavUiState` (Riverpod notifier or `ValueNotifier`) so only affected widgets rebuild; (4) leave `NavigationScreen` as a roughly 600-line shell. Target: no file above 1500 lines. 24 h, risk high (live navigation, SOS entry points: do each extraction behind existing tests; flag any SOS/BLE call sites, do not alter them).
- `routes/map_screen.dart` (2255): `build` about 1100 lines (:~940 onwards) with 20 `ref.watch` in one build (only 1 `select`), so any of settings, filter, search total, nearMe, 3D, SOS, group session changes rebuilds the whole map screen including MapLibre children. Split: `map_search_bar`, `map_top_controls`, `map_filter_header`, `map_overlays` each as `ConsumerWidget` watching only its provider with `.select`; keep the `MapLibre` widget in a `const`-ish subtree. 12 h, medium risk.
- `routes/tour_done_screen.dart` (2470): 25 `setState`; already has private classes (hero header :1827, stats grid :2147, sticky bar :2296, snow vote card :2400). `_TourDoneScreenState.build` about 620 lines plus another 205-line build. Move the 6 private classes into `components/tour/` as public files (this is where the orphan `tour_stats_row.dart` belonged) and the save/upload logic into a `TourSaveController`. 8 h.
- `routes/settings_offline_regions_screen.dart` (2033) plus `massif_offline_pack_service.dart` (2009, +953 this wave): split `_MassifPacksSection` (:1663) to its own file under `components/settings/`; split service into `massif_pack_catalog`, `massif_pack_downloader`, `massif_pack_storage`. 8 h.
- `components/navigation/group_sheet.dart` (2341): `_LiveGroupSheetState` :309 to :2328 (2000-line State). Split into tabs/members list/invite/chat parts. 6 h.
- `routes/profile_screen.dart` (1802): 15 private widgets already, so a mechanical move to `components/profile/` files. 2 h.
- Trail pages (`components/trail/page/*`): none above 1000 lines except `trail_stats_row.dart` (about 700); fine.

## 7. Efficiency

- `map_screen.dart` watcher fan-out (above). Also `ref.watch(localSettingsProvider)` at :1226 and `ref.watch(...)` inside builder callbacks at :997 and :1980 (a `StreamBuilder` fed by a watched provider): move to field-level providers with `select`.
- 570 `ref.watch` in the tree against 23 `ref.listen` and few `select`; pages like `profile_screen.dart` (20 watch, 1 select) are candidates. Pass 1: grep `ref.watch(xProvider)` where only a field is used.
- `NumberFormat(`/`DateFormat(` constructed outside the memoised helpers: 23 sites (item 2 removes most); `util/format.dart` already caches `dateFormatYMMMd`.
- `Image.network` 7 sites outside `cached_network_image`: switch to `CachedNetworkImage` (already a dependency) for list/photo contexts.
- 457 `BoxDecoration(` built every frame; most can be `const` or a cached `HiikoCard`. Low value individually, falls out of item 4.
- 507 `setState` calls across the app; 25 in `tour_done_screen`, 15 in `navigation_screen`: replace with `ValueNotifier`/`ValueListenableBuilder` locally.
- `BackdropFilter`: only iOS and never over MapLibre on Android (correct). Keep.

## 8. Altitude (logic that belongs in services)

- Formatting and unit conversion inside widgets (item 2).
- Sunset/ridge/wind/junction alert decision logic in `navigation_screen.dart` (it already has pure helpers `util/live/ridge_wind_alert_gate.dart`, `util/navigation/sunset_alert_gate.dart`, `junction_alternatives.dart`, `hazard_ahead.dart`, `eta_to_me.dart`; the screen should only call them, not recompute): move remaining inline rules into those gates.
- `tour_done_screen.dart`: save/upload/photo/highlight orchestration (25 `setState`) to a controller.
- `profile_screen.dart:55-100`: `ProfilePhotoEntry`, `ProfileReviewEntry`, `ProfileReviewsData` are models living in a route file; move to `models/profile/`.
- `GroupSheet` distance text (`formatRelativeGroupDistance`, :145) is a pure function in a widget file; move to `util/live/`.
- Do NOT move anything in `services/sos/` or `services/ble/` as part of this; they changed this wave (`sos_flow` +199, `sos_location`, `sos_sender`, `ble_mesh_engine`, `sos_crypto_and_outbox`). Flags only: (a) two SOS red constants (`0xFFC8261B` in `sos_banner_and_dialog.dart:129,219`, `0xFFB62F24` in tokens; `0xFFDC2626` in `group_sheet.dart:86`), (b) `sos_banner_and_dialog.dart` 1785 lines and `sos_crypto_and_outbox.dart` 1890 lines are too large to review as safety code, (c) `sos_send_screen.dart` and `incoming_sos_screen.dart` have 34 and 16 raw colour uses, so a token change there must be verified visually in sun mode, (d) `nav_mini_bar.dart:121` swaps `Icons.sos`/`Icons.hiking`, fine.

## Totals

- Delete outright: about 3,900 lines of unreferenced new code (tour_stats_row 86, planned_trips 1186, compass 753, sun scrubber 706, cabin 472, segment 788, low_battery 273 including the 5 wip files) plus 5 stale assets, 1 unused font, 12 ARB keys.
- Primitive consolidation: about 45 chip/pill classes to 1, about 40 card shells to 1, 21 formatters to 3, 3 palettes to 0, 353 dark ternaries to 0.
- Hours: quick wins (items 1, 2, 14, 15) about 10.5 h; design-system consolidation (3-6, 11) about 38 h; splits (7, 8, 10, 12) about 56 h; icon migration (9) 14 h; services altitude (13) 16 h. Grand total about 135 h.
