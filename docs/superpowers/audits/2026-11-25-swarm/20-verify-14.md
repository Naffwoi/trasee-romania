# Verification Batch 14 (`SAFE-14`..`TRAIL-01`)

```yaml
id: SAFE-14
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/power/mountain_motion_channel.dart:7-14, 208-212; app/lib/services/power/mountain_power_engine.dart:246-256)"
proof_check: "git grep -n --untracked '\"battery\"' -- app/android app/ios -> empty; git grep -n --untracked -w 'battery' -- app/lib/services/power -> only channel enum/switch (lines 10, 210) and engine case (line 246); git grep -n --untracked 'battery' -- app/android app/ios app/test/services/power -> native plugins only emit batteryPercent in getBatterySnapshot/getBatteryHealthStatus, and tests only test getBatterySnapshot."
guards_checked: "Checked Android MountainMotionPlugin.kt, iOS MountainMotionPlugin.swift, navigation_screen.dart:993-1016, and app/test/services/power/mountain_motion_channel_test.dart. Battery updates are polled via getBatterySnapshot() every 15s; no native push event with kind=='battery' exists."
wrong_part: ""
reason: "Verbatim quotes and zero-emitter proofs hold across Dart, Kotlin, Swift, and tests. Dead enum/switch/case branch is safe to remove or implement; low severity."
verified_removable_lines: 12
```

```yaml
id: SAFE-15
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/sos/sos_sender.dart:725-726)"
proof_check: "git grep -n --untracked -w 'isStillActiveOnServer' -- app web db plugins scripts -> only definition at sos_sender.dart:725 and doc-comment ref [isStillActiveOnServer] at sos_sender.dart:731."
guards_checked: "Checked entire repo including tests; superseded by serverStatusOf."
wrong_part: ""
reason: "Method has zero callers in production or test code; verbatim quote matches."
verified_removable_lines: 2
```

```yaml
id: SAFE-16
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/sos/incoming_sos_bus.dart:18-20)"
proof_check: "git grep -n --untracked -w 'sse' -- app/lib/services/sos app/test/services/sos -> only comment line 18 and enum line 20; git grep -n --untracked 'IncomingSosSource' -- app web db plugins scripts -> only .ble and .server constructed or tested."
guards_checked: "Checked all references to IncomingSosSource across app/lib and app/test; tryParsePayload falls back to IncomingSosSource.server and nothing produces 'sse'. Not listed in §3 known decisions."
wrong_part: ""
reason: "IncomingSosSource.sse is documented as not produced yet and has zero constructors or switch branches anywhere. Removing ', sse' does not remove a full line."
verified_removable_lines: 0
```

```yaml
id: SAFE-17
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/ble/sos_crypto_and_outbox.dart:212-214, 265-269)"
proof_check: "git grep -n --untracked -E 'verifyPreimage\\(|verifyBytes\\(|clientSosIdBytes|sosSecretBytes|sosClaimHashBytes' -- app/lib app/test -> verifyPreimage, verifyBytes, clientSosIdBytes have 0 callers; sosSecretBytes and sosClaimHashBytes are read only in app/test/services/ble_mesh_protocol_test.dart:26,27,34,39,41."
guards_checked: "Also checked _clientSosIdBytes, _sosSecretBytes, _sosClaimHashBytes fields in sos_crypto_and_outbox.dart:196-214,257-260; they are only written in the private constructor and read by those getters."
wrong_part: ""
reason: "verifyPreimage, verifyBytes, and clientSosIdBytes (plus _clientSosIdBytes backing field/param) are completely dead (~9 removable lines); sosSecretBytes and sosClaimHashBytes are test-only (excluded from removable count)."
verified_removable_lines: 9
```

```yaml
id: SAFE-18
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:375-420)"
proof_check: "git grep -n --untracked -w 'RescueCoordinatesAndSignalCard' -- app web db plugins scripts -> in Dart only defined at rescue_coordinates_and_signal_card.dart:376-377 and constructed in app/test/components/sos_112_and_waze_photo_test.dart:15 (web/ match is an unrelated Svelte component)."
guards_checked: "Checked SosHereCard in rescue_coordinates_and_signal_card.dart:32-62 (does not accept trailPoints) and sos_112_and_waze_photo_test.dart:10-25 (does not pass trailPoints)."
wrong_part: ""
reason: "Dart wrapper RescueCoordinatesAndSignalCard has zero production callers and silently drops trailPoints; only its unused trailPoints param/field (2 lines) are dead without updating the test."
verified_removable_lines: 2
```

```yaml
id: SAFE-19
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/ble/ble_mesh_engine.dart:80-83, 95-97)"
proof_check: "git grep -n --untracked -w 'advertiseError' -- app web db plugins scripts -> populated by BleProximityPlugin.kt:229 and BleProximityPlugin.swift:130-140, parsed in BleNativeState.fromMap at ble_mesh_engine.dart:95-96, and only read in app/test/services/sos/ble_shared_engine_test.dart:266,268."
guards_checked: "Checked _confirmAdvertising and advertiseState handling in ble_mesh_engine.dart; production Dart never reads BleNativeState.advertiseError."
wrong_part: ""
reason: "Verbatim quotes and test-only status in Dart hold; low severity cleanup or diagnostic logging opportunity."
verified_removable_lines: 0
```

```yaml
id: SAFE-20
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/ble/ble_mesh_protocol.dart:566-589, 609-610)"
proof_check: "git grep -n --untracked -w 'batteryCritical' -- app web db plugins scripts -> only protocol class (566, 589, 609, 752) and app/test/services/ble_mesh_protocol_test.dart:185,210."
guards_checked: "Checked SosSender.blePacketFor (sos_sender.dart:160-175) and all BleSosAlertPacket constructions; batteryCritical is never passed or read in production."
wrong_part: ""
reason: "Wire bit is implemented and unit-tested in BleSosAlertPacket but never wired or read in production Dart; low severity."
verified_removable_lines: 0
```

```yaml
id: SAFE-21
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/ble/ble_mesh_protocol.dart:958-960)"
proof_check: "git grep -n --untracked -w 'statusCancelled' -- app web db plugins scripts -> only ble_mesh_protocol.dart:959, 983, 987, 1025."
guards_checked: "Checked MySosController._broadcastResolvedPacket (sos_controller.dart:707) and all BleSosResolvedPacket call sites across app/lib and app/test; only default statusResolved (0x01) is ever constructed."
wrong_part: ""
reason: "BleSosResolvedPacket.statusCancelled (0x02) is only referenced in encode/decode validation and never constructed in production or tests; low severity."
verified_removable_lines: 1
```

```yaml
id: SAFE-22
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/ble/nearby_peer_counter.dart:26, 39-48, 78-87)"
proof_check: "git grep -n --untracked -w 'record' -- app/lib/services/ble/ble_mesh_engine.dart -> called at lines 962 (peerSeen), 973 (frame/packet), 984 (syncBuffer)."
guards_checked: "Checked BleProximityPlugin.kt:1278-1292 and BleProximityPlugin.swift:22,765-770: native plugins throttle peerSeen to once per 10s per peerId (and Android caps peerLastSeenEmitMs at 256), and NearbyPeerCounter has a 2-minute TTL with a 15s cleanup timer. However, frame/packet and syncBuffer events call record() without throttling, rotating MACs can grow _lastSeenByPeer within the 2-min window without a cap, and _evictExpiredAt unconditionally runs both removeWhere and updateAll on every record() call."
wrong_part: ""
reason: "Mechanics and quotes are exact, but severity is re-graded from medium to low because native 10s peerSeen throttling and the 2-minute TTL keep normal mountain peer counts tiny; still a valid simplification/defensive cap."
verified_removable_lines: 0
```

```yaml
id: SAFE-23
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/sos/incoming_sos_bus.dart:198-200, 244-255, 376; app/lib/services/sos/sos_sender.dart:145-157)"
proof_check: "git grep -n --untracked -E '_known|_resolved|_resolvedKeys|_watches' -- app/lib/services/sos/incoming_sos_bus.dart app/lib/services/sos/sos_sender.dart -> confirmed all usages; dismiss() never removes from _known, _resolved and _resolvedKeys have no eviction/cap, and _watches.putIfAbsent at sos_sender.dart:319 has no corresponding stop/remove."
guards_checked: "Checked all mutations of _known, _resolved, _resolvedKeys in incoming_sos_bus.dart and _watches in sos_sender.dart; no TTL or cap exists on any of them."
wrong_part: ""
reason: "All four session-lifetime collections lack pruning/cleanup; per-session SOS volume is small, so low severity."
verified_removable_lines: 0
```

```yaml
id: SAFE-24
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt:133-146; app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:443-459)"
proof_check: "git grep -n --untracked -E 'openRawResourceFd|ensureStepCounterRegistered' -- app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt -> exact matches; git grep -n --untracked -w 'startStepMonitoring' -- app/lib -> callers at navigation_screen.dart:770,1003 and step_permission_prompt.dart:16,42 ignore the returned Boolean."
guards_checked: "Checked MainActivity.stopSosAlarm() (lines 181-192, only closes sosPlayer/sosVibrator, not afd on throw) and MountainMotionPlugin.ensureStepCounterRegistered() (lines 367-381, sets stepRegistered=true before startStepMonitoringInternal returns accelRegistered)."
wrong_part: ""
reason: "Both resource-leak on exception in MainActivity.kt and misleading false return when stepCounterSensor succeeds without accelSensor in MountainMotionPlugin.kt are verified; low severity since callers currently ignore the bool and R.raw.sos_alarm failures are rare."
verified_removable_lines: 0
```

```yaml
id: SAFE-25
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/services/ble/sos_crypto_and_outbox.dart:1822-1883; app/lib/models/live/trail_live_models.dart:12-91; app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:722-754; app/ios/Runner/MountainMotionPlugin.swift:482-506)"
proof_check: "git grep -n --untracked -E 'readBatterySnapshot|readBatteryHealthStatus' -- app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt app/ios/Runner/MountainMotionPlugin.swift -> exact matches; direct inspection confirms 6 identical JSON coercion helpers across sos_crypto_and_outbox.dart and trail_live_models.dart."
guards_checked: "Checked imports of trail_live_models.dart (only dart:convert and dart:math); extracting shared JSON coercion helpers introduces no circular dependency."
wrong_part: ""
reason: "All 6 JSON coercion helpers (~62 lines) are duplicated verbatim between sos_crypto_and_outbox.dart and trail_live_models.dart, and both native plugins duplicate battery level/low-power reads across two methods; low severity."
verified_removable_lines: 55
```

```yaml
id: SAFE-26
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/navigation/sos_banner_and_dialog.dart:797-809; app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:99-100, 187-200; app/lib/routes/incoming_sos_screen.dart:525-541)"
proof_check: "git grep -n --untracked 'hideCurrentSnackBar' -- app/lib/components/navigation app/lib/routes/incoming_sos_screen.dart -> matches all 3 SOS widgets (plus group_sheet.dart:674)."
guards_checked: "Checked _formatCoordPair usages in rescue_coordinates_and_signal_card.dart (only called once at line 218, forwarding straight to formatSosCoordPair)."
wrong_part: ""
reason: "Identical Clipboard.setData + context.mounted + hideCurrentSnackBar/showSnackBar pattern in 3 SOS widgets and trivial 2-line _formatCoordPair wrapper; low severity."
verified_removable_lines: 14
```

```yaml
id: SAFE-27
verdict: CONFIRMED
verified_severity: low
quote_check: "PASS (app/lib/components/navigation/my_sos_overlay.dart:187-214)"
proof_check: "git grep -n --untracked -w 'resolveNearestSalvamont' -- app/lib/components/navigation/my_sos_overlay.dart -> line 208 inside Widget build()."
guards_checked: "Checked salvamont_ro.json (108 points, 42 services) and MySosOverlay.build (lines 189-191 short-circuit with SizedBox.shrink when sos.active == null && !sos.failed && !sos.submitting). While an SOS is active/submitting/failed, any rebuild from mySosProvider, onlineStatusProvider, localeProvider, or salvamontDatasetProvider recomputes resolveNearestSalvamont."
wrong_part: ""
reason: "Short-circuit prevents work when idle, but during an active SOS resolveNearestSalvamont runs synchronously on every Riverpod rebuild instead of being memoized; low severity."
verified_removable_lines: 0
```

```yaml
id: TRAIL-01
verdict: CONFIRMED
verified_severity: high
quote_check: "PASS (app/lib/services/trail_highlights_repository.dart:373-378, 882-921)"
proof_check: "Direct read of trail_highlights_repository.dart:42-59, 214-224, 370-378, 635-643, 703-715, 790-799, 849-857, 872-921."
guards_checked: "Checked _serialized (only serializes individual disk ops, released immediately after loadPendingActions() at line 883) and _inFlightSync (only deduplicates concurrent syncPending() calls, does not block _enqueuePending in addHighlight/addTip/uploadTrailViewPhoto/vote). Also note addTip (line 674) and vote (line 834) on pending-hl-* IDs skip network calls and immediately call _enqueuePending without waiting, and trailHighlightsRepositoryProvider auto-triggers syncPending() on onlineStatusProvider false->true."
wrong_part: ""
reason: "Classic TOCTOU outbox overwrite: _runSyncPending snapshots the outbox, awaits network I/O outside _serialized, and blindly overwrites the entire outbox file with remaining, silently dropping any offline actions enqueued via _enqueuePending during the flush. High severity (silent user data loss in normal flaky-connectivity use)."
verified_removable_lines: 0
```
