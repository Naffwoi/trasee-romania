# Wave F — G2 Group that survives + useful fusion — detailed steps

Back to the main plan: [`../2026-11-21-wave-f-field-test-fixes.md`](../2026-11-21-wave-f-field-test-fixes.md) · shared names: [`00-contracts.md`](00-contracts.md)

> **Read [02-amendments.md](02-amendments.md) first.** It settles the conflicts between the stream files and overrides this file where they differ.

This stream fixes findings **T3** (the group was lost twice after the app died) and **T4** (group pings faded to 2–10 per 10 min), and makes group fusion useful (**DF-2**, consensus outlier rejection, part of the **T9** fix). It delivers: a persisted group (`GroupSessionStore`, contract C-9) that is restored after a process death (B1); create/join/ping failures that are classified and shown instead of being turned silently into a random Bluetooth group (B2); members that stay listed (greyed, "văzut acum X min") instead of vanishing, with timestamps on the phone's clock (B3); and a consensus rule that drops my own fix when it jumps away from co-located group members while my steps say I did not move, plus fresher peers, a 5 s Bluetooth beacon and a 60 s server ping while standing still in a group (B4).

## Corrections to the main plan

1. **B1 "call `getGroup(code)`" — use `joinGroup` instead.** `GET /live/groups/{code}` (`db/routes/trail_live_groups.go:558-600`) returns the full session only when the caller is still a member in the server's RAM store; otherwise it returns `{"code","member_count"}` (`GroupSummaryDto`, `:139-142`) with no `selfMemberId` and no `members`. Members live only in RAM (`LiveMemoryStore`), are listed only when seen in the last 10 min (`groupActiveMemberWindow`, `:31`) and are garbage-collected after 2 h (`groupStaleMemberGCWindow`, `:32`), and a server restart drops them all. `POST /join` (`:617-683`) is idempotent for the same device (member id = `sha256("group-member:"+code+":"+deviceHash)[:12]`, `:158-163`, and the device token is persistent, `trail_live_service.dart:30-69`), refreshes the 12 h TTL and always returns the full `GroupSessionDto`. Restore therefore calls `joinGroup(code, displayName)`.
2. **B1 "retry on the scheduler"** — `RadioSyncScheduler` exists only inside `NavigationScreen` (`navigation_screen.dart:574-576`); the provider restores at app start, often on the map tab. The provider gets its own backoff timer (15 s, 30 s, 60 s, 180 s, then every 180 s) plus an immediate retry when `onlineStatusProvider` goes `false → true`. While navigation is open its normal pings also confirm the group (see `syncExternalSession`).
3. **Navigation create/join range.** The group create/join code is `navigation_screen.dart:1524-1627` (`_buildOfflineBleGroupSession` `:1524-1556`, `_handleCreateGroup` `:1557-1589`, `_handleJoinGroup` `:1591-1627`), not ≈1559-1614. The silent fallbacks are at `:1572-1577` (create) and `:1608-1614` (join) — those two are right. G2 also needs **one import line** at the top of `navigation_screen.dart` (`package:wanderer/services/group_session_store.dart`); no other stream edits that import.
4. **Do not delegate navigation create/join to the provider.** The existing test `test/components/navigation/group_sheet_code_test.dart:160-164` asserts that `navigation_screen.dart` contains `generateOfflineGroupCode8()`; navigation keeps its own offline builder and only changes the `catch` branches.
5. **The sheet also falls back silently**, not only the provider and navigation: `group_sheet.dart:435-453` (`_handleCreate`) and `:471-482` (`_handleJoin`) build a fake Bluetooth group on *any* exception. B2 changes those `catch` blocks. The `null`-return fallback (`created == null` → local Bluetooth group) stays, because `group_sheet_code_test.dart:135-158` and `trail_live_models_test.dart:1201-1211` rely on it.
6. **Provider line numbers** `:97-103, :135-140` are right; `build()` is `:25-32`.
7. **B4 BLE "every 5 s also when still" at `:189`** cannot be done by changing the number alone: `onLiveCommunityFix` (`nav_live_sync_controller.dart:172-219`) only runs when a fix arrives, and a still phone stops delivering fixes (distance filter). The controller needs its own 5 s timer.
8. **B4 fusion entry point** is `NavTrackProgressController.fuseIncomingFix` (`services/navigation/nav_track_progress_controller.dart:307-329`, G3's file); the `isRecording ? null` guard is at `:314`. `CooperativeGpsFusion.fuse` (`util/navigation/cooperative_gps_fusion.dart:85-227`) is G2's.
9. **B4 scheduler test.** `test/services/power/radio_sync_scheduler_test.dart:186-194` expects 300 s for "stationary + group + foreground". G2 changes that behaviour, so G2 must edit this one expectation (the file is not in G2's ownership row; no other stream touches it).
10. **Sheet tests** are not in G2's test list. G2 adds `test/components/navigation/group_sheet_wave_f_test.dart` (new file only; existing sheet tests are not edited).
11. **Fix age is not relayed by the server** (see Contract notes, C-9): `pingGroupRequest` (`trail_live_groups.go:685-697`) has fixed fields, PocketBase `BindBody` uses a plain `json.Decoder` (pocketbase v0.38.0 `tools/router/event.go:354-374`, no `DisallowUnknownFields`), so extra fields are accepted and dropped; `GroupMemberDto.updatedAt` is the server's receive time (`LastSeen`, `:349-353`).
12. **BLE packet** (`services/ble/ble_mesh_protocol.dart:334-554`, not G2's file): `timestampSec` sits in the nonce and is the per-member dedupe key (`evaluateGroupPos`, `:1251-1269`, a packet is dropped unless its `timestampSec` is larger than the previous one), so it must stay the send time and cannot carry the fix time. Staleness goes into the accuracy byte instead (byte 16, 1–255).
13. **Peers are compared on two clocks today.** Server `updatedAt` is server time, BLE `updatedAt` is phone receive time (`nav_live_sync_controller.dart:589`), and `nowMs` is phone time. `TrailLiveService.serverClockOffset` (`trail_live_service.dart:268-286`) already measures the difference; B3 converts server timestamps to the phone clock on arrival.

## Contract notes

- **C-9, ping fields `fix_age_s` / `stale`.** The server neither stores nor relays them (Correction 11), and no server change is allowed. Design, client-only: a phone whose own last fix is older than `kGroupStaleFixAgeS = 60` s sends **accuracy = max(real, `kGroupStaleWireAccuracyM` = 99 m)** in both the server ping and the BLE packet. Receivers set `PeerGpsObservation.stale = true` when the accuracy is ≥ 99 m or when the member has no timestamp. 99 m is above `CooperativeGpsFusion.maxPeerAccuracyMeters` (60 m), so even phones still on the old app version never fuse or tether to a stale peer. Freshness of a peer comes from the timestamp the server already returns (`updatedAt`, converted to the phone clock) and, for BLE, from the receive time. The two JSON fields can still be added to the ping body (Integration note 6); today they have no effect.
- **C-9, `PeerGpsObservation.fixTime` "null = stale".** `PeerGpsObservation` already has a required `updatedAtMs`, and three tests in `test/util/navigation/smart_navigation_test.dart:67-145` (not G2's) build peers without any new field and expect them to be fresh. Making a missing `fixTime` mean "stale" would break them. Implemented as: `DateTime? fixTime` (informational, for traces; the age is always computed from `updatedAtMs`, which navigation fills with the phone-clock `updatedAt`) and `bool stale = false`. "No timestamp = stale" is enforced where the timestamp is missing, in `NavigationScreen._peerObservations` (`stale: p.updatedAt == null || …`).
- **C-9, `StoredGroupSession.fromJson` returns null.** A Dart factory constructor cannot return `null`; it is a `static StoredGroupSession? fromJson(Object? json)`.
- **C-9, extra file.** The "Rejoin group {code}" offer (B2) needs the last group the user *left*, which `group_session.json` no longer holds after `leaveGroup`. `GroupSessionStore` gets three extra methods (`loadLastLeft`, `saveLastLeft`, `clearLastLeft`) and one extra file `group_session_last.json` (same format, same validation, same atomic write). Please add it to the "Files that persist state" table.
- **C-9, error types.** `GroupErrorKind`, `GroupActionException` and `classifyGroupError` are needed by the provider, the sheet, the sync controller and navigation; they live in the C-9 file `services/group_session_store.dart` (G2 owns no other new file).
- **C-3, `recentSteps(window)`.** B4 asks for steps since my previous accepted fix, with windows from 5 s up to **120 s**. G1 must keep at least 120 s of step samples (A4 mentions a 30 s window for `stepsPerSecond`; `recentSteps` must not be capped at 30 s).
- **C-1, `FilteredFix` as fusion input.** G1 creates `util/navigation/nav_fix.dart` in parallel, so G2's code cannot import it yet. `SelfGpsObservation` gains an optional `bool? stationary` (= `FilteredFix.stationary`), and Integration adds the 8-line adapter `selfObservationFromFilteredFix` (Integration note 3). All new `fuse()` parameters are optional, so today's two callers (`nav_track_progress_controller.dart:316`, `:365`) and `smart_navigation_test.dart` compile unchanged.
- **C-6, `NavTrace`.** G1's file does not exist while G2 runs; the group events (`create|join|restore|leave|expired|offline_fallback`) are left as `// TODO(wave-f-integration)` lines with the exact call (Integration note 4).
- **`FusedGpsSource` gets one value**, `consensusHold` (wire `consensus-hold`). The only `switch` over it is in the same file; other uses are `==` comparisons (`gps_pace_coaster.dart:100-102`, `nav_track_progress_controller.dart:372`, `navigation_screen.dart:833`) and keep working.

## Additions for Step 0

| Key | EN | RO |
|---|---|---|
| `group_waiting_network` | Waiting for signal to reconnect the group | Aștept semnal ca să reconectez grupul |

Placeholders of keys already listed in Step 0 that this stream relies on: `group_rejoin_last` `{code}` (String, the formatted code `XXXX XXXX`), `group_member_last_seen` `{minutes}` (int). Existing keys reused: `group_code_invalid`, `something_went_wrong`, `group_mode_ble`. No permission, plist, entitlement or asset.

## Order of work

1. **B1 store** (`services/group_session_store.dart` + its test) — everything else imports it (`classifyGroupError` too).
2. **B1 provider** (`group_session_provider.dart` + restore tests).
3. **B2** — sheet (`group_sheet.dart`), navigation create/join and seed block, sync controller 404 handling. Needs 1 and 2.
4. **B3** — sync controller member retention and clock conversion, sheet "last seen". Same files as B2: do it after B2, same agent.
5. **B4 fusion** (`cooperative_gps_fusion.dart` + `test/util/navigation/cooperative_gps_fusion_test.dart`) touches no file of steps 1–4 and **can run in parallel with steps 1–4**.
6. **B4 rest** — scheduler (+ its one test expectation), sync controller beacon/stale accuracy, navigation `_peerObservations`. After 4 (sync controller) and 5 (`groupWireAccuracy`, `isStaleWireAccuracy`).

## Codebase primer

**Backend (Go, `db/routes/trail_live_groups.go`, PocketBase v0.38).** Dio base URL ends in `/api/v1`; every call sends header `X-Device-Token` (`trail_live_service.dart:322-336`).

| Call | Request | 200 response | Other statuses |
|---|---|---|---|
| `POST /live/groups` (`:427-551`) | `{trailId?, displayName, preferredCode?, lat?, lon?, …}` | `GroupSessionDto` | 409 `code_taken` (only with `preferredCode`), 400 |
| `GET /live/groups/{code}` (`:558-600`) | — | member: `GroupSessionDto`; non-member: `{code, member_count}` | 400 invalid code, 404 "Group not found or expired", 429 after 10 failed lookups / 10 min |
| `POST /live/groups/{code}/join` (`:617-683`) | `{displayName, lat?, …}` | `GroupSessionDto`, TTL reset to now + 12 h | 400, 404, 429 |
| `POST /live/groups/{code}/ping[?ack=1]` (`:700-783`) | `{displayName?, lat, lon (required), ele, accuracy, heading?, speed?, alongTrackM?, inNavigation, offTrail, stationary}` — unknown fields ignored | full `GroupSessionDto`, or with `ack=1` `{ok:true, code, selfMemberId, expiresAt}` | 400, **404 when the group is not active** (a non-member ping is accepted and re-adds the member) |
| `POST /live/groups/{code}/leave` (`:786-825`) | `{}` | `{ok, groupCode, memberId}` | 400 |

`GroupSessionDto = {code, trailId, expiresAt (RFC 3339), selfMemberId, watchActive, members: [GroupMemberDto]}`; `GroupMemberDto = {memberId, displayName, colorHex, lat, lon, ele, accuracy, heading?, speed?, alongTrackM?, inNavigation, offTrail, stationary, isSelf, updatedAt}` where `updatedAt` = when the server received that member's last ping. Every ping broadcasts SSE `group_member_update {type, groupCode, member}` (`:766-771`); leave broadcasts `group_member_left {type, groupCode, memberId}`. A group lives 12 h after its last create/join/ping (`groupDefaultTTL`, `:29`); the header is in SQLite table `trail_groups`, members only in RAM, listed when seen in the last 10 min, deleted after 2 h idle (`cleanTrailGroupsGC`, `:827-850`). So "404" means exactly "this code has no active group on the server".

**Client API** — `TrailLiveService` (`services/trail_live_service.dart`, provider `trailLiveServiceProvider` `:1137-1149`, `null` in unconfigured tests): `createGroup` `:816-839`, `getGroup` `:841-852`, `joinGroup` `:854-869`, `pingGroup` `:871-941` (ack-only answer rebuilt from a cache, `hasMembersSnapshot: false`), `leaveGroup` `:943-951`. Errors are raw `DioException`s. `isConnectionFailure(DioException)` (`util/connectivity.dart:26-33`, re-exported by `online_status_provider.dart`) is the app's "never reached a server" rule. Models: `GroupSessionModel` / `GroupMemberModel` (`models/live/trail_live_models.dart:981-1240`); `copyWith` cannot set a field to `null`; no `==` override (identity).

**Data flow today.**
- `GlobalGroupSessionController` (`provider/group_session_provider.dart:19-197`, `globalGroupSessionProvider`) starts at `null`, keeps the group in memory only, mirrors it into `sessionNotifier` for the sheet. Used by the map tab (`routes/map_screen.dart:706`, active-group pill) and by `openGlobalGroupSheet` (`:227-274`).
- `NavigationScreen` keeps its own copy in `_liveSync.groupSession` (`navigation_screen.dart:333`), seeds it once from the provider at `:648-653` and pushes every change back with `syncExternalSession` (`:654-660`). Create/join from inside navigation go through `_handleCreateGroup` / `_handleJoinGroup` (`:1557-1627`), leave through `_handleLeaveGroup` (`:1629-1655`), offline→server upgrade at `:2427-2460`.
- `NavLiveSyncController` (`services/navigation/nav_live_sync_controller.dart`): `onLiveCommunityFix` (`:172-219`, per fix) sends the BLE group packet through a `MoveOrElapsedGate` (`:137-141`, 5 m AND 3 s, or 15 s / 120 s in stationary sleep); `executeCoalescedRadioBurst` (`:235-329`, called by `RadioSyncScheduler`) sends the group ping and merges the answer with `mergeGroupMembersWithBle` (`:505-544`, rebuilds the list from the server list → members the server stopped listing disappear); SSE events at `:395-499`; BLE packets at `:546-601`.
- `RadioSyncScheduler.computeBaseInterval` (`services/power/radio_sync_scheduler.dart:51-68`): SOS 10 s, **stationary 300 s**, group 15 s fg / 30 s bg.
- Fusion: per fix, `navigation_screen.dart:787-791` → `NavTrackProgressController.fuseIncomingFix` → `CooperativeGpsFusion.fuse` with peers from `NavigationScreen._peerObservations` (`:866-884`, a peer without timestamp gets `nowMs` = always fresh). `fuse` returns the own fix whenever own accuracy ≤ 12 m (`:190`); peers count for 12 s (`:79`).

**Tests to copy.**
- Sync controller: `test/services/navigation/nav_live_sync_offtrail_ping_test.dart` (subclass `TrailLiveService`, override `pingGroup`, build `NavLiveSyncController` with closures) and `nav_live_sync_controller_test.dart` (`fakeAsync`, fixed `clock`).
- Provider: `ProviderContainer(overrides: [...])`, `trailLiveServiceProvider.overrideWithValue(fake)`; `onlineStatusProvider` needs no override (its `build()` returns `true` and reads nothing).
- Sheet: `test/components/navigation/group_sheet_board_test.dart:8-20` (`wrapSheet` with `AppLocalizations.localizationsDelegates`, locale `ro`).
- Fusion: `test/util/navigation/smart_navigation_test.dart:67-145`.
- Files: `test/store/local_photo_store_test.dart` uses `Directory.systemTemp.createTemp`.

Test data uses **synthetic coordinates** around 45.4400, 25.5500 (as the existing tests do), never the field-test points (DF-7: the owner's location data stays out of the repo). At that latitude 1 m north = 0.000008983° lat, 1 m east = 0.000012802° lon.

---

## Task B1: persist the group

**Files:**
- Create `app/lib/services/group_session_store.dart`.
- Modify `app/lib/provider/group_session_provider.dart` (whole file, 274 lines → rewritten below).
- Test: create `app/test/provider/group_session_store_test.dart`, `app/test/provider/group_session_restore_test.dart`.

**Interfaces:**
- Produces (C-9): `StoredGroupSession`, `GroupSessionStore { load, save, clear }` + `loadLastLeft / saveLastLeft / clearLastLeft`; `GroupErrorKind`, `GroupActionException`, `classifyGroupError(Object)`, `kGroupTtl`.
- Produces in the provider file: `groupSessionStoreProvider`, `groupSessionClockProvider`, and on `GlobalGroupSessionController`: `waitingForNetworkNotifier` (`ValueNotifier<bool>`), `lastLeftNotifier` (`ValueNotifier<StoredGroupSession?>`), `expiredCodeNotifier` (`ValueNotifier<String?>`), `restoreDone` (`Future<void>`, tests), `rejoinCodeFor(String? trailId)`, `markGroupExpired(String code)`, `syncExternalSession(GroupSessionModel?, {String? displayName})`.
- Consumes: `TrailLiveService.joinGroup / createGroup / leaveGroup`, `onlineStatusProvider`, `isConnectionFailure`.

**Current code** (`app/lib/provider/group_session_provider.dart:25-32`):

```dart
  @override
  GroupSessionModel? build() {
    ref.onDispose(() {
      sessionNotifier.dispose();
      busyNotifier.dispose();
    });
    return null;
  }
```

Constants and why:
- `kGroupTtl = 12 h` — server `groupDefaultTTL`. Offline Bluetooth groups have no server expiry; they get `savedAt + 12 h` once and keep it.
- Validation: code `^[A-HJ-NP-Z2-9]{6}([A-HJ-NP-Z2-9]{2})?$` (same as `kValidGroupCodeRegex`, `group_sheet.dart:19-21`); member id `^[0-9a-f]{12}$` (server `hex(sha256)[:12]`, offline `deriveOfflineGroupMemberId`, `sos_crypto_and_outbox.dart:159-168`); trail id `^[A-Za-z0-9_-]{1,64}$` or null; display name 1–24 runes after trim (server `sanitizePlainText(…, 24)`); dates parse as ISO-8601, year 2020–2100, `expiresAt ≥ savedAt`, `expiresAt − savedAt ≤ 13 h` (12 h TTL + 1 h slack for clock noise).
- `kGroupExpirySaveStep = 10 min` — every ping moves `expiresAt` to now + 12 h; saving at most once per 10 min of TTL movement keeps the file within 10 min of the truth with ≤ 6 writes an hour.
- `kGroupRestoreRetryDelays = [15 s, 30 s, 60 s, 180 s]` — same steps as `RadioSyncScheduler.offlineProbeDelayForFailure` (`radio_sync_scheduler.dart:70-78`).

Restore outcomes (exact behaviour of `build()`):
1. No file, or a file that fails to parse/validate → the store deletes it, state stays `null`.
2. File present, `now ≥ expiresAt` → delete, `null`, no network call.
3. File present, offline Bluetooth group → restore at once from the file, no network call.
4. Server group, `joinGroup` → **200**: state = the server session (`isOfflineBleGroup: false`, `trailId` falls back to the stored one), file saved with the new `expiresAt`, `waitingForNetworkNotifier = false`.
5. Server group, **404 or 400**: delete the file, state `null`, code added to the expired set (no rejoin offer for it). If the group had been shown (a retry after "waiting"), state becomes `null` and `expiredCodeNotifier.value = code`.
6. Server group, **network error, 5xx, 408, 429, or no configured service**: state = a placeholder session from the file (`hasMembersSnapshot: false`, only the self member at 0,0, `inNavigation: false`), `waitingForNetworkNotifier = true`, retry after 15/30/60/180 s, and at once when `onlineStatusProvider` turns `true`. The retry stops when: a retry succeeds (→ 4), gets 404 (→ 5), the user leaves / creates / joins another group, or navigation's own ping confirms the group (`syncExternalSession` with the same code and a members snapshot or a new `expiresAt`).
7. If the user already created/joined a group before the file finished loading, the stored one is ignored (not deleted; the next save overwrites it).

UI for "waiting": the sheet's active-code card shows a row with `Icons.cloud_off_rounded` + `group_waiting_network` (B2 sheet step). The map pill and navigation show the group as usual (members fill in once a ping succeeds).

- [ ] **Step 1 — failing store test.** Create `app/test/provider/group_session_store_test.dart`:

```dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/services/group_session_store.dart';

StoredGroupSession _session({
  String code = 'K7P42X9M',
  String selfMemberId = 'a1b2c3d4e5f6',
  String? trailId = 'trail_bucegi1',
  bool isOfflineBleGroup = false,
  String displayName = 'Grigore',
  DateTime? expiresAt,
  DateTime? savedAt,
}) {
  final saved = savedAt ?? DateTime.utc(2026, 11, 21, 9, 31);
  return StoredGroupSession(
    code: code,
    selfMemberId: selfMemberId,
    trailId: trailId,
    isOfflineBleGroup: isOfflineBleGroup,
    displayName: displayName,
    expiresAt: expiresAt ?? saved.add(const Duration(hours: 12)),
    savedAt: saved,
  );
}

void main() {
  late Directory dir;
  late GroupSessionStore store;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('group_session_store_test');
    store = GroupSessionStore.forDirectory(dir);
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  File activeFile() => File('${dir.path}/${GroupSessionStore.fileName}');

  group('GroupSessionStore', () {
    test('a saved group is read back by a new store (process death)', () async {
      await store.save(_session());
      final reopened = GroupSessionStore.forDirectory(dir);
      final loaded = await reopened.load();
      expect(loaded, isNotNull);
      expect(loaded!.code, 'K7P42X9M');
      expect(loaded.selfMemberId, 'a1b2c3d4e5f6');
      expect(loaded.trailId, 'trail_bucegi1');
      expect(loaded.isOfflineBleGroup, isFalse);
      expect(loaded.displayName, 'Grigore');
      expect(loaded.expiresAt, DateTime.utc(2026, 11, 21, 21, 31));
      expect(loaded.savedAt, DateTime.utc(2026, 11, 21, 9, 31));
    });

    test('writes atomically: no .tmp file is left behind', () async {
      await store.save(_session());
      expect(await activeFile().exists(), isTrue);
      expect(await File('${activeFile().path}.tmp').exists(), isFalse);
    });

    test('a file that is not JSON is treated as absent and deleted', () async {
      await activeFile().writeAsString('{"code": "K7P4');
      expect(await store.load(), isNull);
      expect(await activeFile().exists(), isFalse);
    });

    test('a row with invalid values is treated as absent and deleted', () async {
      final bad = <Map<String, Object?>>[
        {..._session().toJson(), 'code': 'BAD'},
        {..._session().toJson(), 'selfMemberId': 'ble-self'},
        {..._session().toJson(), 'displayName': '   '},
        {..._session().toJson(), 'displayName': 'x' * 25},
        {..._session().toJson(), 'trailId': 'bad id/with slash'},
        {..._session().toJson(), 'isOfflineBleGroup': 'no'},
        {..._session().toJson(), 'expiresAt': 'not a date'},
        {
          ..._session().toJson(),
          'expiresAt': DateTime.utc(2026, 11, 21, 8).toIso8601String(),
        },
        {
          ..._session().toJson(),
          'expiresAt': DateTime.utc(2026, 11, 23).toIso8601String(),
        },
      ];
      for (final row in bad) {
        await activeFile().writeAsString(jsonEncode(row));
        expect(await store.load(), isNull, reason: '$row');
        expect(await activeFile().exists(), isFalse, reason: '$row');
      }
    });

    test('save never writes an invalid row', () async {
      await store.save(_session(selfMemberId: 'm1'));
      expect(await activeFile().exists(), isFalse);
    });

    test('clear removes the file and is safe when it is missing', () async {
      await store.save(_session());
      await store.clear();
      expect(await activeFile().exists(), isFalse);
      await store.clear();
      expect(await store.load(), isNull);
    });

    test('the last-left group is kept in its own file', () async {
      await store.save(_session(code: 'K7P42X9M'));
      await store.saveLastLeft(_session(code: 'C7QU5H47'));
      expect((await store.load())!.code, 'K7P42X9M');
      expect((await store.loadLastLeft())!.code, 'C7QU5H47');
      await store.clearLastLeft();
      expect(await store.loadLastLeft(), isNull);
      expect((await store.load())!.code, 'K7P42X9M');
    });

    test('a save followed at once by clear ends cleared (writes are serial)', () async {
      unawaited(store.save(_session()));
      await store.clear();
      expect(await store.load(), isNull);
    });

    test('an unavailable directory reads as absent and never throws', () async {
      final broken = GroupSessionStore(
        directory: () async => throw const FileSystemException('no dir'),
      );
      expect(await broken.load(), isNull);
      await broken.save(_session());
      await broken.clear();
    });
  });

  group('classifyGroupError', () {
    DioException http(int status) {
      final ro = RequestOptions(path: '/live/groups/K7P42X9M/join');
      return DioException(
        requestOptions: ro,
        type: DioExceptionType.badResponse,
        response: Response<Object?>(requestOptions: ro, statusCode: status),
      );
    }

    test('maps statuses and transport errors', () {
      expect(classifyGroupError(http(404)), GroupErrorKind.expired);
      expect(classifyGroupError(http(400)), GroupErrorKind.invalidCode);
      expect(classifyGroupError(http(500)), GroupErrorKind.network);
      expect(classifyGroupError(http(503)), GroupErrorKind.network);
      expect(classifyGroupError(http(429)), GroupErrorKind.network);
      expect(classifyGroupError(http(403)), GroupErrorKind.other);
      expect(
        classifyGroupError(
          DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
        GroupErrorKind.network,
      );
      expect(
        classifyGroupError(const SocketException('down')),
        GroupErrorKind.network,
      );
      expect(classifyGroupError(TimeoutException('t')), GroupErrorKind.network);
      expect(classifyGroupError(StateError('x')), GroupErrorKind.other);
      expect(
        classifyGroupError(const GroupActionException(GroupErrorKind.expired)),
        GroupErrorKind.expired,
      );
    });
  });
}
```

- [ ] **Step 2 — run, expect failure.** `cd app && flutter test test/provider/group_session_store_test.dart` → compile error: `Target of URI doesn't exist: 'package:wanderer/services/group_session_store.dart'`.

- [ ] **Step 3 — implement the store.** Create `app/lib/services/group_session_store.dart`:

```dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wanderer/util/connectivity.dart';

/// Lifetime of a server group after its last create/join/ping
/// (`groupDefaultTTL` in db/routes/trail_live_groups.go). Offline Bluetooth
/// groups get the same lifetime from their first save.
const Duration kGroupTtl = Duration(hours: 12);

final RegExp _kCodeRe = RegExp(r'^[A-HJ-NP-Z2-9]{6}([A-HJ-NP-Z2-9]{2})?$');
final RegExp _kMemberIdRe = RegExp(r'^[0-9a-f]{12}$');
final RegExp _kTrailIdRe = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

/// The group this phone is in, as saved in `group_session.json` (contract C-9).
class StoredGroupSession {
  const StoredGroupSession({
    required this.code,
    required this.selfMemberId,
    required this.trailId,
    required this.isOfflineBleGroup,
    required this.displayName,
    required this.expiresAt,
    required this.savedAt,
  });

  final String code;
  final String selfMemberId;
  final String? trailId;
  final bool isOfflineBleGroup;
  final String displayName;
  final DateTime expiresAt; // UTC
  final DateTime savedAt; // UTC

  Map<String, Object?> toJson() => <String, Object?>{
    'v': 1,
    'code': code,
    'selfMemberId': selfMemberId,
    'trailId': trailId,
    'isOfflineBleGroup': isOfflineBleGroup,
    'displayName': displayName,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
    'savedAt': savedAt.toUtc().toIso8601String(),
  };

  /// Returns null for anything that is not a valid saved group.
  static StoredGroupSession? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final code = raw['code'];
    if (code is! String || !_kCodeRe.hasMatch(code)) return null;
    final selfId = raw['selfMemberId'];
    if (selfId is! String || !_kMemberIdRe.hasMatch(selfId)) return null;
    final trailId = raw['trailId'];
    if (trailId != null && (trailId is! String || !_kTrailIdRe.hasMatch(trailId))) {
      return null;
    }
    final offline = raw['isOfflineBleGroup'];
    if (offline is! bool) return null;
    final rawName = raw['displayName'];
    if (rawName is! String) return null;
    final name = rawName.trim();
    if (name.isEmpty || name.runes.length > 24) return null;
    final expiresAt = _parseUtc(raw['expiresAt']);
    final savedAt = _parseUtc(raw['savedAt']);
    if (expiresAt == null || savedAt == null) return null;
    if (expiresAt.isBefore(savedAt)) return null;
    if (expiresAt.difference(savedAt) > kGroupTtl + const Duration(hours: 1)) {
      return null;
    }
    return StoredGroupSession(
      code: code,
      selfMemberId: selfId,
      trailId: trailId as String?,
      isOfflineBleGroup: offline,
      displayName: name,
      expiresAt: expiresAt,
      savedAt: savedAt,
    );
  }

  static DateTime? _parseUtc(Object? value) {
    if (value is! String) return null;
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return null;
    final utc = parsed.toUtc();
    if (utc.year < 2020 || utc.year > 2100) return null;
    return utc;
  }
}

/// Why a group call failed, as far as the UI cares.
enum GroupErrorKind {
  /// Nothing (working) answered: no signal, timeout, 5xx, 408, 429.
  network,

  /// 404: the code has no active group on the server.
  expired,

  /// 400: the server refused the code.
  invalidCode,

  /// Anything else (401/403/409/parse errors).
  other,
}

class GroupActionException implements Exception {
  const GroupActionException(this.kind);
  final GroupErrorKind kind;

  @override
  String toString() => 'GroupActionException($kind)';
}

GroupErrorKind classifyGroupError(Object error) {
  if (error is GroupActionException) return error.kind;
  if (error is DioException) {
    if (isConnectionFailure(error)) return GroupErrorKind.network;
    if (error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return GroupErrorKind.network;
    }
    final status = error.response?.statusCode;
    if (status == 404) return GroupErrorKind.expired;
    if (status == 400) return GroupErrorKind.invalidCode;
    if (status != null && (status >= 500 || status == 408 || status == 429)) {
      return GroupErrorKind.network;
    }
    return GroupErrorKind.other;
  }
  if (error is SocketException ||
      error is TimeoutException ||
      error is HttpException) {
    return GroupErrorKind.network;
  }
  return GroupErrorKind.other;
}

/// Saves the current group (and the last group the user left) as small JSON
/// files in the app documents directory. Every write is atomic (write
/// `<name>.tmp`, then rename) and all operations run one after another, so a
/// `clear` issued after a `save` always wins. Never throws.
class GroupSessionStore {
  GroupSessionStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationDocumentsDirectory;

  factory GroupSessionStore.forDirectory(Directory dir) =>
      GroupSessionStore(directory: () async => dir);

  static const String fileName = 'group_session.json';
  static const String lastLeftFileName = 'group_session_last.json';

  final Future<Directory> Function() _directory;
  Future<void> _tail = Future<void>.value();

  Future<StoredGroupSession?> load() => _serial(() => _read(fileName));
  Future<void> save(StoredGroupSession session) =>
      _serial(() => _write(fileName, session));
  Future<void> clear() => _serial(() => _delete(fileName));

  Future<StoredGroupSession?> loadLastLeft() =>
      _serial(() => _read(lastLeftFileName));
  Future<void> saveLastLeft(StoredGroupSession session) =>
      _serial(() => _write(lastLeftFileName, session));
  Future<void> clearLastLeft() => _serial(() => _delete(lastLeftFileName));

  Future<T> _serial<T>(Future<T> Function() op) {
    final completer = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await op());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<File?> _file(String name) async {
    try {
      final dir = await _directory();
      return File(p.join(dir.path, name));
    } catch (_) {
      return null;
    }
  }

  Future<StoredGroupSession?> _read(String name) async {
    final file = await _file(name);
    if (file == null) return null;
    try {
      if (!await file.exists()) return null;
      final parsed = StoredGroupSession.fromJson(
        jsonDecode(await file.readAsString()),
      );
      if (parsed == null) await _deleteFile(file);
      return parsed;
    } catch (_) {
      await _deleteFile(file);
      return null;
    }
  }

  Future<void> _write(String name, StoredGroupSession session) async {
    final json = session.toJson();
    if (StoredGroupSession.fromJson(json) == null) return;
    final file = await _file(name);
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(json), flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      // Best effort: worst case the group is not restored after a crash.
    }
  }

  Future<void> _delete(String name) async {
    final file = await _file(name);
    if (file != null) await _deleteFile(file);
  }

  static Future<void> _deleteFile(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
```

- [ ] **Step 4 — run, expect pass.** `cd app && flutter test test/provider/group_session_store_test.dart` → `All tests passed!` (10 tests).

- [ ] **Step 5 — failing provider tests.** Create `app/test/provider/group_session_restore_test.dart`:

```dart
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/models/live/trail_live_models.dart';
import 'package:wanderer/provider/group_session_provider.dart';
import 'package:wanderer/provider/online_status_provider.dart';
import 'package:wanderer/services/group_session_store.dart';
import 'package:wanderer/services/trail_live_service.dart';

const _code = 'K7P42X9M';
const _selfId = 'a1b2c3d4e5f6';
final _now = DateTime.utc(2026, 11, 21, 11, 19);

class _MemoryStore extends GroupSessionStore {
  _MemoryStore({this.active, this.lastLeft})
    : super(directory: () async => Directory.systemTemp);

  StoredGroupSession? active;
  StoredGroupSession? lastLeft;
  int saves = 0;

  @override
  Future<StoredGroupSession?> load() async => active;
  @override
  Future<void> save(StoredGroupSession session) async {
    saves++;
    active = session;
  }

  @override
  Future<void> clear() async => active = null;
  @override
  Future<StoredGroupSession?> loadLastLeft() async => lastLeft;
  @override
  Future<void> saveLastLeft(StoredGroupSession session) async =>
      lastLeft = session;
  @override
  Future<void> clearLastLeft() async => lastLeft = null;
}

class _FakeGroupService extends TrailLiveService {
  _FakeGroupService()
    : super(
        dio: Dio(BaseOptions(baseUrl: 'https://example.test/api/v1')),
        tokenLoader: () async => '0' * 64,
      );

  Object? joinError;
  Object? createError;
  int joinCalls = 0;
  DateTime serverExpiresAt = DateTime.utc(2026, 11, 21, 23, 19);

  GroupSessionModel _session(String code) => GroupSessionModel(
    code: code,
    trailId: 'trail_bucegi1',
    expiresAt: serverExpiresAt,
    selfMemberId: _selfId,
    members: <GroupMemberModel>[
      const GroupMemberModel(
        memberId: _selfId,
        displayName: 'Grigore',
        lat: 45.44,
        lon: 25.55,
        isSelf: true,
      ),
      const GroupMemberModel(
        memberId: 'b1b2c3d4e5f6',
        displayName: 'Maria',
        lat: 45.4401,
        lon: 25.55,
      ),
    ],
  );

  @override
  Future<GroupSessionModel> joinGroup({
    required String code,
    required String displayName,
  }) async {
    joinCalls++;
    final e = joinError;
    if (e != null) throw e;
    return _session(code);
  }

  @override
  Future<GroupSessionModel> createGroup({
    String? trailId,
    required String displayName,
    String? preferredCode,
  }) async {
    final e = createError;
    if (e != null) throw e;
    return _session(_code);
  }

  @override
  Future<void> leaveGroup(String code) async {}
}

DioException _http(int status) {
  final ro = RequestOptions(path: '/live/groups/$_code/join');
  return DioException(
    requestOptions: ro,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(requestOptions: ro, statusCode: status),
  );
}

DioException _offline() => DioException(
  requestOptions: RequestOptions(path: '/live/groups/$_code/join'),
  type: DioExceptionType.connectionError,
);

StoredGroupSession _stored({
  bool offline = false,
  DateTime? expiresAt,
  String code = _code,
}) => StoredGroupSession(
  code: code,
  selfMemberId: _selfId,
  trailId: 'trail_bucegi1',
  isOfflineBleGroup: offline,
  displayName: 'Grigore',
  expiresAt: expiresAt ?? DateTime.utc(2026, 11, 21, 21, 43),
  savedAt: DateTime.utc(2026, 11, 21, 9, 43),
);

ProviderContainer _container(_MemoryStore store, _FakeGroupService service) =>
    ProviderContainer(
      overrides: [
        groupSessionStoreProvider.overrideWithValue(store),
        groupSessionClockProvider.overrideWithValue(() => _now),
        trailLiveServiceProvider.overrideWithValue(service),
      ],
    );

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GlobalGroupSessionController restore (B1)', () {
    test('200: restores the server group after a process death', () async {
      final store = _MemoryStore(active: _stored());
      final service = _FakeGroupService();
      final c = _container(store, service);
      addTearDown(c.dispose);

      expect(c.read(globalGroupSessionProvider), isNull);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;
      await _settle();

      final s = c.read(globalGroupSessionProvider);
      expect(s, isNotNull);
      expect(s!.code, _code);
      expect(s.isOfflineBleGroup, isFalse);
      expect(s.members, hasLength(2));
      expect(service.joinCalls, 1);
      expect(ctrl.waitingForNetworkNotifier.value, isFalse);
      expect(ctrl.sessionNotifier.value?.code, _code);
      expect(store.active!.expiresAt, DateTime.utc(2026, 11, 21, 23, 19));
    });

    test('expired file is cleared without any network call', () async {
      final store = _MemoryStore(
        active: _stored(expiresAt: DateTime.utc(2026, 11, 21, 11, 0)),
      );
      final service = _FakeGroupService();
      final c = _container(store, service);
      addTearDown(c.dispose);

      await c.read(globalGroupSessionProvider.notifier).restoreDone;
      expect(c.read(globalGroupSessionProvider), isNull);
      expect(store.active, isNull);
      expect(service.joinCalls, 0);
    });

    test('404: the group has ended, file cleared, state stays null', () async {
      final store = _MemoryStore(active: _stored());
      final service = _FakeGroupService()..joinError = _http(404);
      final c = _container(store, service);
      addTearDown(c.dispose);

      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;
      expect(c.read(globalGroupSessionProvider), isNull);
      expect(store.active, isNull);
      expect(ctrl.waitingForNetworkNotifier.value, isFalse);
      expect(ctrl.rejoinCodeFor('trail_bucegi1'), isNull);
    });

    test('network error: restored as waiting and retried with backoff', () {
      fakeAsync((async) {
        final store = _MemoryStore(active: _stored());
        final service = _FakeGroupService()..joinError = _offline();
        final c = _container(store, service);

        final ctrl = c.read(globalGroupSessionProvider.notifier);
        async.flushMicrotasks();

        final waiting = c.read(globalGroupSessionProvider);
        expect(waiting?.code, _code);
        expect(waiting!.hasMembersSnapshot, isFalse);
        expect(ctrl.waitingForNetworkNotifier.value, isTrue);
        expect(service.joinCalls, 1);
        expect(store.active, isNotNull, reason: 'kept for the next start');

        async.elapse(const Duration(seconds: 14));
        expect(service.joinCalls, 1);
        async.elapse(const Duration(seconds: 2)); // 16 s: first retry
        expect(service.joinCalls, 2);
        expect(ctrl.waitingForNetworkNotifier.value, isTrue);

        service.joinError = null;
        async.elapse(const Duration(seconds: 31)); // second retry at +30 s
        expect(service.joinCalls, 3);
        expect(ctrl.waitingForNetworkNotifier.value, isFalse);
        expect(c.read(globalGroupSessionProvider)!.members, hasLength(2));

        async.elapse(const Duration(minutes: 5));
        expect(service.joinCalls, 3, reason: 'no retry after success');
        c.dispose();
      });
    });

    test('coming back online retries at once', () {
      fakeAsync((async) {
        final store = _MemoryStore(active: _stored());
        final service = _FakeGroupService()..joinError = _offline();
        final c = _container(store, service);
        final ctrl = c.read(globalGroupSessionProvider.notifier);
        async.flushMicrotasks();
        expect(service.joinCalls, 1);

        c.read(onlineStatusProvider.notifier).markOffline();
        async.flushMicrotasks();
        service.joinError = null;
        c.read(onlineStatusProvider.notifier).markOnline();
        async.flushMicrotasks();

        expect(service.joinCalls, 2);
        expect(ctrl.waitingForNetworkNotifier.value, isFalse);
        c.dispose();
      });
    });

    test('offline Bluetooth group restores locally without a call', () async {
      final store = _MemoryStore(active: _stored(offline: true));
      final service = _FakeGroupService();
      final c = _container(store, service);
      addTearDown(c.dispose);

      await c.read(globalGroupSessionProvider.notifier).restoreDone;
      final s = c.read(globalGroupSessionProvider);
      expect(s?.code, _code);
      expect(s!.isOfflineBleGroup, isTrue);
      expect(s.selfMemberId, _selfId);
      expect(service.joinCalls, 0);
    });

    test('a group created during the restore wins', () async {
      final store = _MemoryStore(active: _stored(code: 'C7QU5H47'));
      final service = _FakeGroupService();
      final c = _container(store, service);
      addTearDown(c.dispose);

      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.createGroup('Grigore', trailId: 'trail_bucegi1');
      await ctrl.restoreDone;
      await _settle();
      expect(c.read(globalGroupSessionProvider)!.code, _code);
      expect(store.active!.code, _code);
      expect(ctrl.waitingForNetworkNotifier.value, isFalse);
    });
  });

  group('GlobalGroupSessionController persistence', () {
    test('create saves, leave clears and offers rejoin on the same trail', () async {
      final store = _MemoryStore();
      final service = _FakeGroupService();
      final c = _container(store, service);
      addTearDown(c.dispose);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;

      await ctrl.createGroup('Grigore', trailId: 'trail_bucegi1');
      await _settle();
      expect(store.active?.code, _code);
      expect(store.active!.displayName, 'Grigore');

      await ctrl.leaveGroup();
      await _settle();
      expect(store.active, isNull);
      expect(store.lastLeft?.code, _code);
      expect(ctrl.rejoinCodeFor('trail_bucegi1'), _code);
      expect(ctrl.rejoinCodeFor(null), _code);
      expect(ctrl.rejoinCodeFor('other_trail'), isNull);
    });

    test('syncExternalSession saves navigation groups and throttles expiresAt', () async {
      final store = _MemoryStore();
      final c = _container(store, _FakeGroupService());
      addTearDown(c.dispose);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;

      final base = GroupSessionModel(
        code: _code,
        selfMemberId: _selfId,
        expiresAt: DateTime.utc(2026, 11, 21, 23, 19),
      );
      ctrl.syncExternalSession(base, displayName: 'Ana');
      await _settle();
      expect(store.saves, 1);
      expect(store.active!.displayName, 'Ana');

      ctrl.syncExternalSession(
        base.copyWith(expiresAt: DateTime.utc(2026, 11, 21, 23, 24)),
      );
      await _settle();
      expect(store.saves, 1, reason: '5 min of TTL movement is not saved');

      ctrl.syncExternalSession(
        base.copyWith(expiresAt: DateTime.utc(2026, 11, 21, 23, 30)),
      );
      await _settle();
      expect(store.saves, 2);
    });

    test('markGroupExpired: no rejoin offer for an ended group', () async {
      final store = _MemoryStore();
      final c = _container(store, _FakeGroupService());
      addTearDown(c.dispose);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;
      ctrl.syncExternalSession(
        GroupSessionModel(
          code: _code,
          selfMemberId: _selfId,
          expiresAt: DateTime.utc(2026, 11, 21, 23, 19),
        ),
        displayName: 'Ana',
      );
      await _settle();

      ctrl.syncExternalSession(null); // navigation saw the 404
      ctrl.markGroupExpired(_code);
      await _settle();
      expect(store.active, isNull);
      expect(store.lastLeft, isNull);
      expect(ctrl.rejoinCodeFor(null), isNull);
    });
  });

  group('GlobalGroupSessionController no silent failures (B2)', () {
    test('create falls back to Bluetooth only on a network error', () async {
      final service = _FakeGroupService()..createError = _offline();
      final c = _container(_MemoryStore(), service);
      addTearDown(c.dispose);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;

      final s = await ctrl.createGroup('Grigore');
      expect(s!.isOfflineBleGroup, isTrue);
      expect(s.code, hasLength(8));
    });

    test('create with HTTP 403 throws instead of inventing a group', () async {
      final service = _FakeGroupService()..createError = _http(403);
      final c = _container(_MemoryStore(), service);
      addTearDown(c.dispose);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;

      await expectLater(
        ctrl.createGroup('Grigore'),
        throwsA(
          isA<GroupActionException>().having(
            (e) => e.kind,
            'kind',
            GroupErrorKind.other,
          ),
        ),
      );
      expect(c.read(globalGroupSessionProvider), isNull);
    });

    test('join 404 throws expired and creates no Bluetooth group', () async {
      final service = _FakeGroupService()..joinError = _http(404);
      final c = _container(_MemoryStore(), service);
      addTearDown(c.dispose);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;

      await expectLater(
        ctrl.joinGroup(_code, 'Grigore'),
        throwsA(
          isA<GroupActionException>().having(
            (e) => e.kind,
            'kind',
            GroupErrorKind.expired,
          ),
        ),
      );
      expect(c.read(globalGroupSessionProvider), isNull);
    });

    test('join network error joins over Bluetooth with the same code', () async {
      final service = _FakeGroupService()..joinError = _offline();
      final c = _container(_MemoryStore(), service);
      addTearDown(c.dispose);
      final ctrl = c.read(globalGroupSessionProvider.notifier);
      await ctrl.restoreDone;

      final s = await ctrl.joinGroup(_code, 'Grigore');
      expect(s!.isOfflineBleGroup, isTrue);
      expect(s.code, _code);
    });
  });
}
```

The writes in `_persist` run unawaited; `_settle()` (defined in the test file, below `_container`) lets them finish.

- [ ] **Step 6 — run, expect failure.** `cd app && flutter test test/provider/group_session_restore_test.dart` → compile errors: `groupSessionStoreProvider`, `groupSessionClockProvider`, `restoreDone`, `waitingForNetworkNotifier`, `rejoinCodeFor`, `markGroupExpired` undefined; `syncExternalSession` has no named parameter `displayName`.

- [ ] **Step 7 — implement the provider.** Replace `app/lib/provider/group_session_provider.dart` **lines 1–202** (imports through `globalGroupSessionProvider`) with the code below. Keep `PendingGroupJoinCodeNotifier`, `pendingGroupJoinCodeProvider` (`:204-225`) unchanged. `openGlobalGroupSheet` (`:227-274`) changes in B2.

```dart
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wanderer/components/navigation/group_sheet.dart';
import 'package:wanderer/i18n/app_localizations.dart';
import 'package:wanderer/models/live/trail_live_models.dart';
import 'package:wanderer/provider/auth_provider.dart';
import 'package:wanderer/provider/local_settings_provider.dart';
import 'package:wanderer/provider/online_status_provider.dart';
import 'package:wanderer/services/ble/sos_crypto_and_outbox.dart'
    show
        deriveBleMemberColor,
        deriveOfflineGroupMemberId,
        generateOfflineGroupCode;
import 'package:wanderer/services/group_session_store.dart';
import 'package:wanderer/services/trail_live_service.dart';
import 'package:wanderer/util/app_config.dart';

/// Where the current group is saved. Overridden in tests.
final groupSessionStoreProvider = Provider<GroupSessionStore>(
  (ref) => GroupSessionStore(),
);

/// Clock for expiry checks. Overridden in tests.
final groupSessionClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Retry steps while a restored group waits for the network.
const List<Duration> kGroupRestoreRetryDelays = <Duration>[
  Duration(seconds: 15),
  Duration(seconds: 30),
  Duration(seconds: 60),
  Duration(seconds: 180),
];

/// A new server `expiresAt` is written to disk only when it moved this much.
const Duration kGroupExpirySaveStep = Duration(minutes: 10);

class GlobalGroupSessionController extends Notifier<GroupSessionModel?> {
  final ValueNotifier<GroupSessionModel?> sessionNotifier =
      ValueNotifier<GroupSessionModel?>(null);
  final ValueNotifier<bool> busyNotifier = ValueNotifier<bool>(false);

  /// True while a restored server group could not be confirmed yet.
  final ValueNotifier<bool> waitingForNetworkNotifier = ValueNotifier<bool>(
    false,
  );

  /// The last group the user left (offered as „Intră iar în grupul …”).
  final ValueNotifier<StoredGroupSession?> lastLeftNotifier =
      ValueNotifier<StoredGroupSession?>(null);

  /// Set to a code when a shown group turned out to have ended (404).
  final ValueNotifier<String?> expiredCodeNotifier = ValueNotifier<String?>(
    null,
  );

  String _selfDisplayName = '';
  late GroupSessionStore _store;
  late DateTime Function() _clock;
  StoredGroupSession? _lastSaved;
  StoredGroupSession? _pendingRestore;
  Timer? _retryTimer;
  int _retryCount = 0;
  final Set<String> _expiredCodes = <String>{};
  Future<void> _restoreDone = Future<void>.value();

  /// Completes when the start-up restore finished its first attempt.
  @visibleForTesting
  Future<void> get restoreDone => _restoreDone;

  @override
  GroupSessionModel? build() {
    _store = ref.read(groupSessionStoreProvider);
    _clock = ref.read(groupSessionClockProvider);
    ref.onDispose(() {
      _retryTimer?.cancel();
      sessionNotifier.dispose();
      busyNotifier.dispose();
      waitingForNetworkNotifier.dispose();
      lastLeftNotifier.dispose();
      expiredCodeNotifier.dispose();
    });
    ref.listen<bool>(onlineStatusProvider, (prev, next) {
      if (next && prev == false && _pendingRestore != null) {
        _retryTimer?.cancel();
        unawaited(_attemptRestore());
      }
    });
    _restoreDone = _restoreFromStore();
    return null;
  }

  DateTime _nowUtc() => _clock().toUtc();

  String _defaultDisplayName() {
    final locale = ref.read(localeProvider) ?? const Locale('ro');
    return lookupAppLocalizations(locale).group_hiker_default;
  }

  String get selfDisplayName =>
      _selfDisplayName.isNotEmpty ? _selfDisplayName : _defaultDisplayName();

  // ---------------------------------------------------------------- restore

  Future<void> _restoreFromStore() async {
    final stored = await _store.load();
    final lastLeft = await _store.loadLastLeft();
    if (!ref.mounted) return;
    final now = _nowUtc();
    if (lastLeft != null) {
      if (now.isBefore(lastLeft.expiresAt)) {
        lastLeftNotifier.value = lastLeft;
      } else {
        unawaited(_store.clearLastLeft());
      }
    }
    if (stored == null) return;
    if (!now.isBefore(stored.expiresAt)) {
      await _store.clear();
      // TODO(wave-f-integration): NavTrace.instance.event('group', {'action': 'expired', 'code': stored.code});
      return;
    }
    if (state != null) return;
    _selfDisplayName = stored.displayName;
    _lastSaved = stored;
    if (stored.isOfflineBleGroup) {
      _setState(_sessionFromStored(stored, offline: true), persist: false);
      // TODO(wave-f-integration): NavTrace.instance.event('group', {'action': 'restore', 'code': stored.code});
      return;
    }
    _pendingRestore = stored;
    _retryCount = 0;
    await _attemptRestore();
  }

  GroupSessionModel _sessionFromStored(
    StoredGroupSession stored, {
    required bool offline,
  }) {
    return GroupSessionModel(
      code: stored.code,
      trailId: stored.trailId,
      expiresAt: offline ? null : stored.expiresAt,
      selfMemberId: stored.selfMemberId,
      isOfflineBleGroup: offline,
      hasMembersSnapshot: offline,
      members: <GroupMemberModel>[
        GroupMemberModel(
          memberId: stored.selfMemberId,
          displayName: stored.displayName,
          colorHex: deriveBleMemberColor(stored.selfMemberId),
          lat: 0.0,
          lon: 0.0,
          isSelf: true,
          viaBluetooth: offline,
        ),
      ],
    );
  }

  Future<void> _attemptRestore() async {
    final stored = _pendingRestore;
    if (stored == null) return;
    final service = ref.read(trailLiveServiceProvider);
    if (service == null || !service.isConfigured) {
      _enterWaiting(stored);
      return;
    }
    try {
      final fresh = await service.joinGroup(
        code: stored.code,
        displayName: stored.displayName,
      );
      if (!ref.mounted || _pendingRestore?.code != stored.code) return;
      _cancelPendingRestore();
      _setState(
        fresh.copyWith(
          trailId: fresh.trailId ?? stored.trailId,
          isOfflineBleGroup: false,
        ),
        displayName: stored.displayName,
      );
      // TODO(wave-f-integration): NavTrace.instance.event('group', {'action': 'restore', 'code': stored.code});
    } catch (e) {
      if (!ref.mounted || _pendingRestore?.code != stored.code) return;
      final kind = classifyGroupError(e);
      if (kind == GroupErrorKind.expired ||
          kind == GroupErrorKind.invalidCode) {
        _cancelPendingRestore();
        _expiredCodes.add(stored.code);
        if (state?.code == stored.code) {
          _setState(null, persist: false);
          expiredCodeNotifier.value = stored.code;
        }
        _lastSaved = null;
        await _store.clear();
        if (lastLeftNotifier.value?.code == stored.code && ref.mounted) {
          lastLeftNotifier.value = null;
          await _store.clearLastLeft();
        }
        // TODO(wave-f-integration): NavTrace.instance.event('group', {'action': 'expired', 'code': stored.code});
        return;
      }
      _enterWaiting(stored);
    }
  }

  void _enterWaiting(StoredGroupSession stored) {
    if (state == null) {
      _setState(_sessionFromStored(stored, offline: false), persist: false);
      // TODO(wave-f-integration): NavTrace.instance.event('group', {'action': 'restore', 'code': stored.code});
    }
    waitingForNetworkNotifier.value = true;
    final delay = kGroupRestoreRetryDelays[math.min(
      _retryCount,
      kGroupRestoreRetryDelays.length - 1,
    )];
    _retryCount++;
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () => unawaited(_attemptRestore()));
  }

  void _cancelPendingRestore() {
    _pendingRestore = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryCount = 0;
    if (ref.mounted) waitingForNetworkNotifier.value = false;
  }

  // ---------------------------------------------------------------- state

  void _setState(
    GroupSessionModel? next, {
    bool persist = true,
    String? displayName,
  }) {
    final prev = state;
    state = next;
    sessionNotifier.value = next;
    if (persist) {
      unawaited(_persist(prev, next, displayName: displayName));
    }
  }

  StoredGroupSession? _toStored(
    GroupSessionModel session, {
    String? displayName,
    required DateTime now,
  }) {
    final last = _lastSaved;
    final expiresAt =
        session.expiresAt?.toUtc() ??
        ((last != null && last.code == session.code)
            ? last.expiresAt
            : now.add(kGroupTtl));
    final rawName = (displayName ?? '').trim().isNotEmpty
        ? displayName!.trim()
        : selfDisplayName;
    final candidate = StoredGroupSession(
      code: session.code,
      selfMemberId: session.selfMemberId,
      trailId: (session.trailId?.isNotEmpty ?? false) ? session.trailId : null,
      isOfflineBleGroup: session.isOfflineBleGroup,
      displayName: rawName,
      expiresAt: expiresAt,
      savedAt: now,
    );
    // Validation lives in fromJson: an invalid session is never saved.
    return StoredGroupSession.fromJson(candidate.toJson());
  }

  Future<void> _persist(
    GroupSessionModel? prev,
    GroupSessionModel? next, {
    String? displayName,
  }) async {
    final now = _nowUtc();
    if (next == null) {
      if (prev == null) return;
      _lastSaved = null;
      await _store.clear();
      if (_expiredCodes.contains(prev.code)) return;
      final left = _toStored(prev, displayName: displayName, now: now);
      if (left == null) return;
      await _store.saveLastLeft(left);
      if (ref.mounted && !_expiredCodes.contains(prev.code)) {
        lastLeftNotifier.value = left;
      }
      return;
    }
    final stored = _toStored(next, displayName: displayName, now: now);
    if (stored == null) return;
    final last = _lastSaved;
    if (last != null &&
        last.code == stored.code &&
        last.selfMemberId == stored.selfMemberId &&
        last.isOfflineBleGroup == stored.isOfflineBleGroup &&
        last.trailId == stored.trailId &&
        last.displayName == stored.displayName &&
        stored.expiresAt.difference(last.expiresAt) < kGroupExpirySaveStep) {
      return;
    }
    _lastSaved = stored;
    await _store.save(stored);
    if (ref.mounted && lastLeftNotifier.value?.code == stored.code) {
      lastLeftNotifier.value = null;
      await _store.clearLastLeft();
    }
  }

  /// Navigation pushes every change of its own copy here.
  void syncExternalSession(GroupSessionModel? session, {String? displayName}) {
    if (identical(state, session) || state == session) return;
    final trimmed = displayName?.trim() ?? '';
    if (trimmed.isNotEmpty) _selfDisplayName = trimmed;
    final pending = _pendingRestore;
    if (pending != null) {
      if (session == null || session.code != pending.code) {
        _cancelPendingRestore();
      } else if (session.hasMembersSnapshot ||
          session.expiresAt != state?.expiresAt) {
        // Navigation's ping reached the server: the group is alive.
        _cancelPendingRestore();
      }
    }
    _setState(session, displayName: trimmed.isNotEmpty ? trimmed : null);
  }

  /// Navigation got 404 twice (ping + rejoin): the group has ended.
  void markGroupExpired(String code) {
    _expiredCodes.add(code);
    if (_pendingRestore?.code == code) _cancelPendingRestore();
    if (lastLeftNotifier.value?.code == code) {
      lastLeftNotifier.value = null;
    }
    unawaited(_store.clearLastLeft());
    if (state?.code == code) {
      _setState(null);
    } else if (_lastSaved?.code == code) {
      _lastSaved = null;
      unawaited(_store.clear());
    }
    // TODO(wave-f-integration): NavTrace.instance.event('group', {'action': 'expired', 'code': code});
  }

  /// Code to offer as „Intră iar în grupul …”, or null.
  String? rejoinCodeFor(String? trailId) {
    if (state != null) return null;
    final last = lastLeftNotifier.value;
    if (last == null) return null;
    if (_expiredCodes.contains(last.code)) return null;
    if (!_nowUtc().isBefore(last.expiresAt)) return null;
    final wanted = (trailId != null && trailId.isNotEmpty) ? trailId : null;
    if (last.trailId != null && wanted != null && last.trailId != wanted) {
      return null;
    }
    return last.code;
  }

  // ---------------------------------------------------------------- actions

  Future<GroupSessionModel> _buildOfflineBleGroup({
    required String code,
    required String displayName,
    String? trailId,
  }) async {
    final token = await LiveDeviceTokenStore.getOrCreateToken();
    final normCode = normalizeGroupCodeInput(code);
    final selfId = deriveOfflineGroupMemberId(
      groupCode: normCode,
      deviceToken: token,
    );
    final selfMember = GroupMemberModel(
      memberId: selfId,
      displayName: displayName,
      colorHex: deriveBleMemberColor(selfId),
      lat: 0.0,
      lon: 0.0,
      inNavigation: false,
      isSelf: true,
      viaBluetooth: true,
      updatedAt: DateTime.now().toUtc(),
    );
    return GroupSessionModel(
      code: normCode,
      trailId: trailId,
      selfMemberId: selfId,
      isOfflineBleGroup: true,
      members: <GroupMemberModel>[selfMember],
    );
  }

  /// Creates a server group. Falls back to a Bluetooth-only group ONLY when
  /// the server cannot be reached; any other failure throws
  /// [GroupActionException] so the sheet can say what happened.
  Future<GroupSessionModel?> createGroup(
    String displayName, {
    String? trailId,
  }) async {
    final trimmed = displayName.trim();
    final name = trimmed.isNotEmpty ? trimmed : _defaultDisplayName();
    _selfDisplayName = name;
    final cleanTrailId = (trailId != null && trailId.isNotEmpty)
        ? trailId
        : null;
    busyNotifier.value = true;
    try {
      final service = ref.read(trailLiveServiceProvider);
      final isOnline = ref.read(onlineStatusProvider);
      GroupSessionModel session;
      if (service != null && service.isConfigured && isOnline) {
        try {
          session = await service.createGroup(
            trailId: cleanTrailId,
            displayName: name,
          );
          // TODO(wave-f-integration): NavTrace.instance.event('group', {'action': 'create', 'code': session.code});
        } catch (e) {
          if (classifyGroupError(e) != GroupErrorKind.network) {
            throw const GroupActionException(GroupErrorKind.other);
          }
          session = await _buildOfflineBleGroup(
            code: generateOfflineGroupCode(),
            displayName: name,
            trailId: cleanTrailId,
          );
          // TODO(wave-f-integration): NavTrace.instance.event('group', {'action': 'offline_fallback', 'code': session.code});
        }
      } else {
        session = await _buildOfflineBleGroup(
          code: generateOfflineGroupCode(),
          displayName: name,
          trailId: cleanTrailId,
        );
        // TODO(wave-f-integration): NavTrace.instance.event('group', {'action': 'offline_fallback', 'code': session.code});
      }
      if (!ref.mounted) return session;
      _cancelPendingRestore();
      _setState(session, displayName: name);
      return session;
    } finally {
      if (ref.mounted) busyNotifier.value = false;
    }
  }

  /// Joins [code]. Network error → Bluetooth-only group with the same code.
  /// 404 → [GroupActionException] expired; 400 → invalidCode; else other.
  Future<GroupSessionModel?> joinGroup(String code, String displayName) async {
    final trimmed = displayName.trim();
    final name = trimmed.isNotEmpty ? trimmed : _defaultDisplayName();
    _selfDisplayName = name;
    final normCode = normalizeGroupCodeInput(code);
    busyNotifier.value = true;
    try {
      final service = ref.read(trailLiveServiceProvider);
      final isOnline = ref.read(onlineStatusProvider);
      GroupSessionModel session;
      if (service != null && service.isConfigured && isOnline) {
        try {
          session = await service.joinGroup(code: normCode, displayName: name);
          // TODO(wave-f-integration): NavTrace.instance.event('group', {'action': 'join', 'code': normCode});
        } catch (e) {
          final kind = classifyGroupError(e);
          if (kind != GroupErrorKind.network) {
            if (kind == GroupErrorKind.expired) _expiredCodes.add(normCode);
            throw GroupActionException(kind);
          }
          session = await _buildOfflineBleGroup(
            code: normCode,
            displayName: name,
          );
          // TODO(wave-f-integration): NavTrace.instance.event('group', {'action': 'offline_fallback', 'code': normCode});
        }
      } else {
        session = await _buildOfflineBleGroup(code: normCode, displayName: name);
        // TODO(wave-f-integration): NavTrace.instance.event('group', {'action': 'offline_fallback', 'code': normCode});
      }
      if (!ref.mounted) return session;
      _expiredCodes.remove(normCode);
      _cancelPendingRestore();
      _setState(session, displayName: name);
      return session;
    } finally {
      if (ref.mounted) busyNotifier.value = false;
    }
  }

  Future<({String token, String url, DateTime? expiresAt})?> createWatchLink(
    String code,
  ) async {
    final service = ref.read(trailLiveServiceProvider);
    if (service == null || !service.isConfigured) return null;
    final result = await service.createWatchLink(code);
    final current = state;
    if (current != null &&
        normalizeGroupCodeInput(current.code) ==
            normalizeGroupCodeInput(code)) {
      _setState(current.copyWith(watchActive: true), persist: false);
    }
    return result;
  }

  Future<void> revokeWatchLink(String code) async {
    final service = ref.read(trailLiveServiceProvider);
    if (service == null || !service.isConfigured) return;
    await service.revokeWatchLink(code);
    final current = state;
    if (current != null &&
        normalizeGroupCodeInput(current.code) ==
            normalizeGroupCodeInput(code)) {
      _setState(current.copyWith(watchActive: false), persist: false);
    }
  }

  Future<void> leaveGroup() async {
    final prev = state;
    _cancelPendingRestore();
    _setState(null);
    // TODO(wave-f-integration): if (prev != null) NavTrace.instance.event('group', {'action': 'leave', 'code': prev.code});
    if (prev == null || prev.isOfflineBleGroup) return;
    final service = ref.read(trailLiveServiceProvider);
    if (service == null || !service.isConfigured) return;
    try {
      await service.leaveGroup(prev.code);
    } catch (_) {}
  }
}

final globalGroupSessionProvider =
    NotifierProvider<GlobalGroupSessionController, GroupSessionModel?>(
      GlobalGroupSessionController.new,
    );
```

What must NOT change: the provider stays non-autoDispose; `PendingGroupJoinCodeNotifier` untouched; `syncExternalSession(session)` still works with one positional argument (`explore_quick_chips_test.dart:492-498` calls it with `selfMemberId: 'm1'`, which fails validation and is simply not saved).

- [ ] **Step 8 — run, expect pass.** `cd app && flutter test test/provider/group_session_restore_test.dart test/provider/group_session_store_test.dart test/components/map/explore_quick_chips_test.dart` → all pass (14 + 10 + existing).

- [ ] **Step 9 — analyze.** `cd app && flutter analyze lib/services/group_session_store.dart lib/provider/group_session_provider.dart test/provider/group_session_store_test.dart test/provider/group_session_restore_test.dart` → `No issues found!`

**References:** `db/routes/trail_live_groups.go` (handlers above); PocketBase v0.38.0 `tools/router/event.go:354-374` (`BindBody`); `app/lib/services/trail_live_service.dart:250-262` (existing tmp+rename pattern `_persistNotified`); Dart `File.rename` (atomic on the same filesystem on iOS/Android, POSIX `rename(2)`); Riverpod 3 `Ref.mounted` (already used in `provider/auth_provider.dart:236`).

---

## Task B2: no silent failures

**Files:**
- Modify `app/lib/provider/group_session_provider.dart` — `openGlobalGroupSheet` (`:227-274`); create/join already changed in B1.
- Modify `app/lib/components/navigation/group_sheet.dart` — `showLiveGroupSheet` (`:158-220`), `LiveGroupSheet` fields (`:222-273`), state fields (`:275-292`), `_handleCreate` (`:425-454`), `_handleJoin` (`:456-483`), `build` (code card area `:712-734`), `_buildNoGroupCard` (`:899-955`), `_buildActiveCodeCard` (`:957-1120`, waiting row only).
- Modify `app/lib/routes/navigation_screen.dart` — one import; seed/sync block `:648-660`; `_handleCreateGroup` `:1557-1589`; `_handleJoinGroup` `:1591-1627`.
- Modify `app/lib/services/navigation/nav_live_sync_controller.dart` — ping `catchError` `:294`, resync `catchError` `:429`, new `groupExpiredCode`, `_handleGroupNotFound`, `dispose` `:806-814`.
- Test: create `app/test/components/navigation/group_sheet_wave_f_test.dart`, `app/test/services/navigation/nav_live_sync_group_wave_f_test.dart` (the latter also holds B3/B4 tests).

**Interfaces:**
- Consumes: `classifyGroupError`, `GroupActionException`, `GroupErrorKind` (B1); `GlobalGroupSessionController.waitingForNetworkNotifier`, `rejoinCodeFor`, `markGroupExpired`, `selfDisplayName`, `syncExternalSession(…, displayName:)`.
- Produces: `LiveGroupSheet` / `showLiveGroupSheet` new optional params `ValueListenable<bool>? waitingForNetworkListenable`, `String? rejoinCode`, `DateTime Function()? clock` (clock is used in B3); `NavLiveSyncController.groupExpiredCode` (`ValueNotifier<String?>`).

Behaviour, exactly:

| Where | Outcome | User sees |
|---|---|---|
| create (provider / navigation) | network error, no service, offline | Bluetooth-only group + `group_offline_fallback` under the code card |
| create | any other HTTP error | no group; `something_went_wrong` under „Creează grup” (key `group-create-error`) |
| join (typed, scanned or rejoin) | network error / offline | Bluetooth-only group with that code + `group_offline_fallback` |
| join | 404 | no group; `group_expired` under the code input; the input keeps the code |
| join | 400 | no group; `group_code_invalid` |
| join | other | no group; `something_went_wrong` |
| ping in navigation | 404 | one `joinGroup(code)`; 200 → group kept; 404 again → group cleared, SnackBar `group_expired`, provider `markGroupExpired` (no rejoin offer) |
| ping | network / other | nothing (next burst retries) |
| `onCreateGroup` returns `null` (callers without a server, tests) | — | unchanged local Bluetooth fallback + `group_offline_fallback` |
| no group, last left group for this trail still alive | — | outlined button `group_rejoin_last(XXXX XXXX)` above „Creează grup” (key `group-rejoin-last-btn`) |
| restored group waiting for network | — | row `Icons.cloud_off_rounded` + `group_waiting_network` in the code card (key `group-waiting-network`) |

### B2 — sheet

**Current code** (`group_sheet.dart:425-483`):

```dart
  Future<void> _handleCreate(AppLocalizations l10n, {WidgetRef? ref}) async {
    if (_localBusy) return;
    final allowed = await _passesCreateAccountGate(ref);
    if (!mounted || !allowed) return;
    final name = _effectiveName(l10n);
    setState(() {
      _localBusy = true;
      _errorText = null;
    });
    try {
      final created = await widget.onCreateGroup(name);
      if (!mounted) return;
      if (created == null) {
        final fallback = _buildOfflineFallbackSession(
          generateOfflineGroupCode8(),
          name,
        );
        _assignFallbackSession(fallback);
      }
    } catch (_) {
      if (!mounted) return;
      final fallback = _buildOfflineFallbackSession(
        generateOfflineGroupCode8(),
        name,
      );
      _assignFallbackSession(fallback);
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _handleJoin(AppLocalizations l10n) async {
    if (_localBusy) return;
    final code = normalizeGroupCodeInput(_codeController.text);
    if (!_validGroupCode.hasMatch(code)) {
      setState(() {
        _errorText = l10n.group_code_invalid;
      });
      return;
    }
    final name = _effectiveName(l10n);
    setState(() {
      _localBusy = true;
      _errorText = null;
    });
    try {
      final joined = await widget.onJoinGroup(code, name);
      if (!mounted) return;
      if (joined == null) {
        final fallback = _buildOfflineFallbackSession(code, name);
        _assignFallbackSession(fallback);
      }
      _codeController.clear();
    } catch (_) {
      if (!mounted) return;
      final fallback = _buildOfflineFallbackSession(code, name);
      _assignFallbackSession(fallback);
      _codeController.clear();
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }
```

- [ ] **Step 1 — failing sheet tests.** Create `app/test/components/navigation/group_sheet_wave_f_test.dart`:

```dart
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/components/navigation/group_sheet.dart';
import 'package:wanderer/i18n/app_localizations.dart';
import 'package:wanderer/models/live/trail_live_models.dart';
import 'package:wanderer/services/group_session_store.dart';

Widget _wrap(LiveGroupSheet sheet) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('ro'),
  home: Scaffold(body: SingleChildScrollView(child: sheet)),
);

AppLocalizations _ro() => lookupAppLocalizations(const Locale('ro'));

void main() {
  group('LiveGroupSheet Wave F (B2)', () {
    testWidgets('join 404 shows "group ended" and creates no Bluetooth group', (
      tester,
    ) async {
      final session = ValueNotifier<GroupSessionModel?>(null);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        _wrap(
          LiveGroupSheet(
            sessionListenable: session,
            initialDisplayName: 'Grigore',
            onCreateGroup: (_) async => null,
            onJoinGroup: (_, _) async =>
                throw const GroupActionException(GroupErrorKind.expired),
            onLeaveGroup: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('group-code-input')),
        'K7P42X9M',
      );
      await tester.tap(find.byKey(const ValueKey('group-join-btn')));
      await tester.pumpAndSettle();

      expect(session.value, isNull);
      expect(find.text(_ro().group_expired), findsOneWidget);
      expect(find.text('K7P42X9M'), findsOneWidget, reason: 'input kept');
    });

    testWidgets('a raw 404 DioException is classified the same way', (
      tester,
    ) async {
      final session = ValueNotifier<GroupSessionModel?>(null);
      addTearDown(session.dispose);
      final ro = RequestOptions(path: '/live/groups/K7P42X9M/join');
      await tester.pumpWidget(
        _wrap(
          LiveGroupSheet(
            sessionListenable: session,
            initialDisplayName: 'Grigore',
            onCreateGroup: (_) async => null,
            onJoinGroup: (_, _) async => throw DioException(
              requestOptions: ro,
              type: DioExceptionType.badResponse,
              response: Response<Object?>(requestOptions: ro, statusCode: 404),
            ),
            onLeaveGroup: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('group-code-input')),
        'K7P42X9M',
      );
      await tester.tap(find.byKey(const ValueKey('group-join-btn')));
      await tester.pumpAndSettle();
      expect(session.value, isNull);
      expect(find.text(_ro().group_expired), findsOneWidget);
    });

    testWidgets('create failing with a server error shows an error, no group', (
      tester,
    ) async {
      final session = ValueNotifier<GroupSessionModel?>(null);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        _wrap(
          LiveGroupSheet(
            sessionListenable: session,
            initialDisplayName: 'Grigore',
            onBeforeCreateGroup: (_) async => true,
            onCreateGroup: (_) async =>
                throw const GroupActionException(GroupErrorKind.other),
            onJoinGroup: (_, _) async => null,
            onLeaveGroup: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('group-create-btn')));
      await tester.pumpAndSettle();

      expect(session.value, isNull);
      expect(find.byKey(const ValueKey('group-create-error')), findsOneWidget);
      expect(find.text(_ro().something_went_wrong), findsOneWidget);
    });

    testWidgets('a Bluetooth-only result says so', (tester) async {
      final session = ValueNotifier<GroupSessionModel?>(null);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        _wrap(
          LiveGroupSheet(
            sessionListenable: session,
            initialDisplayName: 'Grigore',
            onBeforeCreateGroup: (_) async => true,
            onCreateGroup: (_) async {
              const s = GroupSessionModel(
                code: 'K7P42X9M',
                selfMemberId: 'a1b2c3d4e5f6',
                isOfflineBleGroup: true,
              );
              session.value = s;
              return s;
            },
            onJoinGroup: (_, _) async => null,
            onLeaveGroup: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('group-create-btn')));
      await tester.pumpAndSettle();
      expect(find.text(_ro().group_offline_fallback), findsOneWidget);
    });

    testWidgets('rejoin button joins the last group with one tap', (
      tester,
    ) async {
      final session = ValueNotifier<GroupSessionModel?>(null);
      addTearDown(session.dispose);
      String? joined;
      await tester.pumpWidget(
        _wrap(
          LiveGroupSheet(
            sessionListenable: session,
            initialDisplayName: 'Grigore',
            rejoinCode: 'C7QU5H47',
            onCreateGroup: (_) async => null,
            onJoinGroup: (code, _) async {
              joined = code;
              final s = GroupSessionModel(code: code, selfMemberId: 'a1b2c3d4e5f6');
              session.value = s;
              return s;
            },
            onLeaveGroup: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey('group-rejoin-last-btn'));
      expect(btn, findsOneWidget);
      expect(find.text(_ro().group_rejoin_last('C7QU 5H47')), findsOneWidget);
      await tester.tap(btn);
      await tester.pumpAndSettle();
      expect(joined, 'C7QU5H47');
      expect(btn, findsNothing);
    });

    testWidgets('waiting for network is shown on the code card', (tester) async {
      final session = ValueNotifier<GroupSessionModel?>(
        const GroupSessionModel(
          code: 'K7P42X9M',
          selfMemberId: 'a1b2c3d4e5f6',
          hasMembersSnapshot: false,
        ),
      );
      final waiting = ValueNotifier<bool>(true);
      addTearDown(session.dispose);
      addTearDown(waiting.dispose);
      await tester.pumpWidget(
        _wrap(
          LiveGroupSheet(
            sessionListenable: session,
            waitingForNetworkListenable: waiting,
            onCreateGroup: (_) async => null,
            onJoinGroup: (_, _) async => null,
            onLeaveGroup: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('group-waiting-network')), findsOneWidget);
      expect(find.text(_ro().group_waiting_network), findsOneWidget);

      waiting.value = false;
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('group-waiting-network')), findsNothing);
    });
  });
}
```

- [ ] **Step 2 — run, expect failure.** `cd app && flutter test test/components/navigation/group_sheet_wave_f_test.dart` → compile errors (`rejoinCode`, `waitingForNetworkListenable` are not parameters of `LiveGroupSheet`; `group_waiting_network` getter missing if Step 0 has not run — Step 0 must be done first).

- [ ] **Step 3 — implement.** In `group_sheet.dart`:

1. Imports: add `import 'package:wanderer/services/group_session_store.dart' show GroupErrorKind, classifyGroupError;`.
2. `showLiveGroupSheet` parameters: after `Future<void> Function(String text)? onShareText,` add

```dart
  ValueListenable<bool>? waitingForNetworkListenable,
  String? rejoinCode,
  DateTime Function()? clock,
```
   and pass them in the `LiveGroupSheet(...)` call: `waitingForNetworkListenable: waitingForNetworkListenable, rejoinCode: rejoinCode, clock: clock,`.
3. `LiveGroupSheet` constructor: add `this.waitingForNetworkListenable, this.rejoinCode, this.clock,` and fields:

```dart
  /// True while a restored group waits for the network (B1).
  final ValueListenable<bool>? waitingForNetworkListenable;

  /// Code of the last group left, offered when there is no group (B2).
  final String? rejoinCode;

  /// Clock for „văzut acum X min” (B3). Defaults to [DateTime.now].
  final DateTime Function()? clock;
```
4. `_LiveGroupSheetState` fields: after `String? _errorText;` add

```dart
  String? _createErrorText;
  String? _infoText;
```
5. Replace `_handleCreate` and `_handleJoin` (quoted above) with:

```dart
  Future<void> _handleCreate(AppLocalizations l10n, {WidgetRef? ref}) async {
    if (_localBusy) return;
    final allowed = await _passesCreateAccountGate(ref);
    if (!mounted || !allowed) return;
    final name = _effectiveName(l10n);
    setState(() {
      _localBusy = true;
      _errorText = null;
      _createErrorText = null;
      _infoText = null;
    });
    try {
      final created = await widget.onCreateGroup(name);
      if (!mounted) return;
      if (created == null) {
        _assignFallbackSession(
          _buildOfflineFallbackSession(generateOfflineGroupCode8(), name),
        );
        setState(() => _infoText = l10n.group_offline_fallback);
      } else if (created.isOfflineBleGroup) {
        setState(() => _infoText = l10n.group_offline_fallback);
      }
    } catch (e) {
      if (!mounted) return;
      if (classifyGroupError(e) == GroupErrorKind.network) {
        // A caller that did not handle the network itself: same as offline.
        _assignFallbackSession(
          _buildOfflineFallbackSession(generateOfflineGroupCode8(), name),
        );
        setState(() => _infoText = l10n.group_offline_fallback);
      } else {
        setState(() => _createErrorText = l10n.something_went_wrong);
      }
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _handleJoin(AppLocalizations l10n) async {
    if (_localBusy) return;
    final code = normalizeGroupCodeInput(_codeController.text);
    if (!_validGroupCode.hasMatch(code)) {
      setState(() {
        _errorText = l10n.group_code_invalid;
      });
      return;
    }
    await _joinWithCode(l10n, code, fromInput: true);
  }

  Future<void> _joinWithCode(
    AppLocalizations l10n,
    String code, {
    required bool fromInput,
  }) async {
    if (_localBusy) return;
    final name = _effectiveName(l10n);
    setState(() {
      _localBusy = true;
      _errorText = null;
      _createErrorText = null;
      _infoText = null;
    });
    try {
      final joined = await widget.onJoinGroup(code, name);
      if (!mounted) return;
      if (joined == null) {
        _assignFallbackSession(_buildOfflineFallbackSession(code, name));
        setState(() => _infoText = l10n.group_offline_fallback);
      } else if (joined.isOfflineBleGroup) {
        setState(() => _infoText = l10n.group_offline_fallback);
      }
      if (fromInput) _codeController.clear();
    } catch (e) {
      if (!mounted) return;
      switch (classifyGroupError(e)) {
        case GroupErrorKind.network:
          _assignFallbackSession(_buildOfflineFallbackSession(code, name));
          setState(() => _infoText = l10n.group_offline_fallback);
          if (fromInput) _codeController.clear();
        case GroupErrorKind.expired:
          setState(() => _errorText = l10n.group_expired);
        case GroupErrorKind.invalidCode:
          setState(() => _errorText = l10n.group_code_invalid);
        case GroupErrorKind.other:
          setState(() => _errorText = l10n.something_went_wrong);
      }
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }
```
6. In `_handleLeave` (`:484-504`) add `_infoText = null;` and `_createErrorText = null;` to the existing `setState`.
7. `build`: replace

```dart
                            else
                              _buildActiveCodeCard(
                                context,
                                l10n,
                                session,
                                isOfflineBleOnly: isOfflineBleOnly,
                              ),
```
   with

```dart
                            else ...[
                              _buildActiveCodeCard(
                                context,
                                l10n,
                                session,
                                isOfflineBleOnly: isOfflineBleOnly,
                              ),
                              if (_infoText != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _infoText!,
                                  key: const ValueKey('group-info-text'),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurface
                                        .withValues(alpha: 0.72),
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ],
```
8. `_buildNoGroupCard`: inside the dark card `Column(children: [...])`, **before** the `FilledButton.icon(key: ValueKey('group-create-btn') …)`, insert

```dart
              if (widget.rejoinCode != null) ...[
                OutlinedButton.icon(
                  key: const ValueKey('group-rejoin-last-btn'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white, width: 1.2),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: isBusy
                      ? null
                      : () => _joinWithCode(
                          l10n,
                          widget.rejoinCode!,
                          fromInput: false,
                        ),
                  icon: const Icon(Icons.history_rounded, size: 19),
                  label: Text(
                    l10n.group_rejoin_last(formatGroupCode(widget.rejoinCode!)),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(height: 10),
              ],
```
   and **after** the create button (still inside that `Column`):

```dart
              if (_createErrorText != null) ...[
                const SizedBox(height: 8),
                Text(
                  _createErrorText!,
                  key: const ValueKey('group-create-error'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: const Color(0xFFFCA5A5),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
```
   (`0xFFFCA5A5` = light red readable on the dark card `_kGroupDarkCard`; `_kGroupAlertRed` is too dark there.)
9. `_buildActiveCodeCard`: after the `Align(... group-mode-badge ...)` and before `const SizedBox(height: 12), Text(l10n.group_your_code …)`, insert

```dart
          if (widget.waitingForNetworkListenable != null)
            ValueListenableBuilder<bool>(
              valueListenable: widget.waitingForNetworkListenable!,
              builder: (context, waiting, _) {
                if (!waiting) return const SizedBox.shrink();
                return Padding(
                  key: const ValueKey('group-waiting-network'),
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.cloud_off_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          l10n.group_waiting_network,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
```

What must NOT change: the `created == null` / `joined == null` fallbacks (tests depend on them), keys of existing widgets, the family-link flow (`_handleStartFamilyLink` keeps its own `catch`, it never builds a fake group).

### B2 — provider sheet opener

**Current code** (`group_session_provider.dart:257-273`):

```dart
  await showLiveGroupSheet(
    context,
    sessionListenable: controller.sessionNotifier,
    busyListenable: controller.busyNotifier,
    ...
    onRevokeWatchLink: controller.revokeWatchLink,
    isRo: isRo,
  );
```

- [ ] **Step 4.** Add two arguments to that call, right after `busyListenable: controller.busyNotifier,`:

```dart
    waitingForNetworkListenable: controller.waitingForNetworkNotifier,
    rejoinCode: controller.rejoinCodeFor(trailId),
```

### B2 — navigation create/join and seed block

**Current code** (`navigation_screen.dart:648-660`):

```dart
    final seededGroup = ref.read(globalGroupSessionProvider);
    if (seededGroup != null && _groupSession.value == null) {
      _groupSession.value = seededGroup;
      _configureBleForActiveGroup(seededGroup);
      _radioScheduler.updateState(hasActiveGroup: true);
    }
    _groupSessionSyncListener = () {
      if (!mounted) return;
      ref
          .read(globalGroupSessionProvider.notifier)
          .syncExternalSession(_groupSession.value);
    };
    _groupSession.addListener(_groupSessionSyncListener!);
```

- [ ] **Step 5.** Add at the imports of `navigation_screen.dart` (alphabetical place, next to the other `services/` imports): `import 'package:wanderer/services/group_session_store.dart';`. Replace the block above with:

```dart
    final groupController = ref.read(globalGroupSessionProvider.notifier);
    void seedGroup(GroupSessionModel seeded) {
      _selfGroupDisplayName = groupController.selfDisplayName;
      _groupSession.value = seeded;
      _configureBleForActiveGroup(seeded);
      _radioScheduler.updateState(hasActiveGroup: true);
      if (!seeded.isOfflineBleGroup) {
        unawaited(
          _radioScheduler.triggerImmediateBurst(reason: 'group_restored'),
        );
      }
    }

    final seededGroup = ref.read(globalGroupSessionProvider);
    if (seededGroup != null && _groupSession.value == null) {
      seedGroup(seededGroup);
    }
    // The saved group (B1) may finish restoring after navigation opened, and a
    // restore retry may find that it ended: follow the provider both ways.
    ref.listenManual<GroupSessionModel?>(globalGroupSessionProvider, (
      prev,
      next,
    ) {
      if (!mounted) return;
      final cur = _groupSession.value;
      if (next != null && cur == null) {
        seedGroup(next);
      } else if (next == null && cur != null && prev?.code == cur.code) {
        _groupSession.value = null;
        _syncGroupPingTimer();
      }
    });
    _groupSessionSyncListener = () {
      if (!mounted) return;
      groupController.syncExternalSession(
        _groupSession.value,
        displayName: _selfGroupDisplayName,
      );
    };
    _groupSession.addListener(_groupSessionSyncListener!);
    // Ping 404 + rejoin 404 (B2): the group has ended on the server.
    _liveSync.groupExpiredCode.addListener(() {
      final code = _liveSync.groupExpiredCode.value;
      if (!mounted || code == null) return;
      groupController.markGroupExpired(code);
      _syncGroupPingTimer();
      final l10n = AppLocalizations.of(context) ?? _cachedL10n;
      if (l10n == null) return;
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(l10n.group_expired)));
    });
```
   (The `groupExpiredCode` listener needs no removal: `_liveSync.dispose()` disposes the notifier, `navigation_screen.dart:2875`.)

**Current code** (`navigation_screen.dart:1557-1589`, create; join `:1591-1627` has the same shape with `service.joinGroup(code: normCode, …)` and `code: normCode` in both fallbacks):

```dart
  Future<GroupSessionModel?> _handleCreateGroup(String displayName) async {
    _selfGroupDisplayName = displayName.trim().isNotEmpty
        ? displayName.trim()
        : (_isRo ? 'Drumeț' : 'Hiker');
    final service = _liveService;
    GroupSessionModel session;
    if (service != null &&
        service.isConfigured &&
        ref.read(onlineStatusProvider)) {
      try {
        session = await service.createGroup(
          trailId: widget.isRecording || widget.id.isEmpty ? null : widget.id,
          displayName: _selfGroupDisplayName,
        );
      } catch (_) {
        session = await _buildOfflineBleGroupSession(
          code: generateOfflineGroupCode8(),
          displayName: _selfGroupDisplayName,
        );
      }
    } else {
```

- [ ] **Step 6.** In `_handleCreateGroup`:
   - replace the name line with
     ```dart
         _selfGroupDisplayName = displayName.trim().isNotEmpty
             ? displayName.trim()
             : ((AppLocalizations.of(context) ?? _cachedL10n)
                       ?.group_hiker_default ??
                   'Drumeț');
     ```
   - replace `} catch (_) {` (the one after `service.createGroup`) with
     ```dart
         } catch (e) {
           if (classifyGroupError(e) != GroupErrorKind.network) {
             throw const GroupActionException(GroupErrorKind.other);
           }
     ```
     keeping the existing `session = await _buildOfflineBleGroupSession(code: generateOfflineGroupCode8(), …)` body.

   In `_handleJoinGroup`: same name line; replace its `} catch (_) {` + comment with
     ```dart
         } catch (e) {
           // Bluetooth-only ONLY when the server cannot be reached; a 404 means
           // the code has no group (ended or never existed on the server).
           final kind = classifyGroupError(e);
           if (kind != GroupErrorKind.network) throw GroupActionException(kind);
     ```
     keeping `session = await _buildOfflineBleGroupSession(code: normCode, …)`.
   The `else` (offline) branches and the tail (`_liveSync.clearBleGroupPeers(); _groupSession.value = session; _syncGroupPingTimer();`) stay. The exception reaches the sheet, which shows the message (sheet Step 3). Persisting needs nothing here: `_groupSession.value = session` → sync listener → `syncExternalSession(…, displayName:)` → saved. `generateOfflineGroupCode8()` must stay in this file (`group_sheet_code_test.dart:160-164`).

### B2 — sync controller 404

**Current code** (`nav_live_sync_controller.dart:291-295`):

```dart
              groupSession.value = nextSession;
              _evaluateGroupAlerts(nextSession);
            })
            .catchError((Object _) {}),
      );
```
and (`:426-430`):
```dart
                groupSession.value = nextSession;
                _evaluateGroupAlerts(nextSession);
              })
              .catchError((Object _) {}),
        );
```

- [ ] **Step 7 — failing test.** Create `app/test/services/navigation/nav_live_sync_group_wave_f_test.dart` with the harness below and the B2 tests (B3 and B4 add more `test`s to the same `main`):

```dart
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:wanderer/models/live/trail_live_models.dart';
import 'package:wanderer/services/ble/ble_mesh_protocol.dart';
import 'package:wanderer/services/navigation/nav_live_sync_controller.dart';
import 'package:wanderer/services/power/radio_sync_scheduler.dart';
import 'package:wanderer/services/trail_live_service.dart';

const _code = 'K7P42X9M';
const _selfId = 'a1b2c3d4e5f6';
const _peerId = 'b1b2c3d4e5f6';

DioException _http(int status) {
  final ro = RequestOptions(path: '/live/groups/$_code/ping');
  return DioException(
    requestOptions: ro,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(requestOptions: ro, statusCode: status),
  );
}

class _GroupService extends TrailLiveService {
  _GroupService()
    : super(
        dio: Dio(BaseOptions(baseUrl: 'https://example.test/api/v1')),
        tokenLoader: () async => '0' * 64,
      );

  Object? pingError;
  Object? joinError;
  int joinCalls = 0;
  final List<double> pingedAccuracy = <double>[];
  List<GroupMemberModel> members = const <GroupMemberModel>[];
  Duration? offset;

  @override
  Duration? get serverClockOffset => offset;

  @override
  Future<GroupSessionModel> pingGroup({
    required String code,
    required double lat,
    required double lon,
    double? ele,
    required double accuracy,
    double? heading,
    double? speed,
    double? alongTrackM,
    bool inNavigation = true,
    bool stationary = false,
    bool offTrail = false,
    bool ackOnly = false,
  }) async {
    pingedAccuracy.add(accuracy);
    final e = pingError;
    if (e != null) throw e;
    return GroupSessionModel(
      code: code,
      selfMemberId: _selfId,
      members: members,
    );
  }

  @override
  Future<GroupSessionModel> joinGroup({
    required String code,
    required String displayName,
  }) async {
    joinCalls++;
    final e = joinError;
    if (e != null) throw e;
    return GroupSessionModel(
      code: code,
      selfMemberId: _selfId,
      expiresAt: DateTime.utc(2026, 11, 22, 0),
      members: members,
    );
  }
}

class _Harness {
  _Harness({
    required this.service,
    required DateTime Function() clock,
    this.bleSupported = false,
    this.expedition = false,
    this.stationarySleep = false,
    DateTime? Function()? fixTime,
    double accuracy = 8.0,
  }) {
    ctrl = NavLiveSyncController(
      trailId: 'trail-1',
      isRecording: false,
      liveService: () => service,
      isActive: () => true,
      isUiVisible: () => false,
      isOnline: () => true,
      isRo: () => true,
      isStationarySleep: () => stationarySleep,
      currentGeoFix: () => const ml.Geographic(lat: 45.4400, lon: 25.5500),
      userAltitudeM: () => 1450.0,
      alongTrackM: () => 1000.0,
      latestAccuracy: () => accuracy,
      latestRawLat: () => 45.4400,
      latestRawLon: () => 25.5500,
      latestHeading: () => null,
      latestSpeed: () => 0.0,
      selfGroupDisplayName: () => 'Grigore',
      isBleSupported: () => bleSupported,
      publishBleGroupPosition: (pkt) async => published.add(pkt),
      trackMatcher: () => null,
      triggerImmediateBurst:
          ({required reason, bool forceHeartbeat = false}) async {},
      nextSseReconnectDelay: (_) => const Duration(seconds: 3),
      flushSosOutboxAndRelay: () async {},
      onSummarySos: (_, _) {},
      onSosEvent: (_, _) {},
      onSosCommunityFix: (_, _, _) {},
      clock: clock,
      latestFixTime: fixTime,
      isExpeditionMode: () => expedition,
    );
  }

  final _GroupService service;
  final bool bleSupported;
  bool expedition;
  bool stationarySleep;
  final List<BleGroupPosPacket> published = <BleGroupPosPacket>[];
  late final NavLiveSyncController ctrl;

  Future<bool> burst() => ctrl.executeCoalescedRadioBurst(
    const RadioBurstContext(
      reason: 'test',
      isStationary: false,
      sosActive: false,
      includeHeartbeat: false,
    ),
  );
}

GroupSessionModel _session({List<GroupMemberModel> members = const []}) =>
    GroupSessionModel(code: _code, selfMemberId: _selfId, members: members);

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  final t0 = DateTime.utc(2026, 11, 21, 12, 10);

  group('NavLiveSyncController group 404 (B2)', () {
    test('ping 404 → one rejoin; rejoin 404 → group cleared and reported', () async {
      final service = _GroupService()
        ..pingError = _http(404)
        ..joinError = _http(404);
      final h = _Harness(service: service, clock: () => t0);
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session();

      await h.burst();
      await _settle();

      expect(service.joinCalls, 1);
      expect(h.ctrl.groupSession.value, isNull);
      expect(h.ctrl.groupExpiredCode.value, _code);
    });

    test('ping 404 then rejoin 200 keeps the group', () async {
      final service = _GroupService()..pingError = _http(404);
      final h = _Harness(service: service, clock: () => t0);
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session();

      await h.burst();
      await _settle();

      expect(service.joinCalls, 1);
      expect(h.ctrl.groupSession.value?.code, _code);
      expect(h.ctrl.groupSession.value?.expiresAt, DateTime.utc(2026, 11, 22));
      expect(h.ctrl.groupExpiredCode.value, isNull);
    });

    test('ping network error keeps the group and does not rejoin', () async {
      final service = _GroupService()
        ..pingError = DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionError,
        );
      final h = _Harness(service: service, clock: () => t0);
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session();

      await h.burst();
      await _settle();

      expect(service.joinCalls, 0);
      expect(h.ctrl.groupSession.value?.code, _code);
    });
  });
}
```

- [ ] **Step 8 — run, expect failure.** `cd app && flutter test test/services/navigation/nav_live_sync_group_wave_f_test.dart` → compile errors: no named parameters `latestFixTime`, `isExpeditionMode`; getter `groupExpiredCode` not defined.

- [ ] **Step 9 — implement in `nav_live_sync_controller.dart`.**
   1. Imports: add
      ```dart
      import 'package:wanderer/services/group_session_store.dart'
          show GroupErrorKind, classifyGroupError;
      import 'package:wanderer/util/navigation/cooperative_gps_fusion.dart'
          show groupWireAccuracy;
      ```
      (`groupWireAccuracy` is created in B4 Step 3; if B4 has not run yet, add this import in B4 Step 5.)
   2. Constructor parameters: after `void Function(GroupAlert alert)? onGroupAlert,` add
      ```dart
          DateTime? Function()? latestFixTime,
          bool Function()? isExpeditionMode,
      ```
      initializer list, after `_onGroupAlert = onGroupAlert,`:
      ```dart
             _latestFixTime = latestFixTime ?? (() => null),
             _isExpeditionMode = isExpeditionMode ?? (() => false),
      ```
      and replace the final `_clock = clock ?? DateTime.now;` with
      ```dart
             _clock = clock ?? DateTime.now {
          groupSession.addListener(_syncBleBeaconTimer);
        }
      ```
      (`_syncBleBeaconTimer` is added in B4 Step 5; for B2 alone add it as an empty method `void _syncBleBeaconTimer() {}` and fill it in B4.)
   3. Fields, after `final DateTime Function() _clock;`:
      ```dart
        /// Time of the own fix the pings/BLE packets carry; null = unknown.
        final DateTime? Function() _latestFixTime;
        final bool Function() _isExpeditionMode;
      ```
      and after `final ValueNotifier<bool> liveActionBusy = …;`:
      ```dart
        /// Set to the group code when the server said twice that it has ended.
        final ValueNotifier<String?> groupExpiredCode = ValueNotifier<String?>(
          null,
        );
        bool _rejoinInFlight = false;
      ```
   4. Ping `catchError` (`:294`): `.catchError((Object _) {}),` → 
      ```dart
                  .catchError((Object e) {
                    if (classifyGroupError(e) == GroupErrorKind.expired) {
                      unawaited(_handleGroupNotFound(session));
                    }
                  }),
      ```
      Same change for the resync `getGroup` `catchError` (`:429`), with `session` being the local `session` of that block.
   5. New method (after `_evaluateGroupAlerts`):
      ```dart
        /// The server answered 404 for [lost]: try one rejoin (a group header can
        /// outlive a server restart), then give up and report it.
        Future<void> _handleGroupNotFound(GroupSessionModel lost) async {
          if (_rejoinInFlight) return;
          final service = _liveService();
          if (service == null || !service.isConfigured) return;
          _rejoinInFlight = true;
          try {
            final rejoined = await service.joinGroup(
              code: lost.code,
              displayName: _selfGroupDisplayName(),
            );
            if (!_isActive()) return;
            final cur = groupSession.value;
            if (cur == null || cur.code != lost.code) return;
            final nextSelfId = rejoined.selfMemberId.isNotEmpty
                ? rejoined.selfMemberId
                : cur.selfMemberId;
            groupSession.value = cur.copyWith(
              selfMemberId: nextSelfId,
              expiresAt: rejoined.expiresAt ?? cur.expiresAt,
              watchActive: rejoined.watchActive,
              members: mergeGroupMembersWithBle(
                serverMembers: rejoined.members,
                selfMemberId: nextSelfId,
              ),
            );
          } catch (e) {
            if (!_isActive()) return;
            if (classifyGroupError(e) != GroupErrorKind.expired) return;
            final cur = groupSession.value;
            if (cur == null || cur.code != lost.code) return;
            clearBleGroupPeers();
            selectedGroupMember.value = null;
            // Order matters: listeners of groupExpiredCode read a null session.
            groupSession.value = null;
            groupExpiredCode.value = lost.code;
            // TODO(wave-f-integration): NavTrace.instance.event('group', {'action': 'expired', 'code': lost.code});
          } finally {
            _rejoinInFlight = false;
          }
        }
      ```
      (B3 changes the `serverMembers:` argument to `_toPhoneClock(rejoined.members)` and adds `previousMembers: cur.members`.)
   6. `dispose()` (`:806-814`): add as first lines
      ```dart
          groupSession.removeListener(_syncBleBeaconTimer);
      ```
      and before `groupSession.dispose();` add `groupExpiredCode.dispose();`. (B4 adds the timer cancel.)

- [ ] **Step 10 — run, expect pass.** `cd app && flutter test test/components/navigation/group_sheet_wave_f_test.dart test/services/navigation/nav_live_sync_group_wave_f_test.dart test/components/navigation/ test/services/navigation/nav_live_sync_controller_test.dart test/services/navigation/nav_live_sync_offtrail_ping_test.dart test/services/trail_live_models_test.dart` → all pass (6 new sheet tests, 3 new sync tests, existing green).

- [ ] **Step 11 — analyze.** `cd app && flutter analyze lib/components/navigation/group_sheet.dart lib/provider/group_session_provider.dart lib/routes/navigation_screen.dart lib/services/navigation/nav_live_sync_controller.dart test/components/navigation/group_sheet_wave_f_test.dart test/services/navigation/nav_live_sync_group_wave_f_test.dart` → `No issues found!`

**References:** `app/lib/util/connectivity.dart:26-33` (`isConnectionFailure` rule reused by `classifyGroupError`); `db/routes/trail_live_groups.go:729-735` (ping 404), `:647-654` (join 404); Dart 3 `switch` statements without `break` (exhaustive over `GroupErrorKind`).

---

## Task B3: members don't vanish

**Files:**
- Modify `app/lib/services/navigation/nav_live_sync_controller.dart` — `mergeGroupMembersWithBle` (`:505-544`), ping `.then` (`:273-293`), resync (`:415-428`), SSE update (`:457-482`), new `_toPhoneClock`, `_expireStaleMembers`, `_handleGroupNotFound` (B2).
- Modify `app/lib/components/navigation/group_sheet.dart` — `_buildMemberRow` (`:1663-1795`).
- Test: add to `app/test/services/navigation/nav_live_sync_group_wave_f_test.dart` and `app/test/components/navigation/group_sheet_wave_f_test.dart`.

**Interfaces:** Produces `const Duration kGroupMemberDropAfter = Duration(hours: 2)` (top of `nav_live_sync_controller.dart`), `const int kGroupMemberGreyAfterMin = 3` (top of `group_sheet.dart`); `mergeGroupMembersWithBle(…, List<GroupMemberModel> previousMembers = const [])`. Consumes `TrailLiveService.serverClockOffset`.

Constants:
- **2 h** drop — same as the server's member GC (`groupStaleMemberGCWindow`); after that the member could not come back anyway without a new ping.
- **3 min** grey — a walking member pings every 15–30 s, a still one every 60 s (B4) and BLE every 5 s; 3 min = at least 3 missed pings.
- Times on the phone clock: `updatedAt_phone = updatedAt_server − serverClockOffset` (offset = server − phone, `trail_live_service.dart:268-286`). BLE peers already carry the phone's receive time.

**Current code** (`nav_live_sync_controller.dart:505-544`):

```dart
  List<GroupMemberModel> mergeGroupMembersWithBle({
    required List<GroupMemberModel> serverMembers,
    required String selfMemberId,
  }) {
    final nowUtc = _clock().toUtc();
    _bleGroupPeers.removeWhere((_, peer) {
      final ts = peer.updatedAt;
      return ts != null && nowUtc.difference(ts).inSeconds > 120;
    });
    ...
    return byId.values.toList(growable: false);
  }
```
and SSE (`:463-466`):
```dart
        final incoming = sseMember.copyWith(
          isSelf: sseMember.memberId == session.selfMemberId,
          updatedAt: sseMember.updatedAt ?? now.toUtc(),
        );
```

- [ ] **Step 1 — failing tests.** Append inside `main()` of `nav_live_sync_group_wave_f_test.dart`:

```dart
  group('NavLiveSyncController members (B3)', () {
    test('a member the server stopped listing is kept, then dropped after 2 h', () async {
      var now = t0;
      final service = _GroupService()
        ..members = <GroupMemberModel>[
          const GroupMemberModel(memberId: _selfId, displayName: 'Eu', lat: 45.44, lon: 25.55, isSelf: true),
        ];
      final h = _Harness(service: service, clock: () => now);
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session(
        members: <GroupMemberModel>[
          GroupMemberModel(
            memberId: _peerId,
            displayName: 'Maria',
            lat: 45.4401,
            lon: 25.55,
            updatedAt: t0.subtract(const Duration(minutes: 11)),
          ),
        ],
      );

      await h.burst();
      await _settle();
      expect(
        h.ctrl.groupSession.value!.members.map((m) => m.memberId),
        containsAll(<String>[_selfId, _peerId]),
      );

      now = t0.add(const Duration(hours: 2));
      await h.burst();
      await _settle();
      expect(
        h.ctrl.groupSession.value!.members.map((m) => m.memberId),
        isNot(contains(_peerId)),
      );
    });

    test('server timestamps are moved to the phone clock', () async {
      final service = _GroupService()
        ..offset = const Duration(minutes: 2) // server is 2 min ahead
        ..members = <GroupMemberModel>[
          GroupMemberModel(
            memberId: _peerId,
            displayName: 'Maria',
            lat: 45.4401,
            lon: 25.55,
            updatedAt: t0.add(const Duration(minutes: 2)),
          ),
        ];
      final h = _Harness(service: service, clock: () => t0);
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session();

      await h.burst();
      await _settle();
      final peer = h.ctrl.groupSession.value!.members.firstWhere(
        (m) => m.memberId == _peerId,
      );
      expect(peer.updatedAt, t0);
    });

    test('an SSE member without timestamp stays without timestamp', () async {
      final service = _GroupService();
      final h = _Harness(service: service, clock: () => t0);
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session();

      h.ctrl.handleLiveSseEvent(
        const TrailLiveSseEvent(
          type: TrailLiveSseEvent.groupMemberUpdate,
          groupCode: _code,
          groupMember: GroupMemberModel(
            memberId: _peerId,
            displayName: 'Maria',
            lat: 45.4401,
            lon: 25.55,
          ),
        ),
      );
      final peer = h.ctrl.groupSession.value!.members.firstWhere(
        (m) => m.memberId == _peerId,
      );
      expect(peer.updatedAt, isNull);
    });
  });
```

   Append inside `main()` of `group_sheet_wave_f_test.dart`:

```dart
  group('LiveGroupSheet last seen (B3)', () {
    testWidgets('a member not seen for 7 min is grey with "văzut acum 7 min"', (
      tester,
    ) async {
      final now = DateTime.utc(2026, 11, 21, 12, 20);
      final session = ValueNotifier<GroupSessionModel?>(
        GroupSessionModel(
          code: 'K7P42X9M',
          selfMemberId: 'a1b2c3d4e5f6',
          members: <GroupMemberModel>[
            GroupMemberModel(
              memberId: 'b1b2c3d4e5f6',
              displayName: 'Maria',
              lat: 45.4401,
              lon: 25.55,
              updatedAt: now.subtract(const Duration(minutes: 7)),
            ),
            GroupMemberModel(
              memberId: 'c1b2c3d4e5f6',
              displayName: 'Vlad',
              lat: 45.4401,
              lon: 25.55,
              updatedAt: now.subtract(const Duration(minutes: 1)),
            ),
          ],
        ),
      );
      addTearDown(session.dispose);
      await tester.pumpWidget(
        _wrap(
          LiveGroupSheet(
            sessionListenable: session,
            clock: () => now,
            onCreateGroup: (_) async => null,
            onJoinGroup: (_, _) async => null,
            onLeaveGroup: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining(_ro().group_member_last_seen(7)),
        findsOneWidget,
      );
      final grey = tester.widget<Opacity>(
        find.byKey(const ValueKey('group-member-b1b2c3d4e5f6')),
      );
      expect(grey.opacity, 0.5);
      final fresh = tester.widget<Opacity>(
        find.byKey(const ValueKey('group-member-c1b2c3d4e5f6')),
      );
      expect(fresh.opacity, 1.0);
    });
  });
```

- [ ] **Step 2 — run, expect failure.** `cd app && flutter test test/services/navigation/nav_live_sync_group_wave_f_test.dart test/components/navigation/group_sheet_wave_f_test.dart` → first test: `_peerId` missing after the first burst (server list replaces the members); clock test: `updatedAt` is `t0 + 2 min`; sheet: no `Opacity` with that key.

- [ ] **Step 3 — implement in `nav_live_sync_controller.dart`.**
   1. Top of file (after imports): 
      ```dart
      /// Members not heard from for this long are removed (server GC window).
      const Duration kGroupMemberDropAfter = Duration(hours: 2);
      ```
   2. Replace `mergeGroupMembersWithBle` with:
      ```dart
        List<GroupMemberModel> mergeGroupMembersWithBle({
          required List<GroupMemberModel> serverMembers,
          required String selfMemberId,
          List<GroupMemberModel> previousMembers = const <GroupMemberModel>[],
        }) {
          final nowUtc = _clock().toUtc();
          _bleGroupPeers.removeWhere((_, peer) {
            final ts = peer.updatedAt;
            return ts != null && nowUtc.difference(ts).inSeconds > 120;
          });

          final byId = <String, GroupMemberModel>{};
          for (final m in serverMembers) {
            byId[m.memberId] = m.memberId == selfMemberId
                ? m.copyWith(isSelf: true)
                : m;
          }

          for (final blePeer in _bleGroupPeers.values) {
            if (blePeer.memberId == selfMemberId) continue;
            final existing = byId[blePeer.memberId];
            if (existing == null) {
              byId[blePeer.memberId] = blePeer;
            } else {
              final existingTs = existing.updatedAt;
              final bleTs = blePeer.updatedAt;
              final preferBleCoords =
                  bleTs != null && (existingTs == null || bleTs.isAfter(existingTs));
              byId[blePeer.memberId] = preferBleCoords
                  ? blePeer.copyWith(
                      alongTrackM: blePeer.alongTrackM ?? existing.alongTrackM,
                    )
                  : existing.copyWith(
                      viaBluetooth: true,
                      bleHopCount: blePeer.bleHopCount,
                    );
            }
          }

          // B3: the server lists only members seen in the last 10 min; keep the
          // others (the sheet greys them) until they are 2 h old.
          for (final prev in previousMembers) {
            if (byId.containsKey(prev.memberId)) continue;
            if (prev.isSelf || prev.memberId == selfMemberId) continue;
            final ts = prev.updatedAt;
            if (ts == null || nowUtc.difference(ts) > kGroupMemberDropAfter) {
              continue;
            }
            byId[prev.memberId] = prev;
          }
          byId.removeWhere((id, m) {
            if (m.isSelf || id == selfMemberId) return false;
            final ts = m.updatedAt;
            return ts != null && nowUtc.difference(ts) > kGroupMemberDropAfter;
          });

          return byId.values.toList(growable: false);
        }

        /// Server `updatedAt` is server time; fusion and the sheet compare with
        /// the phone clock.
        List<GroupMemberModel> _toPhoneClock(List<GroupMemberModel> members) {
          final offset = _liveService()?.serverClockOffset;
          if (offset == null || offset == Duration.zero) return members;
          return <GroupMemberModel>[
            for (final m in members) _memberToPhoneClock(m, offset),
          ];
        }

        GroupMemberModel _memberToPhoneClock(GroupMemberModel m, Duration? offset) {
          final ts = m.updatedAt;
          if (offset == null || ts == null) return m;
          return m.copyWith(updatedAt: ts.subtract(offset));
        }

        /// Drops members older than [kGroupMemberDropAfter] even when no server
        /// snapshot arrives (ack-only pings while SSE is connected).
        void _expireStaleMembers(DateTime now) {
          final session = groupSession.value;
          if (session == null) return;
          final nowUtc = now.toUtc();
          final kept = session.members
              .where((m) {
                if (m.isSelf || m.memberId == session.selfMemberId) return true;
                final ts = m.updatedAt;
                return ts == null || nowUtc.difference(ts) <= kGroupMemberDropAfter;
              })
              .toList(growable: false);
          if (kept.length == session.members.length) return;
          groupSession.value = session.copyWith(members: kept);
          final sel = selectedGroupMember.value;
          if (sel != null && !kept.any((m) => m.memberId == sel.memberId)) {
            selectedGroupMember.value = null;
          }
        }
      ```
   3. `executeCoalescedRadioBurst`: first line of the method body add `_expireStaleMembers(_clock());`. In the ping `.then`, replace
      ```dart
                      members: mergeGroupMembersWithBle(
                        serverMembers: updated.members,
                        selfMemberId: nextSelfId,
                      ),
      ```
      with
      ```dart
                      members: mergeGroupMembersWithBle(
                        serverMembers: _toPhoneClock(updated.members),
                        selfMemberId: nextSelfId,
                        previousMembers: cur.members,
                      ),
      ```
   4. Resync (`:421-424`): `serverMembers: _toPhoneClock(fresh.members), selfMemberId: cur.selfMemberId, previousMembers: cur.members,`.
   5. `_handleGroupNotFound` (B2): `serverMembers: _toPhoneClock(rejoined.members), selfMemberId: nextSelfId, previousMembers: cur.members,`.
   6. SSE (`:463-466`) → 
      ```dart
              final incoming = _memberToPhoneClock(
                sseMember,
                _liveService()?.serverClockOffset,
              ).copyWith(isSelf: sseMember.memberId == session.selfMemberId);
      ```
      (no `now` fallback: a member without a timestamp stays without one and is treated as stale by fusion, B4.) The local `now` is still used further down (`_evaluateGroupAlerts(nextSession, now: now)`), keep it.

- [ ] **Step 4 — implement in `group_sheet.dart`.**
   1. Top-level, next to the colour constants (`:77-79`):
      ```dart
      /// A member not heard from for this many minutes is drawn grey.
      const int kGroupMemberGreyAfterMin = 3;
      ```
   2. In `_buildMemberRow`, after `final statusColor = …;` add
      ```dart
          final now = (widget.clock ?? DateTime.now)().toUtc();
          final seenAt = member.updatedAt;
          final notSeenMin = (!member.isSelf && seenAt != null)
              ? now.difference(seenAt.toUtc()).inMinutes
              : 0;
          final isGrey = notSeenMin >= kGroupMemberGreyAfterMin;
          final statusText = isGrey
              ? <String>[
                  if (status.text.isNotEmpty) status.text,
                  l10n.group_member_last_seen(notSeenMin),
                ].join(' · ')
              : status.text;
      ```
   3. Wrap the returned `Padding(padding: const EdgeInsets.only(bottom: 6), child: Material(...))` as
      ```dart
          return Opacity(
            key: ValueKey('group-member-${member.memberId}'),
            opacity: isGrey ? 0.5 : 1.0,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material( /* unchanged */ ),
            ),
          );
      ```
   4. Replace `if (status.text.isNotEmpty) Text(status.text, …)` with `if (statusText.isNotEmpty) Text(statusText, …)` (style unchanged; when grey use `statusColor` as today).

   Must NOT change: the „Bluetooth” badge, tap-to-focus, `_describeMemberStatus` texts (`trail_live_models_test.dart:668-670` looks for „în față · 95 m”, members there have no `updatedAt`, so nothing is appended).

- [ ] **Step 5 — run, expect pass.** `cd app && flutter test test/services/navigation/nav_live_sync_group_wave_f_test.dart test/components/navigation/ test/services/navigation/nav_live_sync_controller_test.dart test/services/navigation/nav_live_sync_offtrail_ping_test.dart test/services/trail_live_models_test.dart` → all pass.

- [ ] **Step 6 — analyze.** `cd app && flutter analyze lib/services/navigation/nav_live_sync_controller.dart lib/components/navigation/group_sheet.dart test/services/navigation/nav_live_sync_group_wave_f_test.dart test/components/navigation/group_sheet_wave_f_test.dart` → `No issues found!`

**References:** `db/routes/trail_live_groups.go:31-32, 387-391` (10 min list window, 2 h GC), `:349-353` (`updatedAt` = `LastSeen`); `app/lib/services/trail_live_service.dart:268-286` (`serverClockOffset` from the HTTP `Date` header).

---

## Task B4: fusion that helps

Field pattern this fixes: three hikers sat at a terrace; one phone's fix jumped about 300 m and stayed there while the other two phones (within 30 m of each other and of the last good fix) did not move and the step counter showed 0. Averaging with peers cannot fix that, because the sharp-self shortcut (`cooperative_gps_fusion.dart:190`) returns the bad fix untouched when its accuracy is ≤ 12 m. The fix is a **consensus veto**: when the group says "we are still here" and the legs say "I did not walk", the jump is held until the evidence changes.

**Files:**
- Modify (full rewrite) `app/lib/util/navigation/cooperative_gps_fusion.dart` (`:1-228`).
- Modify `app/lib/services/power/radio_sync_scheduler.dart` — `computeBaseInterval` (`:51-68`).
- Modify `app/lib/services/navigation/nav_live_sync_controller.dart` — BLE block of `onLiveCommunityFix` (`:185-212`), ping `accuracy:` (`:254-255, :264`), new timer methods, `dispose`.
- Modify `app/lib/routes/navigation_screen.dart` — `_peerObservations` (`:866-884`) only.
- Test: create `app/test/util/navigation/cooperative_gps_fusion_test.dart`; modify `app/test/services/power/radio_sync_scheduler_test.dart:186-194`; add to `app/test/services/navigation/nav_live_sync_group_wave_f_test.dart`.

**Interfaces:**
- Produces (all in `cooperative_gps_fusion.dart`): `FusedGpsSource.consensusHold` (wire `consensus-hold`); `kGroupStaleFixAgeS`, `kGroupStaleWireAccuracyM`, `double groupWireAccuracy(double accuracyM, int? fixAgeS)`, `bool isStaleWireAccuracy(double accuracyM)`; `SelfGpsObservation.stationary` (`bool?`); `PeerGpsObservation.fixTime` (`DateTime?`), `.stale` (`bool`, default false); `CooperativeGpsFusion.isPeerFresh`; `ConsensusReason`, `ConsensusDecision`, `GroupConsensusGuard`; `fuse(…, GroupConsensusGuard? consensus, int? Function(Duration window)? recentSteps)`.
- Consumes: C-3 `MountainPowerEngine.recentSteps(Duration)` (wired at integration, G3), C-1 `FilteredFix` (adapter at integration).
- All new parameters are optional, so today's callers (`nav_track_progress_controller.dart:314`, `smart_navigation_test.dart:67-145`) compile unchanged.

Constants and why:

| Constant | Value | Why |
|---|---|---|
| `coLocatedRadiusM` | 30 m | two phones at the same table/hut disagree by 5–20 m; 30 m keeps "same spot" without catching people 50 m ahead on the trail |
| `jumpThresholdM` | 40 m | below that the Kalman/plausibility layer (G1) already handles noise; only real jumps reach the veto |
| `peerAgreeRadiusM` | 40 m | if a peer is near the *new* fix, the group moved with us: accept |
| `minWalkM` | 20 m | 22 steps; a few shuffles at a table do not count as walking |
| `strideM` | 0.9 m | generous adult stride on mountain paths (short strides uphill make the walked distance smaller, i.e. the rule holds more, never accepts more) |
| step window | 5–120 s | time since the last accepted fix, clamped: < 5 s gives no steps yet, > 120 s is the longest window C-3 guarantees |
| `maxHoldMs` | 10 min | the guard must not freeze a user forever (peer phones can be wrong too); after 10 min of disagreement the own fix wins |
| `maxPeerAgeMs` | 30 s (was 12 s) | a still peer pings every 60 s via server and every 5 s via BLE (both below); 12 s dropped server-only peers between pings |
| `kGroupStaleFixAgeS` | 60 s | an own fix older than this is not a position, it is a memory |
| `kGroupStaleWireAccuracyM` | 99 m | > `maxPeerAccuracyMeters` (60) so every receiver already ignores it; fits the BLE byte (1–255) and the server accepts any accuracy |
| stationary group ping | 60 s (was 300 s) | peers must stay fresh for the consensus to have voters; 1 ping/min is ~1 % of a burst budget at rest |
| BLE beacon | every 5 s (gate max 4.5 s) | radio is cheap on BLE; keeps peers fresh without movement |
| expedition BLE | 120 s still / 15 s moving | unchanged expedition battery rule |

Edge cases, explicit:
- No anchor yet (first fix, or after `reset()`): accept, becomes anchor.
- No fresh co-located peer: accept (the guard needs voters; one user alone is G1's business).
- Phone without step counter (`recentSteps` null or returns null): hold only when `fix.stationary == true` (Kalman zero-velocity state); `stationary == null` → accept.
- Peer near the new fix (≤ 40 m): accept, even with 0 steps (car, lift, the whole group moved).
- During a hold the anchor and its time do not move; the step window grows to 120 s.
- Stale peers (`stale == true`, wire accuracy ≥ 99 m, or no `updatedAt`) never vote and never fuse.
- Own fix not fresh (> 6 s): the existing tether path runs; the guard is not consulted.
- Recording mode: unchanged; the caller (`fuseIncomingFix`) decides (G3 integration).

Must NOT change: IVW weights (`+64`, `+225`), gates 35/45/60 m, `maxOwnFixAgeMs`, `sharpSelfAccuracyM`, `FusedGpsResult` fields, existing wire values.

**Current code:** `app/lib/util/navigation/cooperative_gps_fusion.dart:1-228` (whole file; key lines quoted):

```dart
  static const int maxOwnFixAgeMs = 6000;
  static const int maxPeerAgeMs = 12000;
...
        final ageMs = nowMs - p.updatedAtMs;
        if (ageMs > maxPeerAgeMs || ageMs < -5000) continue;
...
    if (selfAcc <= sharpSelfAccuracyM || eligiblePeers.isEmpty) {
      return FusedGpsResult(
```

### B4 — consensus guard

- [ ] **Step 1 — failing tests.** Create `app/test/util/navigation/cooperative_gps_fusion_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/navigation/cooperative_gps_fusion.dart';

// Synthetic coordinates (DF-7). At lat 45.44: 1 m N = 0.000008983°,
// 1 m E = 0.000012802°.
const _t0 = 1700000000000;

SelfGpsObservation _self(
  double lat,
  double lon,
  int tMs, {
  double acc = 9.0,
  bool? stationary,
}) => SelfGpsObservation(
  lat: lat,
  lon: lon,
  accuracy: acc,
  timestampMs: tMs,
  stationary: stationary,
);

PeerGpsObservation _peer(
  String id,
  double lat,
  double lon,
  int tMs, {
  double acc = 8.0,
  bool stale = false,
}) => PeerGpsObservation(
  memberId: id,
  lat: lat,
  lon: lon,
  accuracy: acc,
  updatedAtMs: tMs,
  stale: stale,
);

// Anchor: the terrace. P1 is 10 m north, P2 is 15 m east of it.
const _aLat = 45.44000, _aLon = 25.55000;
const _p1Lat = 45.44009, _p1Lon = 25.55000;
const _p2Lat = 45.44000, _p2Lon = 25.55019;
// The bad fix: 300 m west.
const _jLat = 45.44000, _jLon = 25.54616;
// 100 m north, where everybody walks to.
const _wLat = 45.44090, _wLon = 25.55000;

List<PeerGpsObservation> _terracePeers(int tMs) => <PeerGpsObservation>[
  _peer('p1', _p1Lat, _p1Lon, tMs),
  _peer('p2', _p2Lat, _p2Lon, tMs),
];

void main() {
  group('GroupConsensusGuard', () {
    test('field pattern: still at the terrace, own fix jumps 300 m → hold; '
        'then everyone walks away together → accept', () {
      final guard = GroupConsensusGuard();
      var d = guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      expect(d.held, isFalse);
      expect(d.reason, ConsensusReason.firstFix);

      d = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 10000),
        peers: _terracePeers(_t0 + 9000),
        nowMs: _t0 + 10000,
        recentSteps: (_) => 0,
      );
      expect(d.held, isTrue);
      expect(d.reason, ConsensusReason.heldByGroup);
      expect(d.lat, _aLat);
      expect(d.lon, _aLon);
      expect(d.coLocatedPeerIds, <String>{'p1', 'p2'});
      expect(guard.isHolding, isTrue);

      d = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 20000),
        peers: _terracePeers(_t0 + 19000),
        nowMs: _t0 + 20000,
        recentSteps: (_) => 2,
      );
      expect(d.held, isTrue, reason: '2 steps = 1.8 m is not walking');

      final walking = <PeerGpsObservation>[
        _peer('p1', _wLat + 0.00009, _wLon, _t0 + 89000),
        _peer('p2', _wLat, _wLon + 0.00019, _t0 + 89000),
      ];
      d = guard.evaluate(
        fix: _self(_wLat, _wLon, _t0 + 90000),
        peers: walking,
        nowMs: _t0 + 90000,
        recentSteps: (_) => 110,
      );
      expect(d.held, isFalse);
      expect(guard.isHolding, isFalse);
      expect(guard.anchor!.lat, _wLat);
    });

    test('enough steps accept the jump even with peers at the terrace', () {
      final guard = GroupConsensusGuard();
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      final d = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 60000),
        peers: _terracePeers(_t0 + 59000),
        nowMs: _t0 + 60000,
        recentSteps: (_) => 140,
      );
      expect(d.held, isFalse);
      expect(d.reason, ConsensusReason.walked);
    });

    test('peers that moved with us accept the jump with 0 steps', () {
      final guard = GroupConsensusGuard();
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      final d = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 30000),
        peers: <PeerGpsObservation>[
          _peer('p1', _jLat + 0.00009, _jLon, _t0 + 29000),
          _peer('p2', _jLat, _jLon + 0.00019, _t0 + 29000),
        ],
        nowMs: _t0 + 30000,
        recentSteps: (_) => 0,
      );
      expect(d.held, isFalse);
    });

    test('walking away alone (60 steps) is accepted', () {
      final guard = GroupConsensusGuard();
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      final d = guard.evaluate(
        fix: _self(_aLat + 0.00054, _aLon, _t0 + 45000), // 60 m north
        peers: _terracePeers(_t0 + 44000),
        nowMs: _t0 + 45000,
        recentSteps: (_) => 60,
      );
      expect(d.held, isFalse);
      expect(d.reason, ConsensusReason.walked);
    });

    test('a jump below 40 m is never held', () {
      final guard = GroupConsensusGuard();
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      final d = guard.evaluate(
        fix: _self(_aLat, _aLon + 0.00038, _t0 + 5000), // ~30 m east
        peers: _terracePeers(_t0 + 4000),
        nowMs: _t0 + 5000,
        recentSteps: (_) => 0,
      );
      expect(d.held, isFalse);
      expect(d.reason, ConsensusReason.smallMove);
    });

    test('stale or old peers do not vote', () {
      final guard = GroupConsensusGuard();
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: const <PeerGpsObservation>[],
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      final stale = <PeerGpsObservation>[
        _peer('p1', _p1Lat, _p1Lon, _t0 + 9000, stale: true),
        _peer('p2', _p2Lat, _p2Lon, _t0 + 9000, acc: 99),
        _peer('p3', _p1Lat, _p2Lon, _t0 + 10000 - 31000),
      ];
      final d = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 10000),
        peers: stale,
        nowMs: _t0 + 10000,
        recentSteps: (_) => 0,
      );
      expect(d.held, isFalse);
      expect(d.reason, ConsensusReason.noPeers);
    });

    test('a 25 s old peer still votes', () {
      final guard = GroupConsensusGuard();
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: const <PeerGpsObservation>[],
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      final d = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 30000),
        peers: <PeerGpsObservation>[_peer('p1', _p1Lat, _p1Lon, _t0 + 5000)],
        nowMs: _t0 + 30000,
        recentSteps: (_) => 0,
      );
      expect(d.held, isTrue);
    });

    test('without a step counter: hold only when the filter says stationary', () {
      GroupConsensusGuard primed() {
        final g = GroupConsensusGuard();
        g.evaluate(
          fix: _self(_aLat, _aLon, _t0),
          peers: _terracePeers(_t0),
          nowMs: _t0,
        );
        return g;
      }

      final held = primed().evaluate(
        fix: _self(_jLat, _jLon, _t0 + 10000, stationary: true),
        peers: _terracePeers(_t0 + 9000),
        nowMs: _t0 + 10000,
      );
      expect(held.held, isTrue);

      final unknown = primed().evaluate(
        fix: _self(_jLat, _jLon, _t0 + 10000),
        peers: _terracePeers(_t0 + 9000),
        nowMs: _t0 + 10000,
        recentSteps: (_) => null,
      );
      expect(unknown.held, isFalse);
      expect(unknown.reason, ConsensusReason.noEvidence);
    });

    test('a hold ends after 10 min', () {
      final guard = GroupConsensusGuard();
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      final first = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 10000),
        peers: _terracePeers(_t0 + 9000),
        nowMs: _t0 + 10000,
        recentSteps: (_) => 0,
      );
      expect(first.held, isTrue);
      final late = guard.evaluate(
        fix: _self(_jLat, _jLon, _t0 + 10000 + 600000),
        peers: _terracePeers(_t0 + 609000),
        nowMs: _t0 + 610000,
        recentSteps: (_) => 0,
      );
      expect(late.held, isFalse);
      expect(late.reason, ConsensusReason.holdCap);
      expect(guard.anchor!.lon, _jLon);
    });

    test('the step window is the time since the anchor, clamped to 5–120 s', () {
      final guard = GroupConsensusGuard();
      final windows = <Duration>[];
      guard.evaluate(
        fix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        recentSteps: (_) => 0,
      );
      for (final dt in <int>[2000, 60000, 300000]) {
        guard.evaluate(
          fix: _self(_jLat, _jLon, _t0 + dt),
          peers: _terracePeers(_t0 + dt - 1000),
          nowMs: _t0 + dt,
          recentSteps: (w) {
            windows.add(w);
            return 0;
          },
        );
      }
      expect(windows, const <Duration>[
        Duration(seconds: 5),
        Duration(seconds: 60),
        Duration(seconds: 120),
      ]);
    });
  });

  group('CooperativeGpsFusion with consensus', () {
    test('a sharp (9 m) jumped fix is held, not passed through', () {
      final guard = GroupConsensusGuard();
      CooperativeGpsFusion.fuse(
        selfFix: _self(_aLat, _aLon, _t0),
        peers: _terracePeers(_t0),
        nowMs: _t0,
        consensus: guard,
        recentSteps: (_) => 0,
      );
      final r = CooperativeGpsFusion.fuse(
        selfFix: _self(_jLat, _jLon, _t0 + 10000),
        peers: _terracePeers(_t0 + 9000),
        nowMs: _t0 + 10000,
        consensus: guard,
        recentSteps: (_) => 0,
      )!;
      expect(r.source, FusedGpsSource.consensusHold);
      expect(r.source.wireValue, 'consensus-hold');
      expect(r.lat, _aLat);
      expect(r.lon, _aLon);
      expect(r.coLocatedPeerIds, <String>{'p1', 'p2'});
    });

    test('without a guard the behaviour is unchanged (sharp self wins)', () {
      final r = CooperativeGpsFusion.fuse(
        selfFix: _self(_jLat, _jLon, _t0 + 10000),
        peers: _terracePeers(_t0 + 9000),
        nowMs: _t0 + 10000,
      )!;
      expect(r.source, FusedGpsSource.self);
      expect(r.lon, _jLon);
    });

    test('stale peers are not fused', () {
      final r = CooperativeGpsFusion.fuse(
        selfFix: _self(_aLat, _aLon, _t0, acc: 30),
        peers: <PeerGpsObservation>[
          _peer('p1', _p1Lat, _p1Lon, _t0, stale: true),
        ],
        nowMs: _t0,
      )!;
      expect(r.source, FusedGpsSource.self);
      expect(r.fusedPeerCount, 0);
    });

    test('peer freshness is 30 s', () {
      expect(
        CooperativeGpsFusion.isPeerFresh(_peer('p', 0, 0, _t0 - 25000), _t0),
        isTrue,
      );
      expect(
        CooperativeGpsFusion.isPeerFresh(_peer('p', 0, 0, _t0 - 31000), _t0),
        isFalse,
      );
      expect(
        CooperativeGpsFusion.isPeerFresh(_peer('p', 0, 0, _t0 + 6000), _t0),
        isFalse,
        reason: 'more than 5 s in the future',
      );
    });
  });

  group('groupWireAccuracy', () {
    test('marks fixes older than 60 s as stale', () {
      expect(groupWireAccuracy(8, 10), 8);
      expect(groupWireAccuracy(8, 60), 8);
      expect(groupWireAccuracy(8, 61), 99);
      expect(groupWireAccuracy(150, 61), 150);
      expect(groupWireAccuracy(8, null), 8);
      expect(groupWireAccuracy(double.nan, 10), 15);
      expect(groupWireAccuracy(0, 10), 15);
      expect(isStaleWireAccuracy(99), isTrue);
      expect(isStaleWireAccuracy(60), isFalse);
    });
  });
}
```

- [ ] **Step 2 — run, expect failure.** `cd app && flutter test test/util/navigation/cooperative_gps_fusion_test.dart` → compile errors: `GroupConsensusGuard`, `ConsensusReason`, `groupWireAccuracy` undefined; `stationary`/`stale` are not parameters.

- [ ] **Step 3 — implement.** Replace `app/lib/util/navigation/cooperative_gps_fusion.dart` with:

```dart
import 'dart:math' as math;

import 'package:maplibre/maplibre.dart';

enum FusedGpsSource {
  self,
  cooperative,
  groupTether,

  /// The own fix jumped while the group and the step counter say we did not
  /// move: the last accepted position is kept (B4).
  consensusHold;

  String get wireValue => switch (this) {
    FusedGpsSource.self => 'self',
    FusedGpsSource.cooperative => 'cooperative',
    FusedGpsSource.groupTether => 'group-tether',
    FusedGpsSource.consensusHold => 'consensus-hold',
  };
}

/// An own fix older than this is sent as stale (C-9, client-side).
const int kGroupStaleFixAgeS = 60;

/// Accuracy sent for a stale own fix. Above
/// [CooperativeGpsFusion.maxPeerAccuracyMeters], so every receiver (old app
/// versions included) already ignores it; fits the BLE accuracy byte.
const double kGroupStaleWireAccuracyM = 99.0;

/// Accuracy to put on the wire (server ping and BLE) for an own fix of
/// [accuracyM] metres that is [fixAgeS] seconds old (null = unknown age).
double groupWireAccuracy(double accuracyM, int? fixAgeS) {
  final acc = (accuracyM.isFinite && accuracyM > 0) ? accuracyM : 15.0;
  if (fixAgeS != null && fixAgeS > kGroupStaleFixAgeS) {
    return math.max(acc, kGroupStaleWireAccuracyM);
  }
  return acc;
}

/// True when a received accuracy marks a stale peer fix.
bool isStaleWireAccuracy(double accuracyM) =>
    accuracyM >= kGroupStaleWireAccuracyM;

class SelfGpsObservation {
  const SelfGpsObservation({
    required this.lat,
    required this.lon,
    required this.accuracy,
    this.ele,
    required this.timestampMs,
    this.stationary,
  });

  final double lat;
  final double lon;
  final double accuracy;
  final double? ele;
  final int timestampMs;

  /// Zero-velocity state of the filter (C-1 `FilteredFix.stationary`);
  /// null when unknown (raw fixes).
  final bool? stationary;
}

class PeerGpsObservation {
  const PeerGpsObservation({
    required this.memberId,
    required this.lat,
    required this.lon,
    required this.accuracy,
    this.ele,
    required this.updatedAtMs,
    this.fixTime,
    this.stale = false,
  });

  final String memberId;
  final double lat;
  final double lon;
  final double accuracy;
  final double? ele;

  /// Phone-clock time the position was received/seen.
  final int updatedAtMs;

  /// Phone-clock time of the peer's fix when known (C-9); informational.
  final DateTime? fixTime;

  /// The sender marked the fix as stale, or it has no timestamp: never fused,
  /// never votes.
  final bool stale;
}

class FusedGpsResult {
  const FusedGpsResult({
    required this.lat,
    required this.lon,
    required this.accuracy,
    required this.source,
    required this.fusedPeerCount,
    this.coLocatedPeerIds = const <String>{},
  });

  final double lat;
  final double lon;
  final double accuracy;
  final FusedGpsSource source;
  final int fusedPeerCount;
  final Set<String> coLocatedPeerIds;

  Geographic get geographic => Geographic(lat: lat, lon: lon);
}

enum ConsensusReason {
  firstFix,
  smallMove,
  noPeers,
  peersAgree,
  walked,
  noEvidence,
  holdCap,
  heldByGroup,
}

class ConsensusDecision {
  const ConsensusDecision({
    required this.held,
    required this.reason,
    required this.lat,
    required this.lon,
    required this.accuracy,
    this.coLocatedPeerIds = const <String>{},
  });

  /// True: use [lat]/[lon] (the anchor) instead of the new fix.
  final bool held;
  final ConsensusReason reason;
  final double lat;
  final double lon;
  final double accuracy;

  /// Fresh peers within [GroupConsensusGuard.coLocatedRadiusM] of the anchor.
  final Set<String> coLocatedPeerIds;
}

/// Consensus outlier rejection (B4): a jump of the own fix is held when fresh
/// peers that were with us are still where we were AND we did not walk.
///
/// One instance per navigation session; [reset] when the group changes.
class GroupConsensusGuard {
  GroupConsensusGuard();

  static const double coLocatedRadiusM = 30.0;
  static const double jumpThresholdM = 40.0;
  static const double peerAgreeRadiusM = 40.0;
  static const double minWalkM = 20.0;
  static const double strideM = 0.9;
  static const int minStepWindowMs = 5000;
  static const int maxStepWindowMs = 120000;
  static const int maxHoldMs = 600000;

  SelfGpsObservation? _anchor;
  int? _holdStartMs;

  /// Last accepted own fix.
  SelfGpsObservation? get anchor => _anchor;

  bool get isHolding => _holdStartMs != null;

  void reset() {
    _anchor = null;
    _holdStartMs = null;
  }

  ConsensusDecision evaluate({
    required SelfGpsObservation fix,
    required List<PeerGpsObservation> peers,
    required int nowMs,
    int? Function(Duration window)? recentSteps,
  }) {
    final anchor = _anchor;
    if (anchor == null) return _accept(fix, ConsensusReason.firstFix);

    final anchorGeo = Geographic(lat: anchor.lat, lon: anchor.lon);
    final fixGeo = Geographic(lat: fix.lat, lon: fix.lon);
    final jumpM = SphericalGreatCircle(anchorGeo).distanceTo(fixGeo);
    if (!jumpM.isFinite || jumpM <= jumpThresholdM) {
      return _accept(fix, ConsensusReason.smallMove);
    }

    final coLocated = <PeerGpsObservation>[];
    for (final p in peers) {
      if (!CooperativeGpsFusion.isPeerFresh(p, nowMs)) continue;
      final d = SphericalGreatCircle(
        anchorGeo,
      ).distanceTo(Geographic(lat: p.lat, lon: p.lon));
      if (d.isFinite && d <= coLocatedRadiusM) coLocated.add(p);
    }
    if (coLocated.isEmpty) return _accept(fix, ConsensusReason.noPeers);

    for (final p in peers) {
      if (!CooperativeGpsFusion.isPeerFresh(p, nowMs)) continue;
      final d = SphericalGreatCircle(
        fixGeo,
      ).distanceTo(Geographic(lat: p.lat, lon: p.lon));
      if (d.isFinite && d <= peerAgreeRadiusM) {
        return _accept(fix, ConsensusReason.peersAgree);
      }
    }

    final windowMs = (nowMs - anchor.timestampMs).clamp(
      minStepWindowMs,
      maxStepWindowMs,
    );
    final steps = recentSteps?.call(Duration(milliseconds: windowMs));
    if (steps != null) {
      if (steps * strideM >= minWalkM) {
        return _accept(fix, ConsensusReason.walked);
      }
    } else if (fix.stationary != true) {
      return _accept(fix, ConsensusReason.noEvidence);
    }

    final holdStart = _holdStartMs ??= nowMs;
    if (nowMs - holdStart >= maxHoldMs) {
      return _accept(fix, ConsensusReason.holdCap);
    }
    // TODO(wave-f-integration): NavTrace.instance.event('fusion', {'action': 'consensus-hold', 'jumpM': jumpM.round(), 'peers': coLocated.length, 'steps': steps});
    return ConsensusDecision(
      held: true,
      reason: ConsensusReason.heldByGroup,
      lat: anchor.lat,
      lon: anchor.lon,
      accuracy: anchor.accuracy,
      coLocatedPeerIds: {for (final p in coLocated) p.memberId},
    );
  }

  ConsensusDecision _accept(SelfGpsObservation fix, ConsensusReason reason) {
    _anchor = fix;
    _holdStartMs = null;
    return ConsensusDecision(
      held: false,
      reason: reason,
      lat: fix.lat,
      lon: fix.lon,
      accuracy: fix.accuracy,
    );
  }
}

/// Best Linear Unbiased Estimator (Inverse-Variance Weighting) in local tangent
/// ENU coordinates for nearby live hiking group peers, guarded by a strict
/// proximity gate (`dist <= max(35 m, selfAcc + peerAcc)`) and freshness gate
/// (`age <= 30 s`, not stale), plus automatic `groupTether` when own GPS drops
/// out `> 6 s`, plus the optional [GroupConsensusGuard] veto on jumps.
class CooperativeGpsFusion {
  const CooperativeGpsFusion._();

  static const int maxOwnFixAgeMs = 6000;
  static const int maxPeerAgeMs = 30000;
  static const double minProximityGateMeters = 35.0;
  static const double maxPeerAccuracyMeters = 60.0;
  static const double tetherLastKnownMaxDistM = 45.0;
  static const double sharpSelfAccuracyM = 12.0;

  /// Fresh = valid coordinates and accuracy (≤ 60 m), not stale, seen within
  /// [maxPeerAgeMs] and at most 5 s in the future (clock skew).
  static bool isPeerFresh(PeerGpsObservation p, int nowMs) {
    if (p.stale) return false;
    if (!p.lat.isFinite || !p.lon.isFinite) return false;
    if (!p.accuracy.isFinite ||
        p.accuracy <= 0.0 ||
        p.accuracy > maxPeerAccuracyMeters) {
      return false;
    }
    final ageMs = nowMs - p.updatedAtMs;
    return ageMs <= maxPeerAgeMs && ageMs >= -5000;
  }

  static FusedGpsResult? fuse({
    required SelfGpsObservation? selfFix,
    required List<PeerGpsObservation> peers,
    Set<String> lastCoLocatedPeerIds = const <String>{},
    required int nowMs,
    GroupConsensusGuard? consensus,
    int? Function(Duration window)? recentSteps,
  }) {
    final hasValidSelfCoords =
        selfFix != null && selfFix.lat.isFinite && selfFix.lon.isFinite;
    final hasFreshSelf =
        selfFix != null &&
        hasValidSelfCoords &&
        (nowMs - selfFix.timestampMs) <= maxOwnFixAgeMs;

    if (!hasFreshSelf) {
      final tetherPeers = <PeerGpsObservation>[];
      for (final p in peers) {
        if (!isPeerFresh(p, nowMs)) continue;

        var wasNearby = lastCoLocatedPeerIds.contains(p.memberId);
        if (!wasNearby && selfFix != null && hasValidSelfCoords) {
          final d = SphericalGreatCircle(
            Geographic(lat: selfFix.lat, lon: selfFix.lon),
          ).distanceTo(Geographic(lat: p.lat, lon: p.lon));
          if (d.isFinite && d <= tetherLastKnownMaxDistM) {
            wasNearby = true;
          }
        }
        if (wasNearby) {
          tetherPeers.add(p);
        }
      }

      if (tetherPeers.isEmpty) {
        return null;
      }

      final origin = tetherPeers.first;
      const mPerDegLat = 111320.0;
      final mPerDegLon =
          111320.0 * math.max(0.1, math.cos(origin.lat * math.pi / 180.0));

      var sumW = 0.0;
      var sumE = 0.0;
      var sumN = 0.0;
      final coLocated = <String>{};

      for (final p in tetherPeers) {
        coLocated.add(p.memberId);
        final e = (p.lon - origin.lon) * mPerDegLon;
        final n = (p.lat - origin.lat) * mPerDegLat;
        // 15 m formation dispersion -> hypot(peer.accuracy, 15.0) for 1 peer.
        final w = 1.0 / (p.accuracy * p.accuracy + 225.0);
        sumW += w;
        sumE += w * e;
        sumN += w * n;
      }

      return FusedGpsResult(
        lat: origin.lat + (sumN / sumW) / mPerDegLat,
        lon: origin.lon + (sumE / sumW) / mPerDegLon,
        accuracy: math.sqrt(1.0 / sumW),
        source: FusedGpsSource.groupTether,
        fusedPeerCount: tetherPeers.length,
        coLocatedPeerIds: coLocated,
      );
    }

    if (consensus != null) {
      final decision = consensus.evaluate(
        fix: selfFix,
        peers: peers,
        nowMs: nowMs,
        recentSteps: recentSteps,
      );
      if (decision.held) {
        return FusedGpsResult(
          lat: decision.lat,
          lon: decision.lon,
          accuracy: decision.accuracy,
          source: FusedGpsSource.consensusHold,
          fusedPeerCount: 0,
          coLocatedPeerIds: decision.coLocatedPeerIds,
        );
      }
    }

    final selfAcc = (selfFix.accuracy.isFinite && selfFix.accuracy > 0.0)
        ? selfFix.accuracy
        : 15.0;
    final selfGeo = Geographic(lat: selfFix.lat, lon: selfFix.lon);
    final eligiblePeers = <PeerGpsObservation>[];
    final nextCoLocated = <String>{};

    for (final p in peers) {
      if (!isPeerFresh(p, nowMs)) continue;

      final distM = SphericalGreatCircle(
        selfGeo,
      ).distanceTo(Geographic(lat: p.lat, lon: p.lon));
      if (!distM.isFinite) continue;

      final gateM = math.max(minProximityGateMeters, selfAcc + p.accuracy);
      if (distM <= tetherLastKnownMaxDistM || distM <= gateM) {
        nextCoLocated.add(p.memberId);
      }
      if (distM <= gateM) {
        eligiblePeers.add(p);
      }
    }

    if (selfAcc <= sharpSelfAccuracyM || eligiblePeers.isEmpty) {
      return FusedGpsResult(
        lat: selfFix.lat,
        lon: selfFix.lon,
        accuracy: selfAcc,
        source: FusedGpsSource.self,
        fusedPeerCount: 0,
        coLocatedPeerIds: nextCoLocated,
      );
    }

    const mPerDegLat = 111320.0;
    final mPerDegLon =
        111320.0 * math.max(0.1, math.cos(selfFix.lat * math.pi / 180.0));

    final wSelf = 1.0 / math.max(9.0, selfAcc * selfAcc);
    var sumW = wSelf;
    var sumE = 0.0;
    var sumN = 0.0;

    for (final p in eligiblePeers) {
      final e = (p.lon - selfFix.lon) * mPerDegLon;
      final n = (p.lat - selfFix.lat) * mPerDegLat;
      final w = 1.0 / (p.accuracy * p.accuracy + 64.0);
      sumW += w;
      sumE += w * e;
      sumN += w * n;
    }

    return FusedGpsResult(
      lat: selfFix.lat + (sumN / sumW) / mPerDegLat,
      lon: selfFix.lon + (sumE / sumW) / mPerDegLon,
      accuracy: math.sqrt(1.0 / sumW),
      source: FusedGpsSource.cooperative,
      fusedPeerCount: eligiblePeers.length,
      coLocatedPeerIds: nextCoLocated,
    );
  }
}
```

   Note for the implementer: `FusedGpsSource` is switched on elsewhere. Run `grep -rn "FusedGpsSource\." app/lib app/test` and give every exhaustive `switch` a `consensusHold` arm with the same behaviour as `self` (today only `wireValue` switches; NavTrace/debug overlays print `wireValue`).

- [ ] **Step 4 — run, expect pass.** `cd app && flutter test test/util/navigation/cooperative_gps_fusion_test.dart test/util/navigation/smart_navigation_test.dart` → all pass (15 new, 3 existing).

### B4 — keep peers fresh: scheduler, server ping, BLE beacon

**Current code** (`radio_sync_scheduler.dart:58-59`):

```dart
    if (sosActive) return const Duration(seconds: 10);
    if (isStationary) return const Duration(seconds: 300);
```

(`radio_sync_scheduler_test.dart:186-194`):

```dart
      expect(
        RadioSyncScheduler.computeBaseInterval(
          sosActive: false,
          isStationary: true,
          hasActiveGroup: true,
          uiForeground: true,
          expeditionMode: false,
        ),
        const Duration(seconds: 300),
      );
```

**Current code** (`nav_live_sync_controller.dart:185-212`): the BLE block quoted at the top of this file's primer, `if (activeGroup != null && _isBleSupported()) { final stationaryBle = Duration(milliseconds: _isStationarySleep() ? 120000 : 15000); if (_bleGroupBroadcastGate.checkAndRecord(fix, now, maxElapsedOverride: stationaryBle)) { … BleGroupPosPacket(…, accuracyM: accM, …, timestampSec: now.toUtc().millisecondsSinceEpoch ~/ 1000); unawaited(_publishBleGroupPosition(pkt)); } }`. Ping (`:254-255`): `final rawAcc = _latestAccuracy(); final acc = (rawAcc != null && rawAcc > 0) ? rawAcc : 15.0;`.

- [ ] **Step 5 — failing tests.**
   1. In `radio_sync_scheduler_test.dart`, change the expectation at `:194` from `const Duration(seconds: 300)` to `const Duration(seconds: 60)` and add right after that `expect(...)`:

```dart
      expect(
        RadioSyncScheduler.computeBaseInterval(
          sosActive: false,
          isStationary: true,
          hasActiveGroup: true,
          uiForeground: true,
          expeditionMode: true,
        ),
        const Duration(seconds: 300),
        reason: 'expedition keeps the long stationary interval',
      );
      expect(
        RadioSyncScheduler.computeBaseInterval(
          sosActive: false,
          isStationary: true,
          hasActiveGroup: false,
          uiForeground: true,
          expeditionMode: false,
        ),
        const Duration(seconds: 300),
        reason: 'no group: nobody needs our position',
      );
```
   2. Append inside `main()` of `nav_live_sync_group_wave_f_test.dart`:

```dart
  group('NavLiveSyncController freshness (B4)', () {
    test('a fix older than 60 s is pinged as stale (99 m)', () async {
      final service = _GroupService();
      final h = _Harness(
        service: service,
        clock: () => t0,
        fixTime: () => t0.subtract(const Duration(seconds: 70)),
      );
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session();
      await h.burst();
      await _settle();
      expect(service.pingedAccuracy, <double>[99.0]);
    });

    test('a fresh fix is pinged with its own accuracy', () async {
      final service = _GroupService();
      final h = _Harness(
        service: service,
        clock: () => t0,
        fixTime: () => t0.subtract(const Duration(seconds: 3)),
      );
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session();
      await h.burst();
      await _settle();
      expect(service.pingedAccuracy, <double>[8.0]);
    });

    test('BLE beacon every 5 s while standing still', () {
      fakeAsync((async) {
        final h = _Harness(
          service: _GroupService(),
          clock: () => t0.add(async.elapsed),
          bleSupported: true,
          fixTime: () => t0.add(async.elapsed),
        );
        h.ctrl.groupSession.value = _session();
        async.elapse(const Duration(seconds: 25));
        expect(h.published, hasLength(5));
        final ts = h.published.map((p) => p.timestampSec).toList();
        for (var i = 1; i < ts.length; i++) {
          expect(ts[i], greaterThan(ts[i - 1]));
        }
        h.ctrl.groupSession.value = null;
        async.elapse(const Duration(seconds: 20));
        expect(h.published, hasLength(5), reason: 'timer stops without group');
        h.ctrl.dispose();
      });
    });

    test('expedition + stationary: BLE every 120 s', () {
      fakeAsync((async) {
        final h = _Harness(
          service: _GroupService(),
          clock: () => t0.add(async.elapsed),
          bleSupported: true,
          expedition: true,
          stationarySleep: true,
        );
        h.ctrl.groupSession.value = _session();
        async.elapse(const Duration(seconds: 125));
        expect(h.published, hasLength(2));
        h.ctrl.dispose();
      });
    });

    test('BLE packet carries 99 m once the own fix is older than 60 s', () {
      fakeAsync((async) {
        final h = _Harness(
          service: _GroupService(),
          clock: () => t0.add(async.elapsed),
          bleSupported: true,
          fixTime: () => t0,
        );
        h.ctrl.groupSession.value = _session();
        async.elapse(const Duration(seconds: 5));
        expect(h.published.last.accuracyM, 8);
        async.elapse(const Duration(seconds: 65));
        expect(h.published.last.accuracyM, 99);
        h.ctrl.dispose();
      });
    });
  });
```

- [ ] **Step 6 — run, expect failure.** `cd app && flutter test test/services/power/radio_sync_scheduler_test.dart test/services/navigation/nav_live_sync_group_wave_f_test.dart` → scheduler: `Expected: 0:01:00.000000 Actual: 0:05:00.000000`; sync: `pingedAccuracy` is `[8.0]` in the stale test, `published` is empty in the beacon tests.

- [ ] **Step 7 — implement.**
   1. `radio_sync_scheduler.dart:59`:
      ```dart
          if (isStationary) {
            // B4: peers need our position for the group consensus; 1/min at rest.
            return (hasActiveGroup && !expeditionMode)
                ? const Duration(seconds: 60)
                : const Duration(seconds: 300);
          }
      ```
   2. `nav_live_sync_controller.dart` fields (next to `_bleGroupBroadcastGate`):
      ```dart
        /// BLE group beacon period (B4): keeps peers fresh while standing still.
        static const Duration kBleBeaconTick = Duration(seconds: 5);
        Timer? _bleBeaconTimer;
        int _lastBleTimestampSec = 0;
      ```
   3. Replace the BLE block in `onLiveCommunityFix` (`:186-212`, from `final activeGroup = groupSession.value;` through the closing `}` of `if (activeGroup != null && _isBleSupported())`) with
      ```dart
          final activeGroup = groupSession.value;
          _syncBleBeaconTimer();
          _maybeBroadcastBleGroupPosition(fix, usableAlt, now);
      ```
      (`activeGroup` is still used by the `_evaluateGroupAlerts` lines below.)
   4. New methods (after `onLiveCommunityFix`):
      ```dart
        void _syncBleBeaconTimer() {
          final want = groupSession.value != null && _isBleSupported();
          if (want) {
            _bleBeaconTimer ??= Timer.periodic(
              kBleBeaconTick,
              (_) => _onBleBeaconTick(),
            );
          } else {
            _bleBeaconTimer?.cancel();
            _bleBeaconTimer = null;
          }
        }

        void _onBleBeaconTick() {
          if (!_isActive()) return;
          final pos = _currentGeoFix();
          if (pos == null) return;
          _maybeBroadcastBleGroupPosition(pos, null, _clock());
        }

        Duration _bleMaxElapsed() {
          if (_isExpeditionMode()) {
            return Duration(milliseconds: _isStationarySleep() ? 120000 : 15000);
          }
          // Just under the 5 s tick so every tick may fire.
          return const Duration(milliseconds: 4500);
        }

        int? _fixAgeS(DateTime now) {
          final t = _latestFixTime();
          if (t == null) return null;
          return now.difference(t).inSeconds;
        }

        void _maybeBroadcastBleGroupPosition(
          ml.Geographic fix,
          double? usableAlt,
          DateTime now,
        ) {
          final activeGroup = groupSession.value;
          if (activeGroup == null || !_isBleSupported()) return;
          // timestampSec is the receivers' dedupe key: strictly increasing.
          final tsSec = now.toUtc().millisecondsSinceEpoch ~/ 1000;
          if (tsSec <= _lastBleTimestampSec) return;
          if (!_bleGroupBroadcastGate.checkAndRecord(
            fix,
            now,
            maxElapsedOverride: _bleMaxElapsed(),
          )) {
            return;
          }
          _lastBleTimestampSec = tsSec;
          final accM = groupWireAccuracy(
            _latestAccuracy() ?? 15.0,
            _fixAgeS(now),
          ).round().clamp(1, 255);
          final eleM = (usableAlt ?? _userAltitudeM() ?? 0.0).round();
          final pkt = BleGroupPosPacket(
            memberIdHex: activeGroup.selfMemberId,
            lat: fix.lat,
            lon: fix.lon,
            eleM: eleM,
            accuracyM: accM,
            inNavigation: true,
            headingDeg: _latestHeading(),
            speedMps: _latestSpeed(),
            displayName: _selfGroupDisplayName(),
            timestampSec: tsSec,
          );
          unawaited(_publishBleGroupPosition(pkt));
        }
      ```
      Replace the empty `_syncBleBeaconTimer() {}` from B2 Step 9 with the version above.
   5. Ping (`:254-255`):
      ```dart
            final rawAcc = _latestAccuracy();
            final acc = groupWireAccuracy(
              (rawAcc != null && rawAcc > 0) ? rawAcc : 15.0,
              _fixAgeS(_clock()),
            );
      ```
      Add the `groupWireAccuracy` import if B2 Step 9.1 skipped it.
   6. `dispose()`: after `groupSession.removeListener(_syncBleBeaconTimer);` add `_bleBeaconTimer?.cancel(); _bleBeaconTimer = null;`.

   Behaviour note: in widget tests that set a group with `isBleSupported: () => true`, the periodic timer runs until `dispose()`; every existing widget test disposes the navigation screen, which calls `_liveSync.dispose()` (`navigation_screen.dart:2875`). If a test reports "A Timer is still pending", it is missing a dispose, not a bug in the timer.

   7. `navigation_screen.dart` `_peerObservations` (`:866-884`): replace the `PeerGpsObservation(...)` with
      ```dart
                PeerGpsObservation(
                  memberId: p.memberId,
                  lat: p.lat,
                  lon: p.lon,
                  accuracy: p.accuracy,
                  ele: p.ele,
                  // No timestamp = unknown age = never fused (B4).
                  updatedAtMs: p.updatedAt?.millisecondsSinceEpoch ?? 0,
                  fixTime: p.updatedAt,
                  stale: p.updatedAt == null || isStaleWireAccuracy(p.accuracy),
                ),
      ```
      (`isStaleWireAccuracy` comes from the existing `cooperative_gps_fusion.dart` import; `nowMs` stays a parameter, it is still used by callers' signatures.)

- [ ] **Step 8 — run, expect pass.** `cd app && flutter test test/util/navigation/ test/services/power/radio_sync_scheduler_test.dart test/services/navigation/ test/components/navigation/ test/provider/` → all pass.

- [ ] **Step 9 — analyze.** `cd app && flutter analyze lib/util/navigation/cooperative_gps_fusion.dart lib/services/power/radio_sync_scheduler.dart lib/services/navigation/nav_live_sync_controller.dart lib/routes/navigation_screen.dart test/util/navigation/cooperative_gps_fusion_test.dart test/services/power/radio_sync_scheduler_test.dart test/services/navigation/nav_live_sync_group_wave_f_test.dart` → `No issues found!` (If `_peerObservations`' `nowMs` becomes unused, analyze does not flag parameters; keep it.)

**References:** `app/lib/services/ble/ble_mesh_protocol.dart:1251-1269` (dedupe on `memberId+timestampSec`), `:334-554` (accuracy byte 1–255); `app/lib/util/navigation/move_or_elapsed_gate.dart:32-55` (hybrid gate); `00-contracts.md` C-1, C-3, C-9; consensus/outlier rejection by majority vote is the standard RANSAC-style idea reduced to one hypothesis ("we did not move") checked against independent sensors.

---

## Integration notes

Each item below is a `TODO(wave-f-integration)` to resolve when G1/G3 land.

1. **NavLiveSyncController construction** (`navigation_screen.dart:577-612`, owned by integration). Add two arguments:
   ```dart
        latestFixTime: () => _lastRawSelfFix == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(_lastRawSelfFix!.timestampMs),
        isExpeditionMode: () => _powerEngine.effectiveExpeditionMode,
   ```
   After G1 lands, `latestFixTime` returns the latest `FilteredFix.time` (`() => _lastFilteredFix?.time`). Until then pings and BLE behave as before (unknown age = not stale) except the beacon and the 60 s ping.

2. **Fusion guard** in `nav_track_progress_controller.dart` (`fuseIncomingFix`, `:307-329`, G3 owns the file). Field and call:
   ```dart
     final GroupConsensusGuard _consensus = GroupConsensusGuard();

     FusedGpsResult? fuseIncomingFix(
       SelfGpsObservation selfFix, {
       required double rawAccuracy,
       required int nowMs,
     }) {
       final peers =
           _resolvePeerObservations?.call(nowMs) ?? const <PeerGpsObservation>[];
       final fused = CooperativeGpsFusion.fuse(
         selfFix: selfFix,
         peers: peers,
         lastCoLocatedPeerIds: _lastCoLocatedPeerIds,
         nowMs: nowMs,
         consensus: _consensus,
         recentSteps: _recentSteps,
       );
       ...
   ```
   - The `isRecording ? null :` guard goes (main plan C5: recording in a group benefits too). If G3 decides to keep it, the consensus is simply not used while recording.
   - New optional ctor param on the progress controller: `int? Function(Duration window)? recentSteps` stored as `_recentSteps`, wired in `navigation_screen.dart` to `_powerEngine.recentSteps` (C-3).
   - `clearCoLocatedPeers()` adds `_consensus.reset();` (called on leave/join).

3. **FilteredFix adapter** (C-1). Add to `cooperative_gps_fusion.dart` once `FilteredFix` exists:
   ```dart
   SelfGpsObservation selfObservationFromFilteredFix(FilteredFix f) =>
       SelfGpsObservation(
         lat: f.lat,
         lon: f.lon,
         accuracy: f.accuracyM,
         ele: f.altitudeM,
         timestampMs: f.time.millisecondsSinceEpoch,
         stationary: f.stationary,
       );
   ```
   G1's per-fix handler (`navigation_screen.dart:754-841`, call at `:787-791`) passes `selfObservationFromFilteredFix(filtered)` instead of building from the raw fix. When `fused?.source == FusedGpsSource.consensusHold`: do not append a breadcrumb, do not add distance/elevation stats, do not move the camera to the raw fix; show the held position. Today's callers that pass raw fixes keep compiling (`stationary` is optional, null = accept when there is no step counter).

4. **NavTrace.** Replace each `// TODO(wave-f-integration): NavTrace…` line in `group_session_provider.dart`, `nav_live_sync_controller.dart` and `cooperative_gps_fusion.dart` with the actual call once G1's NavTrace API is final (events: `group/restore-ok`, `group/restore-wait`, `group/restore-expired`, `group/expired`, `fusion/consensus-hold`).

5. **`_openLiveGroupSheet`** (`navigation_screen.dart:~1666-1700`, not owned by G2). Add to its `showLiveGroupSheet(...)` call:
   ```dart
        waitingForNetworkListenable: ref
            .read(globalGroupSessionProvider.notifier)
            .waitingForNetworkNotifier,
        rejoinCode: ref
            .read(globalGroupSessionProvider.notifier)
            .rejoinCodeFor(widget.isRecording ? null : widget.id),
   ```

6. **Optional ping body fields.** If integration wants them for logs, `pingGroup` may add `'fix_age_s': ageS` to the body; the server ignores unknown fields (`BindBody`, plain `json.Decoder`). Not needed for behaviour; G2 does not add it.

7. **C7 (file validation).** Already done in `GroupSessionStore._read` (B1): invalid/corrupt → deleted, treated as absent.

---

## Verification checklist

- [ ] Step 0 keys exist in `app_en.arb` and `app_ro.arb` (`group_rejoin_last`, `group_expired`, `group_offline_fallback`, `group_member_last_seen`, `group_waiting_network`) and `flutter gen-l10n` output is present.
- [ ] `cd app && flutter test test/provider/group_session_store_test.dart` → 10 pass.
- [ ] `cd app && flutter test test/provider/group_session_restore_test.dart` → 14 pass.
- [ ] `cd app && flutter test test/components/navigation/group_sheet_wave_f_test.dart` → 7 pass.
- [ ] `cd app && flutter test test/services/navigation/nav_live_sync_group_wave_f_test.dart` → 11 pass (3 B2, 3 B3, 5 B4).
- [ ] `cd app && flutter test test/util/navigation/cooperative_gps_fusion_test.dart` → 15 pass.
- [ ] Regression: `cd app && flutter test test/util/navigation/smart_navigation_test.dart test/services/power/radio_sync_scheduler_test.dart test/components/navigation/ test/services/navigation/ test/services/trail_live_models_test.dart test/routes/explore_quick_chips_test.dart` → all pass.
- [ ] `cd app && flutter analyze lib/services/group_session_store.dart lib/provider/group_session_provider.dart lib/components/navigation/group_sheet.dart lib/routes/navigation_screen.dart lib/services/navigation/nav_live_sync_controller.dart lib/util/navigation/cooperative_gps_fusion.dart lib/services/power/radio_sync_scheduler.dart` → `No issues found!`
- [ ] `grep -rn "isRo ?" app/lib/components/navigation/group_sheet.dart app/lib/provider/group_session_provider.dart` shows no new lines added by G2.
- [ ] Simulator (against a local or staging server, never production): create a group, kill the app from the app switcher, reopen → the group sheet shows the same code and members within one ping; airplane mode on, kill, reopen → code card shows „Aștept semnal ca să reconectez grupul”; airplane off → the row disappears within ~15 s.
- [ ] Simulator: leave the group → „Creează grup” card shows „Reintră în grupul XXXX XXXX”; tap → back in the same group.
- [ ] Simulator: type a made-up code `ZZZZ ZZZZ` while online → „Grupul s-a încheiat” (or equivalent `group_expired` text), no Bluetooth group created.
- [ ] Two devices at the same spot, one simulated location jump of 300 m (Xcode location simulation) with no walking → the jumping device's blue dot stays (NavTrace shows `consensus-hold` once wired).

---

## Open questions for the owner

**Answered by the owner on 2026-11-22:** question 1 — show „grupul s-a încheiat” (default). Question 3 — grey in the sheet only, the map keeps today's markers (default). Questions 2 and 4 — defaults kept.

1. **Typed code that the server does not know (404).** Show „grupul s-a încheiat” and create nothing (default), or still create a Bluetooth-only group with that code in case the others are offline too? *Default: show the message; Bluetooth-only only when there is no network at all.*
2. **Server relay of fix age.** Should a later wave add `fix_age_s` to the server (Go) so web watchers also see stale members? *Default: no, the 99 m convention is enough for the app; revisit with the web watch page.*
3. **Grey markers on the map** for members not seen for 3 min (the sheet greys them in this wave). *Default: not in Wave F; the map keeps today's markers.*
4. **Hold cap of 10 min** for the consensus veto. *Default: 10 min; shorter makes a stuck GPS visible sooner, longer protects longer breaks.*
