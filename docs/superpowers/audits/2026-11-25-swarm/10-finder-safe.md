# Wave L Audit — Finder F-SAFE

Scope:
- `app/lib/services/sos/**`
- `app/lib/services/ble/**`
- `app/lib/components/navigation/sos_*`, `my_sos_overlay.dart`, `rescue_coordinates_and_signal_card.dart`
- `app/lib/routes/incoming_sos_screen.dart`
- `app/android/.../MainActivity.kt`, `MountainMotionPlugin.kt`
- `app/ios/Runner/AppDelegate.swift`, `MountainMotionPlugin.swift`

Lenses applied: L1–L4 (L5 only where an L1–L4 defect exposes a correctness/battery/safety bug).
Total findings: 27 (hard cap: 40).

## Native MethodChannel / EventChannel Cross-Check Matrix

| Channel | Method / Event | Android (`MainActivity.kt` / `MountainMotionPlugin.kt`) | iOS (`AppDelegate.swift` / `MountainMotionPlugin.swift`) | Dart Caller (`app/lib/**`) | Status |
|---|---|---|---|---|---|
| `user_ca` | `getUserCaCertificates` | `MainActivity.kt:65` | not registered | `user_ca_trust.dart:75,80` (Android-gated) | Match |
| `sos_alarm` | `start`, `stop`, `setLockScreen(show)`, `requestDismissKeyguard`, `canUseFullScreenIntent` | `MainActivity.kt:75-89` | `AppDelegate.swift:59-67` (lock-screen/keyguard no-op; `canUseFullScreenIntent` -> `true`) | `incoming_sos_bus.dart:534-550` | Match |
| `mountain_motion` | `startStepMonitoring`, `armStationaryWakeTrigger`, `stop`, `getBatterySnapshot`, `getBatteryHealthStatus`, `requestIgnoreBatteryOptimizations`, `hasStepPermission`, `canRequestStepPermission`, `requestStepPermission`, `startAttitude(periodMs)`, `stopAttitude`, `startBarometer`, `stopBarometer`, `setScreenKeepOn(keepOn)`, `pulseWakeScreenForTurn(durationMs)` | `MountainMotionPlugin.kt:393-439` | `MountainMotionPlugin.swift:90-150` | `mountain_motion_channel.dart:228-389` | Match (see `SAFE-01`, `SAFE-24` for fallback/return drift) |
| `mountain_motion/events` | `kind: "steps" \| "baro" \| "rot" \| "step_wake" \| "motion_sample"` | `MountainMotionPlugin.kt:83,162,197,212,675,698` | `MountainMotionPlugin.swift:172,179,217,224,397,471` | `mountain_motion_channel.dart:168-212` | Drift: Dart also handles `"battery"` (`SAFE-14`), which neither native plugin emits |

---

```yaml
id: SAFE-01
lens: L4
title: "MountainMotionPlugin.kt wakeSentinelMode leaves accelerometer unbatched forever after step_wake"
where:
  - "app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:443-459"
  - "app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:480-489"
  - "app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:667-685"
quote: |
  // MountainMotionPlugin.kt:449-458
          val accel = accelSensor ?: return false
          if (!accelRegistered) {
              accelRegistered = sm.registerListener(
                  this,
                  accel,
                  SensorManager.SENSOR_DELAY_NORMAL,
                  BATCH_REPORT_LATENCY_US,
              )
          }
          return accelRegistered
  // MountainMotionPlugin.kt:480-487
          val accel = accelSensor ?: return false
          if (!accelRegistered) {
              accelRegistered = sm.registerListener(
                  this,
                  accel,
                  SensorManager.SENSOR_DELAY_NORMAL,
              )
          }
  // MountainMotionPlugin.kt:670-680
                  if (consecutiveImpactSamples >= 2) {
                      wakeSentinelMode = false
                      consecutiveImpactSamples = 0
                      emitOnMain(
                          mapOf(
                              "kind" to "step_wake",
                              "stepBandVariance" to (linear * linear),
                              "isMovingHardware" to true,
                          ),
                      )
                  }
proof:
  - cmd: "git grep -n --untracked -w 'accelRegistered' -- app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt"
    out: |
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:95:    private var accelRegistered = false
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:450:        if (!accelRegistered) {
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:451:            accelRegistered = sm.registerListener(
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:481:        if (!accelRegistered) {
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:482:            accelRegistered = sm.registerListener(
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:636:        if (accelRegistered) {
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:638:            accelRegistered = false
checked: "Read MountainMotionPlugin.kt:207-220,443-489,635-705 and MountainPowerEngine.dart:257-261."
cost: "On Android devices without TYPE_SIGNIFICANT_MOTION, armStationaryWakeInternal() registers the accelerometer without BATCH_REPORT_LATENCY_US (continuous wake-ups). Unlike significantTriggerListener (line 218), wakeSentinelMode only sets wakeSentinelMode = false without calling unregisterAccelSafe(sm) + startStepMonitoringInternal(). When Dart then calls startStepMonitoring() upon waking, `if (!accelRegistered)` is false, so the accelerometer stays unbatched at ~5 Hz for the rest of the hike instead of using the 5s hardware FIFO."
fix: "In onSensorChanged when wakeSentinelMode triggers (line 670), call `sensorManager?.let(::unregisterAccelSafe)` and `startStepMonitoringInternal()` (matching significantTriggerListener at line 218), or unregister before re-registering when switching between batched and unbatched modes."
effort: S
severity: high
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-02
lens: L4
title: "SosOutboxAndRelayStore.applyVerifiedResolution bypasses kRelayQueueMax = 200 cap"
where:
  - "app/lib/services/ble/sos_crypto_and_outbox.dart:1659-1664"
  - "app/lib/services/ble/sos_crypto_and_outbox.dart:1751-1763"
quote: |
  // upsertRelayedAlert (1661-1664):
      if (!_makeRelayRoom()) return null;
      _relayById[normId] = created;
      await _persist();
      return created;
  // applyVerifiedResolution (1751-1763):
      } else {
        _relayById[normId] = RelayedSosEntry(
          clientSosId: normId,
          sosClaimHash: derivedHash,
          status: 'resolved',
          sosClaimSecret: normSecret,
          lat: 0.0,
          lon: 0.0,
          packetEpochSec: resolvedEpochSec,
          receivedAtEpochSec: nowSec,
        );
      }
proof:
  - cmd: "git grep -n --untracked -w '_makeRelayRoom' -- app/lib/services/ble/sos_crypto_and_outbox.dart"
    out: |
      app/lib/services/ble/sos_crypto_and_outbox.dart:1661:    if (!_makeRelayRoom()) return null;
      app/lib/services/ble/sos_crypto_and_outbox.dart:1684:  bool _makeRelayRoom() {
checked: "Read sos_crypto_and_outbox.dart:1588-1765 and verified navigation_screen.dart:3720 calls applyVerifiedResolution on incoming BLE resolved packets."
cost: "When a BLE peer sends PKT_SOS_RESOLVED for an id not yet in _relayById (where expectedClaimHashHex is null so preimage check is skipped), applyVerifiedResolution inserts into _relayById without calling _makeRelayRoom(), allowing _relayById and wanderer_sos_relay_outbox.json to exceed the 200-entry cap."
fix: "Call `if (!_makeRelayRoom()) return false;` before inserting into `_relayById[normId]` in the `else` branch of `applyVerifiedResolution`."
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: SAFE-03
lens: L3
title: "God file sos_crypto_and_outbox.dart (1883 lines) bundles crypto, 4 outbox models, JSON coercers, and disk store"
where:
  - "app/lib/services/ble/sos_crypto_and_outbox.dart:1-1883"
quote: |
  // sos_crypto_and_outbox.dart:193-194 (crypto)
  class SosOriginCredentials {
  // sos_crypto_and_outbox.dart:274 (models)
  class PendingMySosEntry {
  // sos_crypto_and_outbox.dart:824 (disk store)
  class SosOutboxAndRelayStore {
  // sos_crypto_and_outbox.dart:1822 (JSON coercers)
  String? _optStr(Object? raw) {
proof:
  - cmd: "wc -l app/lib/services/ble/sos_crypto_and_outbox.dart"
    out: "    1883 app/lib/services/ble/sos_crypto_and_outbox.dart"
checked: "Read all 1883 lines of sos_crypto_and_outbox.dart and verified imports in ble_mesh_protocol.dart:8-15 and sos_controller.dart:10."
cost: "1883 lines mixing pure Lamport/HKDF crypto primitives (already imported standalone by ble_mesh_protocol.dart), 4 serialized models, an atomic file-backed store with clock-jump shifting, and private JSON coercion helpers."
fix: |
  Split along 3 exact seams (keeping sos_crypto_and_outbox.dart as a thin barrel export or updating imports):
  1. `app/lib/services/ble/ble_sos_crypto.dart` (lines 14-270): constants, hex/constant-time helpers, Lamport claim hash/preimage functions, responder/group key derivation, and `SosOriginCredentials`.
  2. `app/lib/services/ble/sos_outbox_models.dart` (lines 272-817 + 1822-1883): `PendingMySosEntry`, `PendingSosResolve`, `RelayedSosEntry`, `PendingResponderAction`, and shared JSON coercers.
  3. `app/lib/services/ble/sos_outbox_store.dart` (lines 819-1820): `SosOutboxAndRelayStore`.
effort: M
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: SAFE-04
lens: L3
title: "God file sos_banner_and_dialog.dart (1750 lines) bundles shared SOS UI primitives, trigger dialog, and status banners"
where:
  - "app/lib/components/navigation/sos_banner_and_dialog.dart:1-1750"
quote: |
  // sos_banner_and_dialog.dart:167 (trigger dialog)
  class SosTriggerDialog extends StatefulWidget {
  // sos_banner_and_dialog.dart:667 (shared active-coords block)
  class SosActiveCoordsBlock extends StatefulWidget {
  // sos_banner_and_dialog.dart:991 (owner banner)
  class MyActiveSosBanner extends StatelessWidget {
  // sos_banner_and_dialog.dart:1304 (responder banner)
  class NearbySosResponderBanner extends StatelessWidget {
proof:
  - cmd: "wc -l app/lib/components/navigation/sos_banner_and_dialog.dart"
    out: "    1750 app/lib/components/navigation/sos_banner_and_dialog.dart"
checked: "Read all 1750 lines of sos_banner_and_dialog.dart and its 11 import sites in app/lib."
cost: "1750 lines mixing shared SOS widgets/l10n helpers (imported by my_sos_overlay.dart, incoming_sos_screen.dart, sos_signal_card.dart), the full-screen pre-send dialog + Salvamont card, and both active-SOS banners."
fix: |
  Split along 3 exact seams (re-exported from `sos_banner_and_dialog.dart` for zero-breakage migration):
  1. `app/lib/components/navigation/sos_ui_helpers.dart` (lines 26-67, 665-987, 1662-1750): `sosL10nOf`, `sosReasonLabel`, `SosTriggerSubmission`, `SosSignalTarget`, `SosActiveCoordsBlock`, `SosPhoneButtonsLayout`, `SosEmergencyPhoneButtonsRow`, `_SosActiveInfo`, `sosLastSignText`, `SosLastSignLine`.
  2. `app/lib/components/navigation/sos_trigger_dialog.dart` (lines 69-663, 1519-1660): `showSosTriggerDialog`, `SosFloatingButton`, `SosTriggerDialog`, `_SosNearestSalvamontCard`.
  3. `app/lib/components/navigation/sos_status_banners.dart` (lines 989-1517): `MyActiveSosBanner`, `NearbySosResponderBanner`.
effort: M
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-05
lens: L3
title: "God file sos_controller.dart (1472 lines) combines Riverpod wiring, dual-lane scheduler, send/cancel/resend FSM, keepalives, and BLE ack handling"
where:
  - "app/lib/services/sos/sos_controller.dart:17-79"
  - "app/lib/services/sos/sos_controller.dart:140-1472"
quote: |
  // sos_controller.dart:22-59
  final sosOutboxProvider = Provider<SosOutboxAndRelayStore>((ref) {
  ...
  final sosSenderProvider = Provider<SosSender>((ref) {
  // sos_controller.dart:140
  class MySosController extends Notifier<MySosState> {
proof:
  - cmd: "wc -l app/lib/services/sos/sos_controller.dart"
    out: "    1472 app/lib/services/sos/sos_controller.dart"
checked: "Read all 1472 lines of sos_controller.dart."
cost: "A single 1332-line Notifier owns priority/background lane queuing, disk restore, send/cancel/reissue/resend state transitions, server status polling, 25-min server keepalive + exponential backoff, 10-min BLE re-stamping, and responder BLE ACK aggregation."
fix: |
  Split along 3 seams:
  1. `app/lib/services/sos/sos_providers.dart` (lines 17-79): `sosOutboxProvider`, `bleMeshEngineProvider`, `sosBleBroadcasterProvider`, `sosRadioProvider`, `sosClockProvider`, `sosSenderProvider`.
  2. `app/lib/services/sos/sos_keepalive_scheduler.dart`: extract server polling (`_pollOp`, `_pollDue`, `_lastPollAt`) and owner keepalive backoff (`_keepaliveOp`, `_keepaliveFailures`, `_keepaliveRetryAt`) + BLE keepalive (`_bleKeepaliveOp`, `_nextPacket`).
  3. Keep `MySosState` and the core send/cancel/observe lane coordinator in `sos_controller.dart`.
effort: M
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: SAFE-06
lens: L3
title: "God file ble_mesh_protocol.dart (1411 lines) mixes wire framing, 4 packet codecs, and 256-slot deduplicator"
where:
  - "app/lib/services/ble/ble_mesh_protocol.dart:17-269"
  - "app/lib/services/ble/ble_mesh_protocol.dart:271-1075"
  - "app/lib/services/ble/ble_mesh_protocol.dart:1077-1411"
quote: |
  // ble_mesh_protocol.dart:127
  Uint8List packSyncBuffer(
  // ble_mesh_protocol.dart:277
  class GroupBleCipher {
  // ble_mesh_protocol.dart:1137
  class BlePacketDeduplicator {
proof:
  - cmd: "wc -l app/lib/services/ble/ble_mesh_protocol.dart"
    out: "    1411 app/lib/services/ble/ble_mesh_protocol.dart"
checked: "Read all 1411 lines of ble_mesh_protocol.dart."
cost: "Wire buffer packing/digesting, HKDF group cipher + 4 binary packet codecs, and stateful LRU/tombstone deduplication share one 1411-line file."
fix: |
  Split into `ble_sync_framing.dart` (lines 17-269 + 1056-1075), `ble_packet_codecs.dart` (lines 271-1054), and `ble_packet_deduplicator.dart` (lines 1077-1411), re-exported from `ble_mesh_protocol.dart`.
effort: M
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: SAFE-07
lens: L2
title: "Duplicated distance formatting in sos_banner_and_dialog.dart (4 open-coded copies) and incoming_sos_bus.dart instead of util/format.dart"
where:
  - "app/lib/components/navigation/sos_banner_and_dialog.dart:1142-1146"
  - "app/lib/components/navigation/sos_banner_and_dialog.dart:1339-1343"
  - "app/lib/components/navigation/sos_banner_and_dialog.dart:1535-1537"
  - "app/lib/components/navigation/sos_banner_and_dialog.dart:1602-1602"
  - "app/lib/services/sos/incoming_sos_bus.dart:309-312"
  - "app/lib/util/format.dart:42-64"
quote: |
  // sos_banner_and_dialog.dart:1142-1146
          final distText = (distM != null && distM > 0)
              ? (distM >= 1000
                    ? '${(distM / 1000.0).toStringAsFixed(1)} km'
                    : '${distM.round()} m')
              : null;
  // sos_banner_and_dialog.dart:1339-1343
      final distLabel = (effectiveDistM != null && effectiveDistM.isFinite)
          ? (effectiveDistM >= 1000
                ? '${(effectiveDistM / 1000.0).toStringAsFixed(2)} km'
                : '${effectiveDistM.round()} m')
          : null;
  // sos_banner_and_dialog.dart:1535-1537
      final distStr = primary.distanceM >= 1000
          ? '${(primary.distanceM / 1000.0).toStringAsFixed(1)} km'
          : '${primary.distanceM.round()} m';
  // incoming_sos_bus.dart:309-312
  String formatSosDistance(double meters, String localeName) {
    if (meters < 1000) return '${meters.round()} m';
    return '${NumberFormat('0.0', localeName).format(meters / 1000.0)} km';
  }
  // util/format.dart:42-56
  String formatDistance(
    double? meters, {
    String unit = 'metric',
    int fractionDigits = 2,
  }) {
    if (meters == null) {
      return "-";
    }
    if (unit == "metric") {
      if (meters >= 1000) {
        return "${(meters / 1000).toStringAsFixed(fractionDigits)} km";
      } else {
        return meters % 1 == 0 ? "${meters.toInt()} m" : "${meters.round()} m";
      }
proof:
  - cmd: "git grep -n --untracked -E 'toStringAsFixed\\([12]\\).*km|formatSosDistance' -- app/lib/components/navigation/sos_banner_and_dialog.dart app/lib/services/sos/incoming_sos_bus.dart"
    out: |
      app/lib/components/navigation/sos_banner_and_dialog.dart:1144:                  ? '${(distM / 1000.0).toStringAsFixed(1)} km'
      app/lib/components/navigation/sos_banner_and_dialog.dart:1341:              ? '${(effectiveDistM / 1000.0).toStringAsFixed(2)} km'
      app/lib/components/navigation/sos_banner_and_dialog.dart:1536:        ? '${(primary.distanceM / 1000.0).toStringAsFixed(1)} km'
      app/lib/components/navigation/sos_banner_and_dialog.dart:1602:                    '${resolution.nearestRefuge!.point.name} (${resolution.nearestRefuge!.distanceM >= 1000 ? '${(resolution.nearestRefuge!.distanceM / 1000.0).toStringAsFixed(1)} km' : '${resolution.nearestRefuge!.distanceM.round()} m'})',
      app/lib/services/sos/incoming_sos_bus.dart:309:String formatSosDistance(double meters, String localeName) {
checked: "Read sos_banner_and_dialog.dart, incoming_sos_bus.dart, and util/format.dart."
cost: "5 distance-formatting implementations disagree on precision (1 vs 2 decimals), locale decimal separator (NumberFormat vs '.' in toStringAsFixed), and non-finite guards (MyActiveSosBanner omits `distM.isFinite`, formatting Infinity as 'Infinity km')."
fix: "Route the 4 inline formatters in `sos_banner_and_dialog.dart` through `formatSosDistance` (for locale-aware 1-decimal SOS cards) or `formatDistance` in `util/format.dart` with an optional `localeName` / `isFinite` guard, so all SOS surfaces share one guarded helper."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-08
lens: L2
title: "Duplicated atomic temp-file+rename persistence and corrupt-file quarantine in sos_crypto_and_outbox.dart and sibling stores"
where:
  - "app/lib/services/ble/sos_crypto_and_outbox.dart:1092-1117"
  - "app/lib/services/ble/sos_crypto_and_outbox.dart:1340-1373"
  - "app/lib/services/outbox/live_outbox_store.dart:574-617"
  - "app/lib/services/group_session_store.dart:225-237"
quote: |
  // sos_crypto_and_outbox.dart:1342-1345 (async)
          await file.parent.create(recursive: true);
          final tmp = File('${file.path}.tmp');
          await tmp.writeAsString(jsonEncode(_snapshotPayload()), flush: true);
          await tmp.rename(file.path);
  // sos_crypto_and_outbox.dart:1363-1366 (sync)
        file.parent.createSync(recursive: true);
        final tmp = File('${file.path}.tmps');
        tmp.writeAsStringSync(jsonEncode(_snapshotPayload()), flush: true);
        tmp.renameSync(file.path);
  // live_outbox_store.dart:579-586
        await file.parent.create(recursive: true);
        final tmp = File('${file.path}.tmp');
        final payload = jsonEncode(<String, dynamic>{
          'version': 1,
          'items': _items.map((e) => e.toJson()).toList(growable: false),
        });
        await tmp.writeAsString(payload, flush: true);
        await tmp.rename(file.path);
  // group_session_store.dart:231-234
        await file.parent.create(recursive: true);
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(jsonEncode(json), flush: true);
        await tmp.rename(file.path);
proof:
  - cmd: "git grep -n --untracked -E 'writeAsString.*flush: true' -- app/lib/services/ble app/lib/services/outbox app/lib/services/group_session_store.dart"
    out: |
      app/lib/services/ble/sos_crypto_and_outbox.dart:1344:          await tmp.writeAsString(jsonEncode(_snapshotPayload()), flush: true);
      app/lib/services/group_session_store.dart:233:      await tmp.writeAsString(jsonEncode(json), flush: true);
      app/lib/services/outbox/live_outbox_store.dart:585:      await tmp.writeAsString(payload, flush: true);
checked: "Read sos_crypto_and_outbox.dart:1090-1117,1335-1374, live_outbox_store.dart:574-617, and group_session_store.dart:225-238."
cost: "Atomic write (`mkdir -p` + temp file + flush + rename) and `_quarantine` (`*.corrupt` with timestamp collision fallback and rename->copy+delete fallback) are duplicated verbatim across `SosOutboxAndRelayStore` and `LiveOutboxStore`, plus internal async/sync duplication in `SosOutboxAndRelayStore` and atomic write in `GroupSessionStore`."
fix: "Extract a shared `atomicWriteString` / `atomicWriteStringSync` and `quarantineCorruptFile` helper under `app/lib/util/io/` (or `services/outbox/`) and call it from `SosOutboxAndRelayStore`, `LiveOutboxStore`, and `GroupSessionStore`."
effort: S
severity: medium
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-09
lens: L2
title: "Duplicated geo haversine in sos_signal_card.dart and incoming_sos_bus.dart instead of canonical haversineMeters / navDistanceM"
where:
  - "app/lib/components/navigation/sos_signal_card.dart:24-34"
  - "app/lib/services/sos/incoming_sos_bus.dart:289-306"
  - "app/lib/util/gpx/conversion.dart:105-112"
  - "app/lib/util/navigation/nav_fix.dart:88-103"
quote: |
  // sos_signal_card.dart:24-34
  double _signalHaversineM(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371000.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLon = (lon2 - lon1) * math.pi / 180.0;
    final a =
        math.pow(math.sin(dLat / 2), 2) +
        math.cos(lat1 * math.pi / 180.0) *
            math.cos(lat2 * math.pi / 180.0) *
            math.pow(math.sin(dLon / 2), 2);
    return 2 * r * math.atan2(math.sqrt(a), math.sqrt(math.max(0.0, 1.0 - a)));
  }
  // incoming_sos_bus.dart:289-305
  double? sosDistanceMeters(
    double? fromLat,
    double? fromLon,
    double toLat,
    double toLon,
  ) {
    if (fromLat == null ||
        fromLon == null ||
        !fromLat.isFinite ||
        !fromLon.isFinite ||
        !toLat.isFinite ||
        !toLon.isFinite) {
      return null;
    }
    final d = ml.SphericalGreatCircle(ml.Geographic(lat: fromLat, lon: fromLon))
        .distanceTo(ml.Geographic(lat: toLat, lon: toLon));
    return d.isFinite ? d : null;
  }
proof:
  - cmd: "git grep -n --untracked -E '6371000|SphericalGreatCircle' -- app/lib/components/navigation/sos_signal_card.dart app/lib/services/sos/incoming_sos_bus.dart app/lib/util/gpx/conversion.dart"
    out: |
      app/lib/components/navigation/sos_signal_card.dart:25:  const r = 6371000.0;
      app/lib/services/sos/incoming_sos_bus.dart:303:  final d = ml.SphericalGreatCircle(ml.Geographic(lat: fromLat, lon: fromLon))
      app/lib/util/gpx/conversion.dart:109:  return SphericalGreatCircle(
checked: "Read sos_signal_card.dart, incoming_sos_bus.dart, conversion.dart:67-112, and nav_fix.dart:88-103."
cost: "Hand-rolled `_signalHaversineM` duplicates Earth-radius haversine (`6371000.0` vs `6371008.8` in `navDistanceM` vs `SphericalGreatCircle` in `conversion.dart` / `incoming_sos_bus.dart`), and `incoming_sos_bus.dart` pulls in `package:maplibre` solely for `SphericalGreatCircle`."
fix: "Replace `_signalHaversineM` with `navDistanceM` (or `sosDistanceMeters` backed by `navDistanceM`), removing the extra `maplibre` import from `incoming_sos_bus.dart`."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-10
lens: L1
title: "SosSignalCard.elevationM is write-only (passed by SosTriggerDialog, never read in _SosSignalCardState)"
where:
  - "app/lib/components/navigation/sos_signal_card.dart:43-53"
  - "app/lib/components/navigation/sos_banner_and_dialog.dart:282-286"
quote: |
  // sos_signal_card.dart:40-54
    const SosSignalCard({
      super.key,
      required this.lat,
      required this.lon,
      this.elevationM,
      this.demGrid,
      this.trailPoints = const <Geographic>[],
      this.spatialIndex,
      this.recommendationOverride,
      this.onGoToSignal,
    });

    final double lat;
    final double lon;
    final double? elevationM;
  // sos_banner_and_dialog.dart:282-286
          SosSignalCard(
            lat: effectiveLat,
            lon: effectiveLon,
            elevationM: widget.userEle,
            demGrid: widget.demGrid,
proof:
  - cmd: "git grep -n --untracked -w 'elevationM' -- app/lib/components/navigation/sos_signal_card.dart"
    out: |
      app/lib/components/navigation/sos_signal_card.dart:43:    this.elevationM,
      app/lib/components/navigation/sos_signal_card.dart:53:  final double? elevationM;
checked: "Read all 322 lines of sos_signal_card.dart and checked all elevationM references across sos_signal_card.dart and sos_banner_and_dialog.dart."
cost: "Write-only widget property: callers pass `elevationM` expecting it to inform viewshed calculation, while `_SosSignalCardState._recompute` never reads `widget.elevationM`."
fix: "Remove the unused `elevationM` field from `SosSignalCard` (and its argument in `sos_banner_and_dialog.dart:285`), or pass it through if `findBestGsm112SignalSpot` needs a fallback elevation when DEM is absent."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-11
lens: L1
title: "SosRadioRouter.register, unregister, _override, and _airSubs are dead; _air StreamController also has no dispose"
where:
  - "app/lib/services/sos/sos_radio.dart:31-75"
quote: |
  class SosRadioRouter implements SosRadio, SosRadioHealth {
    SosRadioRouter({required SosRadio fallback}) : _fallback = fallback;

    final SosRadio _fallback;
    SosRadio? _override;

    SosRadio get current => _override ?? _fallback;

    /// The navigation screen takes the radio while it is mounted. The shared
    /// broadcaster is silenced first so two advertisers never run at once.
    Future<void> register(SosRadio radio, {String? silenceClientSosId}) async {
      if (identical(_override, radio)) return;
      _override = radio;
      if (_airSubs.isNotEmpty) _watch(radio);
      if (silenceClientSosId != null) {
        try {
          await _fallback.stopAlert(silenceClientSosId);
        } catch (_) {}
      }
    }

    /// Gives the radio back to the shared broadcaster.
    void unregister(SosRadio radio) {
      if (identical(_override, radio)) _override = null;
    }
proof:
  - cmd: "git grep -n --untracked -E 'sosRadioProvider|SosRadioRouter' -- app/lib app/test && git grep -n --untracked -w 'unregister' -- app/lib app/test"
    out: |
      app/lib/services/sos/sos_controller.dart:50:final sosRadioProvider = Provider<SosRadioRouter>(
      app/lib/services/sos/sos_controller.dart:51:  (ref) => SosRadioRouter(fallback: ref.watch(sosBleBroadcasterProvider)),
      app/lib/services/sos/sos_controller.dart:60:  final radio = ref.watch(sosRadioProvider);
      app/lib/services/sos/sos_controller.dart:282:  SosRadio get _radio => ref.read(sosRadioProvider);
      app/lib/services/sos/sos_controller.dart:300:      final radio = ref.read(sosRadioProvider);
      app/lib/services/sos/sos_radio.dart:31:class SosRadioRouter implements SosRadio, SosRadioHealth {
      app/lib/services/sos/sos_radio.dart:32:  SosRadioRouter({required SosRadio fallback}) : _fallback = fallback;
      app/test/services/sos/sos_single_owner_test.dart:319:        sosRadioProvider.overrideWithValue(SosRadioRouter(fallback: r)),
      app/lib/services/sos/sos_radio.dart:53:  void unregister(SosRadio radio) {
checked: "Read sos_radio.dart:1-87 and searched all references to SosRadioRouter, register, and unregister across app/lib and app/test."
cost: "Dead abstraction: navigation now shares the single app-wide `BleMeshEngine` via `SosBleBroadcaster` and never calls `register`/`unregister`. `SosRadioRouter` adds a permanent indirection layer, 55 lines of unused override/subscription-forwarding code, and a `StreamController` + `_airSubs` map with no `dispose()`."
fix: "Remove `SosRadioRouter` (point `sosRadioProvider` directly at `sosBleBroadcasterProvider` implementing `SosRadio` & `SosRadioHealth`) or add `dispose()` if override support is still planned."
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: SAFE-12
lens: L1
title: "BleMeshEngine constructor callbacks (onGroupPosCallback, onSosAlertCallback, onSosAckCallback, onSosResolvedCallback) are dead"
where:
  - "app/lib/services/ble/ble_mesh_engine.dart:143-146"
  - "app/lib/services/ble/ble_mesh_engine.dart:196-199"
quote: |
  // ble_mesh_engine.dart:143-146 & 196-199
      this.onGroupPosCallback,
      this.onSosAlertCallback,
      this.onSosAckCallback,
      this.onSosResolvedCallback,
    })
    ...
    final ValueChanged<BleGroupPosPacket>? onGroupPosCallback;
    final ValueChanged<BleSosAlertPacket>? onSosAlertCallback;
    final ValueChanged<BleSosAckPacket>? onSosAckCallback;
    final ValueChanged<BleSosResolvedPacket>? onSosResolvedCallback;
proof:
  - cmd: "git grep -n --untracked -E 'onGroupPosCallback|onSosAlertCallback|onSosAckCallback|onSosResolvedCallback' -- app/lib app/test"
    out: |
      app/lib/services/ble/ble_mesh_engine.dart:143:    this.onGroupPosCallback,
      app/lib/services/ble/ble_mesh_engine.dart:144:    this.onSosAlertCallback,
      app/lib/services/ble/ble_mesh_engine.dart:145:    this.onSosAckCallback,
      app/lib/services/ble/ble_mesh_engine.dart:146:    this.onSosResolvedCallback,
      app/lib/services/ble/ble_mesh_engine.dart:196:  final ValueChanged<BleGroupPosPacket>? onGroupPosCallback;
      app/lib/services/ble/ble_mesh_engine.dart:197:  final ValueChanged<BleSosAlertPacket>? onSosAlertCallback;
      app/lib/services/ble/ble_mesh_engine.dart:198:  final ValueChanged<BleSosAckPacket>? onSosAckCallback;
      app/lib/services/ble/ble_mesh_engine.dart:199:  final ValueChanged<BleSosResolvedPacket>? onSosResolvedCallback;
      app/lib/services/ble/ble_mesh_engine.dart:1065:        onGroupPosCallback?.call(decoded);
      app/lib/services/ble/ble_mesh_engine.dart:1115:    onSosAlertCallback?.call(decoded);
      app/lib/services/ble/ble_mesh_engine.dart:1151:    onSosAckCallback?.call(decoded);
      app/lib/services/ble/ble_mesh_engine.dart:1200:    onSosResolvedCallback?.call(decoded);
checked: "Read ble_mesh_engine.dart and grepped all 4 callback names across app/lib and app/test."
cost: "Dead parallel event-delivery API alongside the 4 broadcast Stream getters (`onGroupPosReceived`, `onSosAlertReceived`, `onSosAckReceived`, `onSosResolvedReceived`)."
fix: "Delete the 4 dead callback fields, constructor parameters, and `.call(decoded)` invocations in `BleMeshEngine`."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-13
lens: L1
title: "BleMeshEngine.radioModeListenable, sosPowerPhaseListenable, and clearLocalSosAlert are dead"
where:
  - "app/lib/services/ble/ble_mesh_engine.dart:274-277"
  - "app/lib/services/ble/ble_mesh_engine.dart:657-665"
quote: |
  // ble_mesh_engine.dart:274-277
    ValueListenable<BleRadioMode> get radioModeListenable => _radioMode;

    ValueListenable<BleSosPowerPhase> get sosPowerPhaseListenable =>
        _sosPowerPhase;
  // ble_mesh_engine.dart:657-665
    /// Clears the locally originated active SOS alert without emitting `0x04`.
    Future<void> clearLocalSosAlert() async {
      _localSosAlert = null;
      _localSosAlertFrame = null;
      if (!_disposed &&
          _isSupportedPlatform &&
          _radioMode.value != BleRadioMode.idleOff) {
        await _syncOrStartNative();
      }
    }
proof:
  - cmd: "git grep -n --untracked -E 'radioModeListenable|sosPowerPhaseListenable|clearLocalSosAlert' -- app/lib app/test"
    out: |
      app/lib/services/ble/ble_mesh_engine.dart:274:  ValueListenable<BleRadioMode> get radioModeListenable => _radioMode;
      app/lib/services/ble/ble_mesh_engine.dart:276:  ValueListenable<BleSosPowerPhase> get sosPowerPhaseListenable =>
      app/lib/services/ble/ble_mesh_engine.dart:657:  Future<void> clearLocalSosAlert() async {
checked: "Read ble_mesh_engine.dart and searched app/lib and app/test."
cost: "Dead public surface left behind after `stopLocalSosAlert` replaced `clearLocalSosAlert`."
fix: "Remove `radioModeListenable`, `sosPowerPhaseListenable`, and `clearLocalSosAlert` from `BleMeshEngine`."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-14
lens: L1
title: "MountainMotionEventKind.battery handler is dead on the Android/iOS native bridge (never emitted by either plugin)"
where:
  - "app/lib/services/power/mountain_motion_channel.dart:7-14"
  - "app/lib/services/power/mountain_motion_channel.dart:208-212"
  - "app/lib/services/power/mountain_power_engine.dart:246-256"
quote: |
  // mountain_motion_channel.dart:208-212
      final kind = switch (kindStr) {
        'step_wake' => MountainMotionEventKind.stepWake,
        'battery' => MountainMotionEventKind.battery,
        _ => MountainMotionEventKind.motionSample,
      };
  // mountain_power_engine.dart:246-256
        case MountainMotionEventKind.battery:
          final pct = event.batteryPercent;
          if (pct != null) {
            ingestBatterySnapshot(
              MountainBatterySnapshot(
                batteryPercent: pct,
                osLowPowerMode: event.osLowPowerMode ?? false,
              ),
            );
          }
          return;
proof:
  - cmd: "git grep -n --untracked '\"battery\"' -- app/android app/ios"
    out: ""
  - cmd: "git grep -n --untracked -E 'MountainMotionEventKind\\.battery' -- app/lib app/test"
    out: |
      app/lib/services/power/mountain_motion_channel.dart:210:      'battery' => MountainMotionEventKind.battery,
      app/lib/services/power/mountain_power_engine.dart:246:      case MountainMotionEventKind.battery:
checked: "Read all of MountainMotionPlugin.kt, MountainMotionPlugin.swift, mountain_motion_channel.dart, and mountain_power_engine.dart:225-265."
cost: "Dead native-event branch: neither `MountainMotionPlugin.kt` nor `MountainMotionPlugin.swift` emits `kind: \"battery\"` on `mountain_motion/events` (battery is polled via `getBatterySnapshot`/`getBatteryHealthStatus`)."
fix: "Either emit battery-change events from `MountainMotionPlugin.kt`/`MountainMotionPlugin.swift` if push updates are desired, or remove `MountainMotionEventKind.battery` and its switch branch."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-15
lens: L1
title: "SosSender.isStillActiveOnServer is dead (superseded by serverStatusOf)"
where:
  - "app/lib/services/sos/sos_sender.dart:725-726"
quote: |
    Future<bool> isStillActiveOnServer(PendingMySosEntry mine) async =>
        await serverStatusOf(mine) == 'active';
proof:
  - cmd: "git grep -n --untracked -w 'isStillActiveOnServer' -- app/lib app/test"
    out: |
      app/lib/services/sos/sos_sender.dart:725:  Future<bool> isStillActiveOnServer(PendingMySosEntry mine) async =>
      app/lib/services/sos/sos_sender.dart:731:  /// caller must change nothing. Throws like [isStillActiveOnServer].
checked: "Read sos_sender.dart:719-749 and searched all callers in app/lib and app/test."
cost: "Dead wrapper method with 0 callers."
fix: "Remove `isStillActiveOnServer` and update the doc comment on `serverStatusOf`."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: SAFE-16
lens: L1
title: "IncomingSosSource.sse enum variant is dead (never constructed anywhere)"
where:
  - "app/lib/services/sos/incoming_sos_bus.dart:18-20"
quote: |
  /// Where an incoming SOS was heard. `sse` is not produced yet (see the G4
  /// plan, Contract notes): server alerts from SSE and heartbeats are `server`.
  enum IncomingSosSource { server, sse, ble }
proof:
  - cmd: "git grep -n --untracked 'IncomingSosSource\\.sse' -- app/lib app/test"
    out: ""
checked: "Read incoming_sos_bus.dart:18-73 and searched app/lib and app/test."
cost: "Dead enum value that future `switch` statements must handle despite never being emitted."
fix: "Remove `sse` from `IncomingSosSource` until an actual SSE-only consumer distinction exists."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-17
lens: L1
title: "SosOriginCredentials.verifyPreimage, verifyBytes, and clientSosIdBytes are dead; sosSecretBytes and sosClaimHashBytes are test-only"
where:
  - "app/lib/services/ble/sos_crypto_and_outbox.dart:212-214"
  - "app/lib/services/ble/sos_crypto_and_outbox.dart:265-269"
quote: |
  // sos_crypto_and_outbox.dart:212-214 & 265-269
    Uint8List get clientSosIdBytes => Uint8List.fromList(_clientSosIdBytes);
    Uint8List get sosSecretBytes => Uint8List.fromList(_sosSecretBytes);
    Uint8List get sosClaimHashBytes => Uint8List.fromList(_sosClaimHashBytes);
  ...
    static bool verifyPreimage(String secretHex32, String expectedHashHex16) =>
        verifyPreimageHex(secretHex32, expectedHashHex16);

    static bool verifyBytes(Uint8List reveal16B, Uint8List expectedHash8B) =>
        verifyPreimageBytes(reveal16B, expectedHash8B);
proof:
  - cmd: "git grep -n --untracked -E 'verifyPreimage\\(|verifyBytes\\(|clientSosIdBytes|sosSecretBytes|sosClaimHashBytes' -- app/lib app/test"
    out: |
      app/lib/services/ble/sos_crypto_and_outbox.dart:212:  Uint8List get clientSosIdBytes => Uint8List.fromList(_clientSosIdBytes);
      app/lib/services/ble/sos_crypto_and_outbox.dart:213:  Uint8List get sosSecretBytes => Uint8List.fromList(_sosSecretBytes);
      app/lib/services/ble/sos_crypto_and_outbox.dart:214:  Uint8List get sosClaimHashBytes => Uint8List.fromList(_sosClaimHashBytes);
      app/lib/services/ble/sos_crypto_and_outbox.dart:265:  static bool verifyPreimage(String secretHex32, String expectedHashHex16) =>
      app/lib/services/ble/sos_crypto_and_outbox.dart:268:  static bool verifyBytes(Uint8List reveal16B, Uint8List expectedHash8B) =>
      app/test/services/ble_mesh_protocol_test.dart:26:      expect(creds.sosSecretBytes, hasLength(16));
      app/test/services/ble_mesh_protocol_test.dart:34:        verifyPreimageBytes(creds.sosSecretBytes, creds.sosClaimHashBytes),
      app/test/services/ble_mesh_protocol_test.dart:39:      final tampered = creds.sosSecretBytes;
      app/test/services/ble_mesh_protocol_test.dart:41:      expect(verifyPreimageBytes(tampered, creds.sosClaimHashBytes), isFalse);
checked: "Read sos_crypto_and_outbox.dart:193-270 and searched app/lib and app/test."
cost: "`verifyPreimage`, `verifyBytes`, and `clientSosIdBytes` (plus backing field `_clientSosIdBytes`) are dead code with 0 callers; `sosSecretBytes` and `sosClaimHashBytes` are test-only (that test in `ble_mesh_protocol_test.dart` is still valuable as it verifies Lamport byte-level preimage binding, and could use `tryHexToBytes` directly)."
fix: "Delete `verifyPreimage`, `verifyBytes`, `clientSosIdBytes` / `_clientSosIdBytes`; optionally annotate `sosSecretBytes`/`sosClaimHashBytes` `@visibleForTesting` or decode via `tryHexToBytes` in the test."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: SAFE-18
lens: L1
title: "RescueCoordinatesAndSignalCard is test-only and silently drops its trailPoints parameter"
where:
  - "app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:375-420"
quote: |
  /// Backward-compatible alias wrapper delegating to [SosHereCard].
  class RescueCoordinatesAndSignalCard extends StatelessWidget {
    const RescueCoordinatesAndSignalCard({
      super.key = const ValueKey('rescue-coordinates-card'),
      ...
      this.trailPoints = const <Geographic>[],
  ...
    @override
    Widget build(BuildContext context) {
      return SosHereCard(
        key: key,
        lat: lat,
        lon: lon,
        elevationM: elevationM,
        accuracyM: accuracyM,
        reasonRo: reasonRo,
        demGrid: demGrid,
        isApproximate: isApproximate,
        locatingText: locatingText,
        approximateText: approximateText,
        initiallyExpandedFormats: initiallyExpandedFormats,
      );
    }
  }
proof:
  - cmd: "git grep -n --untracked -w 'RescueCoordinatesAndSignalCard' -- app/lib app/test"
    out: |
      app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:376:class RescueCoordinatesAndSignalCard extends StatelessWidget {
      app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:377:  const RescueCoordinatesAndSignalCard({
      app/test/components/sos_112_and_waze_photo_test.dart:10:    'RescueCoordinatesAndSignalCard renders offline WGS84, DMS, UTM 35T, Plus Code and SMS 113',
      app/test/components/sos_112_and_waze_photo_test.dart:15:            body: RescueCoordinatesAndSignalCard(
checked: "Read rescue_coordinates_and_signal_card.dart:375-420 and searched all callers."
cost: "Test-only legacy wrapper (the test in `sos_112_and_waze_photo_test.dart` is still valuable because it verifies coordinate formatting & SMS 113 buttons on `SosHereCard`, so switching the test directly to `SosHereCard` preserves coverage)."
fix: "Update `sos_112_and_waze_photo_test.dart` to construct `SosHereCard` directly and delete `RescueCoordinatesAndSignalCard`."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: SAFE-19
lens: L1
title: "BleNativeState.advertiseError is test-only (parsed from native getState, never read in production Dart)"
where:
  - "app/lib/services/ble/ble_mesh_engine.dart:80-83"
  - "app/lib/services/ble/ble_mesh_engine.dart:95-97"
quote: |
  // ble_mesh_engine.dart:80-83 & 95-97
    /// Last advertiser failure code the native side saw (Android
    /// `AdvertiseCallback.ADVERTISE_FAILED_*`, iOS error code), or `null` when
    /// the last start worked / none was reported.
    final int? advertiseError;
  ...
        advertiseError: map['advertiseError'] is num
            ? (map['advertiseError'] as num).toInt()
            : null,
proof:
  - cmd: "git grep -n --untracked -w 'advertiseError' -- app/lib app/test"
    out: |
      app/lib/services/ble/ble_mesh_engine.dart:60:    this.advertiseError,
      app/lib/services/ble/ble_mesh_engine.dart:83:  final int? advertiseError;
      app/lib/services/ble/ble_mesh_engine.dart:95:      advertiseError: map['advertiseError'] is num
      app/lib/services/ble/ble_mesh_engine.dart:96:          ? (map['advertiseError'] as num).toInt()
      app/test/services/sos/ble_shared_engine_test.dart:21:  int? advertiseError;
      app/test/services/sos/ble_shared_engine_test.dart:42:          if (advertiseError != null) 'advertiseError': advertiseError,
      app/test/services/sos/ble_shared_engine_test.dart:262:      native.advertiseError = 3;
      app/test/services/sos/ble_shared_engine_test.dart:266:      expect(st.advertiseError, 3);
      app/test/services/sos/ble_shared_engine_test.dart:268:        BleNativeState.fromMap(<Object?, Object?>{}).advertiseError,
checked: "Read ble_mesh_engine.dart:52-100,596-644 and searched app/lib and app/test."
cost: "Test-only field: `_confirmAdvertising` checks `state.advertising == true` and never logs or acts on `state.advertiseError` (the test in `ble_shared_engine_test.dart` is valuable for checking native-state parsing, or could be paired with logging `state.advertiseError` in `_confirmAdvertising`)."
fix: "Log `state.advertiseError` in `_confirmAdvertising` when `!state.advertising`, or drop the unused field if `advertiseState` event logging suffices."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-20
lens: L1
title: "BleSosAlertPacket.batteryCritical wire flag is test-only (never set in production)"
where:
  - "app/lib/services/ble/ble_mesh_protocol.dart:566-589"
  - "app/lib/services/ble/ble_mesh_protocol.dart:609-610"
quote: |
  // ble_mesh_protocol.dart:566-589 & 609
    this.batteryCritical = false,
    this.isStationary = false,
  ...
    final bool batteryCritical;
    final bool isStationary;
  ...
    if (batteryCritical) out |= flagBatteryCritical;
proof:
  - cmd: "git grep -n --untracked -w 'batteryCritical' -- app/lib app/test"
    out: |
      app/lib/services/ble/ble_mesh_protocol.dart:566:    this.batteryCritical = false,
      app/lib/services/ble/ble_mesh_protocol.dart:589:  final bool batteryCritical;
      app/lib/services/ble/ble_mesh_protocol.dart:609:    if (batteryCritical) out |= flagBatteryCritical;
      app/lib/services/ble/ble_mesh_protocol.dart:752:      batteryCritical: (rf & flagBatteryCritical) != 0,
      app/test/services/ble_mesh_protocol_test.dart:185:        batteryCritical: true,
      app/test/services/ble_mesh_protocol_test.dart:210:        expect(d.batteryCritical, isTrue);
checked: "Read ble_mesh_protocol.dart:561-764, sos_sender.dart:160-176,350-369, and sos_controller.dart:1286-1299."
cost: "Test-only flag in Dart: `SosSender.blePacketFor` and `MySosController._nextPacket` never pass `batteryCritical`, and `IncomingSosBleBridge` never reads it (the protocol test in `ble_mesh_protocol_test.dart` remains valuable to lock the `0x10` wire bit layout)."
fix: "Keep wire-bit test coverage if reserved in protocol spec, or wire `MountainBatterySnapshot` <= 15% into `SosSendRequest` / `BleSosAlertPacket`."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: SAFE-21
lens: L1
title: "BleSosResolvedPacket.statusCancelled constant is dead (never constructed in app/lib or app/test)"
where:
  - "app/lib/services/ble/ble_mesh_protocol.dart:958-960"
quote: |
    static const int statusResolved = 0x01;
    static const int statusCancelled = 0x02;
proof:
  - cmd: "git grep -n --untracked -w 'statusCancelled' -- app/lib app/test"
    out: |
      app/lib/services/ble/ble_mesh_protocol.dart:959:  static const int statusCancelled = 0x02;
      app/lib/services/ble/ble_mesh_protocol.dart:983:    if (status != statusResolved && status != statusCancelled) {
      app/lib/services/ble/ble_mesh_protocol.dart:987:        'Must be statusResolved (0x01) or statusCancelled (0x02)',
      app/lib/services/ble/ble_mesh_protocol.dart:1025:    if (wireStatus != statusResolved && wireStatus != statusCancelled) {
checked: "Read ble_mesh_protocol.dart:905-1054 and sos_controller.dart:700-715."
cost: "Unused protocol variant in Dart (`MySosController._broadcastResolvedPacket` always sends `statusResolved`)."
fix: "Either pass `statusCancelled` on self-cancel in `_broadcastResolvedPacket` (if rescuers distinguish cancel vs resolved) or document `0x02` as reserved."
effort: S
severity: low
confidence: verified
uncommitted: "no"
```

```yaml
id: SAFE-22
lens: L4
title: "NearbyPeerCounter runs two full-map scans on every BLE event and has no max-peer cap"
where:
  - "app/lib/services/ble/nearby_peer_counter.dart:26-48"
  - "app/lib/services/ble/nearby_peer_counter.dart:78-87"
quote: |
  // nearby_peer_counter.dart:26, 39-48, 78-87
    final Map<String, DateTime> _lastSeenByPeer = <String, DateTime>{};
  ...
    void record(String peerId) {
      if (_disposed) return;
      final id = peerId.trim();
      if (id.isEmpty) return;

      final now = _clock();
      _evictExpiredAt(now);
      _lastSeenByPeer[id] = now;
      _syncCountAndTimer();
    }
  ...
    void _evictExpiredAt(DateTime now) {
      if (_lastSeenByPeer.isEmpty) return;
      _lastSeenByPeer.removeWhere((_, seenAt) {
        if (now.isBefore(seenAt)) return false;
        return now.difference(seenAt) >= window;
      });
      _lastSeenByPeer.updateAll(
        (_, seenAt) => now.isBefore(seenAt) ? now : seenAt,
      );
    }
proof:
  - cmd: "git grep -n --untracked -w 'record' -- app/lib/services/ble/ble_mesh_engine.dart"
    out: |
      app/lib/services/ble/ble_mesh_engine.dart:962:          _nearbyPeerCounter.record(peerId);
      app/lib/services/ble/ble_mesh_engine.dart:973:          _nearbyPeerCounter.record(peerId);
      app/lib/services/ble/ble_mesh_engine.dart:984:          _nearbyPeerCounter.record(peerId);
checked: "Read all 105 lines of nearby_peer_counter.dart and ble_mesh_engine.dart:959-993."
cost: "Every incoming `peerSeen`, `frame`, and `syncBuffer` event triggers `removeWhere` + `updateAll` across the entire `_lastSeenByPeer` map even though a 15s cleanup ticker already runs whenever `count > 0`, and `_lastSeenByPeer` has no upper bound against rotating BLE RPAs in crowded trailheads."
fix: "Move `_evictExpiredAt(now)` to the 15s timer tick (or throttle it inside `record`), replace `updateAll` with a single clamp check during eviction, and cap `_lastSeenByPeer` (e.g. 256 entries, evicting oldest)."
effort: S
severity: medium
confidence: verified
uncommitted: "no"
```

```yaml
id: SAFE-23
lens: L4
title: "Unbounded session-lifetime collections in IncomingSosBus, IncomingSosBleBridge, and SosSender"
where:
  - "app/lib/services/sos/incoming_sos_bus.dart:198-200"
  - "app/lib/services/sos/incoming_sos_bus.dart:244-255"
  - "app/lib/services/sos/incoming_sos_bus.dart:376-376"
  - "app/lib/services/sos/sos_sender.dart:145-157"
quote: |
  // incoming_sos_bus.dart:198-200 & 244-255
    final Map<String, IncomingSos> _known = <String, IncomingSos>{};
    final List<String> _open = <String>[];
    final Set<String> _resolved = <String>{};
  ...
    void dismiss(String id) {
      if (_open.remove(id)) notifyListeners();
    }
  // incoming_sos_bus.dart:376
    final Set<String> _resolvedKeys = <String>{};
  // sos_sender.dart:145
    final Map<String, Stopwatch> _watches = <String, Stopwatch>{};
proof:
  - cmd: "git grep -n --untracked -E '_known|_resolved|_resolvedKeys|_watches' -- app/lib/services/sos/incoming_sos_bus.dart app/lib/services/sos/sos_sender.dart"
    out: |
      app/lib/services/sos/incoming_sos_bus.dart:198:  final Map<String, IncomingSos> _known = <String, IncomingSos>{};
      app/lib/services/sos/incoming_sos_bus.dart:200:  final Set<String> _resolved = <String>{};
      app/lib/services/sos/incoming_sos_bus.dart:376:  final Set<String> _resolvedKeys = <String>{};
      app/lib/services/sos/sos_sender.dart:145:  final Map<String, Stopwatch> _watches = <String, Stopwatch>{};
checked: "Read incoming_sos_bus.dart:188-453 and sos_sender.dart:143-325."
cost: "`_known` retains every non-resolved `IncomingSos` payload for the process lifetime (`dismiss` only removes from `_open`), `_resolved` / `_resolvedKeys` are never pruned, and `SosSender._watches` never removes/stops completed SOS `Stopwatch`es."
fix: "Cap `_resolved` / `_resolvedKeys` / `_known` (e.g. LRU or 6h TTL matching `kBleTombstoneWindowSec`), and stop/remove `_watches[clientSosId]` when `clearMyPendingSos` / `moveMySosToPendingResolve` completes."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-24
lens: L4
title: "MainActivity.kt leaks AssetFileDescriptor on MediaPlayer failure, and MountainMotionPlugin.kt returns false when only stepCounterSensor succeeds"
where:
  - "app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt:133-146"
  - "app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:443-459"
quote: |
  // MainActivity.kt:134-144
          val afd = resources.openRawResourceFd(R.raw.sos_alarm)
          val player = MediaPlayer()
          player.setAudioAttributes(...)
          player.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
          afd.close()
  // MountainMotionPlugin.kt:443-458
      private fun startStepMonitoringInternal(): Boolean {
          ensureStepCounterRegistered()
          val sm = sensorManager ?: return false
          cancelSignificantMotionSafe(sm)
          wakeSentinelMode = false
          resetWindow()
          val accel = accelSensor ?: return false
          if (!accelRegistered) {
              accelRegistered = sm.registerListener(...)
          }
          return accelRegistered
      }
proof:
  - cmd: "git grep -n --untracked -E 'openRawResourceFd|ensureStepCounterRegistered' -- app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt"
    out: |
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MainActivity.kt:134:            val afd = resources.openRawResourceFd(R.raw.sos_alarm)
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:367:    private fun ensureStepCounterRegistered() {
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:444:        ensureStepCounterRegistered()
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:462:        ensureStepCounterRegistered()
checked: "Read MainActivity.kt:131-155 and MountainMotionPlugin.kt:367-381,443-459."
cost: "If `setDataSource` throws in `startSosAlarm()`, `afd.close()` is skipped and the file descriptor leaks until GC; in `MountainMotionPlugin.kt`, if `accelSensor == null` but `stepCounterSensor` succeeded, `startStepMonitoring` returns `false` while still streaming `steps` events."
fix: "Wrap `afd` in `resources.openRawResourceFd(R.raw.sos_alarm).use { afd -> ... }` in `MainActivity.kt`, and return `accelRegistered || stepRegistered` from `startStepMonitoringInternal()` in `MountainMotionPlugin.kt`."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-25
lens: L2
title: "Duplicated JSON coercion helpers (sos_crypto_and_outbox.dart vs trail_live_models.dart) and battery-status readers (Android & iOS plugins)"
where:
  - "app/lib/services/ble/sos_crypto_and_outbox.dart:1822-1883"
  - "app/lib/models/live/trail_live_models.dart:12-48"
  - "app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:722-754"
  - "app/ios/Runner/MountainMotionPlugin.swift:482-506"
quote: |
  // sos_crypto_and_outbox.dart:1822-1838
  String? _optStr(Object? raw) {
    if (raw == null) return null;
    final s = raw.toString().trim();
    return s.isEmpty ? null : s;
  }
  double _numDouble(Object? raw, [double fallback = 0.0]) {
    if (raw is num) {
      final d = raw.toDouble();
      return d.isFinite ? d : fallback;
    }
    if (raw is String) {
      final d = double.tryParse(raw.trim());
      if (d != null && d.isFinite) return d;
    }
    return fallback;
  }
  // trail_live_models.dart:12-46
  String? _parseOptionalString(Object? raw) {
    if (raw == null) return null;
    final text = raw.toString().trim();
    return text.isEmpty ? null : text;
  }
  double _parseDouble(Object? raw, [double fallback = 0.0]) {
    if (raw is num) {
      final val = raw.toDouble();
      return val.isFinite ? val : fallback;
    }
    if (raw is String) {
      final parsed = double.tryParse(raw.trim());
      if (parsed != null && parsed.isFinite) return parsed;
    }
    return fallback;
  }
proof:
  - cmd: "git grep -n --untracked -E 'readBatterySnapshot|readBatteryHealthStatus' -- app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt app/ios/Runner/MountainMotionPlugin.swift"
    out: |
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:406:                result.success(readBatterySnapshot())
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:409:                result.success(readBatteryHealthStatus())
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:722:    private fun readBatterySnapshot(): Map<String, Any> {
      app/android/app/src/main/kotlin/com/openwanderer/wanderer/MountainMotionPlugin.kt:735:    private fun readBatteryHealthStatus(): Map<String, Any> {
      app/ios/Runner/MountainMotionPlugin.swift:107:      result(readBatterySnapshot())
      app/ios/Runner/MountainMotionPlugin.swift:110:      result(readBatteryHealthStatus())
      app/ios/Runner/MountainMotionPlugin.swift:482:  private func readBatterySnapshot() -> [String: Any] {
      app/ios/Runner/MountainMotionPlugin.swift:493:  private func readBatteryHealthStatus() -> [String: Any] {
checked: "Read sos_crypto_and_outbox.dart:1822-1883, trail_live_models.dart:12-48, MountainMotionPlugin.kt:722-754, and MountainMotionPlugin.swift:482-506."
cost: "Two identical private JSON coercion suites and two pairs of native battery-read methods duplicate clamping and fallback rules."
fix: "Share public `jsonOptStr`/`jsonNumDouble`/`jsonOptDouble`/`jsonNumInt`/`jsonOptInt`/`jsonBoolVal` helpers across `sos_outbox_models.dart` and `trail_live_models.dart`, and have `readBatterySnapshot` delegate to a shared battery-percent helper in each native plugin."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-26
lens: L2
title: "Duplicated clipboard-copy + SnackBar feedback in 3 SOS widgets and trivial _formatCoordPair wrapper"
where:
  - "app/lib/components/navigation/sos_banner_and_dialog.dart:797-809"
  - "app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:99-100"
  - "app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:187-200"
  - "app/lib/routes/incoming_sos_screen.dart:525-541"
quote: |
  // sos_banner_and_dialog.dart:798-808
                  final copyText = _clipboardText(eleM, pair);
                  await Clipboard.setData(ClipboardData(text: copyText));
                  if (!context.mounted) return;
                  ScaffoldMessenger.maybeOf(context)
                    ?..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(l10n.sos_copied),
                        duration: const Duration(seconds: 2),
                      ),
                    );
  // rescue_coordinates_and_signal_card.dart:99-100 & 188-199
    String _formatCoordPair(double lat, double lon, String localeName) =>
        formatSosCoordPair(lat, lon, localeName: localeName);
  ...
                  await Clipboard.setData(
                    ClipboardData(text: bundle.clipboardFullCardRo),
                  );
                  if (!context.mounted) return;
                  ScaffoldMessenger.maybeOf(context)
                    ?..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(l10n.sos_copied),
                        duration: const Duration(seconds: 2),
                      ),
                    );
proof:
  - cmd: "git grep -n --untracked 'hideCurrentSnackBar' -- app/lib/components/navigation app/lib/routes/incoming_sos_screen.dart"
    out: |
      app/lib/components/navigation/sos_banner_and_dialog.dart:802:                    ?..hideCurrentSnackBar()
      app/lib/components/navigation/rescue_coordinates_and_signal_card.dart:193:                    ?..hideCurrentSnackBar()
      app/lib/routes/incoming_sos_screen.dart:534:                ?..hideCurrentSnackBar()
checked: "Read sos_banner_and_dialog.dart, rescue_coordinates_and_signal_card.dart, and incoming_sos_screen.dart."
cost: "3 copies of the identical clipboard + SnackBar sequence and a redundant 1-line `_formatCoordPair` wrapper."
fix: "Extract `copyTextWithFeedback(BuildContext context, String text, String message)` in `sos_ui_helpers.dart` and call `formatSosCoordPair` directly in `SosHereCard`."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```

```yaml
id: SAFE-27
lens: L4
title: "MySosOverlay.build recomputes resolveNearestSalvamont on every Riverpod rebuild"
where:
  - "app/lib/components/navigation/my_sos_overlay.dart:187-214"
quote: |
    @override
    Widget build(BuildContext context, WidgetRef ref) {
      final sos = ref.watch(mySosProvider);
      if (sos.active == null && !sos.failed && !sos.submitting) {
        return const SizedBox.shrink();
      }
      final isOnline = ref.watch(onlineStatusProvider);
      ...
      final ds = ref.watch(salvamontDatasetProvider).value;
      final active = sos.active;
      final hasCoords = SosActiveCoordsBlock.hasValidCoordinates(
        active?.lat,
        active?.lon,
      );
      final res = (ds == null || !hasCoords)
          ? null
          : resolveNearestSalvamont(
              ds,
              active!.lat,
              active.lon,
              userEle: active.ele > 0 ? active.ele : null,
              localeCode: langCode,
            );
proof:
  - cmd: "git grep -n --untracked -w 'resolveNearestSalvamont' -- app/lib/components/navigation/my_sos_overlay.dart"
    out: |
      app/lib/components/navigation/my_sos_overlay.dart:208:        : resolveNearestSalvamont(
checked: "Read my_sos_overlay.dart:180-271."
cost: "Rebuilds triggered by `onlineStatusProvider`, `submitting`, `viaBluetooth`, or `bleAckCount` changes re-run spatial Salvamont/refuge nearest-base resolution on the UI thread even when coordinates and locale are unchanged."
fix: "Memoize `resolveNearestSalvamont` in a Riverpod `Provider.family` keyed by rounded `(lat, lon, ele, langCode)` or in a `ConsumerStatefulWidget` when `(lat, lon, ele, langCode, ds)` changes."
effort: S
severity: low
confidence: verified
uncommitted: "yes"
```
