# Adversarial Verification — Batch 18 (`WEB-16`..`XDEAD-04`)

```yaml
id: WEB-16
verdict: REJECTED
verified_severity: low
quote_check: "PASS (web/src/lib/emergency/gsm_viewshed.ts:115-120; web/src/lib/navigation/eta_calculator.ts:24-25)"
proof_check: "git grep -n --untracked 'Math\\.exp(-3\\.5' -- web/src -> matched web/src/lib/emergency/gsm_viewshed.ts:118, web/src/lib/navigation/eta_calculator.ts:24, and web/src/lib/navigation/navigation.test.ts:267"
guards_checked: "Checked app/lib/util/emergency/gsm_viewshed.dart:168-173 and app/lib/util/navigation/eta_calculator.dart:73-81; §3 known decisions (SOS/BLE isolated from navigation; Dart<->TS ports deliberate)"
wrong_part: ""
reason: "web/src/lib/emergency/gsm_viewshed.ts:115-120 is a direct 1:1 port of app/lib/util/emergency/gsm_viewshed.dart:168-173, which deliberately uses a 0.8 km/h floor without eta_calculator's 0.7 floor or 7.5 km/h upper clamp and stays decoupled from runtime navigation code. Replacing toblerSeconds with toblerHikingSpeedKmh from eta_calculator.ts would violate emergency/navigation isolation and introduce Dart<->TS drift with gsm_viewshed.dart."
verified_removable_lines: 0
```

```yaml
id: WEB-17
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (web/src/lib/components/navigation/live_elevation_sheet.svelte:204-213, 250-259, 712-721)"
proof_check: "git grep -n --untracked '111132' -- web/src/lib/components/navigation/live_elevation_sheet.svelte -> matched lines 206, 207, 252, 253, 714, 715"
guards_checked: "Checked all three blocks in live_elevation_sheet.svelte:190-265 and 706-724; all three scan pts with identical equirectangular dx/dy and 300 m threshold"
wrong_part: ""
reason: "Three identical ~15-line O(N) nearest-track-point scans (report, group member, and Salvamont point) are duplicated inside live_elevation_sheet.svelte and can share one local helper. Severity stays low as small intra-file duplication."
verified_removable_lines: 24
```

```yaml
id: WEB-18
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (web/src/routes/api/v1/valhalla/height/+server.ts:39-44; route/+server.ts:38-43; trace-route/+server.ts:80-84; trace-attributes/+server.ts:75-79)"
proof_check: "git grep -n --untracked 'VALHALLA_URL not set' -- web/src/routes/api/v1/valhalla -> matched height/+server.ts:43, route/+server.ts:42, trace-route/+server.ts:83, trace-attributes/+server.ts:77, plus trace_attributes.test.ts and valhalla_url.test.ts"
guards_checked: "Checked web/src/lib/server/valhalla.ts:1-9 and valhalla_url.test.ts:19-34; !valhallaUrl is checked before event.fetch in all four routes (tests pass 400), though height, route, and trace-route concatenate valhallaUrl + path (and height/route await event.request.json()) before checking !valhallaUrl"
wrong_part: ""
reason: "All four Valhalla endpoints duplicate getValhallaUrl(), the 400 guard, event.fetch, and 502 error handling, with inconsistent ordering of the !valhallaUrl check relative to URL concatenation and body parsing. Low severity because runtime 400 behavior is already guarded and tested."
verified_removable_lines: 20
```

```yaml
id: WEB-19
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (web/src/lib/navigation/hybrid_rejoin_router.ts:98-106, 205-213)"
proof_check: "git grep -n --untracked 'extractOuterRing' -- web/src/lib/navigation/hybrid_rejoin_router.ts -> matched lines 98, 145, 149, 162, 205"
guards_checked: "Checked callers at lines 145, 149, 162 in hybrid_rejoin_router.ts; the two 9-line functions are identical except minimum coordinate count (3 vs 2)"
wrong_part: ""
reason: "extractOuterRing and extractOuterRingForLine in hybrid_rejoin_router.ts are exact 9-line duplicates differing only in minimum length (3 vs 2) and can be collapsed into one helper."
verified_removable_lines: 8
```

```yaml
id: WEB-20
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (web/src/lib/util/maplibre_util.ts:108-114, 119-125, 157-163)"
proof_check: "git grep -n --untracked 'appendChild(' -- web/src/lib/util/maplibre_util.ts -> matched duplicate icon appends at lines 110 & 113, 121 & 124, and 159 & 162"
guards_checked: "Checked lines 106-165 of maplibre_util.ts; DOM appendChild moves the existing node so no duplicate element renders, making the first appendChild in each of the three builders dead copy-paste"
wrong_part: ""
reason: "All three popup button builders (deleteButton, loopButton, createWaypointButton) append the same <i> element twice (the third even retains the copy-pasted variable name deleteButtonIcon)."
verified_removable_lines: 3
```

```yaml
id: WEB-21
verdict: PARTLY
verified_severity: low
quote_check: "PASS (web/src/lib/components/navigation/sos_modal_and_banner.svelte:89-94; web/src/lib/live/report_markers.ts:428-434)"
proof_check: "git grep -n --untracked -E 'SHORT_REASON_RO|formatCompactDistance' -- web/src -> matched sos_modal_and_banner.svelte:89, 418, 444 and report_markers.ts:428, 469, 470, 475, 476, 489"
guards_checked: "Checked sos_modal_and_banner.svelte:2-6 (already imports SOS_REASON_META from live_client.ts), live_client.ts:256-268, format_util.ts:1, 52-81, and report_markers.test.ts:1-30"
wrong_part: "The formatCompactDistance sub-claim (report_markers.ts:428-434 vs format_util.ts:52-81): format_util.ts imports SvelteKit $app/state (which is absent in pure-TS Vitest unit tests like report_markers.test.ts), lacks Math.abs() required for negative behind-deltas at report_markers.ts:475, and formats distances <10 km to 2 decimal places instead of 1."
reason: "SHORT_REASON_RO in sos_modal_and_banner.svelte:89-94 genuinely duplicates SOS_REASON_META (already imported on line 3) and can be folded into a shortLabelRo property on SOS_REASON_META. However, formatCompactDistance in report_markers.ts has different semantics (Math.abs, 1-decimal km) and must stay decoupled from SvelteKit's $app/state."
verified_removable_lines: 4
```

```yaml
id: WEB-22
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (web/src/lib/components/profile/activity_card.svelte:32; web/src/lib/components/base/file_input.svelte:2-4)"
proof_check: "git grep -n --untracked '<sym>' -- . for all 6 filenames -> zero references anywhere in web/, app/, scripts/, or .github/ (only mentioned in prior audit/plan markdown)"
guards_checked: "Checked all 6 files directly (135 + 105 + 53 + 23 + 35 + 100 = 451 lines) and grepped both filenames and component stems across the repo"
wrong_part: ""
reason: "All six Svelte components have zero imports or references in production code or tests and are completely dead."
verified_removable_lines: 451
```

```yaml
id: WEB-23
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (web/src/lib/i18n/account_i18n.test.ts:96; web/tests/playwright/components/dropdown-escape.spec.ts:8)"
proof_check: "git grep -n --untracked '<sym>' -- . -> footer.svelte matched only account_i18n.test.ts:96 and map-page-fixture.ts:62; notification_dropdown.svelte matched only dropdown-escape.spec.ts:8"
guards_checked: "Checked web/src/routes/+layout.svelte:1-100 and grepped web/src/routes/ and web/src/lib/components/; neither component is imported in any production route or component (footer.svelte even contains placeholder mailto:[CONTACT_EMAIL])"
wrong_part: ""
reason: "footer.svelte (41 lines) and notification_dropdown.svelte (166 lines) have zero production callers and are only imported by tests/fixtures. Kept verified_removable_lines at 0 per the test-only rule until fixture migration/retirement is confirmed."
verified_removable_lines: 0
```

```yaml
id: WEB-24
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (web/src/lib/stores/trail_store.ts:193; web/src/lib/stores/list_store.ts:15; web/src/lib/models/tag.ts:13-22)"
proof_check: "git grep -n --untracked -w '<sym>' -- web/ for all 10 symbols -> only the single defining line matched in each file (0 callers in web/src or web/tests)"
guards_checked: "Opened all 8 files (trail_store.ts, list_store.ts, follow_store.ts, plugin_instance_store.ts, settings_store.ts, trail_like_store.ts, trail_link_share_store.ts, tag.ts) and verified zero callers across web/"
wrong_part: ""
reason: "All 9 exported store symbols (editTrail, listTrail, follows_update, plugin_oauth_revoke, settings_show, settings_create, settings_delete, trail_like_index, trail_link_share_update) and the TrailTag class have zero callers anywhere in web/."
verified_removable_lines: 95
```

```yaml
id: WEB-25
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (web/src/lib/live/live_client.ts:296, 328, 389)"
proof_check: "git grep -n --untracked -w '<sym>' -- web/ for all 6 functions and all 18 exported types -> the 6 functions (quantizeMeter1, generateRandomDeviceToken, recordLocalReportVote, normalizeReportDto, normalizeGroupMemberDto, normalizeGroupSessionDto) and 10 types (TemporaryReportCategory, PermanentLandmarkCategory, ReportKind, ReportConditionStatus, SosStatus, TrailLiveSummaryDto, SavedGroupSession, ReportCategoryMeta, WebPushSubscribeResult, LiveStreamCallbacks) matched only inside live_client.ts"
guards_checked: "Checked all exported functions and types in live_client.ts across web/src and web/tests; all 16 symbols are only referenced inside live_client.ts (note several of the 10 types appear in signatures of other exported symbols in live_client.ts)"
wrong_part: ""
reason: "All 6 helper functions and 10 types have zero external imports outside live_client.ts, so dropping unnecessary export modifiers (especially on the 6 internal functions) is a safe L6 tidy-up."
verified_removable_lines: 0
```

```yaml
id: WEB-26
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (web/src/routes/map/trail/[handle]/[id]/navigate/+page.svelte:2654-2658; web/src/routes/trail/edit/[id]/+page.svelte:536-539)"
proof_check: "git grep -n --untracked '__wandererNavTest' -- web/ -> matched navigate/+page.svelte:2655, 2789 and Playwright specs (perf-phase4-web-maplibre.spec.ts, trail-live-navigation.spec.ts, trail-waze-sos-live.spec.ts, terrain-solar-peaks.spec.ts)"
guards_checked: "Checked navigate/+page.svelte:2653-2729, 2788-2790 and trail/edit/[id]/+page.svelte:536-551, 651, 862, 927; all four commented-out blocks exist as claimed and __wandererNavTest is unconditionally attached whenever window is defined"
wrong_part: ""
reason: "Commented-out code in trail/edit/[id]/+page.svelte can be removed cleanly, and __wandererNavTest is attached unconditionally in production builds (requires checking E2E build config before gating). Appropriate info/L6 tidy-up."
verified_removable_lines: 0
```

```yaml
id: XDEAD-01
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/navigation/nav_live_sync_controller.dart:461-467)"
proof_check: "git grep -n --untracked -w resetWatchEta -- app web db plugins scripts Makefile .github contracts fixtures deploy -> matched only nav_live_sync_controller.dart:463; git grep on watchEtaAt, watchExtendedMinutes, and _pendingWatchExtendMinutes across app/ confirms no other reset path exists"
guards_checked: "Checked nav_live_sync_controller.dart:195-202, 421-475, 1231-1232 and navigation_screen.dart:3014-3026, 3080-3086; neither _handleLeaveGroup nor _handleGroupNotFound clears watchEtaAt, watchExtendedMinutes, or _pendingWatchExtendMinutes"
wrong_part: ""
reason: "resetWatchEta() was implemented specifically to clear local watch ETA extension state when a group session ends or watch link is revoked, but it has zero callers anywhere. Leaving or losing a group session during navigation leaves watchExtendedMinutes and pending deltas active across subsequent group sessions."
verified_removable_lines: 0
```

```yaml
id: XDEAD-02
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/massif_offline_pack_service.dart:222-228)"
proof_check: "git grep -n --untracked -w syncMassifDelta / computeMassifDeltaPlan / MassifDeltaPlan / hasChanges -- app web db plugins scripts Makefile .github contracts fixtures deploy -> MassifDeltaPlan, computeMassifDeltaPlan, syncMassifDelta matched only massif_offline_pack_service.dart and app/test/services/massif_delta_sync_test.dart; hasChanges matched only massif_offline_pack_service.dart:236"
guards_checked: "Checked all MassifOfflinePackService callers in app/lib/routes/settings_offline_regions_screen.dart:1414-1480 and trail_getting_there_card.dart:103-210; production UI only calls downloadMassifPack and estimateMassifPack. Not covered by §3 known decisions (DI-1/3/7/13, DJ-1..15)"
wrong_part: ""
reason: "The massif delta-sync API (MassifDeltaPlan, computeMassifDeltaPlan, syncMassifDelta) is only exercised by unit tests and never wired to production UI, while MassifDeltaPlan.hasChanges (1 line) has zero callers anywhere. Downgraded from medium to low because it causes no runtime bug or desync (and only the 1 dead getter line counts toward verified_removable_lines since the rest is test-only)."
verified_removable_lines: 1
```

```yaml
id: XDEAD-03
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/theme/outdoor_tokens.dart:198-210)"
proof_check: "git grep -n --untracked -w shouldSuggestSunMode -- app web db plugins scripts Makefile .github contracts fixtures deploy -> matched only app/lib/theme/outdoor_tokens.dart:198 and app/test/theme/outdoor_tokens_test.dart:170-205"
guards_checked: "Checked SunMode/sunMode references across app/lib/; manual Sun Mode toggle is wired in gps_diagnostics_sheet.dart and settings_appearance_screen.dart, while shouldSuggestSunMode has zero production callers. DI-10 is not in §3 known-decisions list"
wrong_part: ""
reason: "shouldSuggestSunMode (13 lines) is implemented and unit-tested in outdoor_tokens_test.dart but never called by navigation_screen.dart or any production widget. Downgraded from medium to low as a small test-only helper with no runtime failure."
verified_removable_lines: 0
```

```yaml
id: XDEAD-04
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/ble/ble_mesh_engine.dart:24-29)"
proof_check: "git grep -n --untracked -w on kTraseeMeshServiceUuid, kTraseeCharSyncReadUuid, kTraseeCharMeshIngressUuid, and kTraseeServiceDataUuid16 across app web db plugins scripts Makefile .github contracts fixtures deploy -> matched only ble_mesh_engine.dart:25-29; native BleProximityPlugin.kt and BleProximityPlugin.swift define their own literal UUIDs"
guards_checked: "Checked Android Kotlin (BleProximityPlugin.kt:1902-1908), iOS Swift (BleProximityPlugin.swift:14-17), and Dart (ble_mesh_protocol.dart:206); none reference the 4 Dart constants"
wrong_part: ""
reason: "All four BLE GATT UUID / 16-bit ServiceData constants in ble_mesh_engine.dart have zero references anywhere in Dart (production or tests), as native plugins hardcode their own copies."
verified_removable_lines: 5
```
