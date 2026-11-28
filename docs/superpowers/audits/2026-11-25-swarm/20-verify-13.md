# Adversarial Verification — Batch 13 (`PLAN-34`..`SAFE-13`)

```yaml
id: PLAN-34
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (app/lib/util/route/multi_day_stage_splitter.dart:93-97,118-125)"
proof_check: "git grep -n --untracked -w 'RidgeSunsetCalculator' -- app web db plugins scripts .github Makefile -> 13 matches: adapter class + usage in multi_day_stage_splitter.dart:93,94,443,587, doc comments in route_weather_timeline_service.dart:49,259,314 and trip_assistant_scorer.dart:100,310, plus 4 test lines"
guards_checked: "Checked app/lib/util/navigation/ridge_sunset_calculator.dart (exports top-level computeLocalRidgeSunset and RidgeSunsetResult, no RidgeSunsetCalculator class); checked route_weather_timeline_service.dart and trip_assistant_scorer.dart (both call computeLocalRidgeSunset directly despite [RidgeSunsetCalculator] docstrings)"
wrong_part: ""
reason: "Verbatim quotes and grep match. Local adapter RidgeSunsetCalculator in multi_day_stage_splitter.dart creates naming confusion with ridge_sunset_calculator.dart and allocates DemTileGrid() per call when dem is null; appropriate as info L5 naming cleanup."
verified_removable_lines: 0
```

```yaml
id: PLAN-35
verdict: CONFIRMED
verified_severity: info
quote_check: "PASS (app/lib/components/route_planner/route_anchor_sheet.dart:122-131)"
proof_check: "git grep -n --untracked 'onTap: (_) => {' -- app/lib/components/route_planner/route_anchor_sheet.dart -> 1 match at line 122"
guards_checked: "Checked TabBar.onTap signature (void Function(int)?); the arrow + set-literal evaluates the collection-if and calls _sheetController.animateTo(...) before discarding the constructed Set<Set<Future<void>>>, so behavior still works and this is a pure L6 style cleanup"
wrong_part: ""
reason: "Verbatim quote confirmed at lines 122-131. Replacing => { ... } with a block body (_) { ... } avoids allocating a temporary set literal; severity info per rubric."
verified_removable_lines: 0
```

```yaml
id: SAFE-01
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:449-458,480-487,670-680)"
proof_check: "git grep -n --untracked -w 'accelRegistered' -- app web db plugins scripts .github Makefile -> only MountainMotionPlugin.kt:95,450,451,458,481,482,488,636,638; unregisterAccelSafe (lines 635-640) is called only in armStationaryWakeInternal (when significantMotionSensor != null, line 468) and stopAllInternal (line 494)"
guards_checked: "Checked navigation_screen.dart:767-771 (state != stationaryCabanaSleep calls _motionChannel.startStepMonitoring()); checked significantTriggerListener (line 218 calls startStepMonitoringInternal() after sigMotionArmed resets accelRegistered=false at line 468); checked BATCH_REPORT_LATENCY_US = 5_000_000 at line 935"
wrong_part: ""
reason: "When armStationaryWakeInternal falls back to wakeSentinelMode with accelRegistered == false (e.g., requestTriggerSensor returns false or accel was not yet registered without significantMotionSensor), it registers accel without BATCH_REPORT_LATENCY_US. On step_wake, wakeSentinelMode clears without unregistering, so subsequent startStepMonitoringInternal() skips registration because accelRegistered is still true, leaving accel unbatched. Downgraded from high to medium per §6 rubric: rare-device/trigger-failure fallback causing state desync and battery waste rather than normal-use bug, O(n) GPS work, or lost SOS."
verified_removable_lines: 0
```

```yaml
id: SAFE-02
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/ble/sos_crypto_and_outbox.dart:1661-1664,1751-1762)"
proof_check: "git grep -n --untracked -w '_makeRelayRoom' -- app web db plugins scripts .github Makefile -> only sos_crypto_and_outbox.dart:1660,1661,1684; applyVerifiedResolution (lines 1716-1765) writes _relayById[normId] at line 1752 without calling _makeRelayRoom()"
guards_checked: "Checked navigation_screen.dart:3707-3732 (_onBleSosResolvedReceived calls applyVerifiedResolution without expectedClaimHashHex) and ble_mesh_engine.dart:1183-1189; checked sos_mule_hold_test.dart (only tests upsertRelayedAlert eviction). When existing == null and expectedClaimHashHex == null, applyVerifiedResolution skips claim-hash verification and inserts directly into _relayById, bypassing kRelayQueueMax = 200 until 6h expiry."
wrong_part: ""
reason: "Verbatim quotes and search proof confirmed; concrete path via incoming PKT_SOS_RESOLVED for unknown clientSosId bypasses the kRelayQueueMax = 200 cap. Severity medium per §6 rubric."
verified_removable_lines: 0
```

```yaml
id: SAFE-03
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/ble/sos_crypto_and_outbox.dart:193,274,824,1822)"
proof_check: "wc -l app/lib/services/ble/sos_crypto_and_outbox.dart -> 1883 lines"
guards_checked: "Verified file mixes SosOriginCredentials/Lamport crypto (lines 14-270), 4 model classes (lines 272-817), disk store SosOutboxAndRelayStore (lines 824-1820), and JSON coercers (lines 1822-1883); houses both SAFE-02 and SAFE-08"
wrong_part: ""
reason: "1883-line safety-critical SOS god file mixing crypto, data models, atomic disk I/O, and relay queue eviction; medium per §6 rubric."
verified_removable_lines: 0
```

```yaml
id: SAFE-04
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/components/navigation/sos_banner_and_dialog.dart:167,667,991,1304)"
proof_check: "wc -l app/lib/components/navigation/sos_banner_and_dialog.dart -> 1750 lines"
guards_checked: "Verified file combines SOS trigger dialog, floating SOS button, nearest Salvamont card, shared coords/phone blocks, and both active and responder banners; houses 4 open-coded distance formatters (SAFE-07)"
wrong_part: ""
reason: "1750-line SOS UI god file bundling distinct dialogs, banners, and shared primitives; medium per §6 rubric."
verified_removable_lines: 0
```

```yaml
id: SAFE-05
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/sos/sos_controller.dart:22,59,140)"
proof_check: "wc -l app/lib/services/sos/sos_controller.dart -> 1472 lines; git grep confirmed _pollOp (1147), _keepaliveOp (1183), _bleKeepaliveOp (1243), applyBleAck (1428), cancel (590)"
guards_checked: "Verified file combines 6 top-level Riverpod providers (lines 22-79), MySosState (lines 81-118), and MySosController dual-lane FSM, polling, HTTP/BLE keepalives, and BLE ack handling (lines 140-1472)"
wrong_part: ""
reason: "1472-line SOS state-machine god file combining Riverpod wiring with concurrency lanes, timers, and network/BLE orchestration; medium per §6 rubric."
verified_removable_lines: 0
```

```yaml
id: SAFE-06
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/ble/ble_mesh_protocol.dart:127,277,1137)"
proof_check: "wc -l app/lib/services/ble/ble_mesh_protocol.dart -> 1411 lines"
guards_checked: "Verified wire sync framing/digest (lines 17-269), GroupBleCipher + 4 packet codecs + _computeIntegrity4B (lines 271-1075), and BlePacketDeduplicator (lines 1077-1411)"
wrong_part: ""
reason: "1411-line file with 3 clear cohesive seams (framing, codecs, deduplicator); low severity per §6 rubric."
verified_removable_lines: 0
```

```yaml
id: SAFE-07
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/components/navigation/sos_banner_and_dialog.dart:1142-1146,1339-1343,1535-1537,1602; app/lib/services/sos/incoming_sos_bus.dart:309-312; app/lib/util/format.dart:42-56)"
proof_check: "git grep -n --untracked -E 'toStringAsFixed\\([12]\\).*km|formatSosDistance' -- app/lib/components/navigation/sos_banner_and_dialog.dart app/lib/services/sos/incoming_sos_bus.dart -> exact 5 matches (4 inline in sos_banner_and_dialog.dart:1144,1341,1536,1602 + formatSosDistance at incoming_sos_bus.dart:309)"
guards_checked: "Checked formatSosDistance callers (incoming_sos_screen.dart:351, trail_live_service.dart:211, incoming_sos_bus_test.dart:232-235); note formatSosDistance uses locale-aware NumberFormat('0.0', localeName) whereas the 4 inline copies hardcode toStringAsFixed(1)/(2) and 3 omit isFinite guards"
wrong_part: ""
reason: "5 duplicated distance formatters across SOS UI/bus alongside util/format.dart:formatDistance with decimal-precision, locale, and finite-guard drift; medium per §6 rubric (3+ duplicated places)."
verified_removable_lines: 6
```

```yaml
id: SAFE-08
verdict: CONFIRMED
verified_severity: medium
quote_check: "PASS (app/lib/services/ble/sos_crypto_and_outbox.dart:1342-1345,1363-1366; app/lib/services/outbox/live_outbox_store.dart:579-586; app/lib/services/group_session_store.dart:231-234)"
proof_check: "git grep -n --untracked -E 'writeAsString.*flush: true' -- app web db plugins scripts .github Makefile -> 18 matches including sos_crypto_and_outbox.dart:1344,1365, group_session_store.dart:233, live_outbox_store.dart:585 (plus nav_session_persistence.dart:700, planner_poi_service.dart:754, route_weather_timeline_service.dart:992, trail_highlights_repository.dart:281, trail_live_service.dart:505, trail_nearby_places_service.dart:904); _quarantine duplicated at sos_crypto_and_outbox.dart:1092-1117 and live_outbox_store.dart:592-617"
guards_checked: "Inspected all 4 cited blocks plus both 26-line _quarantine implementations; nearly identical atomic write-tmp-rename and .corrupt quarantine logic"
wrong_part: ""
reason: "Atomic temp-file+rename and corrupt-file quarantine logic duplicated across 3+ persistence stores; medium per §6 rubric."
verified_removable_lines: 30
```

```yaml
id: SAFE-09
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/navigation/sos_signal_card.dart:24-34; app/lib/services/sos/incoming_sos_bus.dart:289-305)"
proof_check: "git grep -n --untracked -E '6371000|SphericalGreatCircle' -- app/lib/components/navigation/sos_signal_card.dart app/lib/services/sos/incoming_sos_bus.dart app/lib/util/gpx/conversion.dart -> 5 matches (lines 25, 303, 70, 83, 109); git grep -w 'ml' -- app/lib/services/sos/incoming_sos_bus.dart -> only lines 10, 303, 304"
guards_checked: "Checked util/navigation/nav_fix.dart:92-103 (pure-Dart navDistanceM); sosDistanceMeters has 3 callers (incoming_sos_screen.dart:192, incoming_sos_bus.dart:489, trail_live_service.dart:671) so keeping a null/finite-guarded sosDistanceMeters backed by navDistanceM drops the maplibre import, while _signalHaversineM is directly replaceable by navDistanceM"
wrong_part: ""
reason: "Verbatim quotes and proof confirmed; small geo-distance duplication and removable maplibre import in incoming_sos_bus.dart. Low severity per §6 rubric."
verified_removable_lines: 12
```

```yaml
id: SAFE-10
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/navigation/sos_signal_card.dart:40-54; app/lib/components/navigation/sos_banner_and_dialog.dart:282-286)"
proof_check: "git grep -n --untracked -w 'elevationM' -- app/lib/components/navigation/sos_signal_card.dart -> only lines 43 and 53; also checked app/test (passed in sos_calm_screen_test.dart:237 and gsm_no_terrain_test.dart:54, never read)"
guards_checked: "Read _SosSignalCardState (lines 64-200) and confirmed findBestGsm112SignalSpot (lines 134-140) does not accept elevationM; field is write-only"
wrong_part: ""
reason: "SosSignalCard.elevationM is accepted in constructor and passed by SosTriggerDialog (and 2 tests) but never read anywhere in SosSignalCard or _SosSignalCardState; low severity per §6 rubric."
verified_removable_lines: 3
```

```yaml
id: SAFE-11
verdict: PARTLY
verified_severity: low
quote_check: "PASS (app/lib/services/sos/sos_radio.dart:31-55)"
proof_check: "git grep -n --untracked -E 'sosRadioProvider|SosRadioRouter' -- app web db plugins scripts .github Makefile -> sos_controller.dart:50,51,60,282,300, sos_radio.dart:31,32, sos_single_owner_test.dart:319; git grep -w 'unregister' -- app web db plugins scripts .github Makefile -> only sos_radio.dart:53 (plus unrelated vendor tiptap_flutter); git grep -w 'register' -- app/lib app/test -> only sos_radio.dart:41 for SosRadioRouter; git grep -w '_airSubs' -> used at sos_radio.dart:44,62,66,67 via watchAir() called at sos_controller.dart:301"
guards_checked: "Checked sos_controller.dart:50-52 (sosRadioProvider has no ref.onDispose and SosRadioRouter has no dispose() to close _air or cancel _airSubs) and sos_controller.dart:298-307 (_watchAir calls radio.watchAir() which populates _airSubs[_fallback]); sosRadioProvider is a non-autoDispose singleton Provider"
wrong_part: "Drop the claim that `_airSubs` is dead: `_airSubs` stores the active `StreamSubscription<bool>` for `_fallback.airState` created by `watchAir()` -> `_watch(_fallback)` (`sos_controller.dart:301`, `sos_radio.dart:65-75`)."
reason: "register, unregister, and _override are dead (0 callers in production or tests), and SosRadioRouter._air / _airSubs lack dispose(), but _airSubs IS used in production for _fallback.airState forwarding. Downgraded from medium to low per §6 rubric: dead override API and cleanup on a singleton provider."
verified_removable_lines: 18
```

```yaml
id: SAFE-12
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/ble/ble_mesh_engine.dart:143-146,196-199)"
proof_check: "git grep -n --untracked -E 'onGroupPosCallback|onSosAlertCallback|onSosAckCallback|onSosResolvedCallback' -- app web db plugins scripts .github Makefile -> all 12 matches are internal to ble_mesh_engine.dart (143-146, 196-199, 1065, 1115, 1151, 1200)"
guards_checked: "Checked all BleMeshEngine(...) constructor call sites across app/lib and app/test; none pass any of the 4 callbacks (all consumers listen to on*Received streams)"
wrong_part: ""
reason: "All 4 constructor callbacks and fields in BleMeshEngine have zero callers anywhere in app/lib or app/test; dead code, low severity per §6 rubric."
verified_removable_lines: 12
```

```yaml
id: SAFE-13
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/ble/ble_mesh_engine.dart:274-277,657-665)"
proof_check: "git grep -n --untracked -E 'radioModeListenable|sosPowerPhaseListenable|clearLocalSosAlert' -- app web db plugins scripts .github Makefile -> only their 3 definitions in ble_mesh_engine.dart:274,276,657"
guards_checked: "Checked all BleMeshEngine references across app/lib and app/test; zero callers use radioModeListenable, sosPowerPhaseListenable, or clearLocalSosAlert (stopLocalSosAlert is used instead)"
wrong_part: ""
reason: "Dead public getters and method in BleMeshEngine with zero callers across repository; low severity per §6 rubric."
verified_removable_lines: 13
```
